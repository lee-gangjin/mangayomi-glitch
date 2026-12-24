use crate::vm::{Vm, V, V::*};
use anyhow::{ensure, Context, Result};
use flate2::{read::DeflateDecoder, write::DeflateEncoder, Compression};
use std::{
    collections::VecDeque,
    io::{Read, Write},
    sync::Arc,
    time::{SystemTime, UNIX_EPOCH},
};

const CACHE_LIMIT: usize = 8 << 20;

struct Stored {
    /// Address, request headers and cookies: answers that vary by any of them are separate entries.
    key: String,
    url: V,
    headers: Vec<(Arc<str>, V)>,
    body: Vec<u8>,
    size: usize,
    /// When the server made the answer, by this device's clock.
    born: i64,
    fresh: i64,
    stale: bool,
}
#[derive(Default)]
pub struct Cache(VecDeque<Stored>);

#[derive(Default)]
struct Wanted {
    no_store: bool,
    no_cache: bool,
    max_age: Option<i64>,
    max_stale: i64,
}

fn now() -> i64 {
    let time = SystemTime::now().duration_since(UNIX_EPOCH);
    time.map_or(0, |t| t.as_secs() as i64)
}
fn directive<'a>(text: &'a str, name: &str) -> Option<&'a str> {
    text.split(',').find_map(|part| {
        let (key, value) = part.split_once('=').unwrap_or((part, ""));
        let value = value.trim().trim_matches('"');
        key.trim().eq_ignore_ascii_case(name).then_some(value)
    })
}

impl Vm<'_> {
    fn header_text(&self, holder: &V, name: &str) -> Result<Option<&str>> {
        let Some(headers @ R(_)) = self.get(holder)?.fields.get("headers") else {
            return Ok(None);
        };
        let value = self.get(headers)?.fields.get(name);
        value.map(V::text).transpose()
    }
    fn wanted(&self, request: &V) -> Result<Wanted> {
        let mut wanted = Wanted::default();
        match self.get(request)?.fields.get("cacheControl") {
            // The app's request helpers ask for ten minutes unless told otherwise.
            Some(N(_)) => wanted.max_age = Some(600),
            Some(control) => {
                let fields = &self.get(control)?.fields;
                wanted.no_store = fields.contains_key("noStore");
                wanted.no_cache = fields.contains_key("noCache")
                    || fields.get("name") == Some(&S("FORCE_NETWORK".into()));
                let age = |key| fields.get(key).map(V::num).transpose();
                wanted.max_age = age("maxAgeSeconds")?;
                wanted.max_stale = age("maxStaleSeconds")?.unwrap_or(0);
            }
            None => {}
        }
        let text = self.header_text(request, "cache-control")?.unwrap_or("");
        wanted.no_store |= directive(text, "no-store").is_some();
        wanted.no_cache |= directive(text, "no-cache").is_some();
        if let Some(age) = directive(text, "max-age").and_then(|n| n.parse().ok()) {
            wanted.max_age = Some(age);
        }
        Ok(wanted)
    }
    fn cache_key(&self, request: &V) -> Result<Option<String>> {
        let fields = &self.get(request)?.fields;
        let url = fields.get("url").context("missing URL")?.text()?;
        let (Some(host), false) = (self.host, fields.contains_key("post")) else {
            return Ok(None);
        };
        let mut key = url.to_owned();
        if let Some(headers @ R(_)) = fields.get("headers") {
            for (name, value) in &self.get(headers)?.fields {
                key.extend(["\n", name, ": ", value.text()?]);
            }
        }
        if let Some(cookies) = host.cookies(&url::Url::parse(url)?) {
            key.extend(["\n", &cookies]);
        }
        Ok(Some(key))
    }
    /// Runs where OkHttp has its cache: inside the application interceptors, outside the network ones.
    // shortcut: an entry past its time is fetched whole, without asking the
    // server whether it changed; add ETag support if a site sends one for a
    // large answer that rarely changes.
    pub(crate) fn through_cache(
        &mut self,
        limit: i64,
        request: &V,
        network: impl FnOnce(&mut Self) -> Result<V>,
    ) -> Result<V> {
        let wanted = self.wanted(request)?;
        let (Some(store), Some(key)) = (self.responses, self.cache_key(request)?) else {
            return network(self);
        };
        if wanted.no_store {
            return network(self);
        }
        let mut found = None;
        if !wanted.no_cache {
            let entries = store.borrow();
            let entry = entries.0.iter().find(|entry| entry.key == key);
            if let Some(entry) = entry.filter(|entry| {
                let fresh = entry.fresh.min(wanted.max_age.unwrap_or(i64::MAX));
                let extra = if entry.stale { wanted.max_stale } else { 0 };
                (0..fresh.saturating_add(extra)).contains(&(now() - entry.born))
            }) {
                let mut text = Vec::with_capacity(entry.size);
                DeflateDecoder::new(&entry.body[..]).read_to_end(&mut text)?;
                found = Some((entry.url.clone(), entry.headers.clone(), text));
            }
        }
        if let Some((url, headers, text)) = found {
            self.receive(text.len())?;
            self.status = 200;
            let mut asked = request.clone();
            if self.get(request)?.fields.get("url") != Some(&url) {
                let fields = self.get(request)?.fields.clone();
                asked = self.alloc("Lokhttp3/Request;")?;
                self.edit(&asked)?.fields = fields;
                self.set(&asked, "url", url)?;
            }
            let kept = self.alloc("Lokhttp3/Headers;")?;
            for (name, value) in headers {
                self.set(&kept, &name, value)?;
            }
            return self.response(200, asked, kept, text);
        }
        let response = network(self)?;
        if let Some(entry) = self.storable(key, &response)? {
            let mut entries = store.borrow_mut();
            entries.0.retain(|old| old.key != entry.key);
            entries.0.push_back(entry);
            let limit = CACHE_LIMIT.min(usize::try_from(limit).unwrap_or(0));
            let mut size: usize = entries.0.iter().map(|e| e.body.len()).sum();
            while size > limit {
                size -= entries.0.pop_front().map_or(size, |old| old.body.len());
            }
        }
        Ok(response)
    }
    fn storable(&self, key: String, response: &V) -> Result<Option<Stored>> {
        let fields = &self.get(response)?.fields;
        let control = self.header_text(response, "cache-control")?.unwrap_or("");
        let vary = self.header_text(response, "vary")?.unwrap_or("");
        let has = |name| directive(control, name).is_some();
        let date = |name: &str| -> Result<Option<i64>> {
            let text = self.header_text(response, name)?;
            let time = text.and_then(|text| chrono::DateTime::parse_from_rfc2822(text).ok());
            Ok(time.map(|time| time.timestamp()))
        };
        let received = now();
        let made = date("date")?.unwrap_or(received);
        let expires = date("expires")?.map(|end| end - made);
        let fresh = match directive(control, "max-age") {
            Some(seconds) => seconds.parse().ok(),
            None => expires,
        };
        let (Some(fresh), Some(body @ R(_)), false) = (
            fresh,
            fields.get("body"),
            has("no-store") || has("no-cache") || vary.contains('*'),
        ) else {
            return Ok(None);
        };
        let Some(data) = self.body_held(body)? else {
            return Ok(None);
        };
        if fields.get("code") != Some(&N(200)) {
            return Ok(None);
        }
        let age = self.header_text(response, "age")?;
        let age: i64 = age.and_then(|n| n.parse().ok()).unwrap_or(0);
        let asked = fields.get("request").context("missing request")?;
        let headers = match fields.get("headers") {
            Some(headers @ R(_)) => self.get(headers)?.fields.iter(),
            _ => return Ok(None),
        };
        let mut packed = DeflateEncoder::new(Vec::new(), Compression::fast());
        packed.write_all(data)?;
        Ok(Some(Stored {
            key,
            url: self.field(asked, "url", "URL")?.clone(),
            headers: headers.map(|(k, v)| (k.clone(), v.clone())).collect(),
            body: packed.finish()?,
            size: data.len(),
            born: received - age.max(received - made).max(0),
            fresh,
            stale: !has("must-revalidate"),
        }))
    }
    pub(crate) fn response(
        &mut self,
        code: i64,
        request: V,
        headers: V,
        body: Vec<u8>,
    ) -> Result<V> {
        let value = self.object("Lokhttp3/Response;", "request", request)?;
        self.set(&value, "headers", headers)?;
        self.set(&value, "code", N(code))?;
        let source = self.stream("Lokio/Buffer;", body)?;
        let data = self.object("Lokhttp3/ResponseBody;", "source", source)?;
        if let Some(kind) = self.header_text(&value, "content-type")? {
            let kind = S(kind.into());
            let kind = self.object("Lokhttp3/MediaType;", "value", kind)?;
            self.set(&data, "contentType", kind)?;
        }
        self.set(&value, "body", data)?;
        Ok(value)
    }
    pub(crate) fn cache_seconds(&self, method: &str, value: i64, unit: &V) -> Result<i64> {
        ensure!(value >= 0, "negative cache age");
        if method.contains('-') {
            let millis = if value & 1 == 0 {
                value / 2_000_000
            } else {
                value >> 1
            };
            return Ok(millis / 1000);
        }
        let factor = crate::http::time_unit(self.get(unit)?.fields.get("name"))?;
        Ok((value as i128 * factor as i128 / 1_000_000_000).min(i32::MAX as i128) as i64)
    }
}
