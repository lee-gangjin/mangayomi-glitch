#![forbid(unsafe_code)]
mod apk;
mod browser;
pub use browser::{Browser, BrowserCommand, BrowserEvent, BrowserSettings};
mod cache;
mod decimal;
mod decoding;
mod dex;
mod graphics;
mod heap;
mod http;
mod pace;
mod preferences;
mod rx;
mod serialization;
mod store;
pub use store::{FILES_LIMIT, STORE_LIMIT};
mod time;
mod vm;
mod xml;
use anyhow::{bail, ensure, Context, Result};
pub use apk::APK_LIMIT;
use dex::*;
pub use http::{
    jsoup::page_text,
    streams::{declared_charset, encoding_for},
    Headers, Host, Response, FINAL_URL,
};
use serde_json::{json, Value};
use std::sync::atomic::{AtomicBool, Ordering};
use vm::{
    Object, Vm, CHAPTER, EPISODE, MANGA, SANIME,
    V::{self, *},
    VIDEO,
};

pub const MEMO_LIMIT: usize = 1 << 20;
pub const BODY_LIMIT: usize = 20 << 20;
const TEXT_LIMIT: usize = 40 << 20;

/// The list the app stores and syncs is the addresses alone, so each chapter's memo is taken out and kept here.
fn keep_chapter_memos(
    kept: &mut std::collections::HashMap<(i64, String), Value>,
    id: i64,
    list: &mut Value,
) {
    for entry in list.as_array_mut().into_iter().flatten() {
        let memo = entry.as_object_mut().and_then(|v| v.remove("memo"));
        let (Some(url), Some(memo)) = (entry["url"].as_str(), memo) else {
            continue;
        };
        // shortcut: forgets everything at the cap instead of the oldest; a
        // page list without its memo refetches the chapter list. Keep an
        // order if long sessions start paying for that refetch.
        if kept.len() >= 16384 {
            kept.clear();
        }
        let key = (id, url.to_owned());
        if memo.as_object().is_some_and(|fields| !fields.is_empty())
            && memo.to_string().len() <= 4000
        {
            kept.insert(key, json!({"memo": memo}));
        } else {
            kept.remove(&key);
        }
    }
}

fn keep_listed_pages(
    kept: &mut std::collections::HashMap<(String, String), Value>,
    request: &Value,
    pages: &Value,
) {
    let Some(id) = request["sourceId"].as_str() else {
        return;
    };
    for page in pages.as_array().into_iter().flatten() {
        let (Some(image), Some(path)) = (page["imageUrl"].as_str(), page["url"].as_str()) else {
            continue;
        };
        if path.is_empty() || path.len() > 16384 || !page["index"].is_u64() {
            continue;
        }
        // shortcut: forgets everything at the cap instead of the oldest; a
        // forgotten page only loses the backups its package keeps outside the
        // picture address. Keep an order if long sessions start missing them.
        if kept.len() >= 4096 {
            kept.clear();
        }
        kept.insert(
            (id.to_owned(), image.to_owned()),
            json!({"index": page["index"], "url": path, "imageUrl": image}),
        );
    }
}

fn listed_page(
    kept: &std::collections::HashMap<(String, String), Value>,
    request: &Value,
) -> Option<Value> {
    let page = &request["pageData"];
    if request["method"] != "getImageFallback" || page["url"].as_str() != Some("") {
        return None;
    }
    let key = (
        request["sourceId"].as_str()?.into(),
        page["imageUrl"].as_str()?.into(),
    );
    let mut request = request.clone();
    request["pageData"] = kept.get(&key)?.clone();
    Some(request)
}

#[test]
fn a_failed_picture_is_asked_about_as_the_page_its_package_listed() {
    let mut kept = Default::default();
    let list = json!({"sourceId": "7", "method": "getPageList"});
    let pages = json!([
        {"index": 3, "url": "[\"a\",\"b\"]", "imageUrl": "https://a/1.jpg"},
        {"index": 4, "url": "", "imageUrl": "https://a/2.jpg"},
    ]);
    keep_listed_pages(&mut kept, &list, &pages);
    let ask = |source: &str, image: &str| json!({"sourceId": source, "method": "getImageFallback", "pageData": {"index": 0, "url": "", "imageUrl": image}});
    let found = listed_page(&kept, &ask("7", "https://a/1.jpg")).unwrap();
    assert_eq!(found["pageData"], pages[0]);
    assert_eq!(found["method"], "getImageFallback");
    assert!(listed_page(&kept, &ask("7", "https://a/2.jpg")).is_none());
    assert!(listed_page(&kept, &ask("8", "https://a/1.jpg")).is_none());
    let mut pace = ask("7", "https://a/1.jpg");
    pace["method"] = json!("requestPace");
    assert!(listed_page(&kept, &pace).is_none());
}

#[test]
fn chapter_memos_stay_out_of_the_stored_chapter_list() {
    let mut kept = Default::default();
    let mut list = json!([
        {"url": "chapter-1", "name": "1", "memo": {"mangaPath": "/manga/a/"}},
        {"url": "chapter-2", "name": "2", "memo": {}},
        {"url": "chapter-3", "name": "3"},
    ]);
    keep_chapter_memos(&mut kept, 7, &mut list);
    assert_eq!(
        list,
        json!([{"url": "chapter-1", "name": "1"}, {"url": "chapter-2", "name": "2"},
            {"url": "chapter-3", "name": "3"}])
    );
    assert_eq!(kept.len(), 1);
    assert_eq!(
        kept[&(7, "chapter-1".to_owned())],
        json!({"memo": {"mangaPath": "/manga/a/"}})
    );
    // A refresh that no longer carries a memo forgets the old one.
    let mut list = json!([{"url": "chapter-1", "memo": {}}]);
    keep_chapter_memos(&mut kept, 7, &mut list);
    assert!(kept.is_empty());
}

#[test]
fn a_listed_work_keeps_its_memo_apart_until_newer_ones_push_it_out() {
    let mut kept = Default::default();
    let memo = json!({"id": 1});
    let mut rows: Vec<Value> = (0..300)
        .map(|n| json!({"url": format!("/{n}"), "memo": memo}))
        .chain([json!({"url": "/none", "memo": {}})])
        .collect();
    keep_memos(&mut kept, 7, false, Some(&mut rows));
    assert!(rows.iter().all(|row| row.get("memo").is_none()));
    assert_eq!(kept.len(), 256);
    assert_eq!(
        (&kept[0].1["url"], &kept[0].1["memo"]),
        (&json!("/299"), &memo)
    );
    assert!(kept
        .iter()
        .all(|(_, item)| item["url"] != "/0" && item["url"] != "/none"));
}

pub struct Session {
    store: store::Store,
    files: store::Files,
    dex: Program,
    thumbnail: Option<Vec<u8>>,
    picture: Option<Vec<u8>>,
    heap: Vec<Object>,
    class_tokens: std::collections::HashMap<std::sync::Arc<str>, V>,
    statics: std::collections::HashMap<std::sync::Arc<str>, V>,
    sources: Vec<(i64, V, Value)>,
    recent: std::collections::VecDeque<(i64, Value)>,
    memos: std::collections::VecDeque<(i64, Value)>,
    /// The app stores a chapter as its address alone and tells chapters apart by it, so this never travels in the address.
    chapters: std::collections::HashMap<(i64, String), Value>,
    /// A page as its package listed it, found again by its picture: the app asks about a failed picture by address alone.
    listed: std::collections::HashMap<(String, String), Value>,
    responses: std::cell::RefCell<cache::Cache>,
}

#[test]
fn installed_sessions_can_move_between_app_request_threads() {
    fn send<T: Send>() {}
    send::<Session>();
}

impl Session {
    pub fn open(apk: &[u8], cancel: &AtomicBool) -> Result<Self> {
        Self::open_with_preferences(apk, cancel, b"{}")
    }
    pub fn preferences_snapshot(&self) -> Result<Vec<u8>> {
        Ok(serde_json::to_vec(&self.store)?)
    }
    /// Private to the installed APK and source: keep it outside backups and sync.
    pub fn memo_snapshot(&self) -> Result<Vec<u8>> {
        Ok(serde_json::to_vec(&self.memos)?)
    }
    /// What the source's package wrote to its files. Private to the installed APK and
    /// source, and only a cache: keep it outside backups and sync.
    pub fn files_snapshot(&self) -> Result<Vec<u8>> {
        Ok(serde_json::to_vec(&self.files)?)
    }
    pub fn restore_files(&mut self, data: &[u8]) -> Result<()> {
        let files: store::Files = serde_json::from_slice(data)?;
        let held: usize = files
            .iter()
            .map(|(name, file)| name.len() + file.0.len())
            .sum();
        ensure!(held <= FILES_LIMIT && files.len() <= 64, "file cache size");
        self.files = files;
        Ok(())
    }
    pub fn restore_memos(&mut self, data: &[u8]) -> Result<()> {
        ensure!(data.len() <= MEMO_LIMIT, "memo cache size");
        let rows: std::collections::VecDeque<(i64, Value)> = serde_json::from_slice(data)?;
        ensure!(
            rows.len() <= 256
                && rows
                    .iter()
                    .all(|(id, item)| self.sources.iter().any(|s| s.0 == *id)
                        && item["url"].is_string()
                        && item["episode"].is_boolean()
                        && item["memo"].is_object()
                        && item.to_string().len() <= 4000),
            "invalid memo cache"
        );
        self.memos = rows;
        Ok(())
    }
    pub fn open_with_preferences(apk: &[u8], cancel: &AtomicBool, snapshot: &[u8]) -> Result<Self> {
        ensure!(snapshot.len() <= STORE_LIMIT, "preference size");
        ensure!(!cancel.load(Ordering::Relaxed), "cancelled");
        let apk::Apk {
            class,
            resources,
            dex,
            thumbnail,
        } = apk::unpack(apk)?;
        let mut dex = Program::load(dex)?;
        dex.resources = resources;
        let mut vm = Vm {
            utf16: None,
            graphics: None,
            pace: None,
            refused: None,
            reached: None,
            picture: None,
            held: false,
            cache: Default::default(),
            patterns: Default::default(),
            store: serde_json::from_slice(snapshot)?,
            files: Default::default(),
            serial: Default::default(),
            gc: Default::default(),
            class_tokens: Default::default(),
            prefs: &[],
            host: None,
            responses: None,
            resumes: 0,
            pending: None,
            calls: 0,
            status: 0,
            partial: false,
            spare_steps: 0,
            dex: &dex,
            heap: vec![],
            statics: Default::default(),
            cancel,
            steps: if dex.derives(&class, FACTORY) || dex.derives(&class, ANIME_FACTORY) {
                150000
            } else {
                50000
            },
            bytes: TEXT_LIMIT,
        };
        vm.initialize(&class, 0)?;
        let entry = vm.alloc(&class)?;
        vm.call(&entry, "<init>", &[])?;
        let objects = if dex.derives(&class, FACTORY) || dex.derives(&class, ANIME_FACTORY) {
            let list = vm.call(&entry, "createSources", &[])?;
            vm.get(&list)?.items.clone()
        } else {
            vec![entry]
        };
        ensure!(
            (1..=128).contains(&objects.len()),
            "invalid source count {}",
            objects.len()
        );
        let mut sources = vec![];
        for r in objects {
            let ty = &vm.get(&r)?.class;
            ensure!(
                [SOURCE, HTTP, PARSED, ANIME_SOURCE, ANIME]
                    .iter()
                    .any(|k| dex.derives(ty, k)),
                "unsupported source type"
            );
            let class = ty.clone();
            let name = vm.call(&r, "getName", &[])?;
            let lang = vm.call(&r, "getLang", &[])?;
            let id = if dex.find(&class, "getId")?.is_none()
                && (dex.derives(&class, ANIME) || dex.derives(&class, HTTP))
            {
                vm.source_id(&r)?
            } else {
                vm.call(&r, "getId", &[])?.num()?
            };
            ensure!(
                !sources.iter().any(|(key, _, _)| *key == id),
                "duplicate source ID"
            );
            let latest = vm.call(&r, "getSupportsLatest", &[])?.num()? != 0;
            let meta = json!({"id":id.to_string(),"name":name.text()?,"lang":lang.text()?,"supportsLatest":latest});
            sources.push((id, r, meta))
        }
        // Discovery has no user settings, and a delegated base URL may cache its first read: keep lazy values out of the template.
        let heap = vm.heap.clone();
        let statics = vm.statics.clone();
        let class_tokens = vm.class_tokens.clone();
        for (_, source, meta) in &mut sources {
            meta["baseUrl"] = Value::from(vm.call(source, "getBaseUrl", &[])?.text()?);
        }
        Ok(Self {
            store: vm.store,
            files: Default::default(),
            class_tokens,
            dex,
            thumbnail,
            picture: None,
            heap,
            sources,
            recent: Default::default(),
            memos: Default::default(),
            chapters: Default::default(),
            listed: Default::default(),
            responses: Default::default(),
            statics,
        })
    }
    /// The picture the last `getImageSent` answered with `body`, handed over once.
    pub fn take_picture(&mut self) -> Option<Vec<u8>> {
        self.picture.take()
    }
    pub fn thumbnail_png(&self) -> Option<&[u8]> {
        self.thumbnail.as_deref()
    }
    pub fn sources(&self) -> Vec<Value> {
        self.sources.iter().map(|(_, _, m)| m.clone()).collect()
    }
    pub fn strings(&self) -> impl Iterator<Item = &str> {
        let units = self.dex.units.iter();
        units.flat_map(|unit| unit.strings.iter().map(|text| &**text))
    }
    pub fn request(&mut self, request: &Value, cancel: &AtomicBool) -> Result<Value> {
        self.request_with_host(request, cancel, None)
    }
    pub fn request_with_host(
        &mut self,
        request: &Value,
        cancel: &AtomicBool,
        host: Option<&dyn Host>,
    ) -> Result<Value> {
        let listed = listed_page(&self.listed, request);
        let request = listed.as_ref().unwrap_or(request);
        let mut result = self.request_once(request, cancel, host);
        // Memos live only while the package is loaded; the chapter list of the work brings a missing one back.
        if result.is_err()
            && request["method"] == "getPageList"
            && request["mangaData"]["url"].is_string()
            && !self.has_chapter_memo(request)
        {
            let mut list = request.clone();
            list["method"] = json!("getChapterList");
            if self.request_once(&list, cancel, host).is_ok() && self.has_chapter_memo(request) {
                result = self.request_once(request, cancel, host);
            }
        }
        if request["method"] == "getPageList" {
            if let Ok(pages) = &mut result {
                keep_listed_pages(&mut self.listed, request, pages);
                self.settle_images(request, pages, cancel);
            }
        }
        result
    }
    /// A page whose address stays the same only needs its headers; any other keeps its mark and is asked again when shown.
    fn settle_images(&mut self, request: &Value, pages: &mut Value, cancel: &AtomicBool) {
        let mut ask = request.clone();
        let named = |headers: &Value| {
            let pairs = headers.as_array().into_iter().flatten();
            let pairs: Vec<_> = pairs.filter_map(Value::as_str).collect();
            let pairs = pairs.chunks_exact(2);
            Value::Object(
                pairs
                    .map(|pair| (pair[0].to_ascii_lowercase(), json!(pair[1])))
                    .collect(),
            )
        };
        ask["method"] = json!("headersManga");
        let common = self.request_once(&ask, cancel, None);
        let common = common.map(|headers| named(&headers)).unwrap_or_default();
        ask["method"] = json!("getImageRequest");
        for page in pages.as_array_mut().into_iter().flatten() {
            if page["request"] != true || !page["imageUrl"].is_string() {
                continue;
            }
            ask["pageData"] = page.clone();
            match self.request_once(&ask, cancel, None) {
                Ok(asked) if asked["url"] == page["imageUrl"] => {
                    page["request"] = Value::Bool(false);
                    if asked["headers"] != common {
                        page["headers"] = asked["headers"].clone();
                    }
                }
                _ => return,
            }
        }
    }
    fn has_chapter_memo(&self, request: &Value) -> bool {
        let id = request["sourceId"].as_str().and_then(|id| id.parse().ok());
        let url = request["chapterData"]["url"].as_str();
        id.zip(url)
            .is_some_and(|(id, url)| self.chapters.contains_key(&(id, url.to_owned())))
    }
    fn request_once(
        &mut self,
        request: &Value,
        cancel: &AtomicBool,
        host: Option<&dyn Host>,
    ) -> Result<Value> {
        ensure!(!cancel.load(Ordering::Relaxed), "cancelled");
        let id = request["sourceId"]
            .as_str()
            .context("expected sourceId string")?
            .parse::<i64>()?;
        let (_, source, meta) = self
            .sources
            .iter()
            .find(|(k, _, _)| *k == id)
            .context("unknown source ID")?;
        let mut vm = Vm {
            utf16: None,
            graphics: None,
            pace: None,
            refused: None,
            reached: None,
            picture: None,
            held: false,
            cache: Default::default(),
            patterns: Default::default(),
            store: self.store.clone(),
            files: self.files.clone(),
            dex: &self.dex,
            serial: Default::default(),
            gc: Default::default(),
            class_tokens: self.class_tokens.clone(),
            prefs: request["preferences"]
                .as_array()
                .map_or(&[][..], Vec::as_slice),
            host,
            responses: Some(&self.responses),
            resumes: 0,
            pending: None,
            calls: 0,
            status: 0,
            partial: matches!(
                request["method"].as_str(),
                Some(
                    "getPopularManga"
                        | "getLatestManga"
                        | "getSearchManga"
                        | "getPopularAnime"
                        | "getLatestAnime"
                        | "getSearchAnime"
                        | "getVideoList"
                )
            ),
            heap: self.heap.clone(),
            statics: self.statics.clone(),
            cancel,
            spare_steps: if request["method"] == "getVideoList" {
                150000
            } else {
                0
            },
            steps: 150000,
            bytes: TEXT_LIMIT,
        };
        // Settings can move a source, so the host hears the address in use now.
        vm.isolate_dom()?;
        if let Some(host) = host {
            if let Ok(base) = vm.call(source, "getBaseUrl", &[]) {
                host.base_url(base.text().unwrap_or_default());
            }
        }
        let input = match request["method"].as_str() {
            Some("getDetailsAnime" | "getEpisodeList") => Some(("animeData", false)),
            Some("getDetailsManga" | "getChapterList") => Some(("mangaData", false)),
            Some("getVideoList") => Some(("episodeData", true)),
            _ => None,
        };
        let cached = input.and_then(|(field, episode)| {
            let at = self.memos.iter().position(|(k, item)| {
                *k == id && item["episode"] == episode && item["url"] == request[field]["url"]
            })?;
            // The oldest go first, so a work in use stays.
            let used = self.memos.remove(at)?;
            self.memos.push_front(used);
            self.memos.front().map(|(_, item)| item)
        });
        let chapter = request["chapterData"]["url"]
            .as_str()
            .filter(|_| request["method"] == "getPageList")
            .and_then(|url| self.chapters.get(&(id, url.to_owned())));
        let cached = cached.or(chapter);
        let mut response = vm.request(source, meta, request, cached)?;
        self.picture = vm.picture.take();
        // Measuring and painting replay the same interceptor: neither may commit guest edits or leave a half-run request cached.
        if request["method"] == "renderPage"
            || request["method"] == "requestPace"
            || request["method"] == "getImageFallback"
            || (request["method"] == "changeTextPreference" && response["jobFailed"] == true)
        {
            ensure!(!cancel.load(Ordering::Relaxed), "cancelled");
            return Ok(response);
        }
        let mut recovered = Value::Null;
        if request["method"] == "getDetailsManga"
            && request["allowPartialDetails"] != true
            && self
                .dex
                .find(&vm.get(source)?.class, "getMangaDetails")?
                .is_none()
        {
            let url = &request["mangaData"]["url"];
            let mut original = self
                .recent
                .iter()
                .find(|(k, item)| *k == id && item["url"] == *url)
                .map(|(_, item)| item);
            if original.is_none()
                && response["title"]
                    .as_str()
                    .is_none_or(|s| s.trim().is_empty())
            {
                recovered = vm.request(
                    source,
                    meta,
                    &json!({"method":"getPopularManga","page":1}),
                    None,
                )?;
                let mut matches = recovered["mangas"]
                    .as_array()
                    .context("missing listing")?
                    .iter()
                    .filter(|item| item["url"] == *url);
                original = matches.next();
                ensure!(matches.next().is_none(), "ambiguous original listing");
            }
            if let Some(saved) = original {
                for key in [
                    "title",
                    "thumbnail_url",
                    "artist",
                    "author",
                    "description",
                    "genre",
                    "status",
                ] {
                    if response[key].is_null()
                        || response[key] == ""
                        || (key == "status" && response[key] == 0)
                    {
                        response[key] = saved[key].clone();
                    }
                }
            }
            ensure!(
                response["title"]
                    .as_str()
                    .is_some_and(|v| !v.trim().is_empty()),
                "update requires the original listing"
            );
        }
        vm.dispatch_messages()?;
        vm.heap.truncate(self.heap.len());
        let retained = vm.heap.iter().any(|obj| {
            obj.fields
                .values()
                .chain(&obj.items)
                .any(|v| matches!(v,R(i) if *i>=vm.heap.len()))
        });
        ensure!(!cancel.load(Ordering::Relaxed), "cancelled");
        // Keep private memo fields out of listing, playback and sync data.
        if request["method"] == "changeTextPreference" {
            self.memos.retain(|(k, _)| *k != id);
        }
        let episode = request["method"] == "getEpisodeList";
        if episode {
            keep_memos(&mut self.memos, id, true, response.as_array_mut());
        } else {
            for listing in [&mut response, &mut recovered] {
                for key in ["animes", "mangas"] {
                    let rows = listing.get_mut(key).and_then(Value::as_array_mut);
                    keep_memos(&mut self.memos, id, false, rows);
                }
            }
        }
        if let Some(entries) = response["mangas"]
            .as_array()
            .or_else(|| recovered["mangas"].as_array())
        {
            for entry in entries.iter().take(64) {
                if entry["url"].is_string() && entry.to_string().len() <= 16384 {
                    if self.recent.len() == 64 {
                        self.recent.pop_back();
                    }
                    self.recent.push_front((id, entry.clone()));
                }
            }
        }
        if request["method"] == "getChapterList" {
            keep_chapter_memos(&mut self.chapters, id, &mut response);
        }
        if let Some(memo) = response.as_object_mut().and_then(|v| v.remove("memo")) {
            let url = &request["mangaData"]["url"];
            if url.is_string() && memo.as_object().is_some_and(|fields| !fields.is_empty()) {
                keep_memos(
                    &mut self.memos,
                    id,
                    false,
                    Some(&mut vec![json!({"url": url, "memo": memo})]),
                );
            }
        }
        if !retained && vm.prefs.is_empty() && request["method"] != "changeTextPreference" {
            self.heap = vm.heap;
        }
        self.store = vm.store;
        self.files = vm.files;
        Ok(response)
    }
}
fn keep_memos(
    memos: &mut std::collections::VecDeque<(i64, Value)>,
    id: i64,
    episode: bool,
    rows: Option<&mut Vec<Value>>,
) {
    for entry in rows.into_iter().flatten() {
        let Some(memo) = entry.as_object_mut().and_then(|v| v.remove("memo")) else {
            continue;
        };
        let url = &entry["url"];
        if !url.is_string() {
            continue;
        }
        let item =
            json!({"episode":episode,"url":url,"memo":memo,"fetch_type":entry["fetch_type"]});
        memos.retain(|(k, old)| *k != id || old["episode"] != episode || old["url"] != *url);
        let told = |v: &Value| v.as_object().is_some_and(|fields| !fields.is_empty());
        let useful = item["memo"].is_object()
            && (episode || told(&item["memo"]) || !item["fetch_type"].is_null());
        if useful && item.to_string().len() <= 4000 {
            if memos.len() == 256 {
                let oldest = memos
                    .iter()
                    .rposition(|(_, m)| m["episode"] == episode)
                    .unwrap_or(255);
                memos.remove(oldest);
            }
            memos.push_front((id, item));
        }
    }
}
impl Vm<'_> {
    fn source_update(&mut self, r: &V, method: &str, input: V, detail: bool) -> Result<V> {
        let known = self.alloc("Ljava/util/List;")?;
        let update = self.call(
            r,
            method,
            &[input, known, N(detail as i64), N((!detail) as i64), N(0)],
        )?;
        Ok(self
            .get(&update)?
            .fields
            .get(if detail { "manga" } else { "chapters" })
            .context("missing source update")?
            .clone())
    }

    fn filters(&mut self, r: &V) -> Result<V> {
        let class = &self.get(r)?.class;
        if self.dex.find(class, "getFilterList")?.is_none()
            && [HTTP, PARSED, ANIME]
                .iter()
                .any(|base| self.dex.derives(class, base))
        {
            return self.alloc(if self.dex.derives(class, ANIME) {
                "Leu/kanade/tachiyomi/animesource/model/AnimeFilterList;"
            } else {
                "Leu/kanade/tachiyomi/source/model/FilterList;"
            });
        }
        self.call(r, "getFilterList", &[])
    }
    fn request(
        &mut self,
        r: &V,
        meta: &Value,
        req: &Value,
        cached: Option<&Value>,
    ) -> Result<Value> {
        let method = req["method"].as_str().context("method required")?;
        let page = N(i32::try_from(req["page"].as_i64().unwrap_or(1))?.into());
        let mut budget = 1 << 20;
        match method {
            "renderPage" => self.render_page(r, req),
            "getImageUrl" => {
                let data = &req["pageData"];
                let path = data["url"].as_str().context("missing page path")?;
                ensure!(!path.is_empty(), "invalid page path");
                let page = self.image_page(data, N(0))?;
                let resolved = self.source_entry(r, "getImageUrl", &[page, N(0)])?;
                let image = resolved.text()?;
                ensure!(
                    !image.is_empty() && image.len() <= 16384,
                    "invalid image URL"
                );
                Ok(json!(image))
            }
            "requestPace" => self.request_pace(r, req),
            "getImageFallback" => self.image_fallback(r, req),
            "getImageSent" => self.image_sent(r, req),
            "getImageRequest" => {
                let data = &req["pageData"];
                let image = data["imageUrl"].as_str().context("missing image")?;
                ensure!(image.len() <= 65536, "image size");
                let page = self.image_page(data, S(image.into()))?;
                let asked = self.call(r, "imageRequest", &[page])?;
                self.asked_image(&asked)
            }
            "headersManga" | "headersAnime" => {
                let ty = &self.get(r)?.class;
                if ![HTTP, ANIME, PARSED]
                    .iter()
                    .any(|kind| self.dex.derives(ty, kind))
                {
                    return Ok(json!([]));
                }
                if self.dex.find(ty, "headersBuilder")?.is_none() {
                    return Ok(json!([]));
                }
                let builder = self.call(r, "headersBuilder", &[])?;
                let mut headers = self.get(&builder)?.fields.iter().collect::<Vec<_>>();
                headers.sort_by_key(|(name, _)| *name);
                let mut out = vec![];
                for (k, v) in headers {
                    let mut name = k.to_string();
                    if let Some(first) = name.get_mut(..1) {
                        first.make_ascii_uppercase()
                    }
                    out.push(name);
                    out.push(v.text()?.to_owned());
                }
                Ok(json!(out))
            }
            "changeTextPreference" => self.preference_screen(
                r,
                Some((
                    req["key"].as_str().context("preference key")?,
                    req["value"].as_str().context("preference value")?,
                )),
            ),
            "preferencesManga" | "preferencesAnime" => self.preferences(r),
            "supportLatestManga" | "supportLatestAnime" => Ok(meta["supportsLatest"].clone()),
            "filtersManga" | "filtersAnime" => {
                let filters = self.filters(r)?;
                self.filter_json(&filters, 0, &mut budget)
            }
            "getPopularManga" | "getLatestManga" | "getSearchManga" | "getPopularAnime"
            | "getLatestAnime" | "getSearchAnime" => {
                let result = match method {
                    "getPopularManga" | "getPopularAnime" => {
                        self.source_entry(r, method, &[page, N(0)])?
                    }
                    "getLatestManga" | "getLatestAnime" => {
                        self.source_entry(r, "getLatestUpdates", &[page, N(0)])?
                    }
                    _ => {
                        let q = req["search"].as_str().unwrap_or_default();
                        ensure!(q.len() <= 16384, "query too long");
                        let filters = self.filters(r)?;
                        self.apply_filters(&filters, &req["filterList"], 0)?;
                        self.source_entry(r, method, &[page, S(q.into()), filters, N(0)])?
                    }
                };
                let fields = &self.get(&result)?.fields;
                let items = self.models(
                    fields
                        .get(if method.ends_with("Anime") {
                            "animes"
                        } else {
                            "mangas"
                        })
                        .context("missing list")?,
                    &mut budget,
                )?;
                ensure!(
                    self.status < 400
                        || method.contains("Search")
                        || items.as_array().is_some_and(|rows| !rows.is_empty()),
                    "HTTP {}",
                    self.status
                );
                Ok(
                    json!({(if method.ends_with("Anime"){"animes"}else{"mangas"}):items,"hasNextPage":fields.get("hasNextPage").context("missing pagination")?.num()?!=0}),
                )
            }
            "getDetailsManga" | "getChapterList" | "getPageList" | "getDetailsAnime"
            | "getEpisodeList" | "getVideoList" => {
                let (class, data) = match method {
                    "getPageList" => (CHAPTER, &req["chapterData"]),
                    "getDetailsAnime" | "getEpisodeList" => (SANIME, &req["animeData"]),
                    "getVideoList" => (EPISODE, &req["episodeData"]),
                    _ => (MANGA, &req["mangaData"]),
                };
                let input = self.alloc(class)?;
                for key in ["url", "name", "title"] {
                    if let Some(value) = data[key].as_str() {
                        ensure!(value.len() <= 16384, "input too long");
                        self.set(&input, key, S(value.into()))?
                    }
                }
                if let Some(value) = data["scanlator"].as_str() {
                    ensure!(value.len() <= 16384, "input too long");
                    self.set(&input, "scanlator", S(value.into()))?
                }
                if let Some(at) = data["date_upload"].as_i64() {
                    self.set(&input, "date_upload", N(at))?
                }
                ensure!(data["url"].is_string(), "URL required");
                if let Some(original) = cached {
                    let memo = self.json_element(original["memo"].clone())?;
                    self.set(&input, "setMemo", memo)?;
                }
                if method == "getVideoList"
                    && self
                        .dex
                        .find(&self.get(r)?.class, "getHosterList")?
                        .is_some()
                {
                    let hosters = self.call(r, "getHosterList", &[input, N(0)])?;
                    let mut rows = vec![];
                    for hoster in self
                        .get(&hosters)
                        .context("missing hoster list")?
                        .items
                        .clone()
                    {
                        let videos = self
                            .get(&hoster)
                            .context("missing hoster")?
                            .fields
                            .get("getVideoList")
                            .cloned()
                            .unwrap_or(N(0));
                        let list = if videos == N(0) {
                            self.call(r, "getVideoList", &[hoster, N(0)])?
                        } else {
                            videos
                        };
                        for item in &self.get(&list).context("missing hoster videos")?.items {
                            ensure!(rows.len() < 256, "video limit");
                            rows.push(
                                self.model(item, &mut budget)
                                    .context("invalid hoster video")?,
                            )
                        }
                    }
                    return Ok(Value::Array(rows));
                }
                let detail = matches!(method, "getDetailsManga" | "getDetailsAnime");
                let target = match method {
                    "getDetailsManga" => "getMangaDetails",
                    "getDetailsAnime" => "getAnimeDetails",
                    _ => method,
                };
                let class = &self.get(r)?.class;
                let update = match method {
                    "getDetailsManga" | "getChapterList" => "getMangaUpdate",
                    "getDetailsAnime" | "getEpisodeList"
                        if !cached.is_some_and(|v| v["fetch_type"] == "Episodes")
                            && self.dex.find(class, "getAnimeSeasonUpdate")?.is_some() =>
                    {
                        "getAnimeSeasonUpdate"
                    }
                    "getDetailsAnime" | "getEpisodeList" => "getAnimeEpisodeUpdate",
                    _ => "",
                };
                let out = if !update.is_empty()
                    && self.dex.find(class, target)?.is_none()
                    && self.dex.find(class, update)?.is_some()
                {
                    let result = self.source_update(r, update, input, detail)?;
                    if update == "getAnimeSeasonUpdate" && !detail {
                        let episodes = self.alloc("Ljava/util/List;")?;
                        for season in self.copy_items(&result)? {
                            let list =
                                self.source_update(r, "getAnimeEpisodeUpdate", season, false)?;
                            let items = self.copy_items(&list)?;
                            ensure!(
                                self.get(&episodes)?.items.len() + items.len() <= self.room(4096),
                                "episode limit"
                            );
                            self.edit(&episodes)?.items.extend(items);
                        }
                        episodes
                    } else {
                        result
                    }
                } else {
                    self.source_entry(r, target, &[input, N(0)])?
                };
                if detail {
                    self.model(&out, &mut budget)
                } else {
                    let mut items = self.models(&out, &mut budget)?;
                    if method == "getPageList"
                        && self.dex.units.iter().any(|unit| {
                            unit.types
                                .iter()
                                .any(|ty| &**ty == "Landroid/text/StaticLayout;")
                        })
                    {
                        if let Some(pages) = items.as_array_mut() {
                            for page in pages {
                                if page["imageUrl"]
                                    .as_str()
                                    .is_some_and(|url| url.contains('#'))
                                {
                                    page["render"] = Value::Bool(true);
                                }
                            }
                        }
                    }
                    // The extension writes its own image requests: the page's address or headers alone may not reach the picture.
                    let class = &self.get(r)?.class;
                    if method == "getPageList" && self.dex.find(class, "imageRequest")?.is_some() {
                        for page in items.as_array_mut().into_iter().flatten() {
                            page["request"] = Value::Bool(true);
                        }
                    }
                    Ok(items)
                }
            }
            _ => bail!("unsupported method {method}"),
        }
    }
    fn asked_image(&self, asked: &V) -> Result<Value> {
        let asked = self.get(asked)?;
        ensure!(!asked.fields.contains_key("post"), "image request method");
        let url = asked.fields.get("url").context("image URL")?.text()?;
        ensure!(url.len() <= 65536, "image size");
        let mut headers = serde_json::Map::new();
        if let Some(list @ R(_)) = asked.fields.get("headers") {
            for (name, value) in &self.get(list)?.fields {
                headers.insert(name.to_string(), json!(value.text()?));
            }
        }
        Ok(json!({"url":url,"headers":headers}))
    }
    fn image_page(&mut self, data: &Value, image: V) -> Result<V> {
        let path = data["url"].as_str().unwrap_or_default();
        ensure!(path.len() <= 16384, "invalid page path");
        let index = i32::try_from(data["index"].as_u64().context("page index")?)?;
        let page = self.object(
            "Leu/kanade/tachiyomi/source/model/Page;",
            "index",
            N(index.into()),
        )?;
        self.set(&page, "url", S(path.into()))?;
        self.set(&page, "imageUrl", image)?;
        Ok(page)
    }
    fn models(&self, list: &V, budget: &mut usize) -> Result<Value> {
        self.get(list)?
            .items
            .iter()
            .map(|r| self.model(r, budget))
            .collect::<Result<Vec<Value>>>()
            .map(Value::Array)
    }
    fn model(&self, r: &V, budget: &mut usize) -> Result<Value> {
        let obj = self.get(r)?;
        let mut value = match &*obj.class {
            MANGA | SANIME => {
                json!({"url":null,"title":null,"artist":null,"author":null,"description":null,"genre":null,"status":0,"thumbnail_url":null,"initialized":false})
            }
            EPISODE => {
                json!({"url":null,"name":null,"date_upload":0,"episode_number":-1.0,"scanlator":null,"summary":null,"preview_url":null,"fillermark":false})
            }
            VIDEO => {
                json!({"url":null,"videoUrl":null,"videoTitle":null,"quality":null,"headers":null})
            }
            CHAPTER => {
                json!({"url":null,"name":null,"date_upload":0,"chapter_number":-1.0,"scanlator":null})
            }
            "Leu/kanade/tachiyomi/source/model/Page;" => {
                json!({"index":0,"url":"","imageUrl":null,"headers":null})
            }
            _ => bail!("unsupported model"),
        };
        for (key, v) in &obj.fields {
            if &**key == "setMemo"
                && matches!(&*obj.class, MANGA | SANIME | EPISODE | CHAPTER)
                && *v != N(0)
            {
                let memo = self.serial.get(&v.index()?).context("missing memo")?;
                *budget = budget
                    .checked_sub(memo.to_string().len())
                    .context("memo budget")?;
                value["memo"] = memo.clone();
                continue;
            }
            if matches!(&**key, "setMemo" | "setUpdate_strategy") {
                continue;
            }
            if &*obj.class == VIDEO {
                match &**key {
                    "videoUrl" | "videoTitle" => {
                        let alias = if &**key == "videoUrl" {
                            "url"
                        } else {
                            "quality"
                        };
                        let text = obj.fields.get(alias).unwrap_or(v).text()?;
                        *budget = budget.checked_sub(text.len()).context("video budget")?;
                        value[alias] = json!(text);
                    }
                    "subtitleTracks" | "audioTracks" if *v != N(0) => {
                        let tracks = &self.get(v)?.items;
                        ensure!(tracks.len() <= 64, "track limit");
                        let mut out = Vec::with_capacity(tracks.len());
                        for track in tracks {
                            let obj = self.get(track)?;
                            ensure!(&*obj.class == vm::TRACK, "invalid track");
                            let link =
                                obj.fields.get("url").context("missing track URL")?.text()?;
                            let label = obj
                                .fields
                                .get("lang")
                                .context("missing track language")?
                                .text()?;
                            *budget = budget
                                .checked_sub(link.len() + label.len() + 32)
                                .context("track budget")?;
                            out.push(json!({"url":link,"lang":label}));
                        }
                        value[&**key] = Value::Array(out);
                        continue;
                    }
                    "headers" if *v != N(0) => {
                        let mut pairs = vec![];
                        for (name, val) in &self.get(v)?.fields {
                            let val = val.text()?;
                            *budget = budget
                                .checked_sub(name.len() + val.len())
                                .context("header budget")?;
                            pairs.extend([name.as_ref(), val]);
                        }
                        value["headers"] = json!({"namesAndValues$okhttp":pairs});
                        continue;
                    }
                    _ => continue,
                }
            }
            if &*obj.class == SANIME
                && matches!(&**key, "fetch_type" | "season_number" | "background_url")
            {
                value[&**key] = Value::Null;
            }
            ensure!(value.get(&**key).is_some(), "unknown model field");
            value[&**key] = match v {
                S(s) => {
                    *budget = budget.checked_sub(s.len()).context("response too large")?;
                    json!(&**s)
                }
                R(_) if &**key == "fetch_type" => {
                    json!(self.field(v, "name", "fetch type")?.text()?)
                }
                N(n) if &**key == "season_number" => json!(f64::from_bits(*n as u64)),
                N(n) if matches!(&**key, "chapter_number" | "episode_number") => {
                    json!(f32::from_bits(*n as u32))
                }
                N(n) if matches!(&**key, "initialized" | "fillermark") => json!(*n != 0),
                N(0) if value[&**key].is_null() => Value::Null,
                N(n) => json!(n),
                _ => bail!("unsupported model value"),
            }
        }
        Ok(value)
    }
}
