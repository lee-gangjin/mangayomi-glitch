use super::*;

const FORM: &str = "application/x-www-form-urlencoded";

impl Vm<'_> {
    /// The content type and bytes a request body goes out with. JSON text goes as plain `application/json` unless it names another type; a body of the package's own class writes itself.
    pub(super) fn posted(&mut self, body: &V, depth: usize) -> Result<(String, Vec<u8>)> {
        let class = self.get(body)?.class.clone();
        if let Some((unit, method)) = self.dex.find(&class, "writeTo")? {
            let sink = self.stream("Lokio/Buffer;", vec![])?;
            self.execute(unit, method, &[body.clone(), sink.clone()], depth + 1)?;
            let kind = match self.dex.find(&class, "contentType")? {
                Some((unit, method)) => self.execute(unit, method, &[body.clone()], depth + 1)?,
                None => N(0),
            };
            let kind = match kind {
                R(_) => self.field(&kind, "value", "media type")?.text()?.into(),
                _ => String::new(),
            };
            return Ok((kind, self.read_all(&sink, depth)?));
        }
        let held = self.get(body)?;
        let declared = held.fields.get("media");
        let declared = declared.and_then(|media| self.get(media).ok()?.fields.get("value"));
        let declared = declared
            .and_then(|kind| kind.text().ok())
            .unwrap_or_default();
        Ok(match held.fields.get("text") {
            Some(S(text)) if &*held.class == "Lokhttp3/FormBody;" => {
                (FORM.into(), text.as_bytes().into())
            }
            Some(S(text))
                if (declared.is_empty() || declared.starts_with("application/json"))
                    && serde_json::from_str::<serde_json::Value>(text).is_ok() =>
            {
                ("application/json".into(), text.as_bytes().into())
            }
            Some(S(text)) => (declared.into(), text.as_bytes().into()),
            _ => match held.fields.get("bytes") {
                Some(B(bytes)) => (declared.into(), bytes.to_vec()),
                _ => bail!("missing HTTP body"),
            },
        })
    }
    fn request_body(&mut self, bytes: Vec<u8>, media: Option<&V>) -> Result<V> {
        let kind = media.and_then(|media| self.get(media).ok()?.fields.get("value")?.text().ok());
        // Text that says it is a form is sent as one.
        let form = kind.and_then(|kind| kind.split(';').next()) == Some(FORM);
        let class = if form {
            "Lokhttp3/FormBody;"
        } else {
            "Lokhttp3/RequestBody;"
        };
        let body = match String::from_utf8(bytes) {
            Ok(text) => self.object(class, "text", S(text.into()))?,
            Err(other) => {
                self.object(class, "bytes", B(std::sync::Arc::new(other.into_bytes())))?
            }
        };
        if let Some(media) = media {
            self.set(&body, "media", media.clone())?;
        }
        Ok(body)
    }
    pub(super) fn requests(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        let out = match (&*m.class, &*m.name, args) {
            ("Lokhttp3/CacheControl;", "maxAgeSeconds", [r]) => self
                .get(r)?
                .fields
                .get("maxAgeSeconds")
                .cloned()
                .unwrap_or(N(-1)),
            ("Lokhttp3/Request$Builder;", "url", [_, N(0)]) => {
                return Err(crate::vm::GuestException::Null("null URL").into())
            }
            ("Lokhttp3/Request$Builder;", "url", [r, url]) if matches!(url, R(_)) => {
                let value = self.field(url, "url", "bad URL").cloned()?;
                self.set(r, "url", value)?;
                r.clone()
            }
            ("Lokhttp3/Request$Builder;", "cacheControl" | "headers", [r, value]) => {
                self.set(r, &m.name, value.clone())?;
                r.clone()
            }
            ("Lokhttp3/Request$Builder;", "tag", [r, k, v]) => {
                let name = self.field(k, "name", "tag type")?.text()?;
                self.set(r, &format!("tag:{name}"), v.clone())?;
                r.clone()
            }
            ("Lokhttp3/Request;", "url", [r]) => {
                let url = self.field(r, "url", "URL").cloned()?;
                self.object("Lokhttp3/HttpUrl;", "url", url)?
            }
            ("Lokhttp3/Request;", "tag", [r, k]) => {
                let name = self.field(k, "name", "tag type")?.text()?;
                self.nullable(r, format!("tag:{name}").as_str())?
            }
            ("Lokhttp3/Request;", "body", [r]) => self.nullable(r, "post")?,
            ("Lokhttp3/Request;", "method", [r]) => {
                let held = &self.get(r)?.fields;
                S(match (held.get("verb"), held.contains_key("post")) {
                    (Some(S(verb)), true) => verb,
                    (_, true) => "POST",
                    _ => "GET",
                }
                .into())
            }
            ("Lokhttp3/FormBody$Builder;", "<init>", [r] | [r, N(0), N(1), N(0)]) => {
                self.set(r, "text", S("".into()))?;
                N(0)
            }
            ("Lokhttp3/FormBody$Builder;", "add", [r, S(key), S(val)]) => {
                let prior = self.field(r, "text", "missing form")?.text()?;
                ensure!(prior.len() + key.len() + val.len() <= 65536, "form limit");
                let text = url::form_urlencoded::Serializer::new(prior.to_owned())
                    .append_pair(key, val)
                    .finish();
                self.spend(text.len(), "form limit")?;
                self.set(r, "text", S(text.into()))?;
                r.clone()
            }
            ("Lokhttp3/FormBody$Builder;", "addEncoded", [r, S(key), S(val)]) => {
                let prior = self.field(r, "text", "missing form")?.text()?;
                ensure!(prior.len() + key.len() + val.len() <= 65536, "form limit");
                let text = format!(
                    "{prior}{}{key}={val}",
                    if prior.is_empty() { "" } else { "&" }
                );
                self.spend(text.len(), "form limit")?;
                self.set(r, "text", S(text.into()))?;
                r.clone()
            }
            ("Lokhttp3/FormBody$Builder;", "build", [r]) => {
                let body = self.alloc("Lokhttp3/FormBody;")?;
                self.set(
                    &body,
                    "text",
                    self.field(r, "text", "missing form")?.clone(),
                )?;
                body
            }
            ("Lokhttp3/RequestBody$Companion;", "create$default", [_, data, mime, N(mask), _])
                if &*self.get(data)?.class == "Lokio/ByteString;" =>
            {
                let bytes = self.byte_part(data, &[])?;
                let given = mask & 1 == 0 && *mime != N(0);
                self.request_body(bytes, given.then_some(mime))?
            }
            (
                "Lokhttp3/RequestBody$Companion;",
                "create$default",
                [_, data, mime, N(start), N(count), N(mask), _],
            ) if &*self.get(data)?.class == "[B" => {
                let bytes = &self.get(data)?.items;
                let offset = if mask & 2 != 0 {
                    0
                } else {
                    usize::try_from(*start)?
                };
                let length = if mask & 4 != 0 {
                    bytes.len()
                } else {
                    usize::try_from(*count)?
                };
                ensure!(length <= 65536, "request size");
                let text = bytes
                    .get(offset..)
                    .and_then(|s| s.get(..length))
                    .context("request range")?
                    .iter()
                    .map(|b| b.num().map(|n| n as u8))
                    .collect::<Result<Vec<_>>>()?;
                let given = mask & 1 == 0 && *mime != N(0);
                self.request_body(text, given.then_some(mime))?
            }
            ("Lokhttp3/RequestBody$Companion;", "create", [_, S(text), media]) => {
                let mime = self.field(media, "value", "missing content type")?.text()?;
                ensure!(
                    matches!(mime.split(';').next(), Some(FORM | "application/json")),
                    "unsupported POST content type"
                );
                self.request_body(text.as_bytes().to_vec(), Some(media))?
            }
            (
                "Leu/kanade/tachiyomi/network/RequestsKt;",
                "get$default" | "get",
                [client, url, headers, cache, cont, ..],
            ) => {
                let req = self.http_builtin(
                    &m.class,
                    "GET",
                    &[url.clone(), headers.clone(), cache.clone()],
                )?;
                let call =
                    self.http_builtin("Lokhttp3/OkHttpClient;", "newCall", &[client.clone(), req])?;
                self.http_builtin(
                    "Leu/kanade/tachiyomi/network/OkHttpExtensionsKt;",
                    "awaitSuccess",
                    &[call, cont.clone()],
                )?
            }
            (
                "Leu/kanade/tachiyomi/network/RequestsKt;",
                "GET" | "GET$default" | "POST" | "POST$default",
                [target, headers, rest @ ..],
            ) => {
                let url = match target {
                    S(_) => target.clone(),
                    R(_) if &*self.get(target)?.class == "Lokhttp3/HttpUrl;" => {
                        self.field(target, "url", "missing URL")?.clone()
                    }
                    _ => bail!("bad request URL"),
                };
                let req = self.object("Lokhttp3/Request;", "url", url)?;
                if headers != &N(0) {
                    self.set(&req, "headers", headers.clone())?;
                }
                let post = m.name.starts_with("POST");
                if post {
                    self.set(
                        &req,
                        "post",
                        rest.first().context("missing post body")?.clone(),
                    )?;
                }
                if let Some(cache) = rest.get(post as usize) {
                    self.set(&req, "cacheControl", cache.clone())?;
                }
                req
            }
            // A body goes out by POST unless the request names PUT, the other way a package sends one.
            ("Lokhttp3/Request$Builder;", sent @ ("post" | "put"), [r, body]) => {
                self.set(r, "post", body.clone())?;
                self.edit(r)?.fields.remove("verb");
                if sent == "put" {
                    self.set(r, "verb", S("PUT".into()))?;
                }
                r.clone()
            }
            ("Lokhttp3/Request;", "header", [r, S(key)]) => {
                if let Some(headers) = self.get(r)?.fields.get("headers") {
                    self.nullable(headers, key.to_ascii_lowercase().as_str())?
                } else {
                    N(0)
                }
            }
            ("Lokhttp3/Request;", "headers" | "cacheControl", [r]) => {
                if let Some(value @ R(_)) = self.get(r)?.fields.get(&m.name) {
                    value.clone()
                } else {
                    let property = self.alloc(if &*m.name == "headers" {
                        "Lokhttp3/Headers;"
                    } else {
                        "Lokhttp3/CacheControl;"
                    })?;
                    self.set(r, &m.name, property.clone())?;
                    property
                }
            }
            ("Lokhttp3/Request;", "newBuilder", [r]) => {
                self.with_fields("Lokhttp3/Request$Builder;", r)?
            }
            ("Lokhttp3/Request$Builder;", "removeHeader", [r, S(key)]) => {
                if let Some(old) = self.get(r)?.fields.get("headers").cloned() {
                    let out = self.alloc("Lokhttp3/Headers;")?;
                    self.edit(&out)?.fields = self.get(&old)?.fields.clone();
                    self.edit(&out)?
                        .fields
                        .remove(key.to_ascii_lowercase().as_str());
                    self.set(r, "headers", out)?;
                }
                r.clone()
            }
            ("Lokhttp3/Request$Builder;" | "Lokhttp3/RequestBody;", "<init>", [_]) => N(0),
            // The host has no HEAD: the same answer comes with a body nobody reads.
            ("Lokhttp3/Request$Builder;", "get" | "head", [r]) => {
                self.edit(r)?.fields.remove("post");
                r.clone()
            }
            ("Lokhttp3/Request$Builder;", "method", [r, S(name), body]) => {
                let builder = "Lokhttp3/Request$Builder;";
                let sent = match &**name {
                    "GET" | "HEAD" => {
                        return self.requests(&Member::host(builder, "get"), &[r.clone()], depth)
                    }
                    "POST" => "post",
                    "PUT" => "put",
                    _ => bail!("HTTP method not enabled"),
                };
                return self.requests(
                    &Member::host(builder, sent),
                    &[r.clone(), body.clone()],
                    depth,
                );
            }
            ("Lokhttp3/Request$Builder;", "url", [r, S(url)]) => {
                self.set(r, "url", S(url.clone()))?;
                r.clone()
            }
            ("Lokhttp3/Request$Builder;", "build", [r]) => {
                self.with_fields("Lokhttp3/Request;", r)?
            }
            ("Lokhttp3/Request$Builder;", "delete" | "patch", _) => {
                bail!("HTTP method not enabled")
            }
            _ => return self.client(m, args, depth),
        };
        Ok(Some(out))
    }
}
