use super::*;

impl Vm<'_> {
    pub(super) fn kotlin_text(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            (
                "Lkotlin/text/StringsKt;",
                "replace$default",
                [S(text), N(old), N(new), N(ignore), N(mask), _],
            ) if *ignore == 0 || mask & 4 != 0 => {
                let old = char::from_u32(*old as u32).context("invalid character")?;
                let new = char::from_u32(*new as u32)
                    .context("invalid character")?
                    .to_string();
                let count = text.matches(old).count();
                let size = text.len() - old.len_utf8() * count + new.len() * count;
                self.spend(size, "text limit")?;
                return Ok(S(text.replace(old, &new).into()));
            }
            ("Lkotlin/text/StringsKt;", "getLastIndex", [r]) => {
                let text = match r {
                    S(text) => text,
                    _ => self.get(r)?.buffer.as_str(),
                };
                return Ok(N(text.encode_utf16().count() as i64 - 1));
            }
            ("Lkotlin/text/HexExtensionsKt;", "toHexString$default", [bytes, N(0), ..]) => {
                let bytes = self.get(bytes)?.items.iter();
                let text = bytes.map(|b| Ok(format!("{:02x}", b.num()? as u8)));
                let text = text.collect::<Result<String>>()?;
                return self.string(text);
            }
            ("Lkotlin/text/StringsKt;", "equals$default", [a, b, N(fold), N(mask), _]) => {
                let fold = *fold != 0 && mask & 2 == 0;
                return Ok(N(match (a, b) {
                    (S(a), S(b)) if fold => a.to_lowercase() == b.to_lowercase(),
                    _ => a == b,
                } as i64));
            }
            ("Lkotlin/text/StringsKt;", "takeLast", [S(text), N(count)]) => {
                ensure!(*count >= 0, "negative count");
                let units = text.encode_utf16().collect::<Vec<_>>();
                let start = units.len().saturating_sub(*count as usize);
                return self.string(String::from_utf16_lossy(&units[start..]));
            }
            ("Lkotlin/text/StringsKt;", "toList", [S(text)]) => {
                let units = text.encode_utf16().collect::<Vec<_>>();
                ensure!(units.len() <= self.text_room(), "list limit");
                let list = self.alloc("Ljava/util/ArrayList;")?;
                for unit in units {
                    let unit = self.object("Ljava/lang/Character;", "value", N(unit.into()))?;
                    self.edit(&list)?.items.push(unit);
                }
                return Ok(list);
            }
            ("Lkotlin/text/StringsKt;", "getIndices", [text]) => {
                let last = Member::host("Lkotlin/text/StringsKt;", "getLastIndex");
                let count = self
                    .kotlin_text(&last, std::slice::from_ref(text), depth)?
                    .num()?
                    + 1;
                let until = Member::host("Lkotlin/ranges/RangesKt;", "until");
                return self.collections(&until, &[N(0), N(count)], depth);
            }
            ("Lkotlin/text/StringsKt;", "encodeToByteArray", [S(text)]) => {
                self.spend(text.len() * std::mem::size_of::<V>(), "byte array budget")?;
                return self.collection("[B", text.bytes().map(|v| N(v as i8 as i64)).collect());
            }
            ("Lkotlin/text/StringsKt;", "first", [S(s)]) => {
                return Ok(N(s.encode_utf16().next().context("empty string")? as i64))
            }
            ("Lkotlin/text/StringsKt;", "last", [S(s)]) => {
                let last = s.encode_utf16().last().ok_or(GuestException::Raised(
                    "Ljava/util/NoSuchElementException;",
                    "Char sequence is empty.",
                ))?;
                return Ok(N(last.into()));
            }
            ("Lkotlin/text/StringsKt;", "concatToString", [chars]) => {
                let units = self
                    .get(chars)?
                    .items
                    .iter()
                    .map(|c| c.num().map(|c| c as u16));
                return self.string(String::from_utf16_lossy(
                    &units.collect::<Result<Vec<_>>>()?,
                ));
            }
            ("Lkotlin/text/StringsKt;", "firstOrNull" | "lastOrNull", [S(s)]) => {
                let mut units = s.encode_utf16();
                let unit = if &*m.name == "lastOrNull" {
                    units.last()
                } else {
                    units.next()
                };
                let Some(c) = unit else {
                    return Ok(N(0));
                };
                return self.object("Ljava/lang/Character;", "value", N(c.into()));
            }
            ("Lkotlin/text/CharsKt;", "uppercase", [N(c), locale]) => {
                let ch = char::from_u32(*c as u32).context("invalid character")?;
                let lang = self
                    .get(locale)?
                    .fields
                    .get("name")
                    .and_then(|v| v.text().ok())
                    .unwrap_or("");
                if ch == 'i' && matches!(lang, "tr" | "az") {
                    return Ok(S("İ".into()));
                }
                return Ok(S(ch.to_uppercase().to_string().into()));
            }
            ("Lkotlin/text/CharsKt;", "isWhitespace", [N(c)]) => {
                // Half of a surrogate pair is no character of its own.
                return Ok(N(
                    char::from_u32(*c as u32).is_some_and(char::is_whitespace) as i64,
                ));
            }
            ("Lkotlin/text/CharsKt;", "titlecase", [N(c), _]) => {
                let ch = char::from_u32(*c as u32).context("invalid char")?;
                return Ok(S(ch.to_uppercase().to_string().into()));
            }
            (
                "Lkotlin/text/StringsKt;",
                "replace$default",
                [S(text), S(old), S(new), N(0), _, _],
            ) => {
                let count = text.matches(&**old).count();
                let len = text.len() - old.len() * count
                    + new.len().checked_mul(count).context("text limit")?;
                self.spend(len, "text limit")?;
                return Ok(S(text.replace(&**old, new).into()));
            }
            (
                "Lkotlin/text/StringsKt;",
                "replaceFirst$default",
                [S(text), S(old), S(new), N(ignore), N(mask), _],
            ) if *ignore == 0 || mask & 4 != 0 => {
                return self.string(text.replacen(&**old, new, 1));
            }
            ("Lkotlin/text/StringsKt;", "random", [S(text), rng]) => {
                let units = text.encode_utf16().map(|unit| N(unit.into())).collect();
                let units = self.collection("[C", units)?;
                let pick = Member::host("Lkotlin/collections/ArraysKt;", "random");
                return self.collections(&pick, &[units, rng.clone()], depth);
            }
            ("Lkotlin/text/StringsKt;", "chunked", [S(text), N(width)]) if *width > 0 => {
                let units: Vec<_> = text.encode_utf16().collect();
                let parts = units.chunks(*width as usize);
                let size = parts.len() * std::mem::size_of::<V>() + text.len();
                self.spend(size, "list budget")?;
                let parts = parts.map(|part| S(String::from_utf16_lossy(part).into()));
                return self.collection("Ljava/util/ArrayList;", parts.collect());
            }
            ("Lkotlin/text/StringsKt;", "decodeToString", [array])
                if &*self.get(array)?.class == "[B" =>
            {
                let bytes = self.get(array)?.items.iter().map(|v| Ok(v.num()? as u8));
                let bytes = bytes.collect::<Result<Vec<_>>>()?;
                return self.string(String::from_utf8_lossy(&bytes).into_owned());
            }
            ("Lkotlin/text/StringsKt;", "toLongOrNull", [S(s)]) => {
                let Ok(n) = s.parse::<i64>() else {
                    return Ok(N(0));
                };
                return self.object("Ljava/lang/Long;", "value", N(n));
            }
            ("Lkotlin/text/StringsKt;", "toIntOrNull", [S(s), radix @ ..]) => {
                let radix = radix.first().unwrap_or(&N(10)).num()?;
                ensure!((2..=36).contains(&radix), "number radix");
                let Ok(value) = i32::from_str_radix(s, radix as u32) else {
                    return Ok(N(0));
                };
                return self.object("Ljava/lang/Integer;", "value", N(value.into()));
            }
            (
                "Lkotlin/text/StringsKt;",
                "indexOf$default" | "lastIndexOf$default",
                [S(text), needle, N(start), N(ignore), N(mask), _],
            ) => {
                let hay = text.encode_utf16().collect::<Vec<_>>();
                let query = match needle {
                    S(s) => s.encode_utf16().collect::<Vec<_>>(),
                    N(c) => vec![*c as u16],
                    _ => bail!("bad indexOf needle"),
                };
                let back = m.name.starts_with("last");
                let start = if mask & 2 != 0 {
                    if back {
                        hay.len() as i64 - 1
                    } else {
                        0
                    }
                } else {
                    *start
                };
                if back && start < 0 {
                    return Ok(N(-1));
                }
                let at = (start.max(0) as usize).min(hay.len());
                if query.is_empty() {
                    return Ok(N(at as i64));
                }
                let fold = *ignore != 0 && mask & 4 == 0;
                let equal = |a: u16, b: u16| -> bool {
                    a == b
                        || fold
                            && char::from_u32(a as u32)
                                .zip(char::from_u32(b as u32))
                                .is_some_and(|(a, b)| {
                                    a.to_uppercase().eq(b.to_uppercase())
                                        || a.to_lowercase().eq(b.to_lowercase())
                                })
                };
                for step in 0..=hay.len() {
                    let i = if back {
                        let Some(i) = at.checked_sub(step) else { break };
                        i
                    } else {
                        at + step
                    };
                    let Some(part) = hay.get(i..i + query.len()) else {
                        if back {
                            continue;
                        } else {
                            break;
                        }
                    };
                    self.tick(query.len(), "indexOf budget")?;
                    if part.iter().zip(query.iter()).all(|(a, b)| equal(*a, *b)) {
                        return Ok(N(i as i64));
                    }
                }
                return Ok(N(-1));
            }
            ("Lkotlin/text/StringsKt;", "lines" | "lineSequence", [S(text)]) => {
                self.spend(text.len(), "lines budget")?;
                let list = self.alloc("Ljava/util/ArrayList;")?;
                let text = text.replace("\r\n", "\n");
                let mut lines = vec![];
                for v in text.split(['\n', '\r']) {
                    ensure!(lines.len() < self.room(4096), "line limit");
                    lines.push(S(v.into()));
                }
                self.edit(&list)?.items = lines;
                return Ok(list);
            }
            ("Lkotlin/text/StringsKt;", "contains$default", [S(text), N(ch), N(ignore), _, _]) => {
                let c = *ch as u16;
                if *ignore == 0 {
                    return Ok(N(text.encode_utf16().any(|n| n == c) as i64));
                }
                let needle = char::from_u32(c.into()).context("invalid character")?;
                return Ok(N(text
                    .chars()
                    .any(|item| item.to_lowercase().eq(needle.to_lowercase()))
                    as i64));
            }
            ("Lkotlin/text/StringsKt;", "contains$default", [S(text), S(sub), N(ignore), _, _]) => {
                return Ok(N(if *ignore == 0 {
                    text.contains(&**sub)
                } else {
                    text.to_lowercase().contains(&sub.to_lowercase())
                } as i64))
            }
            ("Lkotlin/text/StringsKt;", "equals", [a, b, N(ignore)]) => {
                let same = if *a == N(0) || *b == N(0) || *ignore == 0 {
                    a == b
                } else {
                    let (a, b) = (a.text()?, b.text()?);
                    self.tick(1 + a.len().min(b.len()) / 32, "comparison limit")?;
                    // JVM equalsIgnoreCase applies single-character mappings, not full case folding.
                    let fold = |c: char| {
                        let mut upper = c.to_uppercase();
                        let first = upper.next().unwrap_or(c);
                        let upper = if upper.next().is_none() { first } else { c };
                        upper.to_lowercase().next().unwrap_or(upper)
                    };
                    a.chars().map(fold).eq(b.chars().map(fold))
                };
                return Ok(N(same as i64));
            }

            ("Lkotlin/text/StringsKt;", "contains", [S(s), S(part), N(ignore)]) => {
                let yes = if *ignore != 0 {
                    s.to_lowercase().contains(&part.to_lowercase())
                } else {
                    s.contains(&**part)
                };
                return Ok(N(yes as i64));
            }
            (
                "Lkotlin/text/StringsKt;",
                "replaceAfterLast$default",
                [S(text), S(delim), S(new), fallback, N(mask), _],
            ) => {
                if let Some((head, _)) = text.rsplit_once(&**delim) {
                    self.spend(head.len() + delim.len() + new.len(), "text limit")?;
                    return Ok(S(format!("{head}{delim}{new}").into()));
                }
                return Ok(if mask & 4 != 0 {
                    S(text.clone())
                } else {
                    fallback.clone()
                });
            }
            ("Lkotlin/text/CharsKt;", "digitToInt", [N(c), radix @ ..]) => {
                let radix = radix.first().map_or(Ok(10), V::num)?;
                ensure!((2..=36).contains(&radix), "radix range");
                let digit = char::from_u32(*c as u32).and_then(|c| c.to_digit(radix as u32));
                return Ok(N(digit
                    .context(GuestException::Raised(
                        "Ljava/lang/IllegalArgumentException;",
                        "not a digit",
                    ))?
                    .into()));
            }
            ("Lkotlin/text/CharsKt;", "checkRadix", [N(radix)]) => {
                ensure!((2..=36).contains(radix), "radix range");
                return Ok(N(*radix));
            }
            ("Lkotlin/text/StringsKt;", "padStart" | "padEnd", [S(text), N(width), N(fill)]) => {
                let missing = usize::try_from(*width)?.saturating_sub(text.encode_utf16().count());
                self.spend(missing.checked_mul(4).context("pad size")?, "text limit")?;
                let fill = char::from_u32(*fill as u32).context("pad character")?;
                let fill = String::from(fill).repeat(missing);
                return Ok(S(if &*m.name == "padStart" {
                    format!("{fill}{text}")
                } else {
                    format!("{text}{fill}")
                }
                .into()));
            }
            ("Lkotlin/text/StringsKt;", "repeat", [S(text), N(count)]) => {
                let n = usize::try_from(*count)?;
                let size = text.len().checked_mul(n).context("repeat size")?;
                self.spend(size, "text limit")?;
                return Ok(S(if text.is_empty() {
                    "".into()
                } else {
                    text.repeat(n).into()
                }));
            }
            ("Lkotlin/text/StringsKt;", "reversed", [S(text)]) => {
                let mut units = text.encode_utf16().collect::<Vec<_>>();
                units.reverse();
                self.spend(text.len(), "text limit")?;
                return Ok(S(String::from_utf16_lossy(&units).into()));
            }

            ("Lkotlin/text/StringsKt;", "removeSurrounding", [S(text), S(before), S(after)]) => {
                return Ok(match text.strip_prefix(&**before) {
                    Some(rest) if rest.ends_with(&**after) => {
                        self.spend(rest.len(), "text limit")?;
                        S(rest[..rest.len() - after.len()].into())
                    }
                    _ => args[0].clone(),
                });
            }
            ("Lkotlin/text/StringsKt;", "removeSurrounding", [S(text), S(delim)]) => {
                if let Some(inner) = text
                    .strip_prefix(&**delim)
                    .and_then(|s| s.strip_suffix(&**delim))
                {
                    return self.string(inner);
                }
                return Ok(S(text.clone()));
            }
            ("Lkotlin/text/StringsKt;", "isBlank", [r @ R(_)])
                if &*self.get(r)?.class == "Ljava/lang/StringBuilder;" =>
            {
                return Ok(N(self.get(r)?.buffer.trim().is_empty() as i64));
            }
            ("Lkotlin/text/StringsKt;", "append", [r, items]) => {
                let parts = self.copy_items(items)?;
                for v in parts {
                    let text = self.text_of(&v, depth)?;
                    self.spend(text.len(), "text budget")?;
                    let limit = self.text_room();
                    let buf = &mut self.edit(r)?.buffer;
                    ensure!(buf.len() + text.len() <= limit, "string limit");
                    buf.push_str(&text);
                }
                return Ok(r.clone());
            }
            ("Lkotlin/text/StringsKt;", "isBlank", [S(text)]) => {
                return Ok(N(text.trim().is_empty() as i64))
            }
            ("Lkotlin/text/StringsKt;", "trimStart" | "trimEnd" | "trim", [S(text), chars]) => {
                let set = self
                    .get(chars)?
                    .items
                    .iter()
                    .map(|v| char::from_u32(v.num()? as u32).context("invalid character"))
                    .collect::<Result<Vec<_>>>()?;
                ensure!(set.len() <= 64, "character set limit");
                self.spend(text.len(), "text limit")?;
                let trimmed = match &*m.name {
                    "trim" => text.trim_matches(set.as_slice()),
                    "trimEnd" => text.trim_end_matches(set.as_slice()),
                    _ => text.trim_start_matches(set.as_slice()),
                };
                return Ok(S(trimmed.into()));
            }
            ("Lkotlin/text/StringsKt;", "trimEnd" | "trimStart" | "trim", [S(text)]) => {
                self.spend(text.len(), "text limit")?;
                return Ok(S(match &*m.name {
                    "trim" => text.trim(),
                    "trimEnd" => text.trim_end(),
                    _ => text.trim_start(),
                }
                .into()));
            }
            ("Lkotlin/text/StringsKt;", "trimIndent", [S(text)]) => {
                self.spend(text.len(), "text limit")?;
                let lines = text.lines().collect::<Vec<_>>();
                let margin = lines
                    .iter()
                    .filter(|s| !s.trim().is_empty())
                    .map(|s| s.chars().take_while(|c| c.is_whitespace()).count())
                    .min()
                    .unwrap_or_default();
                let value = lines
                    .iter()
                    .enumerate()
                    .filter(|(i, line)| {
                        !line.trim().is_empty() || (*i != 0 && i + 1 != lines.len())
                    })
                    .map(|(_, line)| line.chars().skip(margin).collect::<String>())
                    .collect::<Vec<_>>()
                    .join("\n");
                return Ok(S(value.into()));
            }
            (
                "Lkotlin/text/StringsKt;",
                "substringAfter$default"
                | "substringBefore$default"
                | "substringAfterLast$default"
                | "substringBeforeLast$default",
                [S(text), delim, fallback, N(_), _],
            )
            | (
                "Lkotlin/text/StringsKt;",
                "substringAfter" | "substringBefore" | "substringBeforeLast" | "substringAfterLast",
                [S(text), delim, fallback],
            ) => {
                let mask = if args.len() == 5 { args[3].num()? } else { 0 };
                let needle = match delim {
                    S(s) => s.to_string(),
                    N(n) => char::from_u32(*n as u32)
                        .context("bad delimiter")?
                        .to_string(),
                    _ => bail!("invalid delimiter"),
                };
                let part = match m.name.trim_end_matches("$default") {
                    "substringAfter" => text.split_once(&needle).map(|s| s.1),
                    "substringBefore" => text.split_once(&needle).map(|s| s.0),
                    "substringBeforeLast" => text.rsplit_once(&needle).map(|s| s.0),
                    _ => text.rsplit_once(&needle).map(|s| s.1),
                };
                if let Some(value) = part {
                    return self.string(value);
                }
                return Ok(if mask & 2 != 0 {
                    S(text.clone())
                } else {
                    fallback.clone()
                });
            }
            ("Lkotlin/text/StringsKt;", "toDoubleOrNull", [S(text)]) => {
                let Ok(f) = text.trim().parse::<f64>() else {
                    return Ok(N(0));
                };
                return self.object("Ljava/lang/Double;", "value", N(f.to_bits() as i64));
            }
            ("Lkotlin/text/StringsKt;", "toFloatOrNull", [S(text)]) => {
                let Ok(f) = text.trim().parse::<f32>() else {
                    return Ok(N(0));
                };
                return self.object("Ljava/lang/Float;", "value", N(f.to_bits() as i64));
            }
            ("Lkotlin/text/StringsKt;", "removePrefix", [S(text), S(prefix)]) => {
                let out = text.strip_prefix(&**prefix).unwrap_or(text);
                return self.string(out);
            }
            ("Lkotlin/text/StringsKt;", "take" | "drop" | "dropLast", [S(text), N(count)]) => {
                let n = usize::try_from(*count).context("negative character count")?;
                self.spend(text.len() * 3, "text limit")?;
                let units = text.encode_utf16();
                let part: Vec<_> = match &*m.name {
                    "take" => units.take(n).collect(),
                    "drop" => units.skip(n).collect(),
                    _ => units
                        .clone()
                        .take(units.count().saturating_sub(n))
                        .collect(),
                };
                return Ok(S(String::from_utf16_lossy(&part).into()));
            }
            ("Lkotlin/text/StringsKt;", "startsWith" | "endsWith", [S(text), N(ch), N(ignore)])
            | (
                "Lkotlin/text/StringsKt;",
                "startsWith$default" | "endsWith$default",
                [S(text), N(ch), N(ignore), _, _],
            ) if matches!(m.shorty.as_deref(), Some("ZLCZ" | "ZLCZIL")) => {
                let ignore = *ignore != 0 && !matches!(args.get(3), Some(N(mask)) if mask & 2 != 0);
                let edge = if m.name.starts_with("starts") {
                    text.encode_utf16().next()
                } else {
                    text.chars()
                        .next_back()
                        .map(|c| *c.encode_utf16(&mut [0; 2]).last().unwrap())
                };
                let matches = edge.is_some_and(|unit| {
                    unit == *ch as u16 || ignore && matches!(
                        (char::from_u32(unit.into()), char::from_u32(*ch as u16 as u32)),
                        (Some(a), Some(b)) if a.to_uppercase().eq(b.to_uppercase()) || a.to_lowercase().eq(b.to_lowercase())
                    )
                });
                return Ok(N(matches as i64));
            }
            (
                "Lkotlin/text/StringsKt;",
                "startsWith" | "endsWith",
                [S(text), S(lit), N(ignore)],
            )
            | (
                "Lkotlin/text/StringsKt;",
                "startsWith$default" | "endsWith$default",
                [S(text), S(lit), N(ignore), _, _],
            ) => {
                let cmp = |s: &str, v: &str| {
                    if m.name.starts_with("starts") {
                        s.starts_with(v)
                    } else {
                        s.ends_with(v)
                    }
                };
                return Ok(N(
                    if *ignore == 0 || matches!(args.get(3), Some(N(mask)) if mask & 2 != 0) {
                        cmp(text, lit)
                    } else {
                        cmp(&text.to_lowercase(), &lit.to_lowercase())
                    } as i64,
                ));
            }
            ("Lkotlin/text/StringsKt;", "removeSuffix", [S(text), S(suffix)]) => {
                let out = text.strip_suffix(&**suffix).unwrap_or(text);
                return self.string(out);
            }
            (
                "Lkotlin/text/StringsKt;",
                "split$default",
                [S(text), delims, N(0), N(limit), _, _],
            ) => {
                let ds = self
                    .get(delims)?
                    .items
                    .iter()
                    .map(|v| match v {
                        S(d) => Ok(d.clone()),
                        N(c) => Ok(char::from_u32(*c as u32)
                            .context("bad delimiter")?
                            .to_string()
                            .into()),
                        _ => bail!("bad delimiter"),
                    })
                    .collect::<Result<Vec<Arc<str>>>>()?;
                ensure!(
                    ds.len() <= 64 && *limit >= 0 && ds.iter().all(|s| !s.is_empty()),
                    "invalid split"
                );
                let mut parts = vec![];
                let mut start = 0;
                let mut total = 0;
                for (pos, _) in text.char_indices() {
                    if pos < start {
                        continue;
                    }
                    if *limit != 0 && parts.len() + 1 >= *limit as usize {
                        break;
                    }
                    let Some(d) = ds.iter().find(|d| {
                        total += d.len();
                        text[pos..].starts_with(&***d)
                    }) else {
                        ensure!(total <= 8 << 20, "split budget");
                        continue;
                    };
                    ensure!(
                        parts.len() < self.room(4096) && total <= 8 << 20,
                        "split budget"
                    );
                    parts.push(S(text[start..pos].into()));
                    start = pos + d.len();
                }
                parts.push(S(text[start..].into()));
                ensure!(parts.len() <= self.room(4096), "split size");
                self.spend(text.len(), "text limit")?;
                return self.collection("Ljava/util/List;", parts);
            }
            ("Lkotlin/text/StringsKt;", "replace", [S(text), S(old), S(new), N(ignore)]) => {
                let out = if *ignore == 0 {
                    text.replace(&**old, new)
                } else {
                    regex::RegexBuilder::new(&regex::escape(old))
                        .case_insensitive(true)
                        .build()?
                        .replace_all(text, regex::NoExpand(new))
                        .into_owned()
                };
                return self.string(out);
            }
            ("Lkotlin/text/CharsKt;", "titlecase", [N(c)]) => {
                let c = char::from_u32(*c as u32).context("invalid character")?;
                return Ok(S(c.to_uppercase().to_string().into()));
            }
            (
                "Lkotlin/text/StringsKt;",
                "windowed$default",
                [S(text), N(size), N(step), N(partial), N(mask), _],
            ) => {
                let size = usize::try_from(*size)?;
                let step = if mask & 2 != 0 {
                    1
                } else {
                    usize::try_from(*step)?
                };
                ensure!(size > 0 && step > 0, "invalid window size");
                let partial = mask & 4 == 0 && *partial != 0;
                let units: Vec<u16> = text.encode_utf16().collect();
                let list = self.alloc("Ljava/util/ArrayList;")?;
                for start in (0..units.len()).step_by(step) {
                    let end = start.saturating_add(size).min(units.len());
                    if end - start < size && !partial {
                        break;
                    }
                    ensure!(self.get(&list)?.items.len() < 4096, "window limit");
                    let part = String::from_utf16_lossy(&units[start..end]);
                    self.spend(part.len(), "text limit")?;
                    self.edit(&list)?.items.push(S(part.into()));
                }
                return Ok(list);
            }
            ("Lkotlin/text/StringsKt;", "getCASE_INSENSITIVE_ORDER", [_]) => {
                return self.alloc(IGNORE_CASE)
            }
            ("Lkotlin/text/StringsKt;", _, [r @ R(_), rest @ ..])
                if &*self.get(r)?.class == "Ljava/lang/StringBuilder;" =>
            {
                let text = &self.get(r)?.buffer;
                let copied = S(text.as_str().into());
                self.spend(text.len(), "text limit")?;
                return self.builtin(m, &[&[copied], rest].concat(), depth);
            }
            _ => return self.common(m, args, depth),
        }
    }
}
