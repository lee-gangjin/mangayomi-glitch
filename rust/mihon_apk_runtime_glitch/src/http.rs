use crate::{
    dex::{Member, ANIME, HTTP, PARSED, PARSED_ANIME},
    vm::{GuestException, Vm, HTTP_EXCEPTION, V, V::*},
};
use anyhow::{bail, ensure, Context, Result};
use std::collections::BTreeMap;
use std::sync::atomic::{AtomicBool, Ordering};
use url::Url;

mod headers;
pub(crate) mod jsoup;
mod requests;
mod responses;
pub(crate) mod streams;
mod urls;

pub type Headers = BTreeMap<String, String>;
pub const FINAL_URL: &str = ":url";
/// The body of a picture's answer made up to see what the interceptors do with one; plain text, so one that
/// reads it as text and writes it back leaves it as it was.
pub(crate) const MADE: &[u8] = b"made answer";
pub struct Response {
    pub status: u16,
    pub headers: Headers,
    pub body: Vec<u8>,
}

pub trait Host {
    fn open_browser(&self) -> Result<Box<dyn crate::Browser>> {
        bail!(GuestException::Raised(
            "Landroid/util/AndroidRuntimeException;",
            "isolated WebView host unavailable"
        ))
    }
    fn browser_request(
        &self,
        _verb: &str,
        _url: &Url,
        _headers: &Headers,
        _body: &[u8],
        _cancel: &AtomicBool,
    ) -> Result<Response> {
        bail!("isolated WebView HTTP host unavailable")
    }
    /// Application identifier exposed to extensions, independent of the APK package.
    fn package_name(&self) -> Option<&str> {
        None
    }

    /// The `User-Agent` the application sends for an extension that sets none.
    fn user_agent(&self) -> Option<&str> {
        None
    }

    /// Receives the base address the source reports before each request.
    fn base_url(&self, _url: &str) {}

    /// The `Cookie` header an extension may read for this URL; the host decides what it holds.
    fn cookies(&self, _url: &Url) -> Option<String> {
        None
    }
    /// Stores one `Set-Cookie` line that guest code set for this URL.
    fn save_cookie(&self, _url: &Url, _line: &str) {}

    /// Whether the application lets this request leave without TLS.
    fn plain_http(&self, _url: &Url) -> bool {
        false
    }

    /// Sends a body by POST or PUT as this content type; an empty type sends none.
    fn send(
        &self,
        _verb: &str,
        _url: &Url,
        _headers: &Headers,
        _kind: &str,
        _body: &[u8],
        _cancel: &AtomicBool,
    ) -> Result<Response> {
        bail!("sending a body is disabled")
    }
    fn get_once(&self, _url: &Url, _headers: &Headers, _cancel: &AtomicBool) -> Result<Response> {
        bail!("redirect control unavailable")
    }
    fn send_once(
        &self,
        _verb: &str,
        _url: &Url,
        _headers: &Headers,
        _kind: &str,
        _body: &[u8],
        _cancel: &AtomicBool,
    ) -> Result<Response> {
        bail!("body redirect control unavailable")
    }
    fn get(&self, url: &Url, headers: &Headers, cancel: &AtomicBool) -> Result<Response>;
    /// A loopback port the application listens on for a server a package starts. It passes each
    /// request it takes there to the `LocalServer` of the session. Without one the server has a
    /// made-up port that only its own package can reach.
    fn listen(&self) -> Option<u16> {
        None
    }
}

/// Requests one call may make: a package asks as often as it does under Mihon, and
/// this only ends a loop that never would. The call itself ends after 120 seconds,
/// which holds 240 requests half a second apart; what a call may receive in all
/// (`RECEIVED_LIMIT`) and the size of one answer (`BODY_LIMIT`) bound its memory.
const REQUESTS: usize = 256;

/// Tags jsoup lays out as blocks.
const BLOCK_TAGS: [&str; 64] = [
    "html",
    "head",
    "body",
    "frameset",
    "script",
    "noscript",
    "style",
    "meta",
    "link",
    "title",
    "frame",
    "noframes",
    "section",
    "nav",
    "aside",
    "hgroup",
    "header",
    "footer",
    "p",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "ul",
    "ol",
    "pre",
    "div",
    "blockquote",
    "hr",
    "address",
    "figure",
    "figcaption",
    "form",
    "fieldset",
    "ins",
    "del",
    "dl",
    "dt",
    "dd",
    "li",
    "table",
    "caption",
    "thead",
    "tfoot",
    "tbody",
    "colgroup",
    "col",
    "tr",
    "th",
    "td",
    "video",
    "audio",
    "canvas",
    "details",
    "menu",
    "plaintext",
    "template",
    "article",
    "main",
    "svg",
    "math",
    "center",
];
pub(crate) fn time_unit(name: Option<&V>) -> Result<i64> {
    Ok(match name.context("time unit")?.text()? {
        "NANOSECONDS" => 1,
        "MICROSECONDS" => 1000,
        "MILLISECONDS" => 1_000_000,
        "SECONDS" => 1_000_000_000,
        "MINUTES" => 60_000_000_000,
        "HOURS" => 3_600_000_000_000,
        "DAYS" => 86_400_000_000_000,
        _ => bail!("invalid time unit"),
    })
}

impl Vm<'_> {
    pub(crate) fn browser_fetch(
        &mut self,
        url: &str,
        method: &str,
        headers: Headers,
        body: Vec<u8>,
        depth: usize,
    ) -> Result<Response> {
        ensure!(
            matches!(method, "GET" | "POST" | "HEAD"),
            "WebView method denied"
        );
        ensure!(
            body.len() <= 65536 && headers.len() <= 128,
            "WebView request limit"
        );
        let request = self.object("Lokhttp3/Request;", "url", S(url.into()))?;
        let h = self.alloc("Lokhttp3/Headers;")?;
        for (key, value) in headers {
            ensure!(
                !key.contains(['\r', '\n']) && !value.contains(['\r', '\n']),
                "WebView header"
            );
            self.spend(key.len() + value.len(), "WebView header limit")?;
            self.set(&h, &key, S(value.into()))?;
        }
        self.set(&request, "headers", h.clone())?;
        if method != "GET" {
            self.spend(body.len(), "WebView body budget")?;
            let post = self.object(
                "Lokhttp3/RequestBody;",
                "bytes",
                B(std::sync::Arc::new(body)),
            )?;
            let kind = self
                .get(&h)?
                .fields
                .iter()
                .find(|(k, _)| k.eq_ignore_ascii_case("content-type"))
                .map(|(_, v)| v.clone());
            if let Some(kind) = kind {
                let media = self.object("Lokhttp3/MediaType;", "value", kind)?;
                self.set(&post, "media", media)?;
            }
            self.set(&request, "post", post)?;
            self.set(&request, "verb", S(method.into()))?;
        } else {
            ensure!(body.is_empty(), "GET body denied");
        }
        let call = self.object("Lokhttp3/Call;", "followRedirects", N(0))?;
        self.set(&call, ":browser", N(1))?;
        let response = self.send(&call, &request, depth)?;
        let status = self.field(&response, "code", "HTTP status")?.num()? as u16;
        let h = self.field(&response, "headers", "HTTP headers")?.clone();
        let headers = self
            .get(&h)?
            .fields
            .iter()
            .map(|(k, v)| Ok((k.to_string(), v.text()?.to_owned())))
            .collect::<Result<_>>()?;
        let body = self.field(&response, "body", "HTTP body")?.clone();
        Ok(Response {
            status,
            headers,
            body: self.body_bytes(&body, depth)?.as_ref().clone(),
        })
    }
    /// The rows or videos a package has already can go without what one more answer would add. A chapter list cannot.
    fn over(&self, limit: &'static str) -> anyhow::Error {
        if self.partial {
            GuestException::Raised("Ljava/io/IOException;", limit).into()
        } else {
            anyhow::anyhow!(limit)
        }
    }
    fn url(&self, r: &V) -> Result<Url> {
        Ok(Url::parse(self.field(r, "url", "URL")?.text()?)?)
    }
    pub fn exchange(&mut self, call: &V, success: bool) -> Result<V> {
        let request = self.field(call, "request", "missing request")?.clone();
        let start = std::time::Instant::now();
        let response = self.proceed(call, 0, &request, 0)?;
        if let Some(value) = self.get(call)?.fields.get("timeout") {
            let ns = value.num()?;
            ensure!(
                ns == 0 || start.elapsed().as_nanos() <= ns as u128,
                "call timeout"
            )
        }
        if success {
            self.settle(&response)?;
            let code = self.field(&response, "code", "bad HTTP status")?.num()?;
            if !(200..300).contains(&code) {
                let error = self.object(HTTP_EXCEPTION, "code", N(code))?;
                *self.edit(&error)?.buffer = format!("HTTP {code}");
                return Err(self.thrown(&error)?.into());
            }
        }
        Ok(response)
    }

    fn cookie_url(&self, url: &V) -> Result<Url> {
        let text = match url {
            S(text) => text.clone(),
            _ => match self.field(url, "url", "cookie URL")? {
                S(text) => text.clone(),
                _ => bail!("cookie URL"),
            },
        };
        Ok(Url::parse(&text)?)
    }
    fn cookie_pair(&self, cookie: &V) -> Result<String> {
        let fields = &self.get(cookie)?.fields;
        let name = fields.get("name").context("cookie name")?.text()?;
        let value = fields.get("value").context("cookie value")?.text()?;
        ensure!(
            !name.is_empty()
                && !name.contains([';', '=', '\r', '\n'])
                && !value.contains([';', '\r', '\n']),
            "invalid cookie"
        );
        Ok(format!("{name}={value}"))
    }

    fn proceed(&mut self, call: &V, index: usize, request: &V, depth: usize) -> Result<V> {
        ensure!(index < 24 && depth < 32, "interceptor depth");
        let fields = &self.get(call)?.fields;
        if fields.get("cacheAt") == Some(&N(index as i64)) {
            let limit = fields.get("cacheSize").context("cache size")?.num()?;
            return self.through_cache(limit, request, |vm| {
                vm.proceed_past_cache(call, index, request, depth)
            });
        }
        self.proceed_past_cache(call, index, request, depth)
    }
    fn proceed_past_cache(
        &mut self,
        call: &V,
        index: usize,
        request: &V,
        depth: usize,
    ) -> Result<V> {
        if let Some(interceptor) = self.get(call)?.items.get(index).cloned() {
            let chain = self.object("Lokhttp3/Interceptor$Chain;", "call", call.clone())?;
            self.set(&chain, "next", N(index as i64 + 1))?;
            self.set(&chain, "request", request.clone())?;
            let class = self.get(&interceptor)?.class.clone();
            let (unit, m) = self
                .dex
                .find(&class, "intercept")?
                .context("missing interceptor")?;
            return self.execute(unit, m, &[interceptor, chain], depth + 1);
        }
        if let Some((status, asked)) = &mut self.refused {
            let status = *status;
            asked.push(request.clone());
            if let [first, .., last] = &asked[..] {
                let (first, last) = (first.clone(), last.clone());
                let first = self.field(&first, "url", "missing URL")?;
                if first != self.field(&last, "url", "missing URL")? {
                    return Err(crate::pace::Paced.into());
                }
            }
            if status == 0 {
                bail!(GuestException::Raised("Ljava/io/IOException;", "refused"));
            }
            let headers = self.alloc("Lokhttp3/Headers;")?;
            if status != 200 {
                return self.response(status, request.clone(), headers, vec![]);
            }
            self.set(&headers, "content-type", S("image/jpeg".into()))?;
            let made = self.response(status, request.clone(), headers, MADE.to_vec())?;
            self.reached = Some(made.clone());
            return Ok(made);
        }
        if self.pace.is_some() {
            self.reached = Some(request.clone());
            return Err(crate::pace::Paced.into());
        }
        if self.held {
            let waiting = self.object("Lokhttp3/Response;", "request", request.clone())?;
            self.set(&waiting, "held", call.clone())?;
            return Ok(waiting);
        }
        self.send(call, request, depth)
    }
    /// Asks for an answer left waiting, now that the package reads it.
    pub(crate) fn settle(&mut self, response: &V) -> Result<()> {
        let Some(call) = self.get(response)?.fields.get("held").cloned() else {
            return Ok(());
        };
        let request = self.field(response, "request", "missing request")?.clone();
        let answer = self.send(&call, &request, 0)?;
        self.edit(response)?.fields = self.get(&answer)?.fields.clone();
        Ok(())
    }
    fn send(&mut self, call: &V, request: &V, depth: usize) -> Result<V> {
        self.calls += 1;
        let url = Url::parse(self.field(request, "url", "missing URL")?.text()?)?;
        // A picture to draw on is fetched by the application, which applies its own rule to the address.
        if self.graphics.is_some() {
            return self.drawing_input(request, &url);
        }
        if self.calls > REQUESTS {
            return Err(self.over("HTTP limit"));
        }
        // A package may ask its own server, and that never leaves the interpreter.
        if url.scheme() == "http" && matches!(url.host_str(), Some("127.0.0.1" | "localhost")) {
            if let Some(port) = url.port().filter(|port| self.listens(*port)) {
                return self.ask_own_server(request, &url, port, depth);
            }
        }
        ensure!(
            (url.scheme() == "https"
                || (url.scheme() == "http" && self.host.is_some_and(|h| h.plain_http(&url))))
                && url.username().is_empty()
                && url.password().is_none(),
            "invalid HTTPS URL"
        );
        let host = self.host.context("HTTP host required")?;
        ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
        let mut headers = Headers::new();
        if let Some(r) = self.get(request)?.fields.get("headers") {
            for (key, v) in &self.get(r)?.fields {
                headers.insert(key.to_string(), v.text()?.to_owned());
            }
        }
        // Mihon's client names its agent on every request that names none.
        if !headers
            .keys()
            .any(|key| key.eq_ignore_ascii_case("user-agent"))
        {
            let agent = host.user_agent().unwrap_or(headers::USER_AGENT);
            headers.insert("User-Agent".into(), agent.into());
        }
        // A jar the extension installed chooses the cookies; otherwise the host does.
        if let Some(jar) = self.get(call)?.fields.get("cookieJar").cloned() {
            let class = self.get(&jar)?.class.clone();
            let host_jar = &*class == "Lokhttp3/CookieJar;"
                && self.get(&jar)?.fields.get("name") != Some(&S("NO_COOKIES".into()));
            let cookies = if &*class == "Lokhttp3/CookieJar;" {
                self.http_builtin(&class, "loadForRequest", &[jar, S(url.as_str().into())])?
            } else {
                let (unit, m) = self
                    .dex
                    .find(&class, "loadForRequest")?
                    .context("missing cookie jar")?;
                let target = self.object("Lokhttp3/HttpUrl;", "url", S(url.as_str().into()))?;
                self.execute(unit, m, &[jar, target], depth + 1)?
            };
            let mut text = String::new();
            for cookie in self.copy_items(&cookies)? {
                if !text.is_empty() {
                    text.push_str("; ");
                }
                text.push_str(&self.cookie_pair(&cookie)?);
            }
            ensure!(text.len() <= 8192, "cookie size");
            if !host_jar || !text.is_empty() {
                headers.retain(|key, _| !key.eq_ignore_ascii_case("cookie"));
                headers.insert("Cookie".into(), text);
            }
        }
        let browser = self.get(call)?.fields.get(":browser") == Some(&N(1));
        let response = if let Some(body) = self.get(request)?.fields.get("post").cloned() {
            let (kind, bytes) = self.posted(&body, depth)?;
            ensure!(bytes.len() <= 65536, "request size");
            let verb = match self.get(request)?.fields.get("verb") {
                Some(S(verb)) => verb.clone(),
                _ => "POST".into(),
            };
            if browser {
                host.browser_request(&verb, &url, &headers, &bytes, self.cancel)?
            } else {
                host.send(&verb, &url, &headers, &kind, &bytes, self.cancel)?
            }
        } else {
            if browser {
                host.browser_request("GET", &url, &headers, &[], self.cancel)?
            } else if self.get(call)?.fields.get("followRedirects") == Some(&N(0)) {
                host.get_once(&url, &headers, self.cancel)?
            } else {
                host.get(&url, &headers, self.cancel)?
            }
        };
        self.answered(request, response)
    }
    fn ask_own_server(&mut self, request: &V, url: &Url, port: u16, depth: usize) -> Result<V> {
        let fields = self.get(request)?.fields.clone();
        let mut head = String::new();
        if let Some(r) = fields.get("headers") {
            for (key, v) in &self.get(r)?.fields {
                if !matches!(&**key, "connection" | "content-length" | "host") {
                    head.push_str(&format!("{key}: {}\r\n", v.text()?));
                }
            }
        }
        let mut verb = "GET".to_owned();
        let mut body = vec![];
        if let Some(post) = fields.get("post") {
            let (kind, bytes) = self.posted(post, depth)?;
            verb = fields.get("verb").map_or(Ok("POST"), V::text)?.to_owned();
            head.push_str(&format!(
                "content-type: {kind}\r\ncontent-length: {}\r\n",
                bytes.len()
            ));
            body = bytes;
        }
        let path = &url[url::Position::BeforePath..url::Position::AfterQuery];
        let mut raw = format!(
            "{verb} {path} HTTP/1.1\r\nhost: 127.0.0.1:{port}\r\n{head}connection: close\r\n\r\n"
        )
        .into_bytes();
        raw.extend(body);
        let reply = self.serve(port, raw)?;
        self.answered(request, crate::server::parse_reply(&reply)?)
    }
    fn answered(&mut self, request: &V, mut response: Response) -> Result<V> {
        ensure!(response.body.len() <= crate::BODY_LIMIT, "HTTP body limit");
        self.status = response.status;
        self.receive(response.body.len())?;
        ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
        // OkHttp reports the request that produced the body, so a followed redirect shows where it ended.
        let mut asked = request.clone();
        if let Some(end) = response.headers.remove(FINAL_URL) {
            let fields = self.get(request)?.fields.clone();
            asked = self.alloc("Lokhttp3/Request;")?;
            self.edit(&asked)?.fields = fields;
            self.set(&asked, "url", S(end.into()))?;
        }
        let h = self.alloc("Lokhttp3/Headers;")?;
        for (k, v) in response.headers {
            self.spend(k.len() + v.len(), "header limit")?;
            self.set(&h, &k.to_ascii_lowercase(), S(v.into()))?;
        }
        self.response(response.status.into(), asked, h, response.body)
    }
    pub fn http(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        match &*m.class {
            c if c.starts_with("Lorg/jsoup/") => self.jsoup(m, args),
            c if c.starts_with("Lokhttp3/HttpUrl") => self.urls(m, args, depth),
            c if c.starts_with("Landroid/net/Uri") => self.urls(m, args, depth),
            "Lokhttp3/Request;" => self.requests(m, args, depth),
            "Lokhttp3/Request$Builder;" => self.requests(m, args, depth),
            c if c.starts_with("Lokhttp3/RequestBody") => self.requests(m, args, depth),
            c if c.starts_with("Lokhttp3/MultipartBody") => self.requests(m, args, depth),
            c if c.starts_with("Lokhttp3/FormBody") => self.requests(m, args, depth),
            "Leu/kanade/tachiyomi/network/RequestsKt;" => self.requests(m, args, depth),
            c if c.starts_with("Lokhttp3/CacheControl") => self.requests(m, args, depth),
            c if c.starts_with("Lokhttp3/Response") => self.responses(m, args, depth),
            c if c.starts_with("Lokio/")
                || c.starts_with("Ljava/io/")
                || c == "Lkotlin/io/ByteStreamsKt;"
                || c == "Lkotlin/io/CloseableKt;"
                || c == "Ljava/util/zip/Inflater;" =>
            {
                match self.streams(m, args, depth)? {
                    None if c.starts_with("Lokio/") => self.responses(m, args, depth),
                    None => self.client(m, args, depth),
                    found => Ok(found),
                }
            }
            c if c.starts_with("Lokhttp3/Headers") => self.headers(m, args, depth),
            c if c.starts_with("Lokhttp3/Cookie") => self.headers(m, args, depth),
            "Landroid/webkit/CookieManager;" => self.headers(m, args, depth),
            _ => self.client(m, args, depth),
        }
    }
    fn client(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        let out = match (&*m.class, &*m.name, args) {
            (
                "Leu/kanade/tachiyomi/network/OkHttpExtensionsKt;",
                "asObservable" | "asObservableSuccess",
                [call],
            ) => {
                let data = self.exchange(call, &*m.name == "asObservableSuccess")?;
                self.rx("just", &[data], depth)?
            }
            (
                "Lokhttp3/OkHttpClient$Builder;",
                "callTimeout" | "readTimeout" | "writeTimeout" | "connectTimeout",
                [r, N(time), _, unit],
            ) => {
                ensure!(*time >= 0, "negative timeout");
                let factor = time_unit(self.get(unit)?.fields.get("name"))?;
                let ns = time.checked_mul(factor).context("timeout overflow")?;
                ensure!(
                    ns == 0 || (1..=i32::MAX as i64).contains(&(ns / 1_000_000)),
                    "invalid timeout"
                );
                let key = if &*m.name == "callTimeout" {
                    "timeout"
                } else {
                    &m.name
                };
                self.set(r, key, N(ns))?;
                r.clone()
            }
            (
                "Lokhttp3/OkHttpClient$Builder;",
                "callTimeout-LRDsOJo"
                | "pingInterval-LRDsOJo"
                | "readTimeout-LRDsOJo"
                | "writeTimeout-LRDsOJo"
                | "connectTimeout-LRDsOJo",
                [r, N(t), _],
            ) => {
                ensure!(*t >= 0 && t % 2 == 0, "invalid call timeout");
                let key = if m.name.starts_with("callTimeout") {
                    "timeout"
                } else {
                    m.name.split('-').next().unwrap()
                };
                self.set(r, key, N(t / 2))?;
                r.clone()
            }
            ("Lokhttp3/Dispatcher;", "<init>", [r]) => {
                self.set(r, "maxRequests", N(64))?;
                self.set(r, "maxRequestsPerHost", N(5))?;
                N(0)
            }
            ("Lokhttp3/Cache;", "<init>", [r, directory, N(size), _]) => {
                ensure!(*size > 0, "invalid cache size");
                self.field(directory, "path", "missing cache path")?;
                self.set(r, "directory", directory.clone())?;
                self.set(r, "maxSize", N(*size))?;
                N(0)
            }
            ("Lokhttp3/OkHttpClient$Builder;", "cache", [r, cache]) => {
                self.set(r, "cache", cache.clone())?;
                r.clone()
            }
            ("Lokhttp3/Dispatcher;", "setMaxRequests" | "setMaxRequestsPerHost", [r, N(value)]) => {
                ensure!(*value > 0, "invalid dispatcher request limit");
                let key = if &*m.name == "setMaxRequests" {
                    "maxRequests"
                } else {
                    "maxRequestsPerHost"
                };
                self.set(r, key, N(*value))?;
                N(0)
            }
            ("Lokhttp3/OkHttpClient$Builder;", "dns", [r, dns]) => {
                ensure!(
                    self.class_tokens.get("Lokhttp3/Dns;:SYSTEM") == Some(dns),
                    "custom DNS is unsupported"
                );
                r.clone()
            }
            // The application verifies certificates: a package's own trust manager never
            // sees a chain, so what it would add or refuse beyond the system's is not applied.
            ("Lokhttp3/OkHttpClient;", "x509TrustManager", [_]) => {
                self.alloc("Ljavax/net/ssl/X509TrustManager;")?
            }
            ("Ljavax/net/ssl/SSLContext;", "getInstance", [S(_)]) => self.alloc(&m.class)?,
            ("Ljavax/net/ssl/SSLContext;", "init", [_, _, _, _]) => N(0),
            ("Ljavax/net/ssl/SSLContext;", "getSocketFactory", [_]) => {
                self.alloc("Ljavax/net/ssl/SSLSocketFactory;")?
            }
            (
                "Lokhttp3/OkHttpClient$Builder;",
                "sslSocketFactory" | "hostnameVerifier",
                [r, ..],
            ) => r.clone(),
            ("Lokhttp3/OkHttpClient$Builder;", "dispatcher", [r, d]) => {
                self.set(r, "dispatcher", d.clone())?;
                r.clone()
            }
            (class, "getClient", [_])
                if [HTTP, PARSED, ANIME]
                    .iter()
                    .any(|k| self.dex.derives(class, k)) =>
            {
                self.alloc("Lokhttp3/OkHttpClient;")?
            }
            (
                HTTP | ANIME | PARSED | PARSED_ANIME,
                "getSearchAnime" | "getSearchManga" | "getPopularAnime" | "getPopularManga"
                | "getLatestUpdates" | "getAnimeDetails" | "getMangaDetails" | "getEpisodeList"
                | "getChapterList" | "getVideoList" | "getPageList",
                [source, rest @ ..],
            ) => self.source_default(source, &m.name, rest)?,
            (HTTP | ANIME | PARSED | PARSED_ANIME, "getHeaders", [r]) => {
                let ty = self.get(r)?.class.clone();
                if let Some((owner, method)) = self.dex.find(&ty, "headersBuilder")? {
                    let builder =
                        self.execute(owner, method, std::slice::from_ref(r), depth + 1)?;
                    let headers = self.alloc("Lokhttp3/Headers;")?;
                    self.edit(&headers)?.fields = self.get(&builder)?.fields.clone();
                    headers
                } else {
                    self.alloc("Lokhttp3/Headers;")?
                }
            }
            (
                HTTP | PARSED,
                "mangaDetailsRequest" | "chapterListRequest" | "pageListRequest",
                [r, model],
            )
            | (
                ANIME | PARSED_ANIME,
                "animeDetailsRequest" | "episodeListRequest" | "videoListRequest",
                [r, model],
            ) => self.plain_request(r, model, false)?,
            (HTTP | PARSED, "imageRequest", [r, page]) => {
                let url = self.field(page, "imageUrl", "missing image")?.clone();
                let headers = self.http_builtin(HTTP, "getHeaders", std::slice::from_ref(r))?;
                let request = self.object("Lokhttp3/Request;", "url", url)?;
                self.set(&request, "headers", headers)?;
                request
            }
            (
                "Leu/kanade/tachiyomi/util/JsoupExtensionsKt;",
                "asJsoup$default",
                [res, base, N(mask), _],
            ) => {
                self.settle(res)?;
                let body = self.field(res, "body", "no body")?.clone();
                let body = S(self.body_text(&body, depth)?);
                let fields = &self.get(res)?.fields;
                let base = if mask & 1 != 0 || base == &N(0) {
                    self.field(
                        fields.get("request").context("no request")?,
                        "url",
                        "no URL",
                    )?
                    .clone()
                } else {
                    base.clone()
                };
                let doc = self.object("Lorg/jsoup/nodes/Document;", "source", body)?;
                self.set(&doc, "base", base)?;
                doc
            }
            ("Ljava/lang/Throwable;", "getStackTrace", [_]) => {
                self.alloc("[Ljava/lang/StackTraceElement;")?
            }
            ("Lkotlin/coroutines/intrinsics/IntrinsicsKt;", "intercepted", [r]) => r.clone(),
            ("Lkotlinx/coroutines/CancellableContinuationImpl;", "<init>", [state, parent, _]) => {
                self.set(state, "parent", parent.clone())?;
                N(0)
            }
            ("Lkotlinx/coroutines/CancellableContinuationImpl;", "initCancellability", [_]) => N(0),
            (
                "Lkotlinx/coroutines/CancellableContinuationImpl;",
                "invokeOnCancellation",
                [state, handler],
            ) => {
                self.set(state, "handler", handler.clone())?;
                N(0)
            }
            (
                "Lkotlinx/coroutines/CancellableContinuationImpl;",
                "resume",
                [state, response, ..],
            ) => {
                ensure!(
                    !self.get(state)?.fields.contains_key("result"),
                    "already resumed"
                );
                self.set(state, "result", response.clone())?;
                N(0)
            }
            ("Lkotlinx/coroutines/CancellableContinuationImpl;", "getResult", [state]) => {
                let (call, frame, _) = self.pending.clone().context("no pending call")?;
                ensure!(frame == N(0), "request already waiting");
                self.set(&call, "state", state.clone())?;
                let parent = self.field(state, "parent", "continuation").cloned()?;
                self.pending = Some((call, parent, false));
                N(i64::MIN)
            }
            ("Lkotlin/coroutines/jvm/internal/DebugProbesKt;", "probeCoroutineSuspended", [_]) => {
                N(0)
            }
            ("Lokhttp3/Call;", "enqueue", [call, callback]) => {
                let awaited = self.get(callback)?.fields.values().any(|v| {
                    self.get(v).is_ok_and(|v| {
                        &*v.class == "Lkotlinx/coroutines/CancellableContinuationImpl;"
                    })
                });
                // shortcut: a request nobody waits for (a view counter) is not
                // sent; send it after the call when an extension relies on it.
                if !awaited {
                    return Ok(Some(N(0)));
                }
                ensure!(self.pending.is_none(), "already suspended");
                self.set(call, "callback", callback.clone())?;
                self.pending = Some((call.clone(), N(0), false));
                N(0)
            }
            // Application interceptors run before the host opens a connection.
            ("Lokhttp3/Interceptor$Chain;", "connection", [_]) => N(0),
            ("Lokhttp3/OkHttpClient;", "cookieJar", [r]) => {
                match self.get(r)?.fields.get("cookieJar") {
                    Some(jar) => jar.clone(),
                    None => self.alloc("Lokhttp3/CookieJar;")?,
                }
            }
            ("Lokhttp3/Interceptor$Chain;", "request", [r]) => {
                self.field(r, "request", "chain request").cloned()?
            }
            ("Lokhttp3/Interceptor$Chain;", "proceed", [r, req]) => {
                let chain = self.get(r)?;
                let call = chain.fields.get("call").cloned().context("chain")?;
                let next = chain.fields.get("next").context("chain index")?.num()?;
                self.proceed(&call, usize::try_from(next)?, req, depth + 1)?
            }
            (
                "Lokhttp3/Request$Builder;" | "Lokhttp3/Response$Builder;",
                "header" | "addHeader",
                [r, S(key), S(val)],
            ) => {
                let h = self.alloc("Lokhttp3/Headers;")?;
                if let Some(previous) = self.get(r)?.fields.get("headers") {
                    self.edit(&h)?.fields = self.get(previous)?.fields.clone();
                }
                if &*m.name == "addHeader" {
                    ensure!(
                        !self
                            .get(&h)?
                            .fields
                            .contains_key(key.to_ascii_lowercase().as_str()),
                        "duplicate request header"
                    )
                }
                self.set_header(&h, key, val)?;
                self.set(r, "headers", h)?;
                r.clone()
            }
            ("Lokhttp3/OkHttpClient;", "newCall", [r, request]) => {
                let call = self.alloc("Lokhttp3/Call;")?;
                if let Some(timeout) = self.get(r)?.fields.get("timeout").cloned() {
                    self.set(&call, "timeout", timeout)?
                }
                for name in ["followRedirects", "cookieJar"] {
                    if let Some(value) = self.get(r)?.fields.get(name).cloned() {
                        self.set(&call, name, value)?;
                    }
                }
                for name in ["interceptors", "networkInterceptors"] {
                    let cache = self.get(r)?.fields.get("cache").cloned();
                    // A client with its own cookie jar is not cached: the jar decides per request what the answer depends on.
                    if let (Some(cache @ R(_)), "networkInterceptors", false) =
                        (cache, name, self.get(r)?.fields.contains_key("cookieJar"))
                    {
                        let size = self.get(&cache)?.fields.get("maxSize").cloned();
                        self.set(&call, "cacheSize", size.context("cache size")?)?;
                        let at = self.get(&call)?.items.len();
                        self.set(&call, "cacheAt", N(at as i64))?;
                    }
                    if let Some(list) = self.get(r)?.fields.get(name) {
                        for item in self.get(list)?.items.clone() {
                            let class = &self.get(&item)?.class;
                            if class.starts_with("Leu/kanade/tachiyomi/network/interceptor/")
                                || &**class == "Lokhttp3/CompressionInterceptor;"
                            {
                                continue;
                            }
                            self.edit(&call)?.items.push(item);
                        }
                    }
                }
                self.set(&call, "request", request.clone())?;
                call
            }
            (
                "Leu/kanade/tachiyomi/network/OkHttpExtensionsKt;",
                "await" | "awaitSuccess",
                [call, continuation],
            ) => {
                ensure!(self.pending.is_none(), "already suspended");
                self.pending = Some((
                    call.clone(),
                    continuation.clone(),
                    &*m.name == "awaitSuccess",
                ));
                N(i64::MIN)
            }
            ("Lokhttp3/Call;", "execute", [call]) => self.exchange(call, false)?,
            ("Lkotlin/io/CloseableKt;", "closeFinally", [_, N(0)]) => N(0),
            _ => return Ok(None),
        };
        Ok(Some(out))
    }
}

impl Vm<'_> {
    /// The request HttpSource makes when a source does not build its own: the base URL, the model's path and the source headers.
    fn plain_request(&mut self, source: &V, model: &V, join: bool) -> Result<V> {
        let base = self.call(source, "getBaseUrl", &[])?;
        let path = self.field(model, "url", "missing path")?.text()?;
        let url = if join {
            Url::parse(base.text()?)?.join(path)?.to_string()
        } else {
            format!("{}{path}", base.text()?)
        };
        let headers = self.http_builtin(HTTP, "getHeaders", std::slice::from_ref(source))?;
        let request = self.object("Lokhttp3/Request;", "url", S(url.into()))?;
        self.set(&request, "headers", headers)?;
        Ok(request)
    }
    pub(crate) fn http_builtin(&mut self, class: &str, name: &str, args: &[V]) -> Result<V> {
        let member = Member::host(class, name);
        self.http(&member, args, 0)?.context("missing HTTP API")
    }

    pub fn source_entry(&mut self, source: &V, name: &str, args: &[V]) -> Result<V> {
        let class = self.get(source)?.class.clone();
        if self.dex.find(&class, name)?.is_some() {
            return self.call(source, name, args);
        }
        let fetch = format!(
            "fetch{}",
            name.strip_prefix("get").context("bad source entry")?
        );
        if self.dex.find(&class, &fetch)?.is_some() {
            let (_, params) = args.split_last().context("missing continuation")?;
            let obs = self.call(source, &fetch, params)?;
            return self.rx_single(&obs);
        }
        self.source_default(source, name, args)
    }

    pub(crate) fn source_default(&mut self, source: &V, name: &str, args: &[V]) -> Result<V> {
        let class = self.get(source)?.class.clone();
        let anime = self.dex.derives(&class, ANIME);
        let parsed = self.dex.derives(&class, PARSED) || self.dex.derives(&class, PARSED_ANIME);
        ensure!(
            anime || parsed || self.dex.derives(&class, HTTP),
            "missing {name}"
        );
        let stem = match name {
            "getPopularAnime" => "popularAnime",
            "getSearchAnime" => "searchAnime",
            "getAnimeDetails" => "animeDetails",
            "getEpisodeList" => "episodeList",
            "getVideoList" => "videoList",
            "getPopularManga" => "popularManga",
            "getSearchManga" => "searchManga",
            "getLatestUpdates" => "latestUpdates",
            "getMangaDetails" => "mangaDetails",
            "getChapterList" => "chapterList",
            "getImageUrl" => "imageUrl",
            "getPageList" => "pageList",
            _ => bail!("missing {name}"),
        };
        let document_parser = matches!(stem, "mangaDetails" | "animeDetails" | "pageList");
        let children = document_parser
            || matches!(
                stem,
                "imageUrl" | "chapterList" | "episodeList" | "videoList"
            );
        let builder = format!("{stem}Request");
        let request = if !children || self.dex.find(&class, &builder)?.is_some() {
            let (_, params) = args.split_last().context("missing continuation")?;
            self.call(source, &builder, params)?
        } else {
            self.plain_request(
                source,
                args.first().context("missing model")?,
                stem == "imageUrl",
            )?
        };
        let client = if self.dex.find(&class, "getClient")?.is_some() {
            self.call(source, "getClient", &[])?
        } else {
            self.alloc("Lokhttp3/OkHttpClient;")?
        };
        let call = self.http_builtin(
            "Lokhttp3/OkHttpClient;",
            "newCall",
            &[client, request.clone()],
        )?;
        let response = self.exchange(&call, true)?;
        let parser = format!("{stem}Parse");
        if !parsed || (!document_parser && self.dex.find(&class, &parser)?.is_some()) {
            return self.call(source, &parser, &[response]);
        }
        let data = self.http_builtin("Lokhttp3/Response;", "body", &[response])?;
        let text = self.http_builtin("Lokhttp3/ResponseBody;", "string", &[data])?;
        let url = self.field(&request, "url", "missing URL")?.clone();
        let document = self.http_builtin("Lorg/jsoup/Jsoup;", "parse", &[text, url])?;
        if document_parser {
            return self.call(source, &parser, &[document]);
        }
        let selector = self.call(source, &format!("{stem}Selector"), &[])?;
        let selected = self.http_builtin(
            "Lorg/jsoup/nodes/Document;",
            "select",
            &[document.clone(), selector],
        )?;
        let converter = format!("{}FromElement", stem.strip_suffix("List").unwrap_or(stem));
        let rows = self.alloc("Ljava/util/List;")?;
        for element in self.get(&selected)?.items.clone() {
            let row = self.call(source, &converter, &[element])?;
            self.edit(&rows)?.items.push(row);
        }
        if children {
            return Ok(rows);
        }
        let next = self.call(source, &format!("{stem}NextPageSelector"), &[])?;
        let more = next != N(0)
            && self.http_builtin(
                "Lorg/jsoup/nodes/Document;",
                "selectFirst",
                &[document, next],
            )? != N(0);
        let page = self.alloc(if anime {
            "Leu/kanade/tachiyomi/animesource/model/AnimesPage;"
        } else {
            "Leu/kanade/tachiyomi/source/model/MangasPage;"
        })?;
        self.set(&page, if anime { "animes" } else { "mangas" }, rows)?;
        self.set(&page, "hasNextPage", N(more as i64))?;
        Ok(page)
    }
}
