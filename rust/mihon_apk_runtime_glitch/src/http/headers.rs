use super::*;

pub(super) const USER_AGENT: &str = "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36";

impl Vm<'_> {
    pub(super) fn headers(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        let out = match (&*m.class, &*m.name, args) {
            ("Lokhttp3/Headers$Builder;" | "Lokhttp3/Headers;", "get", [r, S(key)]) => {
                match self.nullable(r, key.to_ascii_lowercase().as_str())? {
                    // Mihon gives every source its own agent unless the extension sets one.
                    N(0) if key.eq_ignore_ascii_case("user-agent") => {
                        let known = self.host.and_then(|host| host.user_agent());
                        S(known.unwrap_or(USER_AGENT).into())
                    }
                    value => value,
                }
            }
            ("Lokhttp3/Headers;", "toMultimap", [r]) => {
                let mut known: Vec<_> = self.get(r)?.fields.clone().into_iter().collect();
                known.sort_unstable_by(|a, b| a.0.cmp(&b.0));
                let map = self.alloc("Ljava/util/LinkedHashMap;")?;
                for (key, value) in known {
                    let values = self.collection("Ljava/util/ArrayList;", vec![value])?;
                    self.edit(&map)?.items.extend([S(key), values]);
                }
                map
            }
            ("Lokhttp3/Headers;", "values", [r, S(key)]) => {
                let list = self.alloc("Ljava/util/ArrayList;")?;
                if let Some(value) = self
                    .get(r)?
                    .fields
                    .get(key.to_ascii_lowercase().as_str())
                    .cloned()
                {
                    self.edit(&list)?.items.push(value)
                }
                list
            }
            ("Landroid/webkit/CookieManager;", "getInstance", []) => {
                self.alloc("Landroid/webkit/CookieManager;")?
            }
            // The host decides which cookies exist for a URL; none without one.
            ("Landroid/webkit/CookieManager;", "getCookie", [_, S(url)]) => {
                match self.host.and_then(|h| h.cookies(&Url::parse(url).ok()?)) {
                    Some(text) => S(text.into()),
                    None => N(0),
                }
            }
            ("Landroid/webkit/CookieManager;", "setCookie", [_, S(url), S(value), ..]) => {
                if let (Some(host), Ok(url)) = (self.host, Url::parse(url)) {
                    host.save_cookie(&url, value.split(';').next().unwrap_or_default().trim());
                }
                N(0)
            }
            ("Landroid/webkit/CookieManager;", "flush", [_]) => N(0),
            ("Lokhttp3/CookieJar;", "loadForRequest", [jar, url]) => {
                let list = self.alloc("Ljava/util/List;")?;
                let text = if self.get(jar)?.fields.get("name") == Some(&S("NO_COOKIES".into())) {
                    None
                } else {
                    let url = self.cookie_url(url)?;
                    self.host.and_then(|h| h.cookies(&url))
                };
                for pair in text.iter().flat_map(|t| t.split("; ")).take(64) {
                    let (name, value) = pair.split_once('=').unwrap_or((pair, ""));
                    let cookie = self.object("Lokhttp3/Cookie;", "name", S(name.into()))?;
                    self.set(&cookie, "value", S(value.into()))?;
                    self.edit(&list)?.items.push(cookie);
                }
                list
            }
            ("Lokhttp3/CookieJar;", "saveFromResponse", [_, url, cookies]) => {
                let url = self.cookie_url(url)?;
                for cookie in self.copy_items(cookies)? {
                    let pair = self.cookie_pair(&cookie)?;
                    if let Some(host) = self.host {
                        host.save_cookie(&url, &pair);
                    }
                }
                N(0)
            }
            // The host decides where and how long a cookie applies, so only its name and value are read.
            ("Lokhttp3/Cookie$Companion;", "parse", [_, _, S(line)]) => {
                let pair = line.split(';').next().unwrap_or_default();
                match pair.split_once('=') {
                    Some((name, value)) if !name.trim().is_empty() => {
                        let cookie =
                            self.object("Lokhttp3/Cookie;", "name", S(name.trim().into()))?;
                        self.set(&cookie, "value", S(value.trim().into()))?;
                        cookie
                    }
                    _ => N(0),
                }
            }
            ("Lokhttp3/Cookie$Builder;", "<init>", [_]) => N(0),
            ("Lokhttp3/Cookie$Builder;", "name" | "value", [r, text @ S(_)]) => {
                self.set(r, &m.name, text.clone())?;
                r.clone()
            }
            // The host keeps a cookie for the URL it is saved under, so where and how long it applies is the host's to decide.
            ("Lokhttp3/Cookie$Builder;", "domain" | "hostOnlyDomain" | "path", [r, S(_)])
            | ("Lokhttp3/Cookie$Builder;", "secure" | "httpOnly", [r])
            | ("Lokhttp3/Cookie$Builder;", "expiresAt", [r, N(_), _]) => r.clone(),
            ("Lokhttp3/Cookie$Builder;", "build", [r]) => {
                let cookie = self.alloc("Lokhttp3/Cookie;")?;
                self.edit(&cookie)?.fields = self.get(r)?.fields.clone();
                cookie
            }
            ("Lokhttp3/Cookie;", "name" | "value", [r]) => self
                .get(r)?
                .fields
                .get(&m.name)
                .cloned()
                .context("cookie field")?,
            ("Lokhttp3/Headers$Builder;", "removeAll", [r, S(key)]) => {
                self.edit(r)?
                    .fields
                    .remove(key.to_ascii_lowercase().as_str());
                r.clone()
            }
            _ => return self.client(m, args, depth),
        };
        Ok(Some(out))
    }
}
