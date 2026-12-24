use crate::{
    dex::HTTP,
    vm::{Vm, V, V::*},
};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};
use std::{sync::atomic::Ordering, time::Duration};

const MILLI: i64 = 1_000_000;
const PROBES: usize = 128;

fn limits(waits: &[i64]) -> Vec<(usize, i64)> {
    let mut rules: Vec<(usize, i64)> = vec![];
    for (sent, wait) in waits.iter().enumerate() {
        let known = rules.iter().map(|(n, ms)| waits[sent - n] + ms).max();
        if *wait > known.unwrap_or(0) {
            rules.push((sent, *wait));
        }
    }
    rules
}

impl Vm<'_> {
    /// Runs on a clock only the interceptors' waits move and stops short of the network; answers the
    /// `[requests, milliseconds]` limits, and whether the interceptors ask the network for another address than the
    /// picture's or change the answer they are given.
    pub(crate) fn request_pace(&mut self, source: &V, req: &Value) -> Result<Value> {
        let image = req["pageData"]["imageUrl"].as_str().context("image")?;
        ensure!(image.len() <= 65536, "image size");
        let class = &self.get(source)?.class;
        if self.dex.find(class, "getClient")?.is_none() {
            return Ok(json!({"limits": [], "moved": false}));
        }
        self.host = None;
        let page = self.image_page(&req["pageData"], S(image.into()))?;
        let client = self.call(source, "getClient", &[])?;
        let start = monotonic();
        self.pace = Some(start);
        let mut waits = vec![];
        let mut moved = false;
        while waits.len() < PROBES {
            let before = self.steps;
            let request =
                self.http_builtin(HTTP, "imageRequest", &[source.clone(), page.clone()])?;
            let call = self.http_builtin(
                "Lokhttp3/OkHttpClient;",
                "newCall",
                &[client.clone(), request],
            )?;
            match self.exchange(&call, false) {
                Err(e) if e.is::<Paced>() => {}
                Err(e) => return Err(e),
                Ok(_) => break,
            }
            if waits.is_empty() {
                // A fragment never leaves the device, so one taken off is not another address.
                let place = |vm: &Self, request: &V| -> Option<url::Url> {
                    let text = vm.get(request).ok()?.fields.get("url")?.text().ok()?;
                    let mut url = url::Url::parse(text).ok()?;
                    url.set_fragment(None);
                    Some(url)
                };
                let reached = self.reached.take().context("reached")?;
                moved = place(self, &reached)
                    != url::Url::parse(image).ok().map(|mut url| {
                        url.set_fragment(None);
                        url
                    });
            }
            waits.push((self.pace.context("pace")? - start) / MILLI);
            if self.steps < (before - self.steps) * 2 {
                break;
            }
        }
        // An answer the interceptors do not hand back as it came is theirs to give, like one from another address.
        if !moved && !waits.is_empty() {
            let request =
                self.http_builtin(HTTP, "imageRequest", &[source.clone(), page.clone()])?;
            let call =
                self.http_builtin("Lokhttp3/OkHttpClient;", "newCall", &[client, request])?;
            self.refused = Some((200, vec![]));
            let answer = self.exchange(&call, false);
            self.refused = None;
            let made = self.reached.take();
            moved = match answer {
                Err(e) if e.is::<Paced>() => true,
                // Interceptors that fail count only when they had opened the answer by then.
                Err(_) => made.is_some_and(|made| !self.made_kept(&made, false).unwrap_or(false)),
                Ok(answer) => !self.made_kept(&answer, true).unwrap_or(false),
            };
        }
        // The first wait is what earlier requests left over, not a limit.
        let left = waits.first().copied().unwrap_or(0);
        waits.iter_mut().for_each(|wait| *wait -= left);
        Ok(json!({"limits": limits(&waits), "moved": moved}))
    }

    /// Whether an answer still holds the made-up body: untouched, or when `read`, the same bytes once read to the end.
    fn made_kept(&mut self, answer: &V, read: bool) -> Result<bool> {
        let body = self.field(answer, "body", "body")?.clone();
        if self.body_held(&body)? == Some(crate::http::MADE) {
            return Ok(true);
        }
        let source = self.body_source(&body)?;
        Ok(read && self.read_all(&source, 0)? == crate::http::MADE)
    }

    /// The request the package's client hands back for a picture, as the app's own cover and page fetches make it:
    /// what the interceptors read on the way is fetched here, the picture is left to the app. When they open the
    /// picture too it is fetched here; `body` then says the bytes their code made of it wait in `Session::take_picture`.
    pub(crate) fn image_sent(&mut self, source: &V, req: &Value) -> Result<Value> {
        let image = req["pageData"]["imageUrl"].as_str().context("image")?;
        ensure!(image.len() <= 65536, "image size");
        let class = &self.get(source)?.class;
        if self.dex.find(class, "getClient")?.is_none() {
            return Ok(Value::Null);
        }
        let page = self.image_page(&req["pageData"], S(image.into()))?;
        let client = self.call(source, "getClient", &[])?;
        let request = self.http_builtin(HTTP, "imageRequest", &[source.clone(), page])?;
        let call = self.http_builtin("Lokhttp3/OkHttpClient;", "newCall", &[client, request])?;
        self.held = true;
        // A package changes a picture a byte at a time, so each byte received earns that loop's steps.
        self.gc.work = 32;
        let answer = self.exchange(&call, false);
        self.held = false;
        let answer = answer?;
        let mut asked = self.asked_image(self.field(&answer, "request", "missing request")?)?;
        if !self.get(&answer)?.fields.contains_key("held") {
            ensure!(
                self.field(&answer, "code", "status")? == &N(200),
                "image HTTP status"
            );
            let body = self.field(&answer, "body", "image body")?.clone();
            let source = self.body_source(&body)?;
            self.expect(&source, self.gc.received.min(crate::BODY_LIMIT))?;
            self.picture = Some(self.read_all(&source, 0)?);
            asked["body"] = json!(true);
        }
        Ok(asked)
    }

    /// Where the interceptors turn when the picture's own server fails: refuses the first address and answers the next one asked.
    pub(crate) fn image_fallback(&mut self, source: &V, req: &Value) -> Result<Value> {
        let image = req["pageData"]["imageUrl"].as_str().context("image")?;
        ensure!(image.len() <= 65536, "image size");
        let class = &self.get(source)?.class;
        if self.dex.find(class, "getClient")?.is_none() {
            return Ok(Value::Null);
        }
        self.host = None;
        self.pace = Some(monotonic());
        let page = self.image_page(&req["pageData"], S(image.into()))?;
        let client = self.call(source, "getClient", &[])?;
        // The package's own request carries what its interceptors read; one that cannot be built leaves the plain one.
        let request = match self.call(source, "imageRequest", &[page.clone()]) {
            Ok(request) => request,
            Err(_) => self.http_builtin(HTTP, "imageRequest", &[source.clone(), page])?,
        };
        let call = self.http_builtin("Lokhttp3/OkHttpClient;", "newCall", &[client, request])?;
        for status in [0, 503] {
            self.refused = Some((status, vec![]));
            let result = self.exchange(&call, false);
            let (_, asked) = self.refused.take().context("refused")?;
            if result.is_err_and(|e| e.is::<Paced>()) {
                return self.asked_image(asked.last().context("image request")?);
            }
        }
        Ok(Value::Null)
    }

    /// The made-up clock starts at the real one and only waits move it, so a time the package kept from a real request still compares.
    pub(crate) fn clock(&self) -> i64 {
        self.pace.unwrap_or_else(monotonic)
    }
    /// The time of day in milliseconds, which the made-up clock carries along while it runs.
    pub(crate) fn wall(&self) -> i64 {
        let real = || std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH);
        match self.pace {
            Some(pace) => (began().1 + pace) / MILLI,
            None => real().map_or(0, |now| now.as_millis() as i64),
        }
    }

    pub(crate) fn pause(&mut self, nanos: i64) -> Result<()> {
        ensure!(nanos >= 0, "negative wait");
        if let Some(now) = &mut self.pace {
            *now = now.checked_add(nanos).context("wait limit")?;
            return Ok(());
        }
        ensure!(nanos <= 30_000 * MILLI, "wait limit");
        let until = std::time::Instant::now() + Duration::from_nanos(nanos as u64);
        loop {
            ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
            let left = until.saturating_duration_since(std::time::Instant::now());
            if left.is_zero() {
                return Ok(());
            }
            std::thread::sleep(left.min(Duration::from_millis(20)));
        }
    }
}

/// When the clock began, and the time of day it was then.
fn began() -> &'static (std::time::Instant, i64) {
    static BEGAN: std::sync::LazyLock<(std::time::Instant, i64)> = std::sync::LazyLock::new(|| {
        let day = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH);
        (
            std::time::Instant::now(),
            day.map_or(0, |day| day.as_nanos() as i64),
        )
    });
    &BEGAN
}
fn monotonic() -> i64 {
    began().0.elapsed().as_nanos() as i64
}

#[derive(Debug)]
pub(crate) struct Paced;
impl std::fmt::Display for Paced {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        f.write_str("paced")
    }
}
impl std::error::Error for Paced {}

#[test]
fn limits_follow_the_waits() {
    assert!(limits(&[0, 0, 0]).is_empty());
    assert_eq!(limits(&[0, 0, 1000, 1000, 2000]), [(2, 1000)]);
    assert_eq!(
        limits(&[0, 1000, 2000, 10_000, 11_000]),
        [(1, 1000), (3, 10_000)]
    );
}
