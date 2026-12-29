use super::*;

impl Vm<'_> {
    pub(super) fn responses(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        if &*m.class == "Lokhttp3/Response;" && !matches!(&*m.name, "request" | "close") {
            if let Some(response @ R(_)) = args.first() {
                self.settle(response)?;
            }
        }
        let out = match (&*m.class, &*m.name, args) {
            ("Lokhttp3/Response;", "header$default", [r, S(key), fallback, N(mask), _]) => {
                let h = self.field(r, "headers", "response headers")?;
                self.get(h)?
                    .fields
                    .get(key.to_ascii_lowercase().as_str())
                    .cloned()
                    .unwrap_or(if mask & 2 != 0 {
                        N(0)
                    } else {
                        fallback.clone()
                    })
            }
            ("Lokhttp3/Response;", "headers", [r, S(key)]) => {
                let h = self.field(r, "headers", "response headers").cloned()?;
                self.http_builtin("Lokhttp3/Headers;", "values", &[h, S(key.clone())])?
            }
            ("Lokhttp3/Response;", "peekBody", [r, N(limit), _]) => {
                let body = self.field(r, "body", "response body")?.clone();
                let held = self.body_bytes(&body, depth)?;
                let peek = held[..usize::try_from(*limit)?.min(held.len())].to_vec();
                self.spend(peek.len(), "body limit")?;
                let source = self.stream("Lokio/Buffer;", peek)?;
                let peek = self.object("Lokhttp3/ResponseBody;", "source", source)?;
                if let Some(kind) = self.get(&body)?.fields.get("contentType").cloned() {
                    self.set(&peek, "contentType", kind)?;
                }
                peek
            }
            ("Lokhttp3/Response;", "isRedirect", [r]) => {
                let code = self.field(r, "code", "status")?.num()?;
                N(matches!(code, 300..=303 | 307 | 308) as i64)
            }
            ("Lokhttp3/Response;", "isSuccessful", [r]) => {
                let code = self.field(r, "code", "status")?.num()?;
                N((200..300).contains(&code) as i64)
            }
            ("Lokhttp3/Response;", "close", [_]) => N(0),
            ("Lokhttp3/Response;", "networkResponse", [r]) => r.clone(),
            (
                "Lokhttp3/ResponseBody$Companion;",
                "create" | "create$default",
                [_, data, media, ..],
            ) => {
                let body = match data {
                    S(_) => self.object("Lokhttp3/ResponseBody;", "string", data.clone())?,
                    held => {
                        let source = match &*self.get(held)?.class {
                            "[B" | "Lokio/ByteString;" => {
                                let bytes = self.bytes_of(held)?;
                                self.spend(bytes.len(), "body limit")?;
                                self.stream("Lokio/Buffer;", bytes)?
                            }
                            _ => held.clone(),
                        };
                        self.object("Lokhttp3/ResponseBody;", "source", source)?
                    }
                };
                self.set(&body, "contentType", media.clone())?;
                body
            }
            ("Lokhttp3/ResponseBody;", "contentType", [r]) => self.nullable(r, "contentType")?,
            ("Lokhttp3/ResponseBody;", "byteStream" | "source", [r]) => self.body_source(r)?,
            ("Lokhttp3/ResponseBody;", "string", [r]) => S(self.body_text(r, depth)?),
            ("Lokhttp3/ResponseBody;", name @ ("bytes" | "byteString"), [r]) => {
                let source = self.body_source(r)?;
                let bytes = self.read_all(&source, depth)?;
                self.give(name, bytes)?
            }
            (
                "Lokio/ByteString$Companion;",
                "decodeHex" | "encodeUtf8" | "decodeBase64",
                [_, S(text)],
            ) => {
                use base64::{engine::general_purpose::*, Engine};
                ensure!(text.len() <= 65536, "byte string limit");
                let bytes = match &*m.name {
                    "decodeHex" => {
                        ensure!(text.len() % 2 == 0 && text.is_ascii(), "invalid hex length");
                        text.as_bytes()
                            .as_chunks::<2>()
                            .0
                            .iter()
                            .map(|v| Ok(u8::from_str_radix(std::str::from_utf8(v)?, 16)?))
                            .collect::<Result<Vec<_>>>()?
                    }
                    "encodeUtf8" => text.as_bytes().to_owned(),
                    _ => match STANDARD_NO_PAD.decode(text.trim_end_matches('=')) {
                        Ok(bytes) => bytes,
                        Err(_) => return Ok(Some(N(0))),
                    },
                };
                self.spend(bytes.len() * std::mem::size_of::<V>(), "byte string budget")?;
                self.collection(
                    "Lokio/ByteString;",
                    bytes.into_iter().map(|b| N(b as i64)).collect(),
                )?
            }
            ("Lokio/ByteString$Companion;", "of$default", [_, bytes, N(_), N(_), N(mask), _])
                if mask & 3 == 3 =>
            {
                let bytes = self.copy_items(bytes)?;
                let bytes = bytes.iter().map(|b| Ok(N(b.num()? as u8 as i64)));
                let bytes = bytes.collect::<Result<_>>()?;
                self.collection("Lokio/ByteString;", bytes)?
            }
            ("Lokio/ByteString;", "base64" | "base64Url", [r]) => {
                use base64::{engine::general_purpose::*, Engine};
                let bytes = self.get(r)?.items.iter().map(|b| b.num().map(|n| n as u8));
                let bytes = bytes.collect::<Result<Vec<_>>>()?;
                let text = if &*m.name == "base64" {
                    STANDARD.encode(bytes)
                } else {
                    URL_SAFE.encode(bytes)
                };
                self.string(text)?
            }
            ("Lokio/ByteString;", "hmacSha256", [r, key]) => {
                let key = self.bytes_of(key)?;
                let data = self.bytes_of(r)?;
                let sum = crate::vm::hmac_sha256(&key, &data);
                self.give("readByteString", sum.to_vec())?
            }
            ("Lokio/ByteString;", "hex", [r]) => {
                const HEX: &[u8] = b"0123456789abcdef";
                let items = &self.get(r)?.items;
                let mut text = String::with_capacity(items.len() * 2);
                for byte in items {
                    let byte = byte.num()? as u8;
                    text.push(HEX[(byte >> 4) as usize] as char);
                    text.push(HEX[(byte & 15) as usize] as char);
                }
                self.string(text)?
            }
            ("Lokio/ByteString;", "utf8", [r]) => {
                let bytes = self.get(r)?.items.iter().map(|b| b.num().map(|n| n as u8));
                let text =
                    String::from_utf8_lossy(&bytes.collect::<Result<Vec<_>>>()?).into_owned();
                self.spend(text.len(), "text limit")?;
                S(text.into())
            }
            ("Lokio/ByteString;", "size", [r]) => N(self.get(r)?.items.len() as i64),
            ("Lokio/ByteString;", "toByteArray", [r]) => {
                let bytes = self.copy_items(r)?;
                self.collection("[B", bytes)?
            }
            ("Lokio/BufferedSource;", "rangeEquals", [r, N(offset), _, bytes]) => {
                let expected = self.bytes_of(bytes)?;
                let Ok(start) = usize::try_from(*offset) else {
                    return Ok(Some(N(0)));
                };
                let end = start.saturating_add(expected.len());
                let held = match r {
                    S(text) => text.as_bytes(),
                    _ => {
                        self.fill(r, end, depth)?;
                        self.unread(r)?
                    }
                };
                N((held.get(start..end) == Some(&expected[..])) as i64)
            }
            ("Lokhttp3/Response;", "newBuilder", [r])
            | ("Lokhttp3/Response$Builder;", "build", [r]) => {
                let out = self.alloc(if &*m.name == "build" {
                    "Lokhttp3/Response;"
                } else {
                    "Lokhttp3/Response$Builder;"
                })?;
                self.edit(&out)?.fields = self.get(r)?.fields.clone();
                out
            }
            ("Lokhttp3/Response$Builder;", "<init>", [r]) => {
                let headers = self.alloc("Lokhttp3/Headers;")?;
                self.set(r, "headers", headers)?;
                N(0)
            }
            ("Lokhttp3/Response$Builder;", "protocol" | "message", [r, _]) => r.clone(),
            ("Lokhttp3/Response$Builder;", "removeHeader", [r, S(key)]) => {
                let out = self.alloc("Lokhttp3/Headers;")?;
                if let Some(old) = self.get(r)?.fields.get("headers").cloned() {
                    self.edit(&out)?.fields = self.get(&old)?.fields.clone();
                }
                self.edit(&out)?
                    .fields
                    .remove(key.to_ascii_lowercase().as_str());
                self.set(r, "headers", out)?;
                r.clone()
            }
            // HTTP/2 answers carry no reason phrase, and OkHttp gives the empty text for them.
            ("Lokhttp3/Response;", "message", [_]) => S("".into()),
            // The body arrives decoded, so its length on the wire is unknown, as it is to OkHttp.
            ("Lokhttp3/ResponseBody;", "contentLength", [_]) => N(-1),
            ("Lokhttp3/Response$Builder;", "body" | "request" | "code", [r, value]) => {
                self.set(r, &m.name, value.clone())?;
                r.clone()
            }
            ("Lokhttp3/Response;", "request" | "body" | "code" | "headers", [r]) => self
                .get(r)?
                .fields
                .get(&m.name)
                .cloned()
                .context("missing HTTP property")?,
            _ => return self.client(m, args, depth),
        };
        Ok(Some(out))
    }
}
