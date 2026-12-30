use super::*;

impl Vm<'_> {
    pub(super) fn strings(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        let format_scalar = |v: i64| -> Result<String> {
            let kind = m.shorty.as_deref().and_then(|s| s.as_bytes().get(1));
            Ok(match kind {
                Some(b'F') => format!("{:?}", f32::from_bits(v as u32)),
                Some(b'D') => format!("{:?}", f64::from_bits(v as u64)),
                Some(b'Z') => (v != 0).to_string(),
                Some(b'C') => char::from_u32(v as u32)
                    .context("invalid character")?
                    .to_string(),
                Some(b'L') if v == 0 => "null".into(),
                _ => v.to_string(),
            })
        };
        match (class, &*m.name, args) {
            ("Ljava/nio/charset/Charset;", "forName", [S(name)]) => {
                let charset = self.alloc(class)?;
                self.set(&charset, "name", S(charset_name(name)?.into()))?;
                return Ok(charset);
            }
            ("Ljava/nio/charset/Charset;", "defaultCharset", []) => {
                return self.object(class, "name", S("UTF-8".into()))
            }
            ("Ljava/nio/charset/Charset;", "name" | "toString", [r]) => {
                return self.field(r, "name", "charset name").cloned()
            }
            ("Ljava/lang/String;", "getBytes", [S(text)]) => {
                self.spend(text.len() * std::mem::size_of::<V>(), "text limit")?;
                return self.byte_array("[B", text.as_bytes());
            }
            ("Ljava/lang/String;", "getBytes", [S(text), charset]) => {
                let data = self.encode_text(text, charset)?;
                self.spend(data.len() * std::mem::size_of::<V>(), "byte array budget")?;
                return self.collection("[B", data.iter().map(|n| N(*n as i8 as i64)).collect());
            }
            ("Ljava/lang/String;", "toCharArray", [S(text)]) => {
                let n = text.encode_utf16().count();
                self.spend(n * std::mem::size_of::<V>(), "array budget")?;
                return self.collection("[C", text.encode_utf16().map(|c| N(c.into())).collect());
            }
            ("Ljava/lang/String;", "valueOf", [array])
                if self.get(array).is_ok_and(|a| &*a.class == "[C") =>
            {
                let units = self
                    .get(array)?
                    .items
                    .iter()
                    .map(|n| n.num().map(|x| x as u16))
                    .collect::<Result<Vec<_>>>()?;
                let text = String::from_utf16_lossy(&units);
                return self.string(text);
            }
            ("Ljava/lang/String;", "valueOf", [N(n)] | [N(n), _]) => {
                return Ok(S(format_scalar(*n)?.into()))
            }
            ("Ljava/lang/String;", "format", [_, S(fmt), values] | [S(fmt), values]) => {
                let output = self.format_text(fmt, values, args, depth)?;
                return self.string(output);
            }
            ("Ljava/lang/String;", "equals", [s, other]) => return Ok(N((s == other) as i64)),
            ("Ljava/lang/String;", "getChars", [S(text), N(start), N(end), array, N(offset)]) => {
                let (start, end, offset) = (
                    usize::try_from(*start)?,
                    usize::try_from(*end)?,
                    usize::try_from(*offset)?,
                );
                let count = end.checked_sub(start).context("source range")?;
                ensure!(
                    &*self.get(array)?.class == "[C" && end <= text.len(),
                    "character range"
                );
                self.tick(1 + text.len() / 32, "character budget")?;
                ensure!(end <= text.encode_utf16().count(), "source range");
                let dest = self
                    .edit(array)?
                    .items
                    .get_mut(offset..offset.checked_add(count).context("destination range")?)
                    .context("destination range")?;
                for (slot, unit) in dest.iter_mut().zip(text.encode_utf16().skip(start)) {
                    *slot = N(unit.into());
                }
            }
            ("Ljava/lang/String;", "concat", [S(prefix), S(suffix)]) => {
                self.spend(prefix.len() + suffix.len(), "text limit")?;
                return Ok(S(format!("{prefix}{suffix}").into()));
            }
            ("Ljava/net/URLEncoder;", "encode", [S(input), encoding]) => {
                let data = self.encode_text(input, encoding)?;
                let encoded = url::form_urlencoded::byte_serialize(&data).collect::<String>();
                return self.string(encoded);
            }
            ("Landroid/util/Base64;", "encodeToString" | "encode", [array, N(flags)])
                if flags & !11 == 0 && &*self.get(array)?.class == "[B" =>
            {
                use base64::{engine::general_purpose::*, Engine};
                let bytes = self
                    .get(array)?
                    .items
                    .iter()
                    .map(|v| v.num().map(|n| n as u8))
                    .collect::<Result<Vec<_>>>()?;
                ensure!(bytes.len() <= 49152, "base64 limit");
                let mut text = match (flags & 8 != 0, flags & 1 != 0) {
                    (false, false) => STANDARD.encode(bytes),
                    (false, true) => STANDARD_NO_PAD.encode(bytes),
                    (true, false) => URL_SAFE.encode(bytes),
                    (true, true) => URL_SAFE_NO_PAD.encode(bytes),
                };
                if flags & 2 == 0 && !text.is_empty() {
                    // Android wraps at 76 characters and ends every line unless NO_WRAP is set.
                    text = text
                        .as_bytes()
                        .chunks(76)
                        .flat_map(|line| line.iter().copied().chain([b'\n']))
                        .map(char::from)
                        .collect();
                }
                self.spend(text.len() * std::mem::size_of::<V>(), "text limit")?;
                if &*m.name == "encode" {
                    return self.collection("[B", text.bytes().map(|b| N(b.into())).collect());
                }
                return Ok(S(text.into()));
            }
            (
                "Lkotlin/io/encoding/Base64;",
                "decode$default",
                [codec, S(text), N(0), _, N(mask), _],
            ) if mask & 6 == 6 => {
                let url = self.nullable(codec, "name")? == S("UrlSafe".into());
                let engine = &Member::host("Landroid/util/Base64;", "decode");
                return self.strings(engine, &[S(text.clone()), N(url as i64 * 8)], depth);
            }
            ("Lkotlin/io/encoding/Base64$Default;", "getUrlSafe", [_]) => {
                return self.constant("Lkotlin/io/encoding/Base64;", "UrlSafe")
            }
            ("Lkotlin/io/encoding/Base64;", "withPadding", [codec, option]) => {
                let made = self.with_fields(class, codec)?;
                self.set(
                    &made,
                    "padding",
                    self.field(option, "name", "padding")?.clone(),
                )?;
                return Ok(made);
            }
            ("Lkotlin/io/encoding/Base64;", "encode$default", [codec, bytes, _, _, N(mask), _])
                if mask & 6 == 6 =>
            {
                let url = self.nullable(codec, "name")? == S("UrlSafe".into());
                let bare = self.nullable(codec, "padding")? == S("ABSENT".into());
                let flags = N(2 | url as i64 * 8 | bare as i64);
                let engine = &Member::host("Landroid/util/Base64;", "encodeToString");
                return self.strings(engine, &[bytes.clone(), flags], depth);
            }
            ("Ljava/lang/String;", "compareTo", [a @ S(_), b @ S(_)]) => {
                return Ok(N(self.compare_values(a, b)?))
            }
            ("Ljava/lang/String;", "compareToIgnoreCase", [a @ S(_), b @ S(_)]) => {
                let fold = self.alloc(IGNORE_CASE)?;
                return Ok(N(self.host_compare(&fold, a, b)?));
            }
            ("Ljava/util/Base64;", name, []) => {
                let url = name.contains("Url");
                let kind = if name.ends_with("Decoder") {
                    "Ljava/util/Base64$Decoder;"
                } else {
                    "Ljava/util/Base64$Encoder;"
                };
                // Android's flags: 8 is the URL alphabet, 2 no line breaks, 1 no padding.
                return self.object(kind, "flags", N(2 | (url as i64 * 8)));
            }
            ("Ljava/util/Base64$Encoder;", "withoutPadding", [r]) => {
                let flags = self.field(r, "flags", "encoder")?.num()?;
                return self.object(class, "flags", N(flags | 1));
            }
            ("Ljava/util/Base64$Decoder;", "decode", [r, S(text)]) => {
                let flags = self.field(r, "flags", "decoder")?.clone();
                let engine = &Member::host("Landroid/util/Base64;", "decode");
                return self
                    .strings(engine, &[S(text.clone()), flags], depth)
                    .context(GuestException::Raised(
                        "Ljava/lang/IllegalArgumentException;",
                        "illegal base64 text",
                    ));
            }
            ("Ljava/util/Base64$Encoder;", "encodeToString" | "encode", [r, bytes]) => {
                let flags = self.field(r, "flags", "encoder")?.clone();
                let engine = &Member::host("Landroid/util/Base64;", m.name.clone());
                return self.strings(engine, &[bytes.clone(), flags], depth);
            }
            ("Landroid/util/Base64;", "decode", [S(text), N(flags)]) if flags & !15 == 0 => {
                use base64::{engine::general_purpose::*, Engine};
                ensure!(text.len() <= 65536, "base64 limit");
                let encoded = text
                    .bytes()
                    .filter(|b| !b.is_ascii_whitespace())
                    .collect::<Vec<_>>();
                let engine = match (flags & 8 != 0, encoded.ends_with(b"=")) {
                    (false, true) => STANDARD,
                    (false, false) => STANDARD_NO_PAD,
                    (true, true) => URL_SAFE,
                    (true, false) => URL_SAFE_NO_PAD,
                };
                let bytes = engine.decode(encoded)?;
                self.spend(bytes.len() * std::mem::size_of::<V>(), "byte array budget")?;
                return self
                    .collection("[B", bytes.into_iter().map(|b| N(b as i8 as i64)).collect());
            }
            (
                "Ljava/lang/CharSequence;" | "Ljava/lang/String;",
                "subSequence",
                [S(text), N(from), N(to)],
            ) => {
                let units = text.encode_utf16().collect::<Vec<_>>();
                let part = usize::try_from(*from)
                    .ok()
                    .zip(usize::try_from(*to).ok())
                    .and_then(|(from, to)| units.get(from..to))
                    .context("text range")?;
                return self.string(String::from_utf16_lossy(part));
            }
            ("Ljava/lang/CharSequence;", "length", [r @ R(_)])
                if &*self.get(r)?.class == "Ljava/lang/StringBuilder;" =>
            {
                return Ok(N(self.get(r)?.buffer.encode_utf16().count() as i64));
            }
            ("Ljava/lang/CharSequence;" | "Ljava/lang/String;", "length", [S(s)]) => {
                if let Some((prior, units)) = &self.utf16 {
                    if Arc::ptr_eq(prior, s) {
                        return Ok(N(units.len() as i64));
                    }
                }
                return Ok(N(s.encode_utf16().count() as i64));
            }
            ("Ljava/nio/charset/Charset;", "newEncoder", [charset]) => {
                let class = "Ljava/nio/charset/CharsetEncoder;";
                return self.object(class, "charset", charset.clone());
            }
            ("Ljava/nio/charset/CharsetEncoder;", "canEncode", [r, S(text)]) => {
                let charset = self.field(r, "charset", "encoder charset")?;
                return Ok(N(match self.charset_label(charset)? {
                    "US-ASCII" => text.is_ascii(),
                    "ISO-8859-1" => text.chars().all(|c| c <= '\u{ff}'),
                    _ => !self.charset(charset)?.encode(text).2,
                } as i64));
            }
            // Java trims every character up to the space, not only white space.
            ("Ljava/lang/String;", "trim", [S(text)]) => {
                return self.string(text.trim_matches(|c| c <= ' '));
            }
            ("Ljava/lang/String;", "isEmpty", [S(text)]) => return Ok(N(text.is_empty() as i64)),
            ("Ljava/lang/String;", "contains", [S(text), S(part)]) => {
                return Ok(N(text.contains(&**part) as i64));
            }
            ("Ljava/lang/String;", "equalsIgnoreCase", [S(text), other]) => {
                let same = matches!(other, S(other) if text.to_lowercase() == other.to_lowercase());
                return Ok(N(same as i64));
            }
            ("Ljava/lang/String;", "matches" | "split", [text, pattern]) => {
                let class = "Lkotlin/text/Regex;";
                let regex = self.object(class, "pattern", pattern.clone())?;
                let mut input = vec![regex, text.clone()];
                if &*m.name == "matches" {
                    return self.patterns(&Member::host(class, "matches"), &input, depth);
                }
                input.push(N(0));
                let parts = self.patterns(&Member::host(class, "split"), &input, depth)?;
                let mut parts = self.copy_items(&parts)?;
                // Java leaves the empty parts at the end out.
                while parts.len() > 1 && parts.last() == Some(&S("".into())) {
                    parts.pop();
                }
                return self.collection("[Ljava/lang/String;", parts);
            }
            ("Ljava/lang/String;", "indexOf", [S(text), sought, rest @ ..]) => {
                let text: Vec<u16> = text.encode_utf16().collect();
                let sought: Vec<u16> = match sought {
                    S(part) => part.encode_utf16().collect(),
                    N(c) => char::from_u32(u32::try_from(*c)?)
                        .map_or(vec![*c as u16], |c| c.to_string().encode_utf16().collect()),
                    _ => bail!("expected string"),
                };
                self.tick(text.len().div_ceil(32), "text limit")?;
                let from = rest.first().map_or(Ok(0), V::num)?.max(0) as usize;
                let from = from.min(text.len());
                let found = if sought.is_empty() {
                    Some(0)
                } else {
                    text[from..].windows(sought.len()).position(|w| w == sought)
                };
                return Ok(N(found.map_or(-1, |i| (from + i) as i64)));
            }
            ("Ljava/lang/String;" | "Ljava/lang/CharSequence;", "charAt", [S(text), N(i)]) => {
                let i = usize::try_from(*i)?;
                if text.len() < 256 {
                    self.tick(i.min(text.len()) / 8, "text limit")?;
                    return Ok(N(text
                        .encode_utf16()
                        .nth(i)
                        .context("character index")?
                        .into()));
                }
                if !self
                    .utf16
                    .as_ref()
                    .is_some_and(|(prior, _)| Arc::ptr_eq(prior, text))
                {
                    // charAt indexes UTF-16 units: bill one conversion per buffer and keep at most one index per VM.
                    self.tick(text.len() / 8, "text limit")?;
                    self.spend(text.len() * 2, "UTF-16 limit")?;
                    self.utf16 = Some((text.clone(), text.encode_utf16().collect()));
                }
                let (_, units) = self.utf16.as_ref().context("UTF-16 cache")?;
                return Ok(N((*units.get(i).context("character index")?).into()));
            }
            ("Ljava/text/Collator;", "compare", [_, S(a), S(b)]) => return Ok(N(collate(a, b))),
            ("Ljava/text/Collator;", "getInstance", [locale]) => {
                return self.object(class, "locale", locale.clone());
            }
            ("Ljava/text/Normalizer;", "normalize", [S(text), form]) => {
                use unicode_normalization::UnicodeNormalization;
                self.tick(text.len(), "normalization limit")?;
                let result: String = match self.field(form, "name", "normalizer form")?.text()? {
                    "NFC" => text.nfc().collect(),
                    "NFD" => text.nfd().collect(),
                    "NFKC" => text.nfkc().collect(),
                    "NFKD" => text.nfkd().collect(),
                    _ => bail!("unsupported normalizer form"),
                };
                self.spend(result.len(), "normalization limit")?;
                return Ok(S(result.into()));
            }
            ("Ljava/lang/StringBuilder;", "length", [r]) => {
                return Ok(N(self.get(r)?.buffer.encode_utf16().count() as i64));
            }
            ("Ljava/lang/String;", "substring", [S(text), N(start), end @ ..]) => {
                let units: Vec<_> = text.encode_utf16().collect();
                let stop = if let Some(last) = end.first() {
                    last.num()? as usize
                } else {
                    units.len()
                };
                let out = String::from_utf16(
                    units
                        .get(*start as usize..stop)
                        .context("substring bounds")?,
                )?;
                return self.string(out);
            }
            ("Ljava/lang/String;", "toLowerCase" | "toUpperCase", [S(text), ..]) => {
                let result = if &*m.name == "toLowerCase" {
                    text.to_lowercase()
                } else {
                    text.to_uppercase()
                };
                return self.string(result);
            }
            ("Ljava/lang/StringBuilder;", "<init>", [r, N(capacity)])
                if m.shorty.as_deref() == Some("VI") =>
            {
                // Capacity is a hint. Charge individual appends as they grow the buffer.
                ensure!(*capacity >= 0, "negative capacity");
                self.edit(r)?.buffer.clear();
            }
            ("Ljava/lang/StringBuilder;", "insert", [r, N(at), N(c)])
                if m.shorty.as_deref() == Some("LIC") =>
            {
                let ch = char::from_u32(*c as u32).context("invalid character")?;
                let text = &mut self.edit(r)?.buffer;
                let mut left = usize::try_from(*at)?;
                let mut place = 0;
                for c in text.chars() {
                    if left == 0 {
                        break;
                    }
                    left = left.checked_sub(c.len_utf16()).context("text index")?;
                    place += c.len_utf8();
                }
                ensure!(left == 0, "text index");
                text.insert(place, ch);
                return Ok(r.clone());
            }
            (
                "Ljava/lang/StringBuilder;" | "Ljava/lang/Appendable;",
                "append",
                [r, v] | [r, v, _],
            ) => {
                let value = match v {
                    S(s) => s.to_string(),
                    N(n) => format_scalar(*n)?,
                    _ => self.text_of(v, depth)?,
                };
                self.spend(value.len(), "text limit")?;
                let limit = self.text_room();
                let buf = &mut self.edit(r)?.buffer;
                ensure!(buf.len() + value.len() <= limit, "string limit");
                buf.push_str(&value);
                return Ok(r.clone());
            }
            ("Ljava/lang/StringBuilder;", "toString", [r]) => {
                self.spend(self.get(r)?.buffer.len(), "text limit")?;
                return Ok(S(self.get(r)?.buffer.as_str().into()));
            }
            ("Landroid/text/TextUtils;", "isEmpty", [v]) => {
                return Ok(N((*v == N(0) || v.text()?.is_empty()) as i64))
            }
            ("Ljava/lang/String;", "valueOf", [v @ R(_)])
                if &*self.get(v)?.class == "Lokhttp3/HttpUrl;" =>
            {
                return self.field(v, "url", "URL").cloned()
            }
            ("Ljava/lang/String;", "valueOf", [v @ (S(_) | R(_))]) => {
                let class = "Ljava/lang/StringBuilder;";
                let buffer = self.alloc(class)?;
                self.strings(
                    &Member::host(class, "append"),
                    &[buffer.clone(), v.clone()],
                    depth,
                )?;
                return self.strings(&Member::host(class, "toString"), &[buffer], depth);
            }
            ("Ljava/net/URLDecoder;", "decode", [S(text), _]) => {
                let plain = text.replace('+', " ");
                let out = percent_encoding::percent_decode_str(&plain).decode_utf8_lossy();
                return self.string(out);
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }

    /// What `String.valueOf` makes of a value.
    pub(super) fn text_of(&mut self, v: &V, depth: usize) -> Result<String> {
        ensure!(depth < DEPTH, "text depth");
        let class = match v {
            S(text) => return Ok(text.to_string()),
            N(0) => return Ok("null".into()),
            N(_) => bail!("expected string"),
            _ => self.get(v)?.class.clone(),
        };
        let bits = self.get(v)?.fields.get("value").and_then(|n| n.num().ok());
        let boxed = class.strip_prefix("Ljava/lang/").zip(bits);
        if let Some((kind, n)) = boxed {
            return Ok(match kind {
                "Boolean;" => (n != 0).to_string(),
                "Float;" => format!("{:?}", f32::from_bits(n as u32)),
                "Double;" => format!("{:?}", f64::from_bits(n as u64)),
                "Character;" => String::from_utf16_lossy(&[n as u16]),
                _ => n.to_string(),
            });
        }
        let args = std::slice::from_ref(v);
        if let Some((unit, f)) = self.dex.find(&class, "toString")? {
            let text = self.execute(unit, f, args, depth + 1)?;
            return Ok(text.text()?.to_owned());
        }
        if self.dex.derives(&class, "Ljava/lang/Enum;") {
            return Ok(self.field(v, "name", "enum name")?.text()?.to_owned());
        }
        let (owner, name) = match &*class {
            "Lorg/jsoup/nodes/Element;" => (&*class, "outerHtml"),
            "Lorg/jsoup/nodes/Document;" => (&*class, "html"),
            "Ljava/util/List;"
            | "Ljava/util/ArrayList;"
            | "Ljava/util/Set;"
            | "Ljava/util/HashSet;"
            | "Ljava/util/LinkedHashSet;" => ("Ljava/lang/Object;", "toString"),
            _ => (&*class, "toString"),
        };
        let text = self.host(&Member::host(owner, name), args, depth + 1)?;
        Ok(text.text()?.to_owned())
    }

    fn format_text(&mut self, fmt: &str, values: &V, args: &[V], depth: usize) -> Result<String> {
        let values = self.copy_items(values)?;
        let mut output = String::new();
        let (mut rest, mut next) = (fmt, 0);
        while let Some((plain, tail)) = rest.split_once('%') {
            output.push_str(plain);
            let end = tail
                .find(|c: char| c.is_ascii_alphabetic() || c == '%')
                .context("unsupported string format")?;
            let kind = tail.as_bytes()[end];
            let mut spec = &tail[..end];
            rest = &tail[end + 1..];
            if matches!(kind, b'%' | b'n') {
                output.push(if kind == b'n' { '\n' } else { '%' });
                continue;
            }
            let index = match spec.split_once('$') {
                Some((at, tail)) => {
                    spec = tail;
                    at.parse::<usize>()?
                        .checked_sub(1)
                        .context("format index")?
                }
                None => {
                    next += 1;
                    next - 1
                }
            };
            let arg = values.get(index).context("missing argument")?;
            let sized = spec.trim_start_matches(['-', '0', ',', '+']);
            let flags = &spec[..spec.len() - sized.len()];
            let (width, precision) = sized.split_once('.').unwrap_or((sized, ""));
            let size = |text: &str| match text {
                "" => Ok(None),
                _ => text
                    .parse::<usize>()
                    .map(Some)
                    .context("unsupported string format"),
            };
            let (width, precision) = (size(width)?.unwrap_or(0), size(precision)?);
            ensure!(width <= 128, "format width");
            let mut text = match kind {
                b's' => {
                    let text = self.text_of(arg, depth)?;
                    precision.map_or(text.clone(), |n| text.chars().take(n).collect())
                }
                _ if *arg == N(0) => "null".into(),
                b'd' | b'x' | b'X' => {
                    let n = self.field(arg, "value", "format integer")?.num()?;
                    let bits = match &*self.get(arg)?.class {
                        "Ljava/lang/Byte;" => n as u8 as u64,
                        "Ljava/lang/Long;" => n as u64,
                        _ => n as u32 as u64,
                    };
                    match kind {
                        b'd' => n.to_string(),
                        b'x' => format!("{bits:x}"),
                        _ => format!("{bits:X}"),
                    }
                }
                b'f' => {
                    let locale = match args {
                        [locale @ R(_), _, _] => self.field(locale, "name", "locale")?.text()?,
                        _ => "",
                    };
                    ensure!(
                        matches!(locale, "" | "US" | "ROOT" | "en" | "ENGLISH"),
                        "unsupported number locale"
                    );
                    let bits = self.field(arg, "value", "missing number")?.num()?;
                    let x = match &*self.get(arg)?.class {
                        "Ljava/lang/Float;" => f64::from(f32::from_bits(bits as u32)),
                        "Ljava/lang/Double;" => f64::from_bits(bits as u64),
                        _ => bail!("expected floating point"),
                    };
                    let precision = precision.unwrap_or(6);
                    ensure!(precision <= 9, "unsupported number format");
                    crate::decimal::plain(&x.to_string(), Some(precision as i64), false)?
                }
                _ => bail!("unsupported string format"),
            };
            if flags.contains(',') {
                text = grouped(&text);
            }
            if flags.contains('+') && !text.starts_with('-') {
                text.insert(0, '+');
            }
            let missing = width.saturating_sub(text.chars().count());
            if flags.contains('-') {
                text.push_str(&" ".repeat(missing));
            } else if flags.contains('0') {
                let sign = text.starts_with(['-', '+']) as usize;
                text.insert_str(sign, &"0".repeat(missing));
            } else {
                text.insert_str(0, &" ".repeat(missing));
            }
            output.push_str(&text);
            ensure!(output.len() <= 16384, "formatted text limit");
        }
        output.push_str(rest);
        Ok(output)
    }
}

/// A number with a comma between each three digits before its point.
pub(super) fn grouped(text: &str) -> String {
    let whole = text.find('.').unwrap_or(text.len());
    let mut out = String::new();
    for (at, c) in text.char_indices() {
        if at > 0 && at < whole && (whole - at) % 3 == 0 && !out.ends_with('-') {
            out.push(',');
        }
        out.push(c);
    }
    out
}
