use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use mihon_apk_runtime::{
    Headers, Host, Response, Session, APK_LIMIT, BODY_LIMIT, FILES_LIMIT, FINAL_URL, MEMO_LIMIT,
    STORE_LIMIT,
};
use parking_lot::Mutex;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    collections::HashMap,
    ffi::{c_char, CStr, CString},
    fs,
    io::{Read, Write},
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, AtomicU64, Ordering},
        Arc, LazyLock,
    },
    time::{Duration, Instant},
};

mod server;

struct Installed {
    session: Session,
    file: Option<PathBuf>,
    saved: Vec<u8>,
    memos: Vec<u8>,
    files: Vec<u8>,
}

#[derive(Clone, Copy, PartialEq, Debug)]
enum Zone {
    Site,
    Outside,
}

struct Outgoing {
    headers: Vec<(String, String)>,
    clearance: bool,
    paired: bool,
}

#[derive(Default)]
struct Relay {
    extension: u8,
    webview: u8,
    outcome: u8,
}

fn challenged(url: &url::Url, res: &reqwest::Response) -> bool {
    url.path().starts_with("/.within.website")
        || matches!(res.status().as_u16(), 403 | 503)
            && res
                .headers()
                .get("server")
                .is_some_and(|v| v.as_bytes().starts_with(b"cloudflare"))
}

#[derive(Clone, Copy, PartialEq)]
enum Reach {
    Host,
    Domain,
    Unknown,
}

struct Cookie {
    host: String,
    reach: Reach,
    name: String,
    value: String,
}

fn cookie_key(key: &str) -> (&str, Reach) {
    match key.as_bytes().first() {
        Some(b'=') => (&key[1..], Reach::Host),
        Some(b'.') => (&key[1..], Reach::Domain),
        _ => (key, Reach::Unknown),
    }
}

fn bucket_key(host: &str, reach: Reach) -> String {
    let mark = match reach {
        Reach::Host => "=",
        Reach::Domain => ".",
        Reach::Unknown => "",
    };
    format!("{mark}{host}")
}

fn cookie_attributes(line: &str) -> impl Iterator<Item = (&str, &str)> {
    line.split(';')
        .skip(1)
        .filter_map(|part| part.trim().split_once('='))
}

fn expired<'a>(attributes: impl Iterator<Item = (&'a str, &'a str)>) -> bool {
    let (mut age, mut date) = (None, None);
    for (key, value) in attributes {
        if key.eq_ignore_ascii_case("max-age") {
            age = value.trim().parse::<i64>().ok();
        } else if key.eq_ignore_ascii_case("expires") {
            date = chrono::DateTime::parse_from_rfc2822(&value.trim().replace('-', " ")).ok();
        }
    }
    match (age, date) {
        (Some(age), _) => age <= 0,
        (None, Some(date)) => date <= chrono::Utc::now(),
        (None, None) => false,
    }
}

fn within(host: &str, domain: &str) -> bool {
    host.strip_suffix(domain).is_some_and(|s| s.ends_with('.'))
}

fn header(pairs: &[(String, String)]) -> String {
    let pairs = pairs.iter().map(|(name, value)| format!("{name}={value}"));
    pairs.collect::<Vec<_>>().join("; ")
}

fn same_site(a: &str, b: &str) -> bool {
    !a.is_empty()
        && (a == b || psl::domain_str(a).is_some_and(|site| Some(site) == psl::domain_str(b)))
}

fn jellyfin_approval(req: &Value) -> Option<&Value> {
    if !matches!(
        req["digest"].as_str(),
        Some(
            "be6028c529b767a6bbcf3ec063dad9aeecb1497f237529fe6b3ae61d75d10910"
                | "6e72dfd9643f51a1ec56b26dbde1fca320186a5993c156b49b5af1dfc96d4f1b"
        )
    ) {
        return None;
    }
    let approval = &req["jellyfinApproval"];
    let generation = approval["generation"].as_str()?;
    if generation.len() != 48
        || !generation.bytes().all(|b| b.is_ascii_hexdigit())
        || approval["sourceId"] != req["sourceId"]
        || approval["digest"] != req["digest"]
        || !approval["localId"].is_i64()
    {
        return None;
    }
    let address = approval["address"].as_str()?;
    let url = url::Url::parse(address).ok()?;
    if url.origin().ascii_serialization() != approval["origin"].as_str()?
        || url.query().is_some()
        || url.fragment().is_some()
    {
        return None;
    }
    let mut fields = req["preferences"]
        .as_array()?
        .iter()
        .filter(|p| p["key"] == "host_url");
    if fields.next()?["editTextPreference"]["value"] != address || fields.next().is_some() {
        return None;
    }
    Some(approval)
}

fn jellyfin_auth_header(name: &str, value: &str) -> bool {
    if name == "x-emby-token" {
        return !value.is_empty()
            && value.len() <= 4096
            && value.bytes().all(|b| b.is_ascii_alphanumeric());
    }
    if !matches!(name, "authorization" | "x-emby-authorization") {
        return false;
    }
    let Some(fields) = value
        .strip_prefix("MediaBrowser ")
        .or_else(|| value.strip_prefix("Emby "))
    else {
        return false;
    };
    let mut seen = std::collections::HashSet::new();
    fields.len() <= 8192
        && fields.split(',').all(|field| {
            let Some((key, value)) = field.trim().split_once('=') else {
                return false;
            };
            let value = value.trim();
            matches!(key, "Client" | "Device" | "DeviceId" | "Version" | "Token")
                && seen.insert(key)
                && value.len() >= 2
                && value.starts_with('"')
                && value.ends_with('"')
                && value[1..value.len() - 1]
                    .bytes()
                    .all(|b| b.is_ascii_graphic() && b != b'"' && b != b'\\' || b == b' ')
        })
}

fn local_preferences(req: &Value) -> Result<Option<PathBuf>> {
    let Some(dir) = req["supportDirectory"].as_str() else {
        return Ok(None);
    };
    let dir = Path::new(dir);
    ensure!(dir.is_absolute(), "invalid application directory");
    let mut scope = json!([&req["digest"], &req["sourceId"], &req["lang"], &req["name"]]);
    if let Some(approval) = jellyfin_approval(req) {
        scope.as_array_mut().unwrap().push(approval.clone());
    }
    let scope = serde_json::to_vec(&scope)?;
    let key = format!("{:x}", Sha256::digest(scope));
    Ok(Some(dir.join("mihon-local").join(format!("{key}.json"))))
}

impl Installed {
    fn open(bytes: &[u8], file: Option<PathBuf>, cancel: &AtomicBool) -> Result<Self> {
        let mut saved = b"{}".to_vec();
        if let Some(path) = &file {
            match fs::File::open(path) {
                Ok(reader) => {
                    saved.clear();
                    reader
                        .take(STORE_LIMIT as u64 + 1)
                        .read_to_end(&mut saved)?;
                }
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => (),
                Err(e) => return Err(e.into()),
            }
        }
        let mut session = Session::open_with_preferences(bytes, cancel, &saved)?;
        let mut memos = b"[]".to_vec();
        if let Some(reader) = file
            .as_ref()
            .and_then(|path| fs::File::open(path.with_extension("memo")).ok())
        {
            let mut data = Vec::new();
            reader.take(MEMO_LIMIT as u64 + 1).read_to_end(&mut data)?;
            if session.restore_memos(&data).is_ok() {
                memos = data;
            }
        }
        let mut files = b"{}".to_vec();
        if let Some(reader) = file
            .as_ref()
            .and_then(|path| fs::File::open(path.with_extension("files")).ok())
        {
            let mut data = Vec::new();
            reader
                .take(2 * FILES_LIMIT as u64 + 1)
                .read_to_end(&mut data)?;
            if session.restore_files(&data).is_ok() {
                files = data;
            }
        }
        Ok(Self {
            session,
            file,
            saved,
            memos,
            files,
        })
    }
    fn persist(&mut self) -> Result<()> {
        let Some(path) = &self.file else {
            return Ok(());
        };
        Self::write_changed(path, self.session.preferences_snapshot()?, &mut self.saved)?;
        Self::write_changed(
            &path.with_extension("memo"),
            self.session.memo_snapshot()?,
            &mut self.memos,
        )?;
        Self::write_changed(
            &path.with_extension("files"),
            self.session.files_snapshot()?,
            &mut self.files,
        )
    }
    fn write_changed(path: &Path, data: Vec<u8>, previous: &mut Vec<u8>) -> Result<()> {
        if &data == previous {
            return Ok(());
        }
        fs::create_dir_all(path.parent().context("local preference directory")?)?;
        let temp = path.with_extension(format!(
            "{}.{}.tmp",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let mut options = fs::OpenOptions::new();
        options.create_new(true).write(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::OpenOptionsExt;
            options.mode(0o600);
        }
        let mut writer = options.open(&temp)?;
        let result = writer.write_all(&data).and_then(|_| writer.sync_all());
        drop(writer);
        if let Err(e) = result.and_then(|_| fs::rename(&temp, path)) {
            let _ = fs::remove_file(&temp);
            return Err(e.into());
        }
        *previous = data;
        Ok(())
    }
}
type Slot = Arc<Mutex<Option<Installed>>>;
static CACHE: LazyLock<Mutex<HashMap<String, (Instant, Slot)>>> = LazyLock::new(Default::default);
static JOBS: LazyLock<Mutex<HashMap<u64, Arc<AtomicBool>>>> = LazyLock::new(Default::default);
static PICTURES: LazyLock<Mutex<HashMap<u64, Vec<u8>>>> = LazyLock::new(Default::default);
static NEXT: AtomicU64 = AtomicU64::new(1);
static LIMITED: LazyLock<Mutex<HashMap<String, Instant>>> = LazyLock::new(Default::default);
const LIMITED_PAUSE: u64 = 60;
const LIMITED_PAUSE_LIMIT: u64 = 600;

fn panicked(cause: &(dyn std::any::Any + Send)) -> String {
    let text = cause.downcast_ref::<String>().map(String::as_str);
    let text = text.or_else(|| cause.downcast_ref::<&str>().copied());
    format!("interpreter failed: {}", text.unwrap_or("unknown panic"))
}

fn run(
    req: Value,
    apk: Option<&[u8]>,
    cancel: &AtomicBool,
    picture: &mut Option<Vec<u8>>,
) -> Result<Value> {
    let key = req["digest"].as_str().context("missing APK digest")?;
    ensure!(
        key.len() == 64 && key.bytes().all(|b| b.is_ascii_hexdigit()),
        "invalid APK digest"
    );
    let scope = serde_json::to_vec(&(
        key,
        &req["sourceId"],
        &req["lang"],
        &req["name"],
        &req["supportDirectory"],
        jellyfin_approval(&req),
    ))?;
    let cache_key = format!("{:x}", Sha256::digest(scope));
    let key = cache_key.as_str();
    let slot = loop {
        ensure!(!cancel.load(Ordering::Relaxed), "cancelled");
        let mut cache = CACHE.lock();
        cache.retain(|_, (at, s)| {
            at.elapsed() < Duration::from_secs(600) || Arc::strong_count(s) > 1
        });
        if !cache.contains_key(key) {
            if apk.is_none() {
                return Ok(json!({"load":true}));
            }
            if cache.len() >= 4 {
                let oldest = cache
                    .iter()
                    .filter(|(_, (_, s))| Arc::strong_count(s) == 1)
                    .min_by_key(|(_, (t, _))| t)
                    .map(|(k, _)| k.clone());
                let Some(oldest) = oldest else {
                    drop(cache);
                    std::thread::sleep(Duration::from_millis(30));
                    continue;
                };
                cache.remove(&oldest);
            }
        }
        let entry = cache
            .entry(key.to_owned())
            .or_insert_with(|| (Instant::now(), Slot::default()));
        entry.0 = Instant::now();
        break entry.1.clone();
    };
    let mut guard = loop {
        ensure!(!cancel.load(Ordering::Relaxed), "cancelled");
        if let Some(guard) = slot.try_lock_for(Duration::from_millis(30)) {
            break guard;
        }
    };
    let session = &mut *guard;
    std::thread::scope(|scope| {
        std::thread::Builder::new()
            .stack_size(8 << 20)
            .spawn_scoped(scope, || {
                let result = interpret(session, req, apk, cancel)?;
                *picture = session.as_mut().and_then(|s| s.session.take_picture());
                if let Some(installed) = session {
                    if let Err(e) = installed.persist() {
                        *session = None;
                        return Err(e);
                    }
                }
                Ok(result)
            })?
            .join()
            .map_err(|cause| anyhow::anyhow!(panicked(&*cause)))?
    })
}

fn interpret(
    session: &mut Option<Installed>,
    mut req: Value,
    apk: Option<&[u8]>,
    cancel: &AtomicBool,
) -> Result<Value> {
    if session.is_none() {
        let Some(data) = apk else {
            return Ok(json!({"load":true}));
        };
        ensure!(data.len() <= APK_LIMIT.div_ceil(3) * 4, "APK size limit");
        let bytes = STANDARD.decode(data)?;
        ensure!(
            format!("{:x}", Sha256::digest(&bytes)) == req["digest"],
            "APK digest mismatch"
        );
        *session = Some(Installed::open(&bytes, local_preferences(&req)?, cancel)?)
    }
    let installed = session.as_mut().context("no session")?;
    let session = &mut installed.session;
    if req["sourceId"].is_null() {
        let candidates = session.sources();
        let mut sources = candidates.iter().filter(|s| {
            s["lang"] == req["lang"] && (s["name"] == req["name"] || s["baseUrl"] == req["baseUrl"])
        });
        let found = sources
            .next()
            .context("no matching installed Mihon source")?;
        ensure!(sources.next().is_none(), "ambiguous installed Mihon source");
        req["sourceId"] = found["id"].clone();
    }
    let web = PublicWeb::for_request(&req);
    let host = (req["directNetwork"] == true).then_some(&web as &dyn Host);
    let mut result = session.request_with_host(&req, cancel, host)?;
    if req["method"] == "changeTextPreference" && result["jobFailed"] == true {
        result["jobFailure"] = json!(web.failure.take());
    }
    if req["method"] == "renderPage" && result["needImage"] == true {
        ensure!(
            req["directNetwork"] == true,
            "Mihon drawing network disabled"
        );
        let mut url = url::Url::parse(
            req["pageData"]["imageUrl"]
                .as_str()
                .context("drawing URL")?,
        )?;
        url.set_fragment(None);
        let res = web.get(&url, &Headers::new(), cancel)?;
        ensure!(res.status == 200, "drawing image HTTP {}", res.status);
        ensure!(
            res.body.starts_with(&[0xff, 0xd8, 0xff])
                || res.body.starts_with(b"\x89PNG\r\n\x1a\n")
                || (res.body.starts_with(b"RIFF") && res.body.get(8..12) == Some(b"WEBP")),
            "unsupported drawing image"
        );
        result = json!({"background":STANDARD.encode(res.body),"headers":res.headers});
    }
    if req["method"] == "getImageUrl" {
        web.authorize(&url::Url::parse(result.as_str().context("image URL")?)?)?;
    }
    if req["method"] == "getVideoList" {
        web.filter_media(&mut result);
        let local = session.take_server();
        if let (Some(door), Some(local)) = (web.door.take(), local) {
            if door.hand_out(&mut result) {
                let mut req = req.clone();
                if let Some(jar) = req["cookies"].as_array_mut() {
                    let changed = web.changed.borrow();
                    jar.retain(|entry| !entry[0].as_str().is_some_and(|k| changed.contains(k)));
                    jar.extend(changed.iter().map(|key| json!([key, web.bucket(key)])));
                }
                door.serve(local, req)?;
            }
        }
    }
    let mut budget = 1usize << 20;
    let mut thumbnail = |entry: &mut Value| -> Result<()> {
        if entry["thumbnail_url"]
            .as_str()
            .is_some_and(|url| url.starts_with("https://thumbnail/"))
        {
            entry["thumbnail_url"] = if let Some(png) = session.thumbnail_png() {
                let data = format!("data:image/png;base64,{}", STANDARD.encode(png));
                budget = budget
                    .checked_sub(data.len())
                    .context("embedded thumbnail limit")?;
                Value::String(data)
            } else {
                Value::Null
            };
        }
        Ok(())
    };
    thumbnail(&mut result)?;
    for key in ["mangas", "animes"] {
        if let Some(items) = result.get_mut(key).and_then(Value::as_array_mut) {
            for entry in items {
                thumbnail(entry)?;
            }
        }
    }
    let mut reply = json!({"result":result});
    let changed = web.changed.borrow();
    if !changed.is_empty() {
        reply["cookies"] = changed
            .iter()
            .map(|key| json!([key, web.bucket(key)]))
            .collect();
    }
    Ok(reply)
}

#[no_mangle]
pub unsafe extern "C" fn glitch_same_site(a: *const c_char, b: *const c_char) -> bool {
    match (CStr::from_ptr(a).to_str(), CStr::from_ptr(b).to_str()) {
        (Ok(a), Ok(b)) => same_site(&a.to_ascii_lowercase(), &b.to_ascii_lowercase()),
        _ => false,
    }
}

#[no_mangle]
pub extern "C" fn glitch_mihon_roots() -> *mut c_char {
    let mut pem = String::new();
    for cert in webpki_root_certs::TLS_SERVER_ROOT_CERTS {
        pem.push_str("-----BEGIN CERTIFICATE-----\n");
        for block in cert.as_ref().chunks(48) {
            STANDARD.encode_string(block, &mut pem);
            pem.push('\n');
        }
        pem.push_str("-----END CERTIFICATE-----\n");
    }
    CString::new(pem)
        .map(CString::into_raw)
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn glitch_mihon_begin() -> u64 {
    let token = NEXT.fetch_add(1, Ordering::Relaxed);
    JOBS.lock().insert(token, Arc::default());
    token
}
#[no_mangle]
pub extern "C" fn glitch_mihon_end(token: u64) {
    let mut jobs = JOBS.lock();
    if let Some(cancel) = jobs.remove(&token) {
        cancel.store(true, Ordering::Relaxed)
    }
    PICTURES.lock().remove(&token);
}
#[no_mangle]
pub unsafe extern "C" fn glitch_mihon_request(
    token: u64,
    request: *const c_char,
    apk: *const c_char,
) -> *mut c_char {
    let result = std::panic::catch_unwind(|| -> Result<Value> {
        ensure!(!request.is_null(), "missing request");
        let cancel = JOBS.lock().get(&token).cloned().context("cancelled")?;
        let bytes = CStr::from_ptr(request).to_bytes();
        ensure!(bytes.len() <= 1 << 20, "request too large");
        let mut picture = None;
        let value = run(
            serde_json::from_slice(bytes)?,
            (!apk.is_null()).then(|| CStr::from_ptr(apk).to_bytes()),
            &cancel,
            &mut picture,
        )?;
        let jobs = JOBS.lock();
        if let (Some(picture), true) = (picture, jobs.contains_key(&token)) {
            PICTURES.lock().insert(token, picture);
        }
        Ok(value)
    });
    let reply = match result {
        Ok(Ok(value)) => value,
        Ok(Err(e)) => json!({"error":format!("{e:#}")}),
        Err(cause) => json!({"error":panicked(&*cause)}),
    };
    CString::new(reply.to_string())
        .map(CString::into_raw)
        .unwrap_or(std::ptr::null_mut())
}
#[no_mangle]
pub unsafe extern "C" fn glitch_mihon_picture(token: u64, size: *mut usize) -> *const u8 {
    match PICTURES.lock().get(&token) {
        Some(picture) if !size.is_null() => {
            *size = picture.len();
            picture.as_ptr()
        }
        _ => std::ptr::null(),
    }
}
#[no_mangle]
pub unsafe extern "C" fn glitch_mihon_free(data: *mut c_char) {
    if !data.is_null() {
        drop(CString::from_raw(data))
    }
}

const COOKIE_LIMIT: usize = 2048;
const FORM: &str = "application/x-www-form-urlencoded";

struct PublicWeb<'a> {
    origin: &'a str,
    sni: bool,
    media_only: bool,
    lists_videos: bool,
    door: std::cell::RefCell<Option<server::Door>>,
    jellyfin: bool,
    pictures: bool,
    failure: std::cell::RefCell<Option<String>>,
    cookies: std::cell::RefCell<Vec<Cookie>>,
    changed: std::cell::RefCell<std::collections::BTreeSet<String>>,
    declared: std::cell::RefCell<Option<url::Url>>,
    agent: &'a str,
    webview: Option<(u16, &'a str)>,
    runtime: CallRuntime,
    clients: std::cell::RefCell<Vec<(String, Vec<std::net::SocketAddr>, reqwest::Client, Opens)>>,
}

type Opens = Option<Arc<AtomicU64>>;

struct Pinned(Vec<std::net::SocketAddr>, Arc<AtomicU64>);

impl reqwest::dns::Resolve for Pinned {
    fn resolve(&self, _: reqwest::dns::Name) -> reqwest::dns::Resolving {
        self.1.fetch_add(1, Ordering::Relaxed);
        let list = self.0.clone();
        Box::pin(async move { Ok(Box::new(list.into_iter()) as reqwest::dns::Addrs) })
    }
}

#[derive(Default)]
struct CallRuntime(std::cell::OnceCell<tokio::runtime::Runtime>);

impl Drop for CallRuntime {
    fn drop(&mut self) {
        if let Some(runtime) = self.0.take() {
            runtime.shutdown_background();
        }
    }
}

impl<'a> PublicWeb<'a> {
    fn for_request(req: &'a Value) -> Self {
        let approved = jellyfin_approval(req);
        let base = approved
            .and_then(|a| a["origin"].as_str())
            .unwrap_or_else(|| req["baseUrl"].as_str().unwrap_or_default());
        let media_only = base.is_empty() && req["method"] == "getVideoList";
        let origin = if media_only {
            req["episodeData"]["url"].as_str().unwrap_or_default()
        } else {
            base
        };
        Self {
            jellyfin: approved.is_some(),
            pictures: req["method"] == "getImageSent",
            failure: Default::default(),
            cookies: std::cell::RefCell::new(
                req["cookies"]
                    .as_array()
                    .filter(|_| approved.is_none())
                    .into_iter()
                    .flatten()
                    .filter_map(|entry| Some((entry[0].as_str()?, entry[1].as_str()?)))
                    .flat_map(|(key, text)| {
                        text.split(';')
                            .filter_map(|pair| pair.trim().split_once('='))
                            .map(move |(name, value)| Cookie {
                                host: cookie_key(key).0.to_ascii_lowercase(),
                                reach: cookie_key(key).1,
                                name: name.to_owned(),
                                value: value.to_owned(),
                            })
                    })
                    .take(COOKIE_LIMIT)
                    .collect(),
            ),
            changed: Default::default(),
            declared: Default::default(),
            agent: req["userAgent"].as_str().unwrap_or_default().trim(),
            webview: req["webview"][0]
                .as_u64()
                .and_then(|port| u16::try_from(port).ok())
                .zip(req["webview"][1].as_str()),
            origin,
            sni: req["managedSni"] == true,
            lists_videos: req["method"] == "getVideoList",
            door: Default::default(),
            media_only,
            runtime: Default::default(),
            clients: Default::default(),
        }
    }

    fn filter_media(&self, result: &mut Value) {
        let door = self.door.borrow();
        let open = |address: &str| {
            url::Url::parse(address.trim()).is_ok_and(|url| {
                door.as_ref().is_some_and(|door| door.owns(&url)) || self.authorize(&url).is_ok()
            })
        };
        if let Some(videos) = result.as_array_mut() {
            videos.retain(|video| {
                let address = video[server::address_key(video)].as_str().map(str::trim);
                let address = address.filter(|text| !text.is_empty() && *text != "null");
                self.jellyfin || address.is_none_or(open)
            });
            for video in videos {
                if !self.jellyfin && !self.agent.is_empty() {
                    server::add_header(video, "user-agent", self.agent);
                }
                for key in ["subtitleTracks", "audioTracks"] {
                    if let Some(tracks) = video.get_mut(key).and_then(Value::as_array_mut) {
                        tracks.retain(|track| track["url"].as_str().is_some_and(open));
                    }
                }
            }
        }
    }

    fn allow_ajax(&self, url: &url::Url, value: &str, post: bool) -> bool {
        !post
            && !self.media_only
            && value == "XMLHttpRequest"
            && self.authorize(url).is_ok()
            && url::Url::parse(self.origin).is_ok_and(|base| base.origin() == url.origin())
    }

    fn redirect(&self, from: &url::Url, location: &str) -> Result<url::Url> {
        let mut to = from.join(location)?;
        if !self.jellyfin
            && from.scheme() == "https"
            && to.scheme() == "http"
            && to.domain() == from.domain()
            && to.port().is_none()
        {
            to.set_scheme("https")
                .map_err(|_| anyhow::anyhow!("invalid HTTPS redirect"))?;
        }
        self.authorize(&to)?;
        Ok(to)
    }
}

#[cfg(test)]
thread_local!(static LOOPBACK_PUBLIC: std::cell::Cell<bool> = const { std::cell::Cell::new(false) });

fn public_address(ip: std::net::IpAddr) -> bool {
    #[cfg(test)]
    if ip.is_loopback() && LOOPBACK_PUBLIC.get() {
        return true;
    }
    match ip {
        std::net::IpAddr::V4(v) => {
            let [a, b, c, _] = v.octets();
            !v.is_private()
                && !v.is_loopback()
                && !v.is_link_local()
                && !v.is_documentation()
                && a != 0
                && a < 224
                && !(a == 100 && (64..128).contains(&b))
                && !(a == 198 && (18..=19).contains(&b))
                && !(a == 192 && ((b == 0 && c == 0) || (b == 88 && c == 99)))
        }
        std::net::IpAddr::V6(v) => {
            if let Some(mapped) = v.to_ipv4_mapped() {
                return public_address(mapped.into());
            }
            if let [0x64, 0xff9b, 0, 0, 0, 0, hi, lo] = v.segments() {
                return public_address(
                    std::net::Ipv4Addr::from((u32::from(hi) << 16) | u32::from(lo)).into(),
                );
            }
            let [a, b, ..] = v.segments();
            (0x2000..0x4000).contains(&a)
                && a != 0x2002
                && !(a == 0x2001 && (b < 0x200 || b == 0xdb8))
                && a != 0x3fff
        }
    }
}

fn check_destinations(addresses: &[std::net::SocketAddr]) -> Result<()> {
    ensure!(!addresses.is_empty(), "empty Mihon DNS response");
    let public = addresses.iter().filter(|a| public_address(a.ip())).count();
    ensure!(public != 0, "nonpublic Mihon destination");
    ensure!(public == addresses.len(), "mixed Mihon DNS response");
    Ok(())
}

impl PublicWeb<'_> {
    fn authorize(&self, url: &url::Url) -> Result<Zone> {
        let base = url::Url::parse(self.origin).ok();
        if self.jellyfin {
            ensure!(
                base.is_some_and(|base| url.origin() == base.origin())
                    && url.username().is_empty()
                    && url.password().is_none(),
                "Jellyfin origin denied"
            );
            return Ok(Zone::Site);
        }
        ensure!(
            matches!(url.scheme(), "http" | "https")
                && url.username().is_empty()
                && url.password().is_none(),
            "Mihon source origin denied"
        );
        let Some(name) = url.domain() else {
            let address = match url.host().context("host required")? {
                url::Host::Ipv4(v) => v.into(),
                url::Host::Ipv6(v) => v.into(),
                url::Host::Domain(_) => anyhow::bail!("host required"),
            };
            ensure!(public_address(address), "nonpublic Mihon destination");
            return Ok(Zone::Outside);
        };
        ensure!(
            name.contains('.')
                && !name.ends_with('.')
                && !name.ends_with(".local")
                && !name.ends_with(".localhost"),
            "local domain denied"
        );
        let own = |base: &url::Url| {
            url.scheme() == "https"
                && url.port().is_none()
                && base.port().is_none()
                && base.username().is_empty()
                && base.password().is_none()
                && base.domain().is_some_and(|domain| {
                    if self.media_only {
                        name == domain && base.path() == url.path()
                    } else {
                        same_site(name, domain)
                    }
                })
        };
        if base.as_ref().is_some_and(own)
            || !self.media_only && self.declared.borrow().as_ref().is_some_and(own)
        {
            return Ok(Zone::Site);
        }
        Ok(Zone::Outside)
    }
    fn outgoing(
        &self,
        url: &url::Url,
        headers: &Headers,
        hop: usize,
        post: bool,
    ) -> Result<Outgoing> {
        let zone = self.authorize(url)?;
        let site = zone == Zone::Site;
        let mut out = vec![];
        let stored = if site && !self.jellyfin {
            self.matching(url.host_str().unwrap_or_default())
        } else {
            vec![]
        };
        let clearance = stored.iter().find(|(key, _)| key == "cf_clearance");
        let paired = clearance.is_some() && !self.agent.is_empty();
        let mut cookie = None;
        let mut agent = "";
        for (key, val) in headers {
            let lower = key.to_ascii_lowercase();
            match lower.as_str() {
                name if self.jellyfin => ensure!(
                    matches!(
                        name,
                        "accept" | "accept-language" | "cache-control" | "user-agent"
                    ) || matches!(name, "origin" | "referer")
                        && self.authorize(&url::Url::parse(val)?).is_ok()
                        || name == "x-requested-with" && self.allow_ajax(url, val, post)
                        || jellyfin_auth_header(name, val),
                    "unsupported Mihon request header"
                ),
                "host" | "content-length" | "accept-encoding" | "connection"
                | "transfer-encoding" | "upgrade" => continue,
                name if name.starts_with("proxy-") || name.starts_with("x-glitch-") => continue,
                "content-type" if post => continue,
                "cookie" => {
                    cookie = site.then_some(val.as_str());
                    continue;
                }
                "user-agent" => {
                    agent = val;
                    if paired {
                        continue;
                    }
                }
                "accept" | "accept-language" | "cache-control" => (),
                _ if site => (),
                "origin" | "referer"
                    if url::Url::parse(val).is_ok_and(|url| self.authorize(&url).is_ok()) => {}
                _ if hop > 0 => continue,
                _ => (),
            }
            out.push((key.clone(), val.clone()));
        }
        if paired {
            agent = self.agent;
            out.push(("user-agent".into(), agent.into()));
        }
        let cookie = match cookie {
            Some(own) => match clearance {
                Some((key, value)) if !own.contains("cf_clearance=") => {
                    format!("{own}; {key}={value}")
                }
                _ => own.to_owned(),
            },
            None => header(&stored),
        };
        if !cookie.is_empty() {
            out.push(("cookie".into(), cookie));
        }
        Ok(Outgoing {
            clearance: clearance.is_some(),
            paired: !agent.is_empty() && agent == self.agent,
            headers: out,
        })
    }
    fn matching(&self, host: &str) -> Vec<(String, String)> {
        let cookies = self.cookies.borrow();
        let fits = |c: &&Cookie| match c.reach {
            Reach::Host => c.host == host,
            Reach::Domain => c.host == host || within(host, &c.host),
            Reach::Unknown => same_site(&c.host, host),
        };
        let exact = cookies.iter().filter(|c| c.host == host);
        let mut found = Vec::<(String, String)>::new();
        for c in exact.chain(cookies.iter()).filter(fits) {
            if !found.iter().any(|(name, _)| *name == c.name) {
                found.push((c.name.clone(), c.value.clone()));
            }
        }
        found
    }
    fn bucket(&self, key: &str) -> String {
        let cookies = self.cookies.borrow();
        let (host, reach) = cookie_key(key);
        let found = cookies
            .iter()
            .filter(|c| c.host == host && c.reach == reach);
        let pairs = found.map(|c| format!("{}={}", c.name, c.value));
        pairs.collect::<Vec<_>>().join("; ")
    }
    fn store(&self, host: &str, reach: Reach, pair: &str) {
        let Some((name, value)) = pair.split_once('=') else {
            return;
        };
        let (name, value) = (name.trim(), value.trim());
        if name.is_empty()
            || name.len() + value.len() > 4096
            || pair.contains([';', ',', '\r', '\n'])
        {
            return;
        }
        self.forget(host, reach, name, false);
        let mut cookies = self.cookies.borrow_mut();
        let known = cookies
            .iter_mut()
            .find(|c| c.host == host && c.reach == reach && c.name == name);
        if let Some(entry) = known {
            if entry.value == value {
                return;
            }
            entry.value = value.to_owned();
        } else if cookies.len() < COOKIE_LIMIT + 64 {
            cookies.push(Cookie {
                host: host.to_owned(),
                reach,
                name: name.to_owned(),
                value: value.to_owned(),
            });
        } else {
            return;
        }
        self.changed.borrow_mut().insert(bucket_key(host, reach));
    }
    fn forget(&self, host: &str, reach: Reach, name: &str, all: bool) {
        if reach == Reach::Unknown && !all {
            return;
        }
        let mut changed = self.changed.borrow_mut();
        self.cookies.borrow_mut().retain(|c| {
            let gone = c.name == name
                && (all && c.host == host && c.reach == reach
                    || c.reach == Reach::Unknown
                        && (c.host == host || reach == Reach::Domain && within(&c.host, host)));
            if gone {
                changed.insert(bucket_key(&c.host, c.reach));
            }
            !gone
        });
    }
    fn receive(&self, url: &url::Url, header: &str) {
        let Some(host) = url.domain() else {
            return;
        };
        if self.jellyfin || self.authorize(url).ok() != Some(Zone::Site) {
            return;
        }
        let pair = header.split(';').next().unwrap_or_default();
        let domain = cookie_attributes(header)
            .find(|(key, _)| key.eq_ignore_ascii_case("domain"))
            .map(|(_, value)| value.trim().trim_start_matches('.').to_ascii_lowercase());
        let (host, reach) = match &domain {
            Some(domain) if domain == host => (host, Reach::Domain),
            Some(domain) => {
                if !within(host, domain) || psl::domain_str(domain).is_none() {
                    return;
                }
                (&**domain, Reach::Domain)
            }
            None => (host, Reach::Host),
        };
        if expired(cookie_attributes(header)) {
            let name = pair.split_once('=').map_or(pair, |(name, _)| name).trim();
            self.forget(host, reach, name, true)
        } else {
            self.store(host, reach, pair)
        }
    }
    async fn relay(
        &self,
        url: &url::Url,
        out: &Outgoing,
        post: Option<(&str, &str, &[u8])>,
        follow: bool,
        report: &mut Relay,
    ) -> Option<(url::Url, reqwest::Response)> {
        let (port, key) = self.webview?;
        report.outcome = 2;
        let mut headers = serde_json::Map::new();
        for (name, value) in &out.headers {
            if !matches!(name.as_str(), "cookie" | "user-agent") {
                headers.insert(name.clone(), json!(value));
            }
        }
        let sent = match post {
            Some(("POST", _, body)) => Some(std::str::from_utf8(body).ok()?),
            Some(_) => return None,
            None => None,
        };
        if let Some((_, mime, _)) = post.filter(|(_, mime, _)| !mime.is_empty()) {
            headers.insert("content-type".into(), json!(mime));
        }
        let res = reqwest::Client::builder()
            .no_proxy()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(13))
            .build()
            .ok()?
            .post(format!("http://127.0.0.1:{port}/webview_fetch"))
            .header("x-glitch-key", key)
            .body(
                json!({"url":url.as_str(),"headers":headers,"follow":follow,
                    "body":sent})
                .to_string(),
            )
            .send()
            .await
            .ok()?;
        let digit = |at: usize| {
            let route = res.headers().get("x-glitch-route")?.as_bytes();
            route.get(at).map(|c| c.wrapping_sub(b'0'))
        };
        report.webview = digit(0).unwrap_or(0);
        if self.sni {
            report.extension = digit(1).unwrap_or(0);
        }
        let last = url::Url::parse(res.headers().get("x-glitch-url")?.to_str().ok()?).ok()?;
        if last.origin() != url.origin() || self.authorize(&last).is_err() {
            return None;
        }
        report.outcome = 1;
        Some((last, res))
    }
    async fn fetch(
        &self,
        mut url: url::Url,
        headers: &Headers,
        follow: bool,
        mut post: Option<(&str, &str, &[u8])>,
    ) -> Result<Response> {
        for hop in 0..4 {
            let out = self.outgoing(&url, headers, hop, post.is_some())?;
            let name = url.host_str().context("host required")?;
            let port = url.port_or_known_default().unwrap_or(443);
            let addresses = tokio::net::lookup_host((name.trim_matches(['[', ']']), port))
                .await
                .context("Mihon DNS resolution failed")?
                .collect::<Vec<_>>();
            if !self.jellyfin {
                check_destinations(&addresses)?;
            }
            let mut again = true;
            let mut res = loop {
                let kept =
                    self.clients
                        .borrow()
                        .iter()
                        .find_map(|(host, pinned, client, opens)| {
                            (host == name && *pinned == addresses)
                                .then(|| (client.clone(), opens.clone()))
                        });
                let reused = kept.is_some();
                let (client, opens) = if let Some(kept) = kept {
                    kept
                } else {
                    let mut opens: Opens = None;
                    let mut builder = reqwest::Client::builder()
                        .no_proxy()
                        .pool_idle_timeout(Duration::from_secs(5))
                        .redirect(reqwest::redirect::Policy::none());
                    if cfg!(target_os = "android") {
                        let roots = crate::api::rhttp::client::webpki_tls_config();
                        builder = builder
                            .use_preconfigured_tls(roots.map_err(|e| anyhow::anyhow!("{e:?}"))?);
                    }
                    let client = if self.sni && !self.jellyfin {
                        let mut pins = reqwest::header::HeaderMap::new();
                        let list = addresses.iter().map(|a| a.ip().to_string());
                        pins.insert("x-glitch-pin", list.collect::<Vec<_>>().join(",").parse()?);
                        builder
                            .dns_resolver(Arc::new(Pinned(addresses.clone(), Arc::default())))
                            .proxy(reqwest::Proxy::https("http://127.0.0.1:48798")?.headers(pins))
                    } else {
                        if matches!(url.host(), Some(url::Host::Domain(_))) {
                            opens = Some(Arc::default());
                        }
                        match &opens {
                            Some(count) => builder
                                .dns_resolver(Arc::new(Pinned(addresses.clone(), count.clone()))),
                            None => builder,
                        }
                    }
                    .build()?;
                    let mut clients = self.clients.borrow_mut();
                    clients.push((
                        name.to_owned(),
                        addresses.clone(),
                        client.clone(),
                        opens.clone(),
                    ));
                    (client, opens)
                };
                let opened = opens.as_ref().map(|count| count.load(Ordering::Relaxed));
                let mut request = if let Some((verb, mime, body)) = post {
                    let verb = reqwest::Method::from_bytes(verb.as_bytes())?;
                    let sent = client.request(verb, url.clone()).body(body.to_vec());
                    if mime.is_empty() {
                        sent
                    } else {
                        sent.header("content-type", mime)
                    }
                } else {
                    client.get(url.clone())
                };
                for (key, val) in &out.headers {
                    request = request.header(key.as_str(), val.as_str());
                }
                match request.send().await {
                    Err(e)
                        if again
                            && reused
                            && e.is_request()
                            && !e.is_connect()
                            && match &opens {
                                Some(count) => Some(count.load(Ordering::Relaxed)) == opened,
                                None => post.is_none(),
                            } =>
                    {
                        again = false;
                        self.clients.borrow_mut().retain(|(host, ..)| host != name);
                    }
                    sent => break sent.map_err(reqwest::Error::without_url)?,
                }
            };
            for value in res.headers().get_all("set-cookie") {
                if let Ok(header) = value.to_str() {
                    self.receive(&url, header);
                }
            }
            let family = match res.remote_addr() {
                Some(_) if self.sni => 0,
                Some(address) if address.is_ipv6() => 6,
                Some(_) => 4,
                None => 0,
            };
            let mut relay = Relay {
                extension: family,
                ..Default::default()
            };
            let mut arrived = hop > 0;
            if !self.jellyfin && out.clearance && challenged(&url, &res) {
                if let Some(answer) = self.relay(&url, &out, post, follow, &mut relay).await {
                    arrived |= answer.0 != url;
                    (url, res) = answer;
                }
            }
            let status = res.status().as_u16();
            if status == 429 {
                let asked = res.headers().get("retry-after");
                let asked = asked.and_then(|v| v.to_str().ok()?.trim().parse().ok());
                let pause = asked.unwrap_or(LIMITED_PAUSE).min(LIMITED_PAUSE_LIMIT);
                let mut limited = LIMITED.lock();
                limited.retain(|_, until| *until > Instant::now());
                let host = url.host_str().unwrap_or_default().to_owned();
                limited.insert(host, Instant::now() + Duration::from_secs(pause));
            }
            ensure!(status != 451, "HTTP 451");
            ensure!(
                self.jellyfin || !challenged(&url, &res),
                "Mihon challenge page [{status} c{} u{} p{} v{} r{} w{} m{}]",
                out.clearance as u8,
                out.paired as u8,
                self.sni as u8,
                relay.extension,
                relay.webview,
                relay.outcome,
                res.headers().contains_key("cf-mitigated") as u8,
            );
            if follow && matches!(status, 301 | 302 | 303 | 307 | 308) {
                let next = self.redirect(
                    &url,
                    res.headers()
                        .get("location")
                        .context("redirect without location")?
                        .to_str()?,
                )?;
                if matches!(status, 307 | 308) {
                    ensure!(
                        post.is_none() || next.origin() == url.origin(),
                        "Mihon form denied"
                    );
                } else {
                    post = None;
                }
                url = next;
                continue;
            }
            let mut headers = Headers::new();
            if arrived {
                headers.insert(FINAL_URL.into(), url.to_string());
            }
            for key in [
                "location",
                "content-type",
                "cache-control",
                "date",
                "expires",
                "last-modified",
                "etag",
                "age",
            ] {
                if let Some(v) = res.headers().get(key) {
                    headers.insert(key.into(), v.to_str()?.into());
                }
            }
            let vary: Vec<_> = res.headers().get_all("vary").iter().collect();
            if !vary.is_empty() {
                let names: Result<Vec<_>, _> = vary.iter().map(|v| v.to_str()).collect();
                headers.insert("vary".into(), names?.join(", "));
            }
            let mut body = Vec::new();
            while let Some(bytes) = res.chunk().await.map_err(reqwest::Error::without_url)? {
                ensure!(
                    body.len() + bytes.len() <= BODY_LIMIT,
                    "Mihon HTTP body limit"
                );
                body.extend_from_slice(&bytes)
            }
            return Ok(Response {
                status,
                headers,
                body,
            });
        }
        anyhow::bail!("Mihon redirect limit")
    }
}

impl PublicWeb<'_> {
    fn execute(
        &self,
        url: &url::Url,
        headers: &Headers,
        cancel: &AtomicBool,
        follow: bool,
        post: Option<(&str, &str, &[u8])>,
    ) -> Result<Response> {
        ensure!(!cancel.load(Ordering::Relaxed), "cancelled");
        let name = url.host_str().unwrap_or_default();
        ensure!(
            !self.pictures
                || LIMITED
                    .lock()
                    .get(name)
                    .is_none_or(|until| *until <= Instant::now()),
            "HTTP 429"
        );
        if self.runtime.0.get().is_none() {
            let mut runtime = tokio::runtime::Builder::new_current_thread();
            let _ = self.runtime.0.set(runtime.enable_all().build()?);
        }
        let runtime = self.runtime.0.get().context("runtime")?;
        let result=runtime.block_on(async {
            tokio::select!{
                result=tokio::time::timeout(Duration::from_secs(15),self.fetch(url.clone(),headers,follow,post))=>result.context("Mihon HTTP timeout")?,
                _=async {while !cancel.load(Ordering::Relaxed){tokio::time::sleep(Duration::from_millis(30)).await}}=>anyhow::bail!("cancelled")
            }
        });
        *self.failure.borrow_mut() = match &result {
            Ok(res) if res.status >= 400 => Some(format!("HTTP {}", res.status)),
            Ok(_) => None,
            Err(e) => Some(format!("{e:#}")),
        };
        result
    }
}

impl Host for PublicWeb<'_> {
    fn package_name(&self) -> Option<&str> {
        Some("com.kodjodevf.mangayomi.glitch")
    }

    fn user_agent(&self) -> Option<&str> {
        Some(self.agent).filter(|agent| !agent.is_empty())
    }

    fn plain_http(&self, url: &url::Url) -> bool {
        self.authorize(url).is_ok()
    }

    fn base_url(&self, url: &str) {
        *self.declared.borrow_mut() = url::Url::parse(url).ok();
    }

    fn listen(&self) -> Option<u16> {
        let mut door = self.door.borrow_mut();
        if !self.lists_videos || self.media_only || self.jellyfin || door.is_some() {
            return None;
        }
        Some(door.insert(server::Door::open().ok()?).port)
    }

    fn cookies(&self, url: &url::Url) -> Option<String> {
        if self.jellyfin || self.authorize(url).ok()? != Zone::Site {
            return None;
        }
        Some(header(&self.matching(url.domain()?))).filter(|text| !text.is_empty())
    }
    fn save_cookie(&self, url: &url::Url, line: &str) {
        // Only a deletion keeps its attributes: a cookie the extension sets stays on this host.
        let pair = line.split(';').next().unwrap_or_default().trim();
        self.receive(url, if expired(cookie_attributes(line)) { line } else { pair })
    }

    fn get(&self, url: &url::Url, headers: &Headers, cancel: &AtomicBool) -> Result<Response> {
        self.execute(url, headers, cancel, true, None)
    }
    fn get_once(&self, url: &url::Url, headers: &Headers, cancel: &AtomicBool) -> Result<Response> {
        self.execute(url, headers, cancel, false, None)
    }
    fn send(
        &self,
        verb: &str,
        url: &url::Url,
        headers: &Headers,
        kind: &str,
        body: &[u8],
        cancel: &AtomicBool,
    ) -> Result<Response> {
        ensure!(matches!(verb, "POST" | "PUT"), "HTTP method not enabled");
        let form = kind
            .split(';')
            .next()
            .is_some_and(|kind| kind.trim().eq_ignore_ascii_case(FORM));
        self.authorize(url)?;
        if form {
            ensure!(
                !self.media_only && url.fragment().is_none() && body.len() <= 8192,
                "Mihon form denied"
            );
        } else {
            ensure!(!self.media_only, "media inspection requires GET");
        }
        self.execute(url, headers, cancel, form, Some((verb, kind, body)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_cookie_removed_by_the_extension_is_never_stored() {
        let req = json!({"baseUrl":"https://example.org",
            "cookies":[["=example.org","a=1; b=2; c=3; login=kept"]]});
        let web = PublicWeb::for_request(&req);
        let site = link("https://example.org/");
        for line in ["a=; Max-Age=-1", "b=x; Path=/; Max-Age=0",
            "c=x; Expires=Thu, 01 Jan 1970 00:00:00 GMT", "new=x; Max-Age=0"] {
            web.save_cookie(&site, line);
        }
        web.save_cookie(&site, "d=4; Path=/; Max-Age=60; Secure");
        assert_eq!(web.cookies(&site).as_deref(), Some("login=kept; d=4"));
        assert_eq!(web.bucket("=example.org"), "login=kept; d=4");
    }

    #[test]
    fn a_response_cached_before_login_is_not_served_after_it() -> Result<()> {
        struct Site<'a>(PublicWeb<'a>, &'a std::cell::Cell<usize>);
        impl Host for Site<'_> {
            fn cookies(&self, url: &url::Url) -> Option<String> {
                self.0.cookies(url)
            }
            fn get(&self, _: &url::Url, _: &Headers, _: &AtomicBool) -> Result<Response> {
                self.1.set(self.1.get() + 1);
                Ok(Response {
                    status: 200,
                    headers: Headers::from([("cache-control".into(), "max-age=600".into())]),
                    body: format!("reply {}", self.1.get()).into_bytes(),
                })
            }
        }
        let apk = include_bytes!("../../test/glitch/eval/mihon/fixtures/cookies/cached.apk");
        let cancel = AtomicBool::new(false);
        let mut session = Session::open(apk, &cancel)?;
        let id = session.sources()[0]["id"].clone();
        let served = std::cell::Cell::new(0);
        let mut ask = |cookies: Value| -> Result<String> {
            let req = json!({"method":"headersManga","sourceId":id,"preferences":[],
                "baseUrl":"https://example.org","cookies":cookies});
            let host = Site(PublicWeb::for_request(&req), &served);
            Ok(session.request_with_host(&req, &cancel, Some(&host))?.to_string())
        };
        let before = ask(json!([]))?;
        assert!(before.contains("reply 1"), "{before}");
        assert_eq!(ask(json!([]))?, before);
        let login = json!([["=example.org", "session=1"]]);
        assert!(ask(login.clone())?.contains("reply 2"));
        assert!(ask(login)?.contains("reply 2"));
        Ok(())
    }

    #[test]
    fn missing_isolated_webview_fails_without_using_the_shared_cookie_store() {
        let req = json!({"baseUrl":"https://example.org", "cookies":[["example.org","session=kept"]]});
        let web = PublicWeb::for_request(&req);
        let url = url::Url::parse("https://example.org").unwrap();
        let before = web.cookies(&url);
        let error = match web.open_browser() {
            Ok(_) => panic!("no isolated app provider is installed"),
            Err(error) => error,
        };
        assert!(format!("{error:#}").contains("isolated WebView host unavailable"));
        assert_eq!(web.cookies(&url), before);
        assert!(web.changed.borrow().is_empty());
    }

    #[test]
    fn a_picture_waits_for_its_call_and_goes_with_it() {
        let token = glitch_mihon_begin();
        PICTURES.lock().insert(token, vec![7, 8]);
        let mut size = 0;
        let held = unsafe { glitch_mihon_picture(token, &mut size) };
        assert_eq!(unsafe { std::slice::from_raw_parts(held, size) }, [7, 8]);
        glitch_mihon_end(token);
        assert!(unsafe { glitch_mihon_picture(token, &mut size) }.is_null());
    }

    fn approved_jellyfin() -> Value {
        let digest = "be6028c529b767a6bbcf3ec063dad9aeecb1497f237529fe6b3ae61d75d10910";
        json!({"digest":digest,"sourceId":"fixture","baseUrl":"",
            "supportDirectory":"/synthetic",
            "preferences":[{"key":"host_url","editTextPreference":{"value":"https://a.invalid"}}],
            "jellyfinApproval":{"digest":digest,"sourceId":"fixture","localId":452,
                "generation":"a".repeat(48),"address":"https://a.invalid","origin":"https://a.invalid"}})
    }

    #[test]
    fn a_request_waits_for_a_busy_session_to_finish() {
        let held: Vec<Slot> = (0..4).map(|_| Slot::default()).collect();
        for (i, slot) in held.iter().enumerate() {
            let entry = (Instant::now(), slot.clone());
            CACHE.lock().insert(format!("held {i}"), entry);
        }
        let ask = std::thread::spawn(|| {
            let req = json!({"digest":"a".repeat(64),"supportDirectory":"busy"});
            run(req, Some(b""), &AtomicBool::new(false), &mut None)
        });
        std::thread::sleep(Duration::from_millis(150));
        let waited = !ask.is_finished();
        drop(held);
        let failure = ask.join().unwrap().unwrap_err().to_string();
        CACHE.lock().retain(|key, _| !key.starts_with("held "));
        assert!(waited, "{failure}");
        assert_eq!(failure, "APK digest mismatch");
    }
    #[test]
    fn a_panic_keeps_its_reason() {
        let reason = |f: fn()| panicked(&*std::panic::catch_unwind(f).unwrap_err());
        assert_eq!(
            reason(|| panic!("no verifier")),
            "interpreter failed: no verifier"
        );
        assert_eq!(
            reason(|| panic!("index {}", std::hint::black_box(3))),
            "interpreter failed: index 3"
        );
    }
    #[test]
    fn jellyfin_requires_bound_identity_and_exact_public_origin() {
        let req = approved_jellyfin();
        assert!(jellyfin_approval(&req).is_some());
        let web = PublicWeb::for_request(&req);
        assert!(web
            .authorize(&url::Url::parse("https://a.invalid/Users").unwrap())
            .is_ok());
        for target in [
            "https://b.invalid",
            "https://sub.a.invalid",
            "http://a.invalid",
            "https://a.invalid:8443",
            "https://user@a.invalid",
            "https://127.0.0.1",
        ] {
            assert!(web.authorize(&url::Url::parse(target).unwrap()).is_err());
        }
        let mut home = req.clone();
        for key in ["address", "origin"] {
            home["jellyfinApproval"][key] = json!("http://192.168.0.10:8096");
        }
        home["preferences"][0]["editTextPreference"]["value"] = json!("http://192.168.0.10:8096");
        let web = PublicWeb::for_request(&home);
        let inside = url::Url::parse("http://192.168.0.10:8096/Users").unwrap();
        assert!(web.authorize(&inside).is_ok() && web.plain_http(&inside));
        for target in [
            "http://192.168.0.10/Users",
            "http://192.168.0.11:8096",
            "https://192.168.0.10:8096",
        ] {
            let url = url::Url::parse(target).unwrap();
            assert!(web.authorize(&url).is_err() && !web.plain_http(&url));
        }
        let open = json!({"baseUrl":"https://example.org"});
        let web = PublicWeb::for_request(&open);
        assert!(web.plain_http(&link("http://cdn.partner.net/clip.mp4")));
        assert!(!web.plain_http(&link("http://192.168.0.10:8096/Users")));
        for key in ["digest", "sourceId", "generation", "origin", "address"] {
            let mut changed = req.clone();
            changed["jellyfinApproval"][key] = json!("invalid");
            assert!(jellyfin_approval(&changed).is_none());
        }
        let mut changed = req.clone();
        changed["digest"] = json!("0".repeat(64));
        changed["jellyfinApproval"]["digest"] = changed["digest"].clone();
        assert!(jellyfin_approval(&changed).is_none());
        let mut changed = req.clone();
        changed["jellyfinApproval"]["generation"] = json!("b".repeat(48));
        assert_ne!(
            local_preferences(&req).unwrap(),
            local_preferences(&changed).unwrap()
        );
        changed["jellyfinApproval"]["localId"] = json!(453);
        assert_ne!(
            local_preferences(&req).unwrap(),
            local_preferences(&changed).unwrap()
        );
    }

    fn link(text: &str) -> url::Url {
        url::Url::parse(text).unwrap()
    }

    #[test]
    fn hosts_without_a_name_share_no_site() {
        assert!(same_site("www.example.co.uk", "api.example.co.uk"));
        assert!(same_site("localhost", "localhost"));
        for (a, b) in [("", ""), ("", "example.org"), ("example.org", "")] {
            let (first, second) = (
                std::ffi::CString::new(a).unwrap(),
                std::ffi::CString::new(b).unwrap(),
            );
            assert!(!unsafe { glitch_same_site(first.as_ptr(), second.as_ptr()) });
        }
    }

    #[test]
    fn one_rule_sorts_every_address_into_site_outside_or_denied() {
        let req = json!({"baseUrl":"https://www.example.org"});
        let web = PublicWeb::for_request(&req);
        web.base_url("https://moved.example.net/app");
        let zone = |text: &str| web.authorize(&link(text)).ok();
        for site in [
            "https://www.example.org/a",
            "https://example.org",
            "https://api.example.org",
            "https://moved.example.net",
            "https://cdn.example.net",
        ] {
            assert_eq!(zone(site), Some(Zone::Site), "{site}");
        }
        for outside in [
            "https://player.partner.net/x",
            "https://partner.net:8443",
            "https://example.org:8443",
            "https://blog.github.io",
            "https://example.org.evil.test",
            "https://notexample.org",
            "https://93.184.216.34/clip.m3u8",
            "https://[2606:2800:220:1::1]/clip.m3u8",
            "http://example.org",
            "http://www.example.org/a",
            "http://moved.example.net",
            "http://player.partner.net",
            "http://partner.net:8080/clip.m3u8",
            "http://93.184.216.34/clip.m3u8",
            "http://[2606:2800:220:1::1]/clip.m3u8",
        ] {
            assert_eq!(zone(outside), Some(Zone::Outside), "{outside}");
        }
        for denied in [
            "https://user@example.org",
            "http://user@example.org",
            "https://user:pass@player.partner.net",
            "http://user:pass@player.partner.net",
            "https://10.0.0.1/x",
            "http://10.0.0.1/x",
            "http://192.168.0.2:8080/clip.m3u8",
            "http://169.254.169.254/latest",
            "https://127.0.0.1",
            "http://127.0.0.1",
            "https://[::1]",
            "http://[::1]",
            "http://[fe80::1]",
            "https://reader.local",
            "http://reader.local",
            "https://intranet",
            "http://intranet",
            "http://localhost",
            "file:///tmp/clip.mp4",
            "ftp://example.org/clip.mp4",
        ] {
            assert_eq!(zone(denied), None, "{denied}");
        }
        let plain = json!({"baseUrl":"http://www.example.org"});
        let web = PublicWeb::for_request(&plain);
        assert_eq!(
            web.authorize(&link("https://example.org/a")).unwrap(),
            Zone::Site
        );
        assert_eq!(
            web.authorize(&link("http://www.example.org/a")).unwrap(),
            Zone::Outside
        );
        let shared = json!({"baseUrl":"https://reader.github.io"});
        let web = PublicWeb::for_request(&shared);
        assert!(web.authorize(&link("https://reader.github.io/x")).is_ok());
        for other in ["https://other.github.io", "https://github.io"] {
            assert_eq!(web.authorize(&link(other)).unwrap(), Zone::Outside);
        }
    }

    #[test]
    fn cookies_follow_browser_rules_and_never_leave_the_site() {
        let req = json!({"baseUrl":"https://example.org",
            "cookies":[["=example.org","a=1"],[".example.org","w=2"],
                ["www.example.org","old=3; w=stale"],
                ["other.net","o=9"],["=api.partner.net","p=8"],[".partner.net","q=7"]]});
        let web = PublicWeb::for_request(&req);
        let sent = |text: &str| Host::cookies(&web, &link(text));
        assert_eq!(
            sent("https://example.org/x").as_deref(),
            Some("a=1; w=2; old=3")
        );
        assert_eq!(
            sent("https://www.example.org").as_deref(),
            Some("old=3; w=stale")
        );
        assert_eq!(
            sent("https://api.example.org").as_deref(),
            Some("w=2; old=3")
        );
        for outside in [
            "https://api.partner.net",
            "https://other.net",
            "https://example.org.evil.net",
            "http://example.org",
            "http://www.example.org/x",
            "https://example.org:8443",
            "https://127.0.0.1",
        ] {
            assert!(sent(outside).is_none(), "{outside}");
            web.save_cookie(&link(outside), "c=3");
            web.receive(&link(outside), "d=4; Domain=example.org");
        }
        assert!(web.changed.borrow().is_empty());

        web.receive(&link("https://www.example.org"), "h=5; Path=/; HttpOnly");
        web.receive(&link("https://www.example.org"), "s=6; domain=.Example.org");
        web.receive(&link("https://www.example.org"), "x=7; Domain=org");
        web.receive(&link("https://www.example.org"), "y=7; Domain=other.net");
        web.save_cookie(&link("https://example.org"), "a=9");
        web.store("example.org", Reach::Host, "bad=1;x");
        assert_eq!(
            sent("https://www.example.org").as_deref(),
            Some("old=3; w=stale; h=5; s=6")
        );
        assert_eq!(
            sent("https://api.example.org").as_deref(),
            Some("w=2; old=3; s=6")
        );
        let changed = web.changed.borrow().iter().cloned().collect::<Vec<_>>();
        assert_eq!(
            changed,
            [".example.org", "=example.org", "=www.example.org"]
        );
        assert_eq!(web.bucket(".example.org"), "w=2; s=6");
        assert_eq!(web.bucket("=example.org"), "a=9");
        assert_eq!(web.bucket("=www.example.org"), "h=5");

        web.receive(&link("https://example.org"), "w=8; Domain=example.org");
        assert_eq!(
            sent("https://www.example.org").as_deref(),
            Some("old=3; h=5; w=8; s=6")
        );
        assert_eq!(web.bucket("www.example.org"), "old=3");
        assert!(web.changed.borrow().contains("www.example.org"));

        let approved = approved_jellyfin();
        let mut jellyfin = approved.clone();
        jellyfin["cookies"] = json!([["a.invalid", "a=1"]]);
        let web = PublicWeb::for_request(&jellyfin);
        assert!(Host::cookies(&web, &link("https://a.invalid")).is_none());
    }

    #[test]
    fn an_expired_set_cookie_removes_the_stored_cookie() {
        let req = json!({"baseUrl":"https://example.org",
            "cookies":[["=www.example.org","sid=1; keep=2"],[".example.org","sid=3; token=4"],
                ["www.example.org","token=old"]]});
        let web = PublicWeb::for_request(&req);
        let www = link("https://www.example.org");
        let sent = || Host::cookies(&web, &www).unwrap_or_default();
        web.receive(&www, "sid=; Expires=Fri, 01 Jan 2100 00:00:00 GMT");
        web.receive(&www, "keep=; Expires=someday");
        web.receive(
            &www,
            "keep=; Max-Age=60; Expires=Thu, 01 Jan 1970 00:00:00 GMT",
        );
        web.receive(
            &link("https://evil.net"),
            "sid=; Max-Age=0; Domain=example.org",
        );
        assert_eq!(sent(), "sid=; keep=; token=old");

        web.receive(&www, "sid=deleted; Path=/; Max-Age=0");
        assert_eq!(web.bucket("=www.example.org"), "keep=");
        assert_eq!(web.bucket(".example.org"), "sid=3; token=4");
        web.receive(
            &www,
            "token=x; Domain=example.org; expires=Thu, 01-Jan-1970 00:00:01 GMT",
        );
        assert_eq!(sent(), "keep=; sid=3");
        web.receive(&www, "keep=; max-age=-1");
        let changed = web.changed.borrow().iter().cloned().collect::<Vec<_>>();
        assert_eq!(
            changed,
            [".example.org", "=www.example.org", "www.example.org"]
        );
        assert_eq!(web.bucket("=www.example.org"), "");
        assert_eq!(web.bucket("www.example.org"), "");
    }

    #[test]
    fn a_redirect_may_leave_the_site_but_not_for_a_local_address() {
        let req = json!({"baseUrl":"https://example.org","method":"getVideoList",
            "cookies":[["example.org","a=1"],["new-home.net","b=2"]]});
        let web = PublicWeb::for_request(&req);
        let site = link("https://www.example.org/list");
        for bad in [
            "http://user@plain-home.net/",
            "https://user@new-home.net/",
            "https://10.0.0.1/",
            "http://10.0.0.1/",
            "http://127.0.0.1:8080/",
            "https://[::1]/",
            "https://printer.local/",
            "http://printer.local/",
            "https://intranet/",
        ] {
            assert!(web.redirect(&site, bad).is_err(), "{bad}");
        }
        let home = web
            .redirect(&site, "https://www.new-home.net/list")
            .unwrap();
        assert_eq!(web.authorize(&home).unwrap(), Zone::Outside);
        assert!(web.redirect(&home, "https://third.net:8443/").is_ok());
        assert!(check_destinations(&["10.0.0.1:443".parse().unwrap()]).is_err());

        let own = Headers::from([
            ("Authorization".into(), "Bearer secret".into()),
            ("Cookie".into(), "session=secret".into()),
            ("X-Token".into(), "secret".into()),
            ("User-Agent".into(), "Extension/1".into()),
        ]);
        let plain = web.redirect(&site, "http://plain-home.net/").unwrap();
        let lower = web.redirect(&site, "http://cdn.example.org/list").unwrap();
        for next in [&home, &plain, &lower] {
            assert_eq!(web.authorize(next).unwrap(), Zone::Outside, "{next}");
            let sent = web.outgoing(next, &own, 1, false).unwrap().headers;
            assert_eq!(sent, [("User-Agent".to_owned(), "Extension/1".to_owned())]);
            assert!(Host::cookies(&web, next).is_none());
            web.receive(next, "c=3");
        }
        assert!(web.changed.borrow().is_empty());
        let cancel = AtomicBool::new(true);
        for kind in [FORM, "Application/X-WWW-Form-Urlencoded; charset=UTF-8"] {
            let form = web.send("POST", &home, &Headers::new(), kind, b"q=a", &cancel);
            assert_eq!(form.err().unwrap().to_string(), "cancelled");
        }
    }

    #[test]
    fn outside_and_redirected_requests_carry_no_source_credentials() {
        let req = json!({"baseUrl":"https://example.org","userAgent":"Browser/1",
            "cookies":[["example.org","a=1"]]});
        let web = PublicWeb::for_request(&req);
        let own = Headers::from([
            ("Authorization".into(), "Bearer secret".into()),
            ("Cookie".into(), "session=secret".into()),
            ("X-Token".into(), "secret".into()),
            ("Host".into(), "evil.test".into()),
            ("Proxy-Authorization".into(), "Basic secret".into()),
            ("X-Glitch-Pin".into(), "203.0.113.1".into()),
            ("Referer".into(), "https://example.org/".into()),
            ("User-Agent".into(), "Extension/1".into()),
        ]);
        let send = |text: &str, hop| {
            web.outgoing(&link(text), &own, hop, false)
                .map(|out| out.headers)
        };
        let pair = |key: &str, value: &str| (key.to_owned(), value.to_owned());
        assert_eq!(
            send("https://example.org/a", 0).unwrap(),
            [
                pair("Authorization", "Bearer secret"),
                pair("Referer", "https://example.org/"),
                pair("User-Agent", "Extension/1"),
                pair("X-Token", "secret"),
                pair("cookie", "session=secret"),
            ]
        );
        assert_eq!(
            send("https://api.partner.net/a", 0).unwrap(),
            [
                pair("Authorization", "Bearer secret"),
                pair("Referer", "https://example.org/"),
                pair("User-Agent", "Extension/1"),
                pair("X-Token", "secret"),
            ]
        );
        assert_eq!(
            send("https://api.partner.net/a", 1).unwrap(),
            [
                pair("Referer", "https://example.org/"),
                pair("User-Agent", "Extension/1"),
            ]
        );
        for plain in ["http://api.partner.net/a", "http://example.org/a"] {
            assert_eq!(
                send(plain, 0).unwrap(),
                [
                    pair("Authorization", "Bearer secret"),
                    pair("Referer", "https://example.org/"),
                    pair("User-Agent", "Extension/1"),
                    pair("X-Token", "secret"),
                ],
                "{plain}"
            );
            assert_eq!(
                send(plain, 1).unwrap(),
                [
                    pair("Referer", "https://example.org/"),
                    pair("User-Agent", "Extension/1"),
                ],
                "{plain}"
            );
        }
        let site = Headers::from([
            ("Origin".into(), "https://example.org".into()),
            ("Referer".into(), "https://example.org/".into()),
        ]);
        let named_only = web.outgoing(
            &link("https://api.partner.net/v1/a?page=1"),
            &site,
            0,
            false,
        );
        assert_eq!(
            named_only.unwrap().headers,
            [
                pair("Origin", "https://example.org"),
                pair("Referer", "https://example.org/"),
            ]
        );
        let plain = web.outgoing(&link("https://api.partner.net"), &Headers::new(), 0, false);
        assert!(plain.unwrap().headers.is_empty());
        let plain = web.outgoing(&link("https://example.org"), &Headers::new(), 0, false);
        assert_eq!(plain.unwrap().headers, [pair("cookie", "a=1")]);
    }

    #[test]
    fn a_clearance_travels_with_the_browser_that_earned_it() {
        let req = json!({"baseUrl":"https://example.org","userAgent":"Browser/1",
            "cookies":[[".example.org","cf_clearance=pass"],["=www.example.org","login=1"]]});
        let web = PublicWeb::for_request(&req);
        let own = Headers::from([
            ("Cookie".into(), "own=1".into()),
            ("User-Agent".into(), "Extension/1".into()),
        ]);
        let out = web
            .outgoing(&link("https://example.org"), &own, 0, false)
            .unwrap();
        assert!(out.clearance && out.paired);
        assert_eq!(
            out.headers,
            [
                ("user-agent".to_owned(), "Browser/1".to_owned()),
                ("cookie".to_owned(), "own=1; cf_clearance=pass".to_owned()),
            ]
        );
        let out = web
            .outgoing(&link("https://example.org"), &Headers::new(), 0, false)
            .unwrap();
        assert_eq!(out.headers[1].1, "cf_clearance=pass");
    }

    #[test]
    fn nothing_the_site_stored_rides_a_plaintext_request() {
        for base in ["https://example.org", "http://example.org"] {
            let req = json!({"baseUrl":base,"userAgent":"Browser/1",
                "cookies":[[".example.org","cf_clearance=pass"],["=www.example.org","login=1"],
                    ["example.org","seen=1"]]});
            let web = PublicWeb::for_request(&req);
            let own = Headers::from([
                ("Cookie".into(), "own=1".into()),
                ("User-Agent".into(), "Extension/1".into()),
            ]);
            for lower in ["http://example.org/a", "http://www.example.org/a"] {
                let lower = link(lower);
                for hop in [0, 1] {
                    let out = web.outgoing(&lower, &own, hop, false).unwrap();
                    assert!(!out.clearance && !out.paired, "{base} {lower}");
                    assert_eq!(
                        out.headers,
                        [("User-Agent".to_owned(), "Extension/1".to_owned())],
                        "{base} {lower}"
                    );
                }
                assert!(Host::cookies(&web, &lower).is_none());
                web.save_cookie(&lower, "planted=1");
                web.receive(&lower, "planted=2; Domain=example.org");
                web.receive(&lower, "login=; Max-Age=0");
            }
            assert!(web.changed.borrow().is_empty(), "{base}");
            let upper = link("https://www.example.org/a");
            let out = web.outgoing(&upper, &Headers::new(), 0, false).unwrap();
            assert_eq!(
                out.headers[1].1, "login=1; cf_clearance=pass; seen=1",
                "{base}"
            );
        }
    }

    #[test]
    fn a_plaintext_request_reaches_a_public_host_and_keeps_every_other_rule() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let address = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
        let server = std::thread::spawn(move || {
            let mut seen = vec![];
            for answer in [
                "302 Found\r\nlocation: /b\r\nset-cookie: planted=1\r\n",
                "200 OK\r\n",
                "200 OK\r\n",
                "307 Temporary Redirect\r\nlocation: http://127.0.0.1:1/c\r\n",
            ] {
                let (mut stream, _) = listener.accept().unwrap();
                let mut data = vec![];
                let mut chunk = [0; 4096];
                while !data.ends_with(b"\r\n\r\n") && !data.ends_with(b"q=a") {
                    let n = stream.read(&mut chunk).unwrap();
                    data.extend_from_slice(&chunk[..n]);
                }
                write!(
                    stream,
                    "HTTP/1.1 {answer}content-length: 2\r\nconnection: close\r\n\r\nok"
                )
                .unwrap();
                seen.push(String::from_utf8(data).unwrap().to_lowercase());
            }
            seen
        });
        let cancel = AtomicBool::new(false);
        let own = Headers::from([("Authorization".into(), "Bearer secret".into())]);
        let first = link(&format!("{address}/a"));
        let req = json!({"baseUrl":"https://example.org","cookies":[["example.org","a=1"]]});
        let web = PublicWeb::for_request(&req);
        assert_eq!(
            Host::get(&web, &first, &own, &cancel)
                .err()
                .unwrap()
                .to_string(),
            "nonpublic Mihon destination"
        );
        LOOPBACK_PUBLIC.set(true);
        let answer = Host::get(&web, &first, &own, &cancel).unwrap();
        assert_eq!((answer.status, &answer.body[..]), (200, &b"ok"[..]));
        assert_eq!(answer.headers[FINAL_URL], format!("{address}/b"));
        assert!(web.changed.borrow().is_empty());
        let managed = json!({"baseUrl":"https://example.org","managedSni":true});
        let web = PublicWeb::for_request(&managed);
        let answer = Host::get(&web, &link(&format!("{address}/d")), &own, &cancel).unwrap();
        assert_eq!(answer.status, 200);
        let form = web.send("POST", &first, &Headers::new(), FORM, b"q=a", &cancel);
        assert_eq!(form.err().unwrap().to_string(), "Mihon form denied");
        LOOPBACK_PUBLIC.set(false);
        let seen = server.join().unwrap();
        assert!(seen[0].starts_with("get /a ") && seen[0].contains("authorization: bearer secret"));
        assert!(seen[1].starts_with("get /b ") && !seen[1].contains("authorization"));
        assert!(seen[2].starts_with("get /d ") && seen[3].starts_with("post /a "));
        assert!(seen.iter().all(|sent| !sent.contains("cookie")));
    }

    #[test]
    fn a_refused_request_is_repeated_only_inside_its_own_origin() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = std::thread::spawn(move || {
            let mut seen = vec![];
            for (status, last) in [
                ("200 OK", Some("https://example.org/b")),
                ("200 OK", Some("https://www.example.org/b")),
                ("403 Forbidden", Some("https://example.org/a")),
                ("502 Bad Gateway", None),
            ] {
                let (mut stream, _) = listener.accept().unwrap();
                let mut data = vec![];
                let mut chunk = [0; 4096];
                while !data.ends_with(b"}") {
                    let n = stream.read(&mut chunk).unwrap();
                    data.extend_from_slice(&chunk[..n]);
                }
                let last = last.map_or(String::new(), |url| format!("x-glitch-url: {url}\r\n"));
                write!(
                    stream,
                    "HTTP/1.1 {status}\r\nserver: cloudflare\r\nx-glitch-route: 64\r\n{last}\
                     content-length: 2\r\nconnection: close\r\n\r\nok"
                )
                .unwrap();
                seen.push(String::from_utf8(data).unwrap());
            }
            seen
        });
        let req = json!({"baseUrl":"https://example.org","managedSni":true,
            "webview":[port,"key"],"userAgent":"Browser/1",
            "cookies":[["example.org","cf_clearance=secret"]]});
        let web = PublicWeb::for_request(&req);
        let url = link("https://example.org/a");
        let headers = Headers::from([("X-Extra".into(), "1".into())]);
        let out = web.outgoing(&url, &headers, 0, true).unwrap();
        assert!(out.clearance);
        let form = Some(("POST", FORM, &b"q=a"[..]));
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let mut results = vec![];
        for _ in 0..4 {
            let mut report = Relay::default();
            let answer = runtime.block_on(web.relay(&url, &out, form, true, &mut report));
            assert_eq!((report.webview, report.extension), (6, 4));
            results.push((
                answer.map(|(last, res)| (last.to_string(), challenged(&last, &res))),
                report.outcome,
            ));
        }
        assert_eq!(
            results,
            [
                (Some(("https://example.org/b".into(), false)), 1),
                (None, 2),
                (Some(("https://example.org/a".into(), true)), 1),
                (None, 2),
            ]
        );
        let seen = server.join().unwrap();
        assert!(seen[0].contains("x-glitch-key: key") && !seen[0].contains("secret"));
        let body: Value = serde_json::from_str(seen[0].split("\r\n\r\n").nth(1).unwrap()).unwrap();
        assert_eq!(
            body,
            json!({"url":"https://example.org/a","follow":true,"body":"q=a",
                "headers":{"X-Extra":"1","content-type":"application/x-www-form-urlencoded"}})
        );
        let req = json!({"baseUrl":"https://example.org"});
        let alone = PublicWeb::for_request(&req);
        let mut report = Relay::default();
        assert!(runtime
            .block_on(alone.relay(&url, &out, None, true, &mut report))
            .is_none());
        assert_eq!(report.outcome, 0);
    }

    #[test]
    fn requests_of_one_call_share_a_connection_and_carry_bytes_both_ways() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let address = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
        let sent = [8, 0x96, 1, 0xff];
        let server = std::thread::spawn(move || {
            let (mut accepted, mut served, mut posted) = (0, 0, vec![]);
            while served < 3 {
                let (mut stream, _) = listener.accept().unwrap();
                accepted += 1;
                let mut data = vec![];
                let mut chunk = [0; 4096];
                while served < 3 {
                    let n = stream.read(&mut chunk).unwrap_or(0);
                    if n == 0 {
                        break;
                    }
                    data.extend_from_slice(&chunk[..n]);
                    let post = data.starts_with(b"PUT");
                    if data.ends_with(if post { &sent } else { b"\r\n\r\n" }) {
                        if post {
                            posted = std::mem::take(&mut data);
                        }
                        data.clear();
                        served += 1;
                        stream
                            .write_all(b"HTTP/1.1 200 OK\r\ncontent-length: 3\r\n\r\n\x00\xff\x80")
                            .unwrap();
                    }
                }
            }
            (accepted, posted)
        });
        let mut req = approved_jellyfin();
        req["preferences"][0]["editTextPreference"]["value"] = json!(address);
        req["jellyfinApproval"]["address"] = json!(address);
        req["jellyfinApproval"]["origin"] = json!(address);
        let cancel = AtomicBool::new(false);
        let web = PublicWeb::for_request(&req);
        for path in ["/a", "/b", "/a"] {
            let url = link(&format!("{address}{path}"));
            let answer = if path == "/b" {
                web.send(
                    "PUT",
                    &url,
                    &Headers::new(),
                    "application/protobuf",
                    &sent,
                    &cancel,
                )
            } else {
                Host::get(&web, &url, &Headers::new(), &cancel)
            }
            .unwrap();
            assert_eq!(
                (answer.status, &answer.body[..]),
                (200, &[0, 0xff, 0x80][..])
            );
        }
        let (accepted, posted) = server.join().unwrap();
        assert_eq!(accepted, 1);
        let head = String::from_utf8_lossy(&posted[..posted.len() - sent.len()]).to_lowercase();
        assert!(
            head.contains("content-type: application/protobuf\r\n"),
            "{head}"
        );
        assert!(posted.ends_with(&sent));
    }

    #[test]
    fn a_host_that_answered_429_is_not_asked_for_pictures_for_a_while() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let address = format!("http://127.0.0.1:{}", listener.local_addr().unwrap().port());
        let server = std::thread::spawn(move || {
            let mut served = 0;
            listener.set_nonblocking(true).unwrap();
            let end = Instant::now() + Duration::from_secs(3);
            while Instant::now() < end {
                let Ok((mut stream, _)) = listener.accept() else {
                    std::thread::sleep(Duration::from_millis(10));
                    continue;
                };
                stream.set_nonblocking(false).unwrap();
                let mut data = vec![];
                let mut chunk = [0; 4096];
                while !data.ends_with(b"\r\n\r\n") {
                    let n = stream.read(&mut chunk).unwrap();
                    data.extend_from_slice(&chunk[..n]);
                }
                served += 1;
                stream
                    .write_all(if served == 3 {
                        b"HTTP/1.1 429 Too Many Requests\r\nretry-after: 1\r\nconnection: close\r\ncontent-length: 0\r\n\r\n"
                    } else {
                        b"HTTP/1.1 429 Too Many Requests\r\nconnection: close\r\ncontent-length: 0\r\n\r\n"
                    })
                    .unwrap();
            }
            served
        });
        let mut req = approved_jellyfin();
        req["preferences"][0]["editTextPreference"]["value"] = json!(address);
        req["jellyfinApproval"]["address"] = json!(address);
        req["jellyfinApproval"]["origin"] = json!(address);
        let cancel = AtomicBool::new(false);
        let url = link(&format!("{address}/post"));
        let ask = |method: &str| {
            let mut req = req.clone();
            req["method"] = json!(method);
            let web = PublicWeb::for_request(&req);
            Host::get(&web, &url, &Headers::new(), &cancel).map(|answer| answer.status)
        };
        assert_eq!(ask("getImageSent").unwrap(), 429);
        for _ in 0..30 {
            assert_eq!(ask("getImageSent").unwrap_err().to_string(), "HTTP 429");
        }
        assert_eq!(ask("getChapterList").unwrap(), 429);
        cancel.store(true, Ordering::Relaxed);
        assert_eq!(ask("getChapterList").unwrap_err().to_string(), "cancelled");
        cancel.store(false, Ordering::Relaxed);
        LIMITED.lock().clear();
        assert_eq!(ask("getImageSent").unwrap(), 429);
        assert!(ask("getImageSent").is_err());
        std::thread::sleep(Duration::from_millis(1100));
        assert_eq!(ask("getImageSent").unwrap(), 429);
        LIMITED.lock().clear();
        assert_eq!(server.join().unwrap(), 4);
    }

    #[test]
    fn a_reused_connection_that_broke_is_replaced_once() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let server = std::thread::spawn(move || {
            let mut seen = vec![];
            for (answers, last) in [
                (1, ""),
                (1, "connection: close\r\n"),
                (0, ""),
                (1, ""),
                (1, ""),
                (1, ""),
            ] {
                let (mut stream, _) = listener.accept().unwrap();
                for turn in 0..=answers {
                    let mut data = vec![];
                    let mut chunk = [0; 4096];
                    while !data.ends_with(b"\r\n\r\n") && !data.ends_with(b"q=a") {
                        let n = stream.read(&mut chunk).unwrap();
                        if n == 0 {
                            break;
                        }
                        data.extend_from_slice(&chunk[..n]);
                    }
                    if data.is_empty() {
                        break;
                    }
                    seen.push(String::from_utf8(data).unwrap()[..7].trim().to_owned());
                    if turn < answers {
                        write!(
                            stream,
                            "HTTP/1.1 200 OK\r\n{last}content-length: 2\r\n\r\nok"
                        )
                        .unwrap();
                    }
                }
            }
            seen
        });
        let cancel = AtomicBool::new(false);
        let call = |host: &str| {
            let address = format!("http://{host}:{port}");
            let mut req = approved_jellyfin();
            req["preferences"][0]["editTextPreference"]["value"] = json!(address);
            req["jellyfinApproval"]["address"] = json!(address);
            req["jellyfinApproval"]["origin"] = json!(address);
            (req, address)
        };
        let ask = |web: &PublicWeb, address: &str, path: &str, form: bool| {
            let url = link(&format!("{address}{path}"));
            if form {
                web.send("POST", &url, &Headers::new(), FORM, b"q=a", &cancel)
            } else {
                Host::get(web, &url, &Headers::new(), &cancel)
            }
            .map(|answer| String::from_utf8(answer.body).unwrap())
            .map_err(|e| format!("{e:#}"))
        };
        let (req, address) = call("localhost");
        let web = PublicWeb::for_request(&req);
        assert_eq!(ask(&web, &address, "/a", false).unwrap(), "ok");
        assert_eq!(ask(&web, &address, "/b", true).unwrap(), "ok");
        let opened = ask(&web, &address, "/c", false).unwrap_err();
        assert!(opened.contains("error sending request"), "{opened}");
        let (req, address) = call("127.0.0.1");
        let web = PublicWeb::for_request(&req);
        assert_eq!(ask(&web, &address, "/d", false).unwrap(), "ok");
        assert!(ask(&web, &address, "/e", true).is_err());
        assert_eq!(ask(&web, &address, "/f", false).unwrap(), "ok");
        assert_eq!(ask(&web, &address, "/g", false).unwrap(), "ok");
        drop(web);
        assert_eq!(
            server.join().unwrap(),
            [
                "GET /a", "POST /b", "POST /b", "GET /c", "GET /d", "POST /e", "GET /f", "GET /g",
                "GET /g"
            ]
        );
    }

    #[test]
    fn jellyfin_headers_accept_only_required_authentication_grammar() {
        assert!(jellyfin_auth_header("authorization", "MediaBrowser Client=\"Fixture\", Device=\"Offline\", DeviceId=\"Fixture452\", Version=\"1\""));
        assert!(jellyfin_auth_header("x-emby-token", "synthetic452"));
        for (name, value) in [
            ("cookie", "a=b"),
            ("authorization", "Bearer fixture"),
            ("authorization", "MediaBrowser Other=\"fixture\""),
            ("authorization", "MediaBrowser Token=\"a\", Token=\"b\""),
            ("x-emby-token", "a\r\nb"),
            ("x-emby-token", ""),
        ] {
            assert!(!jellyfin_auth_header(name, value));
        }
    }

    #[test]
    fn ajax_only_allows_a_fixed_marker_on_same_origin_get() {
        let req = json!({"baseUrl":"https://example.org","method":"getPopularAnime"});
        let web = PublicWeb::for_request(&req);
        let check = |s: &str, val: &str, post: bool| {
            web.allow_ajax(&url::Url::parse(s).unwrap(), val, post)
        };
        let url = "https://example.org/list";
        let marker = "XMLHttpRequest";
        assert!(check(url, marker, false));
        assert!(!check(url, marker, true));
        assert!(!check(url, "other", false));
        for s in [
            "https://other.org",
            "http://example.org",
            "https://child.example.org",
            "https://x@example.org",
        ] {
            assert!(!check(s, marker, false));
        }
    }

    #[test]
    fn preferences_follow_relocated_containers_but_keep_sources_separate() {
        let path = |root: &str, id: &str| {
            local_preferences(&json!({"digest":"abc","sourceId":id,"supportDirectory":root}))
                .unwrap()
                .unwrap()
        };
        let here = std::env::temp_dir();
        let a = path(here.to_str().unwrap(), "1");
        let b = path(here.join("new").to_str().unwrap(), "1");
        assert_eq!(a.file_name(), b.file_name());
        assert_ne!(a, b);
        assert_ne!(a.file_name(), path(here.to_str().unwrap(), "2").file_name());
    }

    #[test]
    fn the_files_a_source_keeps_stay_inside_its_own_folder() {
        let root = std::env::temp_dir().join(format!("mihon-files-{}", std::process::id()));
        let req =
            json!({"digest":"abc","sourceId":"../../x","name":"../y","supportDirectory":root});
        let kept = local_preferences(&req).unwrap().unwrap();
        let path = kept.with_extension("files");
        let folder = root.join("mihon-local");
        assert_eq!(path.parent(), Some(folder.as_path()));
        let held = br#"{"../../../outside":["[1]",1]}"#.to_vec();
        let mut previous = b"{}".to_vec();
        Installed::write_changed(&path, held.clone(), &mut previous).unwrap();
        assert_eq!((fs::read(&path).unwrap(), &previous), (held.clone(), &held));
        assert_eq!(fs::read_dir(&folder).unwrap().count(), 1);
        assert_eq!(fs::read_dir(&root).unwrap().count(), 1);
        fs::remove_file(&path).unwrap();
        fs::remove_dir(&folder).unwrap();
        fs::remove_dir(&root).unwrap();
    }

    #[test]
    fn forms_go_wherever_a_request_may_and_carry_no_source_cookie_outside() {
        let req = json!({"baseUrl":"https://example.org", "method":"getChapterList",
            "cookies":[["example.org","a=1"]]});
        let web = PublicWeb::for_request(&req);
        web.base_url("https://moved.example.net");
        let cancel = AtomicBool::new(true);
        let deny = |target: &str, body: &str| {
            web.send(
                "POST",
                &link(target),
                &Headers::new(),
                FORM,
                body.as_bytes(),
                &cancel,
            )
            .err()
            .unwrap()
            .to_string()
        };
        for target in [
            "https://example.org/wp-admin/admin-ajax.php",
            "https://example.org/index.php?do=search",
            "https://moved.example.net/search",
            "https://cdn.example.org/search",
            "https://api.partner.net/search",
            "https://other.test/search",
            "http://example.org/search",
            "http://other.test/search",
        ] {
            assert_eq!(deny(target, "action=list&vars[paged]=1"), "cancelled");
        }
        let own = Headers::from([
            ("Cookie".into(), "session=secret".into()),
            ("Authorization".into(), "AidLogin 1:2".into()),
        ]);
        let sent = |target: &str| web.outgoing(&link(target), &own, 0, true).unwrap().headers;
        assert_eq!(
            sent("https://api.partner.net/search"),
            [("Authorization".to_owned(), "AidLogin 1:2".to_owned())]
        );
        assert!(sent("https://cdn.example.org/search")
            .contains(&("cookie".into(), "session=secret".into())));
        for target in ["http://127.0.0.1/search", "https://127.0.0.1/search"] {
            assert_ne!(deny(target, "q=abc"), "cancelled", "{target}");
        }
        assert_eq!(deny("https://example.org/ajax/chapters/", ""), "cancelled");
        assert_ne!(
            deny("https://example.org/search", &"q=".repeat(4097)),
            "cancelled"
        );
        let media = json!({"method":"getVideoList","episodeData":{"url":"https://example.org/a"}});
        assert_eq!(
            PublicWeb::for_request(&media)
                .send(
                    "POST",
                    &link("https://example.org/a"),
                    &Headers::new(),
                    FORM,
                    b"q=a",
                    &cancel
                )
                .err()
                .unwrap()
                .to_string(),
            "Mihon form denied"
        );
    }

    #[test]
    fn media_keeps_only_addresses_a_request_may_reach() {
        let req = json!({"baseUrl":"https://example.org"});
        let web = PublicWeb::for_request(&req);
        let mut result = json!([{
            "subtitleTracks":[{"url":"https://sub.example.org/en.vtt","lang":"en"},
                {"url":"file:///tmp/sub.vtt"},{"url":"https://127.0.0.1/sub.vtt"}],
            "audioTracks":[{"url":"https://cdn.partner.net/audio"},{"url":"http://example.org/audio"},
                {"url":"http://192.168.0.2/audio"},{"url":"http://user@example.org/audio"}]
        }]);
        web.filter_media(&mut result);
        assert_eq!(
            result[0]["subtitleTracks"],
            json!([{"url":"https://sub.example.org/en.vtt","lang":"en"}])
        );
        assert_eq!(
            result[0]["audioTracks"],
            json!([{"url":"https://cdn.partner.net/audio"},{"url":"http://example.org/audio"}])
        );
        let mut videos = json!([
            {"videoUrl":"https://cdn.partner.net/a.m3u8","url":"http://192.168.0.2/page"},
            {"videoUrl":"http://cdn.partner.net/b.mp4"},
            {"videoUrl":"null","url":" http://93.184.216.34/c.mp4 "},
            {"quality":"none"},
            {"videoUrl":"http://192.168.0.2/d.mp4","url":"https://example.org/d"},
            {"videoUrl":"http://127.0.0.1:8080/e.mp4"},
            {"url":"http://[fe80::1]/f.mp4"},
            {"videoUrl":"http://user:pass@cdn.partner.net/g.mp4"},
            {"videoUrl":"http://nas.local/h.mp4"},
            {"videoUrl":"file:///tmp/i.mp4"}
        ]);
        web.filter_media(&mut videos);
        assert_eq!(videos.as_array().unwrap().len(), 4, "{videos}");
        let approved = approved_jellyfin();
        let mut own = json!([{"videoUrl":"http://192.168.0.10:8096/Videos/1/stream"}]);
        PublicWeb::for_request(&approved).filter_media(&mut own);
        assert_eq!(own.as_array().unwrap().len(), 1);
    }

    #[test]
    fn only_public_addresses_are_destinations() {
        for ip in [
            "0.0.0.0",
            "127.0.0.1",
            "10.0.0.1",
            "172.17.0.1",
            "192.168.1.1",
            "169.254.169.254",
            "100.64.0.1",
            "192.0.2.1",
            "2001:db8::1",
            "::ffff:127.0.0.1",
            "::1",
            "fd00::1",
            "fe80::1",
            "ff05::1",
            "64:ff9b::1",
            "2002::1",
        ] {
            assert!(!public_address(ip.parse().unwrap()), "{ip}");
        }
        for ip in ["1.1.1.1", "2606:4700:4700::1111"] {
            assert!(public_address(ip.parse().unwrap()));
        }
    }
    #[test]
    fn dns_requires_every_destination_to_be_public() {
        let public = [
            "1.1.1.1:443",
            "[::ffff:1.1.1.1]:443",
            "[64:ff9b::101:101]:443",
        ]
        .map(|s| s.parse().unwrap());
        assert!(check_destinations(&public).is_ok());
        assert!(check_destinations(&[])
            .unwrap_err()
            .to_string()
            .contains("empty"));
        for blocked in [
            "[::1]:443",
            "[::1.1.1.1]:443",
            "[::ffff:10.0.0.1]:443",
            "[64:ff9b::127.0.0.1]:443",
            "[64:ff9b::169.254.169.254]:443",
            "[64:ff9b::192.168.0.1]:443",
            "[64:ff9b::100.64.0.1]:443",
            "[64:ff9b:1::101:101]:443",
            "[fd00::101:101]:443",
        ] {
            let addr = blocked.parse().unwrap();
            assert_eq!(
                check_destinations(&[addr]).unwrap_err().to_string(),
                "nonpublic Mihon destination"
            );
            for mixed in [[public[1], addr], [addr, public[2]]] {
                assert_eq!(
                    check_destinations(&mixed).unwrap_err().to_string(),
                    "mixed Mihon DNS response"
                );
            }
        }
    }

    #[test]
    fn media_without_a_catalogue_can_only_inspect_the_supplied_resource() {
        let mut req =
            json!({"method":"getVideoList","episodeData":{"url":"https://example.org/clip.mp4"}});
        let web = PublicWeb::for_request(&req);
        let view = url::Url::parse("https://example.org/clip.mp4?a=view").unwrap();
        assert!(web.authorize(&view).is_ok());
        assert!(web
            .send(
                "POST",
                &view,
                &Headers::new(),
                "application/json",
                b"{}",
                &AtomicBool::new(false)
            )
            .is_err());
        assert_eq!(web.authorize(&view).unwrap(), Zone::Site);
        for other in [
            "https://cdn.example.org/clip.mp4",
            "https://example.org/other",
            "https://player.partner.net/embed",
        ] {
            assert_eq!(web.authorize(&link(other)).unwrap(), Zone::Outside);
        }
        let lower = link("http://example.org/clip.mp4");
        assert_eq!(web.authorize(&lower).unwrap(), Zone::Outside);
        let cancel = AtomicBool::new(true);
        for kind in [FORM, "application/json"] {
            let sent = web.send("POST", &lower, &Headers::new(), kind, b"{}", &cancel);
            assert_ne!(sent.err().unwrap().to_string(), "cancelled");
        }
        let got = Host::get(&web, &lower, &Headers::new(), &cancel);
        assert_eq!(got.err().unwrap().to_string(), "cancelled");
        req["method"] = json!("getPopularAnime");
        assert_eq!(
            PublicWeb::for_request(&req).authorize(&view).unwrap(),
            Zone::Outside
        );
    }
    #[test]
    fn a_redirect_from_tls_to_the_same_plaintext_host_stays_on_tls() {
        let req = json!({"baseUrl":"https://example.org"});
        let web = PublicWeb::for_request(&req);
        let url = url::Url::parse("https://example.org/archive").unwrap();
        assert_eq!(
            web.redirect(&url, "http://example.org/start")
                .unwrap()
                .as_str(),
            "https://example.org/start"
        );
        for lower in [
            "http://cdn.example.org/start",
            "http://other.test/",
            "http://example.org:8080/",
        ] {
            let next = web.redirect(&url, lower).unwrap();
            assert_eq!(next.as_str(), lower);
            assert_eq!(web.authorize(&next).unwrap(), Zone::Outside);
        }
        assert!(web.redirect(&url, "http://x@example.org").is_err());
        let plain = link("http://example.org/archive");
        assert_eq!(
            web.redirect(&plain, "/start").unwrap().as_str(),
            "http://example.org/start"
        );
        assert_eq!(
            web.redirect(&plain, "https://example.org/start")
                .unwrap()
                .as_str(),
            "https://example.org/start"
        );
    }
}
