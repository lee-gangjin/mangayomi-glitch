//! Java's readers, writers and stream wrappers over the one stream of `http::streams`.
use super::*;

/// Where a guest subclass reads the stream it was given.
const OUT: &str = "Ljava/io/FilterOutputStream;:out";
const MARK: &str = ":mark";
const LINE: &str = ":line";

impl Vm<'_> {
    pub(crate) fn java_io(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        let class = &*m.class;
        Ok(Some(match (class, &*m.name, args) {
            ("Ljava/io/File;", "<init>", [r, S(path)]) => {
                self.set(r, "path", S(path.clone()))?;
                if &**path == crate::store::CACHE {
                    self.set(r, "directory", N(1))?;
                }
                N(0)
            }
            (
                "Ljava/io/ByteArrayInputStream;",
                "<init>",
                [r, bytes, start @ N(_), count @ N(_)],
            ) => {
                let bytes = self.byte_part(bytes, &[start.clone(), count.clone()])?;
                self.hold(r, bytes)?
            }
            // What a stream wraps is already here whole, so a buffer takes it over at once.
            ("Ljava/io/BufferedInputStream;", "<init>", [r, from] | [r, from, N(_)])
                if self.is_stream(from) =>
            {
                let bytes = self.read_all(from, depth)?;
                self.hold(r, bytes)?
            }
            ("Ljava/io/InputStreamReader;", "<init>", [r, from, rest @ ..])
                if self.is_stream(from) =>
            {
                let bytes = self.read_all(from, depth)?;
                let charset = rest.first().cloned().unwrap_or(S("UTF-8".into()));
                let text = self.decode_bytes(&bytes, &charset)?;
                let text = self.string(text)?;
                self.set(r, "text", text)?;
                N(0)
            }
            ("Ljava/io/BufferedReader;", "<init>", [r, from] | [r, from, N(_)]) => {
                let text = self.field(from, "text", "reader text")?.clone();
                self.set(r, "text", text)?;
                N(0)
            }
            ("Ljava/io/BufferedReader;", "readLine", [r]) => {
                let at = usize::try_from(self.nullable(r, LINE)?.num()?)?;
                let text = self.field(r, "text", "reader text")?.text()?;
                let rest = text.get(at..).context("reader position")?;
                if rest.is_empty() {
                    return Ok(Some(N(0)));
                }
                let size = rest.find(['\r', '\n']).unwrap_or(rest.len());
                let end = &rest[size..];
                let next = at + size + end.starts_with("\r\n") as usize + !end.is_empty() as usize;
                let line = rest[..size].to_owned();
                self.set(r, LINE, N(next as i64))?;
                self.string(line)?
            }
            (
                "Ljava/io/FilterOutputStream;" | "Ljava/io/BufferedOutputStream;",
                "<init>",
                [r, out] | [r, out, N(_)],
            ) => {
                self.set(r, OUT, out.clone())?;
                N(0)
            }
            (
                "Ljava/io/OutputStreamWriter;"
                | "Ljava/io/BufferedWriter;"
                | "Ljava/io/PrintWriter;",
                "<init>",
                [r, out] | [r, out, _],
            ) => {
                self.set(r, OUT, out.clone())?;
                if let ("Ljava/io/OutputStreamWriter;", [_, _, charset]) = (class, args) {
                    self.set(r, "charset", charset.clone())?;
                }
                N(0)
            }
            (
                _,
                name @ ("write" | "append" | "print" | "println" | "flush" | "close"),
                [r @ R(_), rest @ ..],
            ) if self.get(r)?.fields.contains_key(OUT) => {
                // Nothing is held back, so there is nothing to flush.
                let mut out = r.clone();
                let mut charset = S("UTF-8".into());
                while let Some(inner) = self.get(&out)?.fields.get(OUT).cloned() {
                    if let Some(named) = self.get(&out)?.fields.get("charset") {
                        charset = named.clone();
                    }
                    out = inner;
                }
                let target = Member::host("Ljava/io/OutputStream;", name);
                match rest {
                    [] if name != "println" => return self.http(&target, &[out], depth),
                    [S(text)] => {
                        let mut bytes = self.encode_text(text, &charset)?.into_owned();
                        if name == "println" {
                            bytes.push(b'\n');
                        }
                        ensure!(self.is_stream(&out), "unsupported writer target");
                        self.append(&out, &bytes)?;
                    }
                    _ if name == "write" => {
                        let mut input = vec![out];
                        input.extend_from_slice(rest);
                        return self.http(&target, &input, depth);
                    }
                    _ => return Ok(None),
                }
                if name == "append" {
                    r.clone()
                } else {
                    N(0)
                }
            }
            (_, "mark", [r, N(_)]) if self.is_stream(r) => {
                let held = B(self.unread(r)?.to_vec().into());
                self.set(r, MARK, held)?;
                N(0)
            }
            (_, "reset", [r]) if self.is_stream(r) => {
                let Some(B(held)) = self.get(r)?.fields.get(MARK).cloned() else {
                    bail!(GuestException::Raised(
                        "Ljava/io/IOException;",
                        "mark/reset not supported"
                    ));
                };
                self.read_all(r, depth)?;
                self.hold(r, held.to_vec())?
            }
            (_, "skip", [r, N(count), _])
                if class.starts_with("Ljava/io/") && self.is_stream(r) =>
            {
                let count = self.unread(r)?.len().min((*count).max(0) as usize);
                self.advance(r, count)?;
                N(count as i64)
            }
            ("Ljava/util/StringTokenizer;", "<init>", [r, S(text)] | [r, S(text), S(_)]) => {
                let marks = args.get(2).map_or(Ok(" \t\n\r\u{c}"), V::text)?;
                let parts = text
                    .split(|c| marks.contains(c))
                    .filter(|part| !part.is_empty());
                let parts: Vec<_> = parts.map(|part| S(part.into())).collect();
                self.spend(
                    text.len() + parts.len() * std::mem::size_of::<V>(),
                    "text limit",
                )?;
                self.edit(r)?.items = parts;
                N(0)
            }
            ("Ljava/util/StringTokenizer;", "hasMoreTokens" | "hasMoreElements", [r]) => {
                N(!self.get(r)?.items.is_empty() as i64)
            }
            ("Ljava/util/StringTokenizer;", "countTokens", [r]) => {
                N(self.get(r)?.items.len() as i64)
            }
            ("Ljava/util/StringTokenizer;", "nextToken" | "nextElement", [r]) => {
                ensure!(
                    !self.get(r)?.items.is_empty(),
                    GuestException::Raised("Ljava/util/NoSuchElementException;", "no more tokens")
                );
                self.edit(r)?.items.remove(0)
            }
            _ => return Ok(None),
        }))
    }
    fn hold(&mut self, stream: &V, bytes: Vec<u8>) -> Result<V> {
        self.append(stream, &bytes)?;
        self.set(stream, ":at", N(0))?;
        Ok(N(0))
    }
}
