use super::*;

impl Vm<'_> {
    pub(super) fn urls(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        let out = match (&*m.class, &*m.name, args) {
            ("Lokhttp3/HttpUrl;", "fragment", [r]) => {
                let url = self.url(r)?;
                if let Some(value) = url.fragment() {
                    S(percent_encoding::percent_decode_str(value)
                        .decode_utf8_lossy()
                        .into_owned()
                        .into())
                } else {
                    N(0)
                }
            }
            ("Landroid/net/Uri;", "parse", [S(value)]) => {
                self.object("Landroid/net/Uri;", "url", S(value.clone()))?
            }
            ("Landroid/net/Uri;", "getPath", [r]) => {
                let text = self.field(r, "url", "URI")?.text()?;
                let path = text.split(['?', '#']).next().unwrap_or_default();
                let path = match path.split_once(':') {
                    Some((scheme, rest)) if !scheme.contains('/') => {
                        if !rest.starts_with('/') {
                            return Ok(Some(N(0)));
                        }
                        rest
                    }
                    _ => path,
                };
                let path = if let Some(authority) = path.strip_prefix("//") {
                    authority.find('/').map_or("", |at| &authority[at..])
                } else {
                    path
                };
                S(percent_encoding::percent_decode_str(path)
                    .decode_utf8_lossy()
                    .into_owned()
                    .into())
            }
            ("Landroid/net/Uri;", "buildUpon", [r]) => {
                let builder = self.alloc("Landroid/net/Uri$Builder;")?;
                self.set(&builder, "url", self.field(r, "url", "URI")?.clone())?;
                builder
            }
            ("Landroid/net/Uri$Builder;", "appendQueryParameter", [r, S(key), S(value)]) => {
                let raw = self.field(r, "url", "URI")?.text()?;
                let (base, fragment) = raw.split_at(raw.find('#').unwrap_or(raw.len()));
                let sep = if base.ends_with('?') {
                    ""
                } else if base.contains('?') {
                    "&"
                } else {
                    "?"
                };
                use percent_encoding::{utf8_percent_encode, AsciiSet, NON_ALPHANUMERIC};
                const SET: &AsciiSet = &NON_ALPHANUMERIC
                    .remove(b'_')
                    .remove(b'-')
                    .remove(b'.')
                    .remove(b'!')
                    .remove(b'~')
                    .remove(b'*')
                    .remove(39)
                    .remove(b'(')
                    .remove(b')');
                let text = format!(
                    "{base}{sep}{}={}{fragment}",
                    utf8_percent_encode(key, SET),
                    utf8_percent_encode(value, SET)
                );
                self.spend(text.len(), "URL budget")?;
                self.set(r, "url", S(text.into()))?;
                r.clone()
            }
            ("Landroid/net/Uri$Builder;", "build", [r]) => self.object(
                "Landroid/net/Uri;",
                "url",
                self.field(r, "url", "URI")?.clone(),
            )?,
            ("Landroid/net/Uri;" | "Landroid/net/Uri$Builder;", "toString", [r]) => {
                self.field(r, "url", "URI")?.clone()
            }
            ("Lokhttp3/HttpUrl$Builder;", "<init>", [_]) => N(0),
            ("Lokhttp3/HttpUrl$Builder;", "scheme" | "host" | "port", [r, value]) => {
                let mut url = self
                    .get(r)?
                    .fields
                    .get("url")
                    .map(|v| Url::parse(v.text()?).map_err(anyhow::Error::from))
                    .transpose()?;
                match &*m.name {
                    "scheme" => {
                        let scheme = value.text()?;
                        ensure!(matches!(scheme, "http" | "https"), "unsupported scheme");
                        if let Some(ref mut u) = url {
                            u.set_scheme(scheme)
                                .map_err(|_| anyhow::anyhow!("invalid scheme"))?;
                        }
                    }
                    "host" => {
                        let name = value.text()?;
                        let host = url::Host::parse(name)?;
                        if let Some(ref mut u) = url {
                            u.set_host(Some(name))?;
                        } else if let Some(scheme) = self.get(r)?.fields.get("scheme") {
                            url = Some(Url::parse(&format!("{}://{host}", scheme.text()?))?);
                        }
                    }
                    _ => {
                        let port = u16::try_from(value.num()?)?;
                        ensure!(port != 0, "invalid port");
                        if let Some(ref mut u) = url {
                            u.set_port(Some(port))
                                .map_err(|_| anyhow::anyhow!("invalid port"))?;
                        }
                    }
                }
                self.set(r, &m.name, value.clone())?;
                if let Some(url) = url {
                    self.set(r, "url", S(url.as_str().into()))?;
                }
                r.clone()
            }
            ("Lokhttp3/HttpUrl;", "newBuilder", [r])
            | ("Lokhttp3/HttpUrl$Builder;", "build", [r]) => {
                let url = self.field(r, "url", "URL")?.clone();
                let result = self.alloc(if &*m.name == "build" {
                    "Lokhttp3/HttpUrl;"
                } else {
                    "Lokhttp3/HttpUrl$Builder;"
                })?;
                self.set(&result, "url", url)?;
                result
            }
            (
                "Lokhttp3/HttpUrl$Builder;",
                "addQueryParameter"
                | "username"
                | "password"
                | "setQueryParameter"
                | "setEncodedQueryParameter"
                | "addEncodedQueryParameter"
                | "addEncodedPathSegments"
                | "addPathSegments"
                | "addPathSegment"
                | "addEncodedPathSegment"
                | "encodedPath"
                | "encodedQuery"
                | "query"
                | "fragment"
                | "encodedFragment",
                [r, param, rest @ ..],
            ) => {
                let mut url = self.url(r)?;
                match &*m.name {
                    "addQueryParameter"
                    | "setQueryParameter"
                    | "setEncodedQueryParameter"
                    | "addEncodedQueryParameter" => {
                        let val = rest.first().context("query value")?;
                        let mut pair = String::new();
                        if m.name.contains("EncodedQueryParameter") {
                            use percent_encoding::{utf8_percent_encode, AsciiSet, CONTROLS};
                            const COMPONENT: &AsciiSet = &CONTROLS
                                .add(b' ')
                                .add(b'"')
                                .add(39)
                                .add(b'<')
                                .add(b'>')
                                .add(b'#')
                                .add(b'&')
                                .add(b'=');
                            pair.extend(utf8_percent_encode(param.text()?, COMPONENT));
                            if *val != N(0) {
                                pair.push('=');
                                pair.extend(utf8_percent_encode(val.text()?, COMPONENT));
                            }
                        } else {
                            let mut pairs = url::form_urlencoded::Serializer::new(&mut pair);
                            if *val == N(0) {
                                pairs.append_key_only(param.text()?);
                            } else {
                                pairs.append_pair(param.text()?, val.text()?);
                            }
                            pairs.finish();
                        }
                        if let Some(q) = url.query().filter(|v| !v.is_empty()) {
                            let name = pair.split('=').next().unwrap_or_default();
                            let mut parts = q
                                .split('&')
                                .filter(|part| {
                                    !m.name.starts_with("set")
                                        || part.split('=').next() != Some(name)
                                })
                                .collect::<Vec<_>>();
                            parts.push(&pair);
                            pair = parts.join("&");
                        }
                        url.set_query(Some(&pair));
                    }
                    "username" | "password" => {
                        ensure!(param.text()?.is_empty(), "URL credentials disabled");
                        if m.name.as_ref() == "username" {
                            url.set_username("")
                        } else {
                            url.set_password(None)
                        }
                        .map_err(|_| anyhow::anyhow!("invalid URL authority"))?;
                    }
                    "addPathSegments" => {
                        let path = param.text()?;
                        ensure!(path.len() <= 16384, "path limit");
                        let mut segments = url
                            .path_segments_mut()
                            .map_err(|_| anyhow::anyhow!("invalid path"))?;
                        segments.pop_if_empty();
                        for part in path.split(['/', '\\']) {
                            match part {
                                "." => {}
                                ".." => {
                                    segments.pop();
                                }
                                _ => {
                                    segments.push(part);
                                }
                            }
                        }
                    }
                    "addPathSegment" => {
                        url.path_segments_mut()
                            .map_err(|_| anyhow::anyhow!("invalid path"))?
                            .pop_if_empty()
                            .push(param.text()?);
                    }
                    "addEncodedPathSegments" => {
                        ensure!(param.text()?.len() <= 16384, "path limit");
                        let path = url.path().strip_suffix('/').unwrap_or(url.path());
                        url.set_path(&format!("{path}/{}", param.text()?));
                    }
                    "addEncodedPathSegment" => {
                        url.set_path(&format!(
                            "{}/{}",
                            url.path().trim_end_matches('/'),
                            param.text()?
                        ));
                    }
                    "encodedPath" => url.set_path(param.text()?),
                    "encodedQuery" | "query" => url.set_query(param.text().ok()),
                    _ => url.set_fragment(param.text().ok()),
                }
                ensure!(url.as_str().len() <= 16384, "URL length");
                self.set(r, "url", S(url.as_str().into()))?;
                r.clone()
            }
            (
                "Lokhttp3/HttpUrl$Builder;",
                "removePathSegment" | "setPathSegment",
                [r, N(at), new @ ..],
            ) => {
                let mut url = self.url(r)?;
                let mut coded = Url::parse("https://a/")?;
                if let Some(new) = new.first() {
                    let mut only = coded.path_segments_mut().ok().context("URL path")?;
                    only.clear().push(new.text()?);
                }
                let mut parts: Vec<_> = url.path_segments().context("URL path")?.collect();
                let at = usize::try_from(*at)?;
                ensure!(at < parts.len(), "path segment index");
                if new.is_empty() {
                    parts.remove(at);
                } else {
                    parts[at] = &coded.path()[1..];
                }
                let path = format!("/{}", parts.join("/"));
                url.set_path(&path);
                self.set(r, "url", S(url.as_str().into()))?;
                r.clone()
            }
            ("Lokhttp3/HttpUrl;", "pathSize", [r]) => {
                N(self.url(r)?.path_segments().context("URL path")?.count() as i64)
            }
            ("Lokhttp3/HttpUrl;", "queryParameterValues", [r, S(key)]) => {
                let url = self.url(r)?;
                let found = url.query_pairs().filter(|(k, _)| k == &**key);
                let found = found.map(|(_, v)| S(v.into_owned().into())).collect();
                self.collection("Ljava/util/List;", found)?
            }
            ("Lokhttp3/HttpUrl;", "isHttps", [r]) => {
                let url = self.url(r)?;
                N((url.scheme() == "https") as i64)
            }
            ("Lokhttp3/HttpUrl;", "resolve" | "newBuilder", [r, S(link)]) => {
                let base = self.url(r)?;
                ensure!(link.len() <= 16384, "URL length");
                let Ok(url) = base.join(link) else {
                    return Ok(Some(N(0)));
                };
                if !matches!(url.scheme(), "http" | "https") || url.host().is_none() {
                    return Ok(Some(N(0)));
                }
                ensure!(url.as_str().len() <= 16384, "URL length");
                self.spend(url.as_str().len(), "URL budget")?;
                let out = self.alloc(if &*m.name == "newBuilder" {
                    "Lokhttp3/HttpUrl$Builder;"
                } else {
                    "Lokhttp3/HttpUrl;"
                })?;
                self.set(&out, "url", S(url.as_str().into()))?;
                out
            }
            ("Lokhttp3/HttpUrl;", "querySize", [r]) => {
                let url = self.url(r)?;
                N(url.query().map_or(0, |q| q.split('&').count() as i64))
            }
            ("Lokhttp3/HttpUrl;", "queryParameterNames", [r]) => {
                let url = self.url(r)?;
                let result = self.alloc("Ljava/util/LinkedHashSet;")?;
                for (key, _) in url.query_pairs() {
                    self.add_set(&result, &S(key.into_owned().into()))?;
                }
                result
            }
            ("Lokhttp3/HttpUrl;", "encodedFragment", [r]) => {
                let url = self.url(r)?;
                url.fragment().map(|f| S(f.into())).unwrap_or(N(0))
            }
            ("Lokhttp3/HttpUrl;", "encodedQuery", [r]) => {
                let url = self.url(r)?;
                url.query().map(|q| S(q.into())).unwrap_or(N(0))
            }
            ("Lokhttp3/HttpUrl;", "query", [r]) => {
                let url = self.url(r)?;
                url.query()
                    .map(|q| {
                        let q = q.replace('+', " ");
                        S(percent_encoding::percent_decode_str(&q)
                            .decode_utf8_lossy()
                            .into())
                    })
                    .unwrap_or(N(0))
            }
            ("Lokhttp3/HttpUrl;", "topPrivateDomain", [r]) => {
                let url = self.url(r)?;
                url.domain()
                    .and_then(psl::domain_str)
                    .map(|d| S(d.into()))
                    .unwrap_or(N(0))
            }
            ("Lokhttp3/HttpUrl;", "pathSegments" | "encodedPathSegments", [r]) => {
                let url = self.url(r)?;
                let segments = url.path_segments().context("URL path")?;
                let mut items = Vec::new();
                for part in segments {
                    let value = if &*m.name == "pathSegments" {
                        percent_encoding::percent_decode_str(part).decode_utf8_lossy()
                    } else {
                        part.into()
                    };
                    self.spend(value.len() + std::mem::size_of::<V>(), "URL budget")?;
                    items.push(S(value.into()));
                }
                self.collection("Ljava/util/List;", items)?
            }
            ("Lokhttp3/HttpUrl;", "queryParameter", [r, S(key)]) => {
                let url = self.url(r)?;
                let found = url.query_pairs().find(|(k, _)| k == &**key);
                if let Some((_, v)) = found {
                    self.spend(v.len(), "query limit")?;
                    S(v.into_owned().into())
                } else {
                    N(0)
                }
            }
            ("Lokhttp3/HttpUrl;" | "Lokhttp3/HttpUrl$Builder;", "toString", [r]) => {
                self.field(r, "url", "bad URL").cloned()?
            }
            ("Landroid/net/Uri;", "getHost", [r]) => {
                self.url(r)?.host_str().map_or(N(0), |host| S(host.into()))
            }
            ("Landroid/net/Uri;", "getQueryParameter", [r, S(key)]) => {
                let url = self.url(r)?;
                let found = url.query_pairs().find(|(k, _)| k == &**key);
                found.map_or(N(0), |(_, v)| S(v.into()))
            }
            ("Lokhttp3/HttpUrl$Builder;", "removeAllQueryParameters", [r, S(key)]) => {
                let mut url = self.url(r)?;
                let kept: Vec<(String, String)> = url
                    .query_pairs()
                    .filter(|(k, _)| k != &**key)
                    .map(|(k, v)| (k.into(), v.into()))
                    .collect();
                if kept.is_empty() {
                    url.set_query(None)
                } else {
                    url.query_pairs_mut().clear().extend_pairs(kept);
                }
                self.set(r, "url", S(String::from(url).into()))?;
                r.clone()
            }
            _ => return self.client(m, args, depth),
        };
        Ok(Some(out))
    }
}
