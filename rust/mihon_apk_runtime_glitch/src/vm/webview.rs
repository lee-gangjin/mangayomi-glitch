use super::*;
use crate::{
    browser::BrowserSession, BrowserCommand as C, BrowserEvent as E, BrowserSettings, Headers,
    Response,
};
use std::{
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

impl Vm<'_> {
    fn browser_interfaces(&self, target: &V) -> Result<Vec<String>> {
        let class = &self.get(target)?.class;
        let mut names = Vec::new();
        for unit in &self.dex.units {
            for index in &unit.javascript {
                let method = &unit.methods[*index];
                if !self.dex.derives(class, &method.class) { continue; }
                let Some((_, resolved)) = self.dex.lookup(class, &method.name, Some((unit, *index)))? else { continue; };
                if !std::ptr::eq(resolved, method) { continue; }
                let prototype = unit.prototype(*index)?;
                ensure!(prototype.first() == Some(&"V") && prototype[1..].iter().all(|ty| *ty == "Ljava/lang/String;") && prototype.len() <= 9,
                    "WebView JavaScript interface signature unsupported");
                ensure!(!names.contains(&method.name.to_string()), "WebView JavaScript interface overload unsupported");
                names.push(method.name.to_string());
            }
        }
        ensure!(names.len() <= 32, "WebView JavaScript interface method limit");
        Ok(names)
    }

    fn browser_callback(&mut self, target: &V, name: &str, args: &[V], depth: usize) -> Result<V> {
        if *target == N(0) {
            return Ok(N(0));
        }
        let class = self.get(target)?.class.clone();
        let Some((unit, method)) = self.dex.find(&class, name)? else {
            return Ok(N(0));
        };
        let mut input = vec![target.clone()];
        input.extend_from_slice(args);
        self.execute(unit, method, &input, depth + 1)
    }

    fn browser_settings(&self, view: &V) -> Result<BrowserSettings> {
        let settings = self.field(view, ":settings", "WebView settings")?;
        let settings = BrowserSettings {
            wide_viewport: self.nullable(settings, "setUseWideViewPort")? == N(1),
            overview: self.nullable(settings, "setLoadWithOverviewMode")? == N(1),
            media_requires_gesture: self
                .get(settings)?
                .fields
                .get("setMediaPlaybackRequiresUserGesture")
                != Some(&N(0)),
            javascript: self.nullable(settings, "setJavaScriptEnabled")? == N(1),
            storage: self.nullable(settings, "setDomStorageEnabled")? == N(1),
            user_agent: self
                .get(settings)?
                .fields
                .get("setUserAgentString")
                .filter(|v| **v != N(0))
                .map(V::text)
                .transpose()?
                .map(str::to_owned),
            width: self
                .get(view)?
                .fields
                .get(":width")
                .map(V::num)
                .transpose()?
                .unwrap_or(800) as u32,
            height: self
                .get(view)?
                .fields
                .get(":height")
                .map(V::num)
                .transpose()?
                .unwrap_or(600) as u32,
        };
        ensure!(
            settings
                .user_agent
                .as_ref()
                .is_none_or(|agent| agent.len() <= 8192 && !agent.contains(['\r', '\n'])),
            "WebView user agent limit"
        );
        Ok(settings)
    }

    fn browser_close(&mut self, view: &V) -> Result<()> {
        if let Some(browser) = self.edit(view)?.browser.take() {
            if let Some(mut driver) = browser.lock().unwrap().driver.take() {
                driver.close();
            }
        }
        self.set(view, ":closed", N(1))
    }

    /// Runs one command; a view whose engine failed is closed.
    fn drive_browser(&mut self, view: &V, command: C, depth: usize) -> Result<()> {
        if let Err(error) = self.run_browser(view, command, depth) {
            self.browser_close(view)?;
            return Err(error);
        }
        Ok(())
    }

    fn run_browser(&mut self, view: &V, mut command: C, depth: usize) -> Result<()> {
        ensure!(depth < 64, "WebView callback depth");
        let browser = self
            .get(view)?
            .browser
            .clone()
            .context("WebView destroyed")?;
        for _ in 0..256 {
            self.tick(1, "WebView event limit")?;
            ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
            let deadline = browser.lock().unwrap().deadline;
            ensure!(Instant::now() < deadline, "WebView deadline");
            let event = browser
                .lock().unwrap()
                .driver
                .as_mut()
                .context("WebView destroyed")?
                .exchange(command, self.cancel, deadline)?;
            ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
            ensure!(Instant::now() < deadline, "WebView deadline");
            command = C::Poll;
            let client = self.nullable(view, ":client")?;
            let started = matches!(&event, E::PageStarted(_));
            match event {
                E::Idle => return Ok(()),
                E::JavascriptCall { name, method, arguments } => {
                    ensure!(name.len() <= 128 && method.len() <= 128 && arguments.len() <= 8,
                        "WebView JavaScript interface call limit");
                    let target = self.field(view, &format!(":interface:{name}"), "unknown WebView JavaScript interface")?.clone();
                    ensure!(self.browser_interfaces(&target)?.contains(&method), "unexposed WebView JavaScript method");
                    let class = self.get(&target)?.class.clone();
                    let (unit, member) = self.dex.find(&class, &method)?.context("WebView JavaScript method")?;
                    ensure!(member.shorty.as_ref().is_some_and(|s| s.len() == arguments.len() + 1), "WebView JavaScript argument count");
                    let mut args = vec![target];
                    for value in arguments {
                        ensure!(value.len() <= 8192, "WebView JavaScript argument size");
                        self.spend(value.len(), "WebView JavaScript argument budget")?;
                        args.push(S(value.into()));
                    }
                    self.execute(unit, member, &args, depth + 1)?;
                }
                E::Error(message) => {
                    ensure!(message.len() <= 8192, "WebView error limit");
                    self.spend(message.len(), "WebView error limit")?;
                    bail!("WebView navigation failed: {message}");
                }
                E::NavigationError {
                    url,
                    method,
                    code,
                    description,
                    main_frame,
                } => {
                    ensure!(
                        url.len() <= 8192 && method.len() <= 32 && description.len() <= 8192,
                        "WebView error limit"
                    );
                    self.spend(url.len() + description.len(), "WebView error budget")?;
                    let request =
                        self.object("Landroid/webkit/WebResourceRequest;", "url", S(url.into()))?;
                    self.set(&request, "method", S(method.into()))?;
                    self.set(&request, "main", N(main_frame as i64))?;
                    let headers = self.alloc("Ljava/util/LinkedHashMap;")?;
                    self.set(&request, "headers", headers)?;
                    let error =
                        self.object("Landroid/webkit/WebResourceError;", "code", N(code as i64))?;
                    self.set(&error, "description", S(description.into()))?;
                    self.browser_callback(
                        &client,
                        "onReceivedError",
                        &[view.clone(), request, error],
                        depth,
                    )?;
                }
                E::PageStarted(url) | E::PageFinished(url) => {
                    ensure!(url.len() <= 8192, "WebView URL limit");
                    self.spend(url.len(), "WebView URL limit")?;
                    let name = if started {
                        "onPageStarted"
                    } else {
                        "onPageFinished"
                    };
                    self.set(view, "url", S(url.clone().into()))?;
                    let mut args = vec![view.clone(), S(url.into())];
                    if name == "onPageStarted" {
                        args.push(N(0));
                    }
                    self.browser_callback(&client, name, &args, depth)?;
                }
                E::Evaluation { id, json } => {
                    ensure!(json.len() <= 1 << 20, "WebView result limit");
                    self.spend(json.len(), "WebView result budget")?;
                    let _: serde_json::Value =
                        serde_json::from_str(&json).context("WebView result JSON")?;
                    let callback = self
                        .edit(view)?
                        .fields
                        .remove(&format!(":evaluation:{id}"))
                        .context("unexpected WebView evaluation")?;
                    self.browser_callback(&callback, "onReceiveValue", &[S(json.into())], depth)?;
                }
                E::Request {
                    id,
                    url,
                    method,
                    headers,
                    body,
                    main_frame,
                } => {
                    ensure!(
                        url.len() <= 8192 && body.len() <= 65536 && headers.len() <= 128,
                        "WebView request limit"
                    );
                    let parsed = url::Url::parse(&url)?;
                    ensure!(
                        matches!(parsed.scheme(), "https" | "http")
                            && parsed.username().is_empty()
                            && parsed.password().is_none(),
                        "WebView URL denied"
                    );
                    let request = self.object(
                        "Landroid/webkit/WebResourceRequest;",
                        "url",
                        S(url.clone().into()),
                    )?;
                    self.set(&request, "method", S(method.clone().into()))?;
                    self.set(&request, "main", N(main_frame as i64))?;
                    let h = self.alloc("Ljava/util/LinkedHashMap;")?;
                    for (key, value) in &headers {
                        self.spend(key.len() + value.len(), "WebView header budget")?;
                        self.edit(&h)?
                            .items
                            .extend([S(key.as_str().into()), S(value.as_str().into())]);
                    }
                    self.set(&request, "headers", h)?;
                    let intercepted = self.browser_callback(
                        &client,
                        "shouldInterceptRequest",
                        &[view.clone(), request],
                        depth,
                    )?;
                    if self.get(view)?.browser.is_none() {
                        return Ok(());
                    }
                    let response = if intercepted == N(0) {
                        self.browser_fetch(&url, &method, headers, body, depth)?
                    } else {
                        let stream = self.nullable(&intercepted, "data")?;
                        let body = if stream == N(0) {
                            vec![]
                        } else {
                            self.read_all(&stream, depth)?
                        };
                        ensure!(body.len() <= crate::BODY_LIMIT, "WebView response limit");
                        self.receive(body.len())?;
                        let mut headers = Headers::new();
                        if let S(mime) = self.nullable(&intercepted, "mime")? {
                            let mut kind = mime.to_string();
                            if let S(encoding) = self.nullable(&intercepted, "encoding")? {
                                ensure!(!encoding.contains(['\r', '\n']), "WebView encoding");
                                kind.push_str("; charset=");
                                kind.push_str(&encoding);
                            }
                            ensure!(!kind.contains(['\r', '\n']), "WebView mime");
                            headers.insert("content-type".into(), kind);
                        }
                        Response {
                            status: self
                                .field(&intercepted, "status", "WebView status")?
                                .num()? as u16,
                            headers,
                            body,
                        }
                    };
                    command = C::Respond { id, response };
                }
            }
            if self.get(view)?.browser.is_none() {
                return Ok(());
            }
        }
        bail!("WebView event limit")
    }

    pub(super) fn poll_webviews(&mut self) -> Result<()> {
        let views: Vec<_> = self
            .heap
            .iter()
            .enumerate()
            .filter(|(_, o)| o.browser.is_some())
            .map(|(i, _)| R(i))
            .collect();
        for view in views {
            self.drive_browser(&view, C::Poll, 0)?;
        }
        Ok(())
    }

    pub(super) fn webview(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        let out = match (&*m.class, &*m.name, args) {
            ("Landroid/webkit/WebView;", "<init>", [view, context, ..]) => {
                ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
                ensure!(
                    self.heap.iter().filter(|o| o.browser.is_some()).count() < 4,
                    "WebView count limit"
                );
                let host = self.host.ok_or(GuestException::Raised(
                    "Landroid/util/AndroidRuntimeException;",
                    "isolated WebView host unavailable",
                ))?;
                let driver = host.open_browser()?;
                let browser = Arc::new(Mutex::new(BrowserSession {
                    driver: Some(driver),
                    deadline: Instant::now() + Duration::from_secs(30),
                }));
                let settings = self.alloc("Landroid/webkit/WebSettings;")?;
                self.set(view, ":settings", settings)?;
                self.set(view, ":context", context.clone())?;
                self.edit(view)?.browser = Some(browser);
                N(0)
            }
            ("Landroid/view/View;", "getContext", [view]) => {
                self.field(view, ":context", "WebView context")?.clone()
            }
            ("Landroid/content/Context;", "getResources", [_]) => {
                self.alloc("Landroid/content/res/Resources;")?
            }
            ("Landroid/content/res/Resources;", "getDisplayMetrics", [_]) => {
                let metrics = self.object(
                    "Landroid/util/DisplayMetrics;",
                    "Landroid/util/DisplayMetrics;:widthPixels",
                    N(800),
                )?;
                self.set(
                    &metrics,
                    "Landroid/util/DisplayMetrics;:heightPixels",
                    N(600),
                )?;
                metrics
            }
            ("Landroid/view/View$MeasureSpec;", "makeMeasureSpec", [N(size), N(mode)]) => {
                N((size & 0x3fff_ffff) | (mode & 0xc000_0000))
            }
            ("Landroid/view/View;", "measure", [view, N(width), N(height)]) => {
                ensure!(
                    self.get(view)?.browser.is_some(),
                    "isolated WebView required"
                );
                self.set(view, ":measuredWidth", N(width & 0x3fff_ffff))?;
                self.set(view, ":measuredHeight", N(height & 0x3fff_ffff))?;
                N(0)
            }
            ("Landroid/view/View;", "layout", [view, N(left), N(top), N(right), N(bottom)]) => {
                ensure!(
                    self.get(view)?.browser.is_some(),
                    "isolated WebView required"
                );
                let width = right.checked_sub(*left).context("WebView width")?;
                let height = bottom.checked_sub(*top).context("WebView height")?;
                ensure!(
                    (1..=4096).contains(&width) && (1..=4096).contains(&height),
                    "WebView viewport limit"
                );
                self.set(view, ":width", N(width))?;
                self.set(view, ":height", N(height))?;
                N(0)
            }
            ("Landroid/webkit/WebView;", "getSettings", [view]) => {
                self.field(view, ":settings", "WebView settings")?.clone()
            }
            ("Landroid/webkit/WebView;", "setWebViewClient", [view, client]) => {
                self.set(view, ":client", client.clone())?;
                N(0)
            }
            ("Landroid/webkit/WebView;", "destroy", [view]) => {
                self.browser_close(view)?;
                N(0)
            }
            ("Landroid/webkit/WebView;", "stopLoading", [view]) => {
                self.drive_browser(view, C::Stop, depth)?;
                N(0)
            }
            ("Landroid/webkit/WebView;", "getUrl", [view]) => self.nullable(view, "url")?,
            ("Landroid/webkit/WebView;", "addJavascriptInterface", [view, target, S(name)]) => {
                ensure!(!name.is_empty() && name.len() <= 128, "WebView JavaScript interface name");
                let methods = self.browser_interfaces(target)?;
                let count = self.get(view)?.fields.iter().filter(|(key, _)| key.starts_with(":interface:")).count();
                ensure!(count < 16, "WebView JavaScript interface limit");
                self.set(view, &format!(":interface:{name}"), target.clone())?;
                self.drive_browser(view, C::Expose { name: name.to_string(), methods }, depth)?;
                N(0)
            }
            ("Landroid/webkit/WebView;", "removeJavascriptInterface", [view, S(name)]) => {
                self.edit(view)?.fields.remove(&format!(":interface:{name}"));
                self.drive_browser(view, C::RemoveInterface(name.to_string()), depth)?;
                N(0)
            }
            ("Landroid/webkit/WebView;", "loadUrl", [view, S(url), rest @ ..]) => {
                ensure!(url.len() <= 8192, "WebView URL limit");
                let settings = self.browser_settings(view)?;
                if !url.starts_with("javascript:") {
                    let parsed = url::Url::parse(url)?;
                    ensure!(
                        matches!(parsed.scheme(), "https" | "http")
                            && parsed.username().is_empty()
                            && parsed.password().is_none(),
                        "WebView URL denied"
                    );
                }
                let headers = if let Some(map) = rest.first() {
                    let items = self.copy_items(map)?;
                    items
                        .chunks_exact(2)
                        .map(|pair| Ok((pair[0].text()?.to_owned(), pair[1].text()?.to_owned())))
                        .collect::<Result<_>>()?
                } else {
                    Headers::new()
                };
                let command = if let Some(script) = url.strip_prefix("javascript:") {
                    C::Evaluate {
                        id: 0,
                        script: script.to_owned(),
                    }
                } else {
                    C::Navigate {
                        url: url.to_string(),
                        headers,
                        settings,
                    }
                };
                if url.starts_with("javascript:") {
                    self.set(view, ":evaluation:0", N(0))?;
                }
                self.drive_browser(view, command, depth)?;
                N(0)
            }
            (
                "Landroid/webkit/WebView;",
                "loadDataWithBaseURL",
                [view, S(base), S(data), S(mime), S(encoding), _],
            ) => {
                let parsed = url::Url::parse(base)?;
                ensure!(
                    matches!(parsed.scheme(), "https" | "http")
                        && parsed.username().is_empty()
                        && parsed.password().is_none(),
                    "WebView base URL denied"
                );
                self.spend(data.len(), "WebView data limit")?;
                let settings = self.browser_settings(view)?;
                let command = C::LoadData {
                    base_url: base.to_string(),
                    data: data.to_string(),
                    mime: mime.to_string(),
                    encoding: encoding.to_string(),
                    settings,
                };
                self.drive_browser(view, command, depth)?;
                N(0)
            }
            ("Landroid/webkit/WebView;", "evaluateJavascript", [view, S(script), callback]) => {
                self.spend(script.len(), "WebView script limit")?;
                let id = self.nullable(view, ":nextEvaluation")?.num()? + 1;
                ensure!(id <= 64, "WebView evaluation limit");
                self.set(view, ":nextEvaluation", N(id))?;
                self.set(view, &format!(":evaluation:{id}"), callback.clone())?;
                let id = id as u64;
                let script = script.to_string();
                self.drive_browser(view, C::Evaluate { id, script }, depth)?;
                N(0)
            }
            ("Landroid/webkit/WebSettings;", name, [settings, value])
                if matches!(
                    name,
                    "setJavaScriptEnabled"
                        | "setDomStorageEnabled"
                        | "setUserAgentString"
                        | "setUseWideViewPort"
                        | "setLoadWithOverviewMode"
                        | "setMediaPlaybackRequiresUserGesture"
                ) =>
            {
                self.set(settings, name, value.clone())?;
                N(0)
            }
            ("Landroid/webkit/WebSettings;", "setDatabaseEnabled", [_, N(_)]) => N(0),
            (
                "Landroid/webkit/WebViewClient;",
                "<init>" | "onPageStarted" | "onPageFinished" | "onReceivedError",
                _,
            ) => N(0),
            (
                "Landroid/webkit/WebViewClient;",
                "shouldInterceptRequest" | "shouldOverrideUrlLoading",
                _,
            ) => N(0),
            ("Landroid/webkit/WebResourceError;", "getErrorCode", [error]) => {
                self.field(error, "code", "WebView error code")?.clone()
            }
            ("Landroid/webkit/WebResourceError;", "getDescription", [error]) => self
                .field(error, "description", "WebView error description")?
                .clone(),
            ("Landroid/webkit/WebResourceRequest;", "getUrl", [r]) => self.object(
                "Landroid/net/Uri;",
                "url",
                self.field(r, "url", "WebView URL")?.clone(),
            )?,
            ("Landroid/webkit/WebResourceRequest;", "getMethod", [r]) => {
                self.field(r, "method", "WebView method")?.clone()
            }
            ("Landroid/webkit/WebResourceRequest;", "getRequestHeaders", [r]) => {
                self.field(r, "headers", "WebView headers")?.clone()
            }
            ("Landroid/webkit/WebResourceRequest;", "isForMainFrame", [r]) => {
                self.field(r, "main", "WebView frame")?.clone()
            }
            ("Landroid/webkit/WebResourceResponse;", "<init>", [r, mime, encoding, data]) => {
                for (key, value) in [("mime", mime), ("encoding", encoding), ("data", data)] {
                    self.set(r, key, value.clone())?;
                }
                self.set(r, "status", N(200))?;
                N(0)
            }
            _ => return Ok(None),
        };
        Ok(Some(out))
    }
}
