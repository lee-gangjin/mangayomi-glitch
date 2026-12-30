use super::*;

impl Vm<'_> {
    pub(super) fn web(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        if let Some(value) = self.sockets(m, args)? {
            return Ok(value);
        }
        if let Some(value) = self.webview(m, args, depth)? {
            return Ok(value);
        }
        if let Some(value) = self.live_jsoup(m, args)? {
            return Ok(value);
        }
        let class = &*m.class;
        match (class, &*m.name, args) {
            ("Lokhttp3/HttpUrl;", "port", [r]) => {
                let url = url::Url::parse(self.field(r, "url", "url")?.text()?)?;
                return Ok(N(url.port_or_known_default().context("port")?.into()));
            }
            ("Lokhttp3/HttpUrl$Companion;", "defaultPort", [_, S(s)]) => {
                return Ok(N(match &**s {
                    "https" => 443,
                    "http" => 80,
                    _ => -1,
                }))
            }
            ("Lokhttp3/HttpUrl;", "host" | "scheme" | "encodedPath", [r]) => {
                let url = url::Url::parse(self.field(r, "url", "url")?.text()?)?;
                let value = match &*m.name {
                    "host" => url.host_str().context("host")?,
                    "scheme" => url.scheme(),
                    _ => url.path(),
                };
                return Ok(S(value.into()));
            }
            ("Lokhttp3/CacheControl$Builder;", name, [r, value, unit])
                if matches!(name.split('-').next(), Some("maxAge" | "maxStale")) =>
            {
                let field = name.split("-").next().unwrap();
                let seconds = self.cache_seconds(name, value.num()?, unit)?;
                self.set(r, field, value.clone())?;
                self.set(r, &format!("{field}Seconds"), N(seconds))?;
                return Ok(r.clone());
            }
            ("Lokhttp3/CacheControl$Builder;", "noStore" | "noCache", [r]) => {
                self.set(r, &m.name, N(1))?;
                return Ok(r.clone());
            }
            ("Lokhttp3/CacheControl;", "noStore" | "noCache", [r]) => {
                return Ok(N(self.get(r)?.fields.contains_key(&m.name) as i64))
            }
            ("Lokhttp3/CacheControl$Builder;", "build", [r]) => {
                let out = self.with_fields("Lokhttp3/CacheControl;", r)?;
                return Ok(out);
            }
            ("Lokhttp3/CompressionInterceptor;", "<init>", [r, kinds]) => {
                self.set(r, "algorithms", kinds.clone())?
            }
            // Without the application's client there are no interceptors of its own either.
            ("Lokhttp3/OkHttpClient$Builder;", "<init>", [r]) => {
                for key in ["interceptors", "networkInterceptors"] {
                    let list = self.alloc("Ljava/util/ArrayList;")?;
                    self.set(r, key, list)?;
                }
            }
            ("Lokhttp3/OkHttpClient;", "newBuilder", [_]) => {
                let b = self.alloc("Lokhttp3/OkHttpClient$Builder;")?;
                for (k, names) in [
                    (
                        "interceptors",
                        &[
                            "UncaughtExceptionInterceptor",
                            "UserAgentInterceptor",
                            "CloudflareInterceptor",
                        ][..],
                    ),
                    ("networkInterceptors", &["CloudflareInterceptor"][..]),
                ] {
                    let list = self.alloc("Ljava/util/ArrayList;")?;
                    for name in names {
                        let i = self
                            .alloc(&format!("Leu/kanade/tachiyomi/network/interceptor/{name};"))?;
                        self.edit(&list)?.items.push(i)
                    }
                    self.set(&b, k, list)?
                }
                return Ok(b);
            }
            ("Lokhttp3/OkHttpClient$Builder;", "interceptors" | "networkInterceptors", [r]) => {
                return self
                    .get(r)?
                    .fields
                    .get(&m.name)
                    .cloned()
                    .context("missing client settings")
            }
            (
                "Lokhttp3/OkHttpClient$Builder;",
                "addInterceptor" | "addNetworkInterceptor",
                [r, value],
            ) => {
                let key = if &*m.name == "addInterceptor" {
                    "interceptors"
                } else {
                    "networkInterceptors"
                };
                let list = self.field(r, key, "missing client settings").cloned()?;
                ensure!(self.get(&list)?.items.len() < 32, "interceptor limit");
                self.edit(&list)?.items.push(value.clone());
                return Ok(r.clone());
            }
            ("Lokhttp3/OkHttpClient$Builder;", "build", [r]) => {
                let client = self.with_fields("Lokhttp3/OkHttpClient;", r)?;
                return Ok(client);
            }
            ("Lokhttp3/HttpUrl$Companion;", "parse" | "get", [_, S(s)]) => {
                let Ok(url) = url::Url::parse(s) else {
                    return Ok(N(0));
                };
                if !matches!(url.scheme(), "http" | "https") {
                    return Ok(N(0));
                }
                return self.object("Lokhttp3/HttpUrl;", "url", S(url.as_str().into()));
            }
            ("Lokhttp3/Headers$Builder;", "<init>", [_]) => {}
            ("Lokhttp3/Headers$Companion;", "of", [_, values]) => {
                ensure!(
                    &*self.get(values)?.class == "[Ljava/lang/String;",
                    "expected header array"
                );
                let pairs = self.copy_items(values)?;
                ensure!(
                    pairs.len() % 2 == 0 && pairs.len() <= 128,
                    "bad header count"
                );
                let headers = self.alloc("Lokhttp3/Headers;")?;
                for pair in pairs.as_chunks::<2>().0 {
                    self.set_header(&headers, pair[0].text()?.trim(), pair[1].text()?.trim())?;
                }
                return Ok(headers);
            }
            ("Lokhttp3/Headers$Builder;", "set" | "add", [r, S(key), S(val)]) => {
                self.set_header(r, key, val)?;
                return Ok(r.clone());
            }
            ("Lokhttp3/Headers$Builder;", "build", [r]) => {
                let out = self.with_fields("Lokhttp3/Headers;", r)?;
                return Ok(out);
            }
            (
                "Lokhttp3/MediaType$Companion;",
                "get" | "parse" | "toMediaTypeOrNull",
                [_, S(text)],
            ) => {
                return self.object("Lokhttp3/MediaType;", "value", S(text.clone()));
            }
            ("Lokhttp3/MediaType;", "toString", [r]) => {
                return self.field(r, "value", "media type").cloned()
            }
            ("Lokhttp3/MediaType;", "type" | "subtype", [r]) => {
                let value = self.field(r, "value", "media type")?.text()?;
                let (kind, rest) = value.split_once('/').unwrap_or((value, ""));
                let part = if &*m.name == "type" {
                    kind
                } else {
                    rest.split(';').next().unwrap_or_default()
                };
                return Ok(S(part.trim().to_ascii_lowercase().into()));
            }
            ("Ljava/net/ServerSocket;", "<init>", _) => bail!(GuestException::Raised(
                "Ljava/io/IOException;",
                "unsupported host call Ljava/net/ServerSocket;.<init>"
            )),
            ("Landroid/webkit/WebView;", "<init>", _) => bail!(GuestException::Raised(
                "Landroid/util/AndroidRuntimeException;",
                "unsupported host call Landroid/webkit/WebView;.<init>"
            )),
            // The application keeps the connections.
            ("Lokhttp3/ConnectionPool;", "<init>", _) => {}
            ("Lokhttp3/OkHttpClient$Builder;", "protocols" | "connectionPool", [r, _]) => {
                return Ok(r.clone())
            }
            ("Ljava/net/URL;", "<init>", [r, S(url)]) => {
                if url::Url::parse(url).is_err() {
                    bail!(GuestException::Raised(
                        "Ljava/net/MalformedURLException;",
                        "no protocol"
                    ))
                }
                self.set(r, "uri", S(url.clone()))?;
            }
            ("Ljava/net/URL;" | "Ljava/net/URI;", "toString", [r]) => {
                return self.field(r, "uri", "URI").cloned()
            }
            ("Ljava/net/URI;" | "Ljava/net/URL;", "getScheme" | "getProtocol", [r]) => {
                let uri = url::Url::parse(self.field(r, "uri", "URI")?.text()?);
                return Ok(uri.map_or(N(0), |uri| S(uri.scheme().into())));
            }
            ("Ljava/net/URI;", "<init>", [r, S(uri)]) => {
                self.set(r, "uri", S(uri.clone()))?;
            }
            (
                "Ljava/net/URI;" | "Ljava/net/URL;",
                "getHost" | "getPath" | "getQuery" | "getFragment" | "getRef",
                [r],
            ) => {
                let raw = self.field(r, "uri", "URI")?.text()?;
                let url = url::Url::parse("https://invalid.invalid/")?.join(raw)?;
                let part = match &*m.name {
                    "getHost" if raw.starts_with("//") || url::Url::parse(raw).is_ok() => {
                        url.host_str()
                    }
                    "getHost" => None,
                    // Java keeps the path as written, so an address that ends at its host has none.
                    "getPath"
                        if url.path() == "/"
                            && !raw.split(['?', '#']).next().unwrap_or("").ends_with('/') =>
                    {
                        Some("")
                    }
                    "getPath" => Some(url.path()),
                    "getQuery" => url.query(),
                    _ => url.fragment(),
                };
                if let Some(text) = part {
                    self.spend(text.len(), "URI limit")?;
                    return Ok(S(text.into()));
                }
                return Ok(N(0));
            }
            ("Lorg/jsoup/nodes/Element;" | "Lorg/jsoup/nodes/Node;", "hasAttr", [r, S(key)]) => {
                return Ok(N(
                    self.get(r)?.fields.contains_key(format!("@{key}").as_str()) as i64,
                ))
            }
            ("Landroid/net/Uri;", "decode", [S(text)]) => {
                let out = percent_encoding::percent_decode_str(text).decode_utf8_lossy();
                return self.string(out);
            }
            ("Landroid/net/Uri;", "encode", [S(text)]) => {
                use std::fmt::Write;
                let mut encoded = String::new();
                for b in text.bytes() {
                    if b.is_ascii_alphanumeric() || b"_-!.~'()*".contains(&b) {
                        encoded.push(b as char)
                    } else {
                        write!(&mut encoded, "%{b:02X}")?
                    }
                }
                return self.string(encoded);
            }
            ("Lokhttp3/Interceptor$Chain;", "call", [r]) => {
                return self.field(r, "call", "missing chain call").cloned()
            }
            ("Lokhttp3/Call;", "isCanceled", [_]) => {
                return Ok(N(self.cancel.load(Ordering::Relaxed) as i64))
            }
            ("Lokhttp3/Headers;", "newBuilder", [r]) => {
                let b = self.with_fields("Lokhttp3/Headers$Builder;", r)?;
                return Ok(b);
            }
            ("Lorg/jsoup/nodes/Element;", "id", [r]) => {
                return Ok(self
                    .get(r)?
                    .fields
                    .get("@id")
                    .cloned()
                    .unwrap_or(S("".into())))
            }
            ("Lokhttp3/OkHttpClient$Builder;", "cookieJar", [r, jar]) => {
                self.set(r, "cookieJar", jar.clone())?;
                return Ok(r.clone());
            }
            ("Lokhttp3/OkHttpClient$Builder;", "retryOnConnectionFailure", [r, _]) => {
                return Ok(r.clone())
            }
            ("Lokhttp3/OkHttpClient$Builder;", "followRedirects", [r, v]) => {
                self.set(r, "followRedirects", v.clone())?;
                return Ok(r.clone());
            }
            ("Lokhttp3/HttpUrl;", "username" | "password", [r]) => {
                let u = url::Url::parse(self.field(r, "url", "url")?.text()?)?;
                ensure!(
                    u.username().is_empty() && u.password().is_none(),
                    "URL credentials unsupported"
                );
                return Ok(S("".into()));
            }
            // URLUtil classifies prefixes. Network and file access remain host decisions.
            ("Landroid/webkit/URLUtil;", "isValidUrl", [N(0)]) => return Ok(N(0)),
            ("Landroid/webkit/URLUtil;", "isValidUrl", [S(url)]) => {
                let http = ["http://", "https://"].iter().any(|p| {
                    url.get(..p.len())
                        .is_some_and(|s| s.eq_ignore_ascii_case(p))
                });
                let local = (url.starts_with("file://")
                    && !url.starts_with("file:///cookieless_proxy/"))
                    || ["about:", "javascript:", "content:"]
                        .iter()
                        .any(|p| url.starts_with(p));
                return Ok(N((http || local) as i64));
            }
            ("Lokhttp3/OkHttpClient$Builder;", "followSslRedirects", [r, _]) => {
                return Ok(r.clone())
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }
}
