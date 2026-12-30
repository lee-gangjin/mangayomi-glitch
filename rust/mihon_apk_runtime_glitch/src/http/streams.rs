use super::*;
use std::sync::Arc;

/// What one read asks a source for, as Okio's segments do.
pub(crate) const SEGMENT: usize = 8192;
// Named as no field of a package's class can be, since a package's own source is a stream too.
const DATA: &str = ":data";
const AT: &str = ":at";
const FROM: &str = ":from";
const WINDOW: &str = ":window";
/// How much a stream may keep of what was already read from it.
const READ_ROOM: usize = 1 << 20;
const CURSOR: &str = "Lokio/Buffer$UnsafeCursor;";
/// A cursor's fields, as a package reads them.
const SEEN: &str = "Lokio/Buffer$UnsafeCursor;:data";
const OFFSET: &str = "Lokio/Buffer$UnsafeCursor;:offset";
const START: &str = "Lokio/Buffer$UnsafeCursor;:start";
const END: &str = "Lokio/Buffer$UnsafeCursor;:end";

impl Vm<'_> {
    /// A stream is its bytes and how far reading got; `from`, when set, is where more come from.
    pub(crate) fn stream(&mut self, class: &str, bytes: Vec<u8>) -> Result<V> {
        let out = self.object(class, DATA, B(Arc::new(bytes)))?;
        self.set(&out, AT, N(0))?;
        Ok(out)
    }
    fn at(&self, stream: &V) -> Result<usize> {
        Ok(match self.get(stream)?.fields.get(AT) {
            Some(at) => usize::try_from(at.num()?)?,
            None => 0,
        })
    }
    pub(crate) fn unread(&self, stream: &V) -> Result<&[u8]> {
        let at = self.at(stream)?;
        match self.get(stream)?.fields.get(DATA) {
            Some(B(data)) => data.get(at..).context("stream position"),
            _ => Ok(&[]),
        }
    }
    pub(crate) fn append(&mut self, stream: &V, bytes: &[u8]) -> Result<()> {
        self.spend(bytes.len(), "buffer budget")?;
        let fields = &mut self.edit(stream)?.fields;
        if let Some(B(data)) = fields.get_mut(DATA) {
            Arc::make_mut(data).extend_from_slice(bytes);
            return Ok(());
        }
        fields.insert(DATA.into(), B(Arc::new(bytes.to_vec())));
        Ok(())
    }
    /// Moves reading on; a stream read to its end lets its bytes go, and holds no `data` after.
    pub(crate) fn advance(&mut self, stream: &V, count: usize) -> Result<()> {
        let at = self.at(stream)? + count;
        let size = match self.get(stream)?.fields.get(DATA) {
            Some(B(data)) => data.len(),
            _ => 0,
        };
        ensure!(at <= size, "stream position");
        if at == size {
            self.edit(stream)?.fields.remove(DATA);
            return self.set(stream, AT, N(0));
        }
        // A long stream lets go of what was read as it goes, so moving it into another does not hold it twice.
        // One read byte stays, so it never looks unread.
        if at > READ_ROOM {
            if let Some(B(data)) = self.edit(stream)?.fields.get_mut(DATA) {
                if let Some(data) = Arc::get_mut(data) {
                    data.drain(..at - 1);
                    data.shrink_to_fit();
                    return self.set(stream, AT, N(1));
                }
            }
        }
        self.set(stream, AT, N(at as i64))
    }
    /// Asks where the stream's bytes come from until it holds this many unread, and says whether it does.
    pub(crate) fn fill(&mut self, stream: &V, wanted: usize, depth: usize) -> Result<bool> {
        ensure!(
            !self.get(stream)?.fields.contains_key(":pipe"),
            "virtual socket buffering requires resumable scheduling"
        );
        loop {
            let held = self.unread(stream)?.len();
            if held >= wanted {
                return Ok(true);
            }
            let Some(from) = self.get(stream)?.fields.get(FROM).cloned() else {
                return Ok(false);
            };
            if self.pull(&from, stream, SEGMENT, depth)? < 1 {
                self.edit(stream)?.fields.remove(FROM);
            }
        }
    }
    /// One `Source.read`: a package's own source runs its code, any other hands over what it holds.
    pub(crate) fn pull(&mut self, from: &V, sink: &V, count: usize, depth: usize) -> Result<i64> {
        let class = self.get(from)?.class.clone();
        if let Some((unit, method)) = self.dex.find(&class, "read")? {
            let args = [from.clone(), sink.clone(), N(count as i64), N(0)];
            return self.execute(unit, method, &args, depth + 1)?.num();
        }
        if !self.fill(from, 1, depth + 1)? {
            return Ok(-1);
        }
        let moved = self.unread(from)?;
        let moved = moved[..moved.len().min(count)].to_vec();
        self.advance(from, moved.len())?;
        self.append(sink, &moved)?;
        Ok(moved.len() as i64)
    }
    /// Makes room at once for what a stream is about to draw from its source, so it does not grow by doubling.
    pub(crate) fn expect(&mut self, stream: &V, size: usize) -> Result<()> {
        let fields = &mut self.edit(stream)?.fields;
        if fields.contains_key(FROM) && !fields.contains_key(DATA) {
            fields.insert(DATA.into(), B(Arc::new(Vec::with_capacity(size))));
        }
        Ok(())
    }
    /// Takes all that is left, without a copy when nothing else holds the bytes.
    pub(crate) fn read_all(&mut self, stream: &V, depth: usize) -> Result<Vec<u8>> {
        self.fill(stream, usize::MAX, depth)?;
        let at = self.at(stream)?;
        let fields = &mut self.edit(stream)?.fields;
        let Some(B(data)) = fields.remove(DATA) else {
            return Ok(vec![]);
        };
        fields.insert(AT.into(), N(0));
        let mut bytes = Arc::try_unwrap(data).unwrap_or_else(|shared| (*shared).clone());
        bytes.drain(..at.min(bytes.len()));
        Ok(bytes)
    }
    pub(crate) fn bytes_of(&self, held: &V) -> Result<Vec<u8>> {
        self.byte_part(held, &[])
    }
    /// The stream a body is read from.
    pub(crate) fn body_source(&mut self, body: &V) -> Result<V> {
        if let Some(source) = self.get(body)?.fields.get("source") {
            return Ok(source.clone());
        }
        let text = self.field(body, "string", "response body")?.text()?;
        let source = self.stream("Lokio/Buffer;", text.as_bytes().to_vec())?;
        self.set(body, "source", source.clone())?;
        Ok(source)
    }
    /// A body nobody has read from yet, whole as it arrived.
    pub(crate) fn body_held(&self, body: &V) -> Result<Option<&[u8]>> {
        let Some(source) = self.get(body)?.fields.get("source") else {
            return Ok(None);
        };
        let fields = &self.get(source)?.fields;
        Ok(match (fields.get(DATA), fields.get(AT)) {
            (Some(B(data)), Some(N(0))) if !fields.contains_key(FROM) => Some(data),
            _ => None,
        })
    }
    /// What a body holds, left in place for whoever reads it next.
    pub(crate) fn body_bytes(&mut self, body: &V, depth: usize) -> Result<Arc<Vec<u8>>> {
        let source = self.body_source(body)?;
        self.fill(&source, usize::MAX, depth)?;
        let whole = self.at(&source)? == 0;
        match self.get(&source)?.fields.get(DATA) {
            Some(B(data)) if whole => Ok(data.clone()),
            _ => Ok(Arc::new(self.unread(&source)?.to_vec())),
        }
    }
    /// What `ResponseBody.string` reads: the declared charset unless a byte order mark names another, and the text stays with the body.
    pub(crate) fn body_text(&mut self, body: &V, depth: usize) -> Result<Arc<str>> {
        if let Some(S(text)) = self.get(body)?.fields.get("string") {
            return Ok(text.clone());
        }
        let source = self.field(body, "source", "response body")?.clone();
        let bytes = self.read_all(&source, depth)?;
        let kind = self.get(body)?.fields.get("contentType");
        let kind = kind.and_then(|kind| self.get(kind).ok()?.fields.get("value")?.text().ok());
        let named = kind
            .and_then(declared_charset)
            .and_then(|label| encoding_for(label.as_bytes()));
        let codec = named.unwrap_or(encoding_rs::UTF_8);
        let marked = bytes.starts_with(&[0xef, 0xbb, 0xbf]);
        let text = match String::from_utf8(bytes) {
            Ok(text) if codec == encoding_rs::UTF_8 && !marked => text,
            Ok(text) => codec.decode(text.as_bytes()).0.into_owned(),
            Err(other) => codec.decode(other.as_bytes()).0.into_owned(),
        };
        self.edit(body)?.fields.remove("source");
        let text: Arc<str> = text.into();
        self.set(body, "string", S(text.clone()))?;
        Ok(text)
    }
    /// Fails as a source that ended early does unless this many bytes can be read.
    fn need(&mut self, stream: &V, count: usize, depth: usize) -> Result<()> {
        if !self.fill(stream, count, depth)? {
            bail!(GuestException::Raised(
                "Ljava/io/EOFException;",
                "source exhausted"
            ));
        }
        Ok(())
    }
    pub(crate) fn take(&mut self, stream: &V, count: usize, depth: usize) -> Result<Vec<u8>> {
        self.need(stream, count, depth)?;
        let bytes = self.unread(stream)?[..count].to_vec();
        self.advance(stream, count)?;
        Ok(bytes)
    }
    pub(crate) fn is_stream(&self, held: &V) -> bool {
        matches!(held, R(_))
            && self
                .get(held)
                .is_ok_and(|held| held.fields.contains_key(AT))
    }
    /// Bytes as the call that read them hands them over: text, a byte string or a byte array.
    pub(crate) fn give(&mut self, name: &str, bytes: Vec<u8>) -> Result<V> {
        if name.ends_with("Utf8") || name == "toString" {
            return self.string(String::from_utf8_lossy(&bytes).into_owned());
        }
        self.spend(bytes.len() * std::mem::size_of::<V>(), "buffer budget")?;
        if matches!(name, "readByteString" | "snapshot" | "byteString") {
            let items = bytes.iter().map(|b| N(*b as i64)).collect();
            return self.collection("Lokio/ByteString;", items);
        }
        self.byte_array("[B", &bytes)
    }
    /// Okio's buffers, sources and sinks and Java's byte streams: one stream, whatever name reads or writes it.
    pub(super) fn streams(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        if let Some(r @ R(_)) = args.first() {
            if let Some(value) = self.virtual_stream(&m.name, r, &args[1..], depth)? {
                return Ok(Some(value));
            }
        }
        if let Some(value) = self.java_io(m, args, depth)? {
            return Ok(Some(value));
        }
        Ok(Some(match (&*m.class, &*m.name, args) {
            ("Lokio/Buffer;" | "Ljava/io/ByteArrayOutputStream;", "<init>", [r, ..]) => {
                self.set(r, AT, N(0))?;
                N(0)
            }
            ("Ljava/io/ByteArrayInputStream;", "<init>", [r, bytes]) => {
                let bytes = self.bytes_of(bytes)?;
                self.append(r, &bytes)?;
                self.set(r, AT, N(0))?;
                N(0)
            }
            ("Lokio/ForwardingSource;", "<init>", [r, from]) => {
                self.set(r, AT, N(0))?;
                self.set(r, FROM, from.clone())?;
                N(0)
            }
            // shortcut: what the source holds is run through the cipher when the stream is made;
            // run it by the block if a package ciphers more than an answer.
            ("Lokio/Okio;", "cipherSource", [from, cipher]) => {
                ensure!(self.is_stream(from), "cipher source");
                let held = self.read_all(from, depth)?;
                let made = self.cipher_run(cipher, held)?;
                self.spend(made.len(), "buffer budget")?;
                self.stream("Lokio/CipherSource;", made)?
            }
            (CURSOR, "<init>", [r]) => {
                self.set(r, OFFSET, N(-1))?;
                N(0)
            }
            ("Lokio/Buffer;", "readAndWriteUnsafe" | "readUnsafe", [r, cursor]) => {
                self.set(cursor, "buffer", r.clone())?;
                cursor.clone()
            }
            (CURSOR, "seek", [r, N(offset), _]) => N(self.window(r, Some(*offset))?),
            (CURSOR, "next", [r]) => {
                let held = &self.get(r)?.fields;
                let span = |name: &str| held.get(name).map_or(Ok(0), V::num);
                let next = match span(OFFSET)? {
                    -1 => 0,
                    offset => offset + span(END)? - span(START)?,
                };
                N(self.window(r, Some(next))?)
            }
            (CURSOR, "close", [r]) | ("Lkotlin/io/CloseableKt;", "closeFinally", [r @ R(_), _])
                if &*self.get(r)?.class == CURSOR =>
            {
                self.window(r, None)?;
                N(0)
            }
            ("Lokio/Utf8;", "size$default", [S(text), _, _, N(mask), _]) if mask & 3 == 3 => {
                N(text.len() as i64)
            }
            ("Ljava/util/zip/Inflater;", "<init>", [r, raw]) => {
                self.set(r, "raw", raw.clone())?;
                N(0)
            }
            // shortcut: what the source holds is inflated when the stream is made, not as
            // it is read; inflate by the segment if a package inflates more than an answer.
            ("Lokio/InflaterSource;", "<init>", [r, from, inflater]) => {
                use std::io::Read;
                let packed = self.read_all(from, depth)?;
                let raw = self.field(inflater, "raw", "inflater")? != &N(0);
                let limit = self.bytes as u64 + 1;
                let mut bytes = vec![];
                match raw {
                    true => flate2::read::DeflateDecoder::new(&packed[..])
                        .take(limit)
                        .read_to_end(&mut bytes),
                    false => flate2::read::ZlibDecoder::new(&packed[..])
                        .take(limit)
                        .read_to_end(&mut bytes),
                }
                .map_err(|_| {
                    GuestException::Raised("Ljava/io/IOException;", "bad compressed data")
                })?;
                self.spend(bytes.len(), "buffer budget")?;
                self.set(r, DATA, B(Arc::new(bytes)))?;
                self.set(r, AT, N(0))?;
                N(0)
            }
            ("Lokio/ForwardingSource;", "read", [r, sink, N(count), _]) => {
                let from = self.field(r, FROM, "source ended")?.clone();
                N(self.pull(&from, sink, usize::try_from(*count)?, depth)?)
            }
            ("Lokio/Okio;", "buffer", [of @ R(_)])
                if self.dex.find(&self.get(of)?.class, "read")?.is_some() =>
            {
                let out = self.stream("Lokio/Buffer;", vec![])?;
                self.set(&out, FROM, of.clone())?;
                out
            }
            (_, name, [r, rest @ ..]) if self.is_stream(r) => {
                return self.stream_call(name, r, rest, depth)
            }
            _ => return Ok(None),
        }))
    }
    fn stream_call(&mut self, name: &str, r: &V, rest: &[V], depth: usize) -> Result<Option<V>> {
        let wide = |name: &str| match name.as_bytes().get(name.find(char::is_uppercase)?)? {
            b'S' => Some(2),
            b'I' => Some(4),
            b'L' => Some(8),
            _ => None,
        };
        Ok(Some(match (name, rest) {
            ("exhausted", []) => N(!self.fill(r, 1, depth)? as i64),
            ("request", [N(count), _]) => N(self.fill(r, usize::try_from(*count)?, depth)? as i64),
            ("require", [N(count), _]) => {
                self.need(r, usize::try_from(*count)?, depth)?;
                N(0)
            }
            ("skip", [N(count), _]) => {
                self.take(r, usize::try_from(*count)?, depth)?;
                N(*count)
            }
            ("readByte", []) => N(self.take(r, 1, depth)?[0] as i8 as i64),
            (
                "readShort" | "readShortLe" | "readInt" | "readIntLe" | "readLong" | "readLongLe",
                [],
            ) => {
                let size = wide(&name[4..]).context("number width")?;
                let mut bytes = self.take(r, size, depth)?;
                if name.ends_with("Le") {
                    bytes.reverse();
                }
                let number = bytes.iter().fold(0u64, |n, b| n << 8 | *b as u64);
                let spare = 64 - 8 * size as u32;
                N(((number << spare) as i64) >> spare)
            }
            ("readByteArray" | "readByteString" | "readUtf8" | "readBytes", []) => {
                let bytes = self.read_all(r, depth)?;
                self.give(name, bytes)?
            }
            ("readByteArray" | "readByteString" | "readUtf8", [N(count), _]) => {
                let bytes = self.take(r, usize::try_from(*count)?, depth)?;
                self.give(name, bytes)?
            }
            ("toByteArray" | "snapshot" | "toString", []) => {
                let bytes = self.unread(r)?.to_vec();
                self.give(name, bytes)?
            }
            ("sha256", []) => {
                use sha2::{Digest, Sha256};
                let bytes = Sha256::digest(self.unread(r)?).to_vec();
                self.give("readByteString", bytes)?
            }
            ("size" | "available", []) => N(self.unread(r)?.len() as i64),
            ("getByte", [N(place), _]) => {
                let held = self.unread(r)?.get(usize::try_from(*place)?);
                N(*held.context("buffer offset")? as i8 as i64)
            }
            (
                "getBuffer" | "buffer" | "source" | "sink" | "inputStream" | "outputStream"
                | "emit",
                [],
            ) => r.clone(),
            ("flush" | "close", []) => N(0),
            ("clear", []) => {
                self.read_all(r, depth)?;
                N(0)
            }
            ("read", []) => match self.fill(r, 1, depth)? {
                true => N(self.take(r, 1, depth)?[0] as i64),
                false => N(-1),
            },
            ("read", [sink, N(count), _]) if self.is_stream(sink) => {
                N(self.pull(r, sink, usize::try_from(*count)?, depth)?)
            }
            ("read", [into @ R(_), range @ ..]) => {
                let (start, room) = match range {
                    [N(start), N(room)] => (usize::try_from(*start)?, usize::try_from(*room)?),
                    _ => (0, self.get(into)?.items.len()),
                };
                if room > 0 && !self.fill(r, 1, depth)? {
                    return Ok(Some(N(-1)));
                }
                let count = self.unread(r)?.len().min(room);
                let bytes = self.take(r, count, depth)?;
                let items = &mut self.edit(into)?.items;
                let slots = items.get_mut(start..start + count).context("byte range")?;
                for (slot, byte) in slots.iter_mut().zip(bytes) {
                    *slot = N(byte as i8 as i64);
                }
                N(count as i64)
            }
            ("write" | "writeByte", [N(byte)]) => {
                self.append(r, &[*byte as u8])?;
                r.clone()
            }
            (
                "writeShort" | "writeShortLe" | "writeInt" | "writeIntLe" | "writeLong"
                | "writeLongLe",
                [N(number), ..],
            ) => {
                let size = wide(&name[5..]).context("number width")?;
                let mut bytes = number.to_be_bytes()[8 - size..].to_vec();
                if name.ends_with("Le") {
                    bytes.reverse();
                }
                self.append(r, &bytes)?;
                r.clone()
            }
            ("writeUtf8", [S(text)]) => {
                self.append(r, text.as_bytes())?;
                r.clone()
            }
            ("write", [from, N(count), _]) if self.is_stream(from) => {
                let bytes = self.take(from, usize::try_from(*count)?, depth)?;
                self.append(r, &bytes)?;
                N(0)
            }
            ("write", [bytes @ R(_), range @ ..]) => {
                let bytes = self.byte_part(bytes, range)?;
                self.append(r, &bytes)?;
                r.clone()
            }
            ("writeAll", [from @ R(_)]) => {
                let mut total = 0;
                loop {
                    let moved = self.pull(from, r, SEGMENT, depth)?;
                    if moved < 0 {
                        break N(total);
                    }
                    total += moved;
                }
            }
            _ => return Ok(None),
        }))
    }
    /// Moves a cursor's window: what the package changed in the last one goes back into the buffer, and the bytes from
    /// `to` on, a segment at most, are laid out for it. One array serves every window of a buffer, so a long body costs one.
    fn window(&mut self, cursor: &V, to: Option<i64>) -> Result<i64> {
        let buffer = self
            .field(cursor, "buffer", "cursor without a buffer")?
            .clone();
        let held = &self.get(cursor)?.fields;
        if let (Some(array @ R(_)), Some(N(offset))) = (held.get(SEEN), held.get(OFFSET)) {
            let changed = self.bytes_of(array)?;
            let start = self.at(&buffer)? + usize::try_from(*offset)?;
            if let Some(B(data)) = self.edit(&buffer)?.fields.get_mut(DATA) {
                let kept = Arc::make_mut(data).get_mut(start..start + changed.len());
                kept.context("cursor range")?.copy_from_slice(&changed);
            }
        }
        let size = self.unread(&buffer)?.len();
        let place = to
            .and_then(|to| usize::try_from(to).ok())
            .filter(|to| *to < size);
        let Some(place) = place else {
            ensure!(to.is_none_or(|to| to == size as i64), "cursor offset");
            self.set(cursor, SEEN, N(0))?;
            self.set(cursor, OFFSET, N(to.unwrap_or(-1)))?;
            for edge in [START, END] {
                self.set(cursor, edge, N(-1))?;
            }
            return Ok(-1);
        };
        let part = &self.unread(&buffer)?[place..size.min(place + SEGMENT)];
        let part: Vec<V> = part.iter().map(|b| N(*b as i8 as i64)).collect();
        let array = match self.get(&buffer)?.fields.get(WINDOW) {
            Some(array) => array.clone(),
            None => {
                self.spend(SEGMENT * std::mem::size_of::<V>(), "buffer budget")?;
                let array = self.alloc("[B")?;
                self.set(&buffer, WINDOW, array.clone())?;
                array
            }
        };
        let length = part.len() as i64;
        self.edit(&array)?.items = part;
        self.set(cursor, SEEN, array)?;
        self.set(cursor, OFFSET, N(place as i64))?;
        self.set(cursor, START, N(0))?;
        self.set(cursor, END, N(length))?;
        Ok(length)
    }
}

pub fn declared_charset(kind: &str) -> Option<&str> {
    kind.split(';')
        .skip(1)
        .filter_map(|part| part.split_once('='))
        .find(|(key, _)| key.trim().eq_ignore_ascii_case("charset"))
        .map(|(_, label)| label.trim().trim_matches('"'))
}

pub fn encoding_for(label: &[u8]) -> Option<&'static encoding_rs::Encoding> {
    let korean = [&b"cp949"[..], b"ms949", b"x-windows-949"];
    if korean.iter().any(|name| label.eq_ignore_ascii_case(name)) {
        return Some(encoding_rs::EUC_KR);
    }
    encoding_rs::Encoding::for_label(label)
}
