use super::*;

impl Vm<'_> {
    pub(super) fn numbers(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            ("Ljava/security/MessageDigest;", "getInstance", [S(name)])
                if ["MD5", "SHA-256", "SHA256"]
                    .iter()
                    .any(|a| name.eq_ignore_ascii_case(a)) =>
            {
                return self.object(class, "algorithm", S(name.clone()));
            }
            ("Ljava/security/MessageDigest;", "digest", [r, bytes])
                if self.get(r)?.fields.contains_key("algorithm") =>
            {
                use md5::{Digest, Md5};
                let data = self
                    .get(bytes)?
                    .items
                    .iter()
                    .map(|v| Ok(v.num()? as u8))
                    .collect::<Result<Vec<_>>>()?;
                let result = self.alloc("[B")?;
                self.spend(data.len(), "digest budget")?;
                let name = self.get(r)?.fields["algorithm"].text()?;
                let digest = if name.eq_ignore_ascii_case("MD5") {
                    Md5::digest(&data).to_vec()
                } else {
                    sha2::Sha256::digest(&data).to_vec()
                };
                self.edit(&result)?.items = digest.iter().map(|v| N(*v as i8 as i64)).collect();
                return Ok(result);
            }
            ("Ljava/lang/Character;", "isValidCodePoint", [N(cp)]) => {
                return Ok(N((0..=0x10ffff).contains(cp) as i64))
            }
            ("Ljava/lang/Character;", "isLowerCase" | "toLowerCase" | "toUpperCase", [N(c)]) => {
                let Some(ch) = char::from_u32(*c as u32) else {
                    return Ok(N(if &*m.name == "isLowerCase" { 0 } else { *c }));
                };
                // A letter whose other case is several letters keeps its own.
                let one = |mut letters: Vec<char>| match letters.len() {
                    1 => letters.remove(0) as i64,
                    _ => ch as i64,
                };
                return Ok(N(match &*m.name {
                    "isLowerCase" => ch.is_lowercase() as i64,
                    "toLowerCase" => one(ch.to_lowercase().collect()),
                    _ => one(ch.to_uppercase().collect()),
                }));
            }
            ("Ljava/lang/Character;", "charValue", [r]) => {
                return self.field(r, "value", "missing character").cloned()
            }
            ("Ljava/lang/Character;", "isDigit", [N(c)]) => {
                static DECIMAL: std::sync::LazyLock<regex::Regex> =
                    std::sync::LazyLock::new(|| regex::Regex::new(r"^\p{Nd}$").unwrap());
                return Ok(N(char::from_u32(*c as u32)
                    .is_some_and(|c| DECIMAL.is_match(c.encode_utf8(&mut [0; 4])))
                    as i64));
            }
            ("Ljava/lang/Character;", "isLetter" | "isLetterOrDigit", [N(c)]) => {
                static LETTER: std::sync::LazyLock<regex::Regex> =
                    std::sync::LazyLock::new(|| regex::Regex::new(r"^\p{L}$").unwrap());
                let digit = &*m.name == "isLetterOrDigit"
                    && self.host(&Member::host(m.class.clone(), "isDigit"), args, depth)? == N(1);
                let letter = char::from_u32(*c as u32)
                    .is_some_and(|c| LETTER.is_match(c.encode_utf8(&mut [0; 4])));
                return Ok(N((digit || letter) as i64));
            }
            ("Lkotlin/coroutines/jvm/internal/Boxing;", "boxChar", [N(ch)]) => {
                return self.object("Ljava/lang/Character;", "value", N(*ch as u16 as i64));
            }
            ("Ljava/util/UUID;", "randomUUID", []) => {
                let mut bytes = [0u8; 16];
                getrandom::fill(&mut bytes).map_err(|_| anyhow::anyhow!("random unavailable"))?;
                bytes[6] = (bytes[6] & 15) | 64;
                bytes[8] = (bytes[8] & 63) | 128;
                let hex = format!("{:032x}", u128::from_be_bytes(bytes));
                let out = self.alloc(class)?;
                self.set(
                    &out,
                    "value",
                    S(format!(
                        "{}-{}-{}-{}-{}",
                        &hex[..8],
                        &hex[8..12],
                        &hex[12..16],
                        &hex[16..20],
                        &hex[20..]
                    )
                    .into()),
                )?;
                return Ok(out);
            }
            ("Ljava/util/UUID;", "nameUUIDFromBytes", [name]) => {
                use md5::{Digest, Md5};
                let name = self
                    .get(name)?
                    .items
                    .iter()
                    .map(|b| b.num().map(|n| n as u8));
                let mut bytes: [u8; 16] = Md5::digest(name.collect::<Result<Vec<_>>>()?).into();
                bytes[6] = (bytes[6] & 15) | 48;
                bytes[8] = (bytes[8] & 63) | 128;
                let hex = format!("{:032x}", u128::from_be_bytes(bytes));
                let text = [
                    &hex[..8],
                    &hex[8..12],
                    &hex[12..16],
                    &hex[16..20],
                    &hex[20..],
                ];
                return self.object(class, "value", S(text.join("-").into()));
            }
            // The hash Java gives each primitive.
            ("Ljava/lang/Integer;" | "Ljava/lang/Float;", "hashCode", [N(n)]) => return Ok(N(*n)),
            ("Ljava/lang/Boolean;", "hashCode", [N(n)]) => {
                return Ok(N(if *n != 0 { 1231 } else { 1237 }))
            }
            ("Ljava/lang/Long;" | "Ljava/lang/Double;", "hashCode", [N(n), _]) => {
                return Ok(N((n ^ (*n as u64 >> 32) as i64) as i32 as i64))
            }
            // A float or a double is held as its bits.
            (
                "Ljava/lang/Double;",
                "longBitsToDouble" | "doubleToLongBits" | "doubleToRawLongBits",
                [N(n), _],
            )
            | (
                "Ljava/lang/Float;",
                "intBitsToFloat" | "floatToIntBits" | "floatToRawIntBits",
                [N(n)],
            ) => return Ok(N(*n)),
            ("Ljava/lang/Integer;", "toHexString", [N(n)]) => {
                return self.string(format!("{:x}", *n as u32))
            }
            ("Ljava/lang/Long;", "toHexString", [N(n), _]) => {
                return self.string(format!("{:x}", *n as u64))
            }
            (
                "Ljava/lang/Character;",
                "isHighSurrogate" | "isLowSurrogate" | "isSurrogate",
                [N(c)],
            ) => {
                let range = match &*m.name {
                    "isHighSurrogate" => 0xd800..=0xdbff,
                    "isLowSurrogate" => 0xdc00..=0xdfff,
                    _ => 0xd800..=0xdfff,
                };
                return Ok(N(range.contains(c) as i64));
            }
            ("Ljava/lang/Character;", "isUpperCase", [N(c)]) => {
                return Ok(N(
                    char::from_u32(*c as u32).is_some_and(char::is_uppercase) as i64
                ))
            }
            // Java leaves the three non-breaking spaces and the next-line control out.
            ("Ljava/lang/Character;", "isWhitespace", [N(c)]) => {
                let space = char::from_u32(*c as u32).is_some_and(char::is_whitespace);
                return Ok(N((matches!(c, 0x1c..=0x1f)
                    || space && !matches!(c, 0x85 | 0xa0 | 0x2007 | 0x202f))
                    as i64));
            }
            ("Ljava/lang/Math;", "max" | "min", [N(a), _, N(b), _])
                if m.shorty.as_deref() == Some("DDD") =>
            {
                let (a, b) = (f64::from_bits(*a as u64), f64::from_bits(*b as u64));
                let v = match (a.is_nan() || b.is_nan(), &*m.name) {
                    (true, _) => f64::NAN,
                    (_, "max") => a.max(b),
                    _ => a.min(b),
                };
                return Ok(N(v.to_bits() as i64));
            }
            ("Ljava/lang/Math;", "max" | "min", [N(a), N(b)])
                if m.shorty.as_deref() == Some("FFF") =>
            {
                let (a, b) = (f32::from_bits(*a as u32), f32::from_bits(*b as u32));
                let v = match (a.is_nan() || b.is_nan(), &*m.name) {
                    (true, _) => f32::NAN,
                    (_, "max") => a.max(b),
                    _ => a.min(b),
                };
                return Ok(N(v.to_bits().into()));
            }
            ("Ljava/lang/Math;", "sqrt", [N(n), _]) => {
                return Ok(N(f64::from_bits(*n as u64).sqrt().to_bits() as i64))
            }
            // Half rounds up, a value out of range ends at the range, and no number is zero.
            ("Ljava/lang/Math;", "round", [N(n), _]) => {
                return Ok(N((f64::from_bits(*n as u64) + 0.5).floor() as i64))
            }
            ("Ljava/lang/Math;", "round", [N(n)]) => {
                return Ok(N(((f32::from_bits(*n as u32) + 0.5).floor() as i32).into()))
            }
            ("Lkotlin/math/MathKt;", "roundToLong", [N(n), _]) => {
                let x = f64::from_bits(*n as u64);
                ensure!(
                    !x.is_nan(),
                    GuestException::Raised(
                        "Ljava/lang/IllegalArgumentException;",
                        "Cannot round NaN value."
                    )
                );
                return Ok(N((x + 0.5).floor() as i64));
            }
            ("Ljava/util/UUID;", "toString", [r]) => {
                return self.field(r, "value", "UUID").cloned()
            }
            ("Ljava/lang/Boolean;", "booleanValue", [r]) => {
                let fields = &self.get(r)?.fields;
                return Ok(fields
                    .get("value")
                    .cloned()
                    .unwrap_or(N((fields.get("name") == Some(&S("TRUE".into()))) as i64)));
            }
            (
                "Ljava/lang/Boolean;" | "Lkotlin/coroutines/jvm/internal/Boxing;",
                "valueOf" | "boxBoolean",
                [N(n)],
            ) => return self.boolean(*n != 0),
            ("Ljava/lang/Integer;", "valueOf", [n])
            | ("Lkotlin/coroutines/jvm/internal/Boxing;", "boxInt", [n]) => {
                return self.object("Ljava/lang/Integer;", "value", n.clone());
            }
            ("Ljava/lang/Number;" | "Ljava/lang/Integer;", "intValue", [r]) => {
                return self.field(r, "value", "unbox").cloned()
            }
            ("Ljava/lang/Integer;", "numberOfLeadingZeros", [N(n)]) => {
                return Ok(N((*n as i32).leading_zeros().into()))
            }
            ("Ljava/lang/Integer;", "toString", [N(n), N(radix)])
            | ("Ljava/lang/Long;", "toString", [N(n), _, N(radix)]) => {
                ensure!((2..=36).contains(radix), "radix range");
                let (mut left, mut digits) = (n.unsigned_abs(), Vec::new());
                loop {
                    digits.push(char::from_digit(
                        (left % *radix as u64) as u32,
                        *radix as u32,
                    ));
                    left /= *radix as u64;
                    if left == 0 {
                        break;
                    }
                }
                let sign = if *n < 0 { "-" } else { "" };
                let digits: Option<String> = digits.into_iter().rev().collect();
                return Ok(S(format!("{sign}{}", digits.context("digit")?).into()));
            }
            ("Ljava/lang/Character;" | "Ljava/lang/Byte;", "valueOf", [N(n)])
            | ("Lkotlin/coroutines/jvm/internal/Boxing;", "boxByte", [N(n)]) => {
                let boxed = self.alloc(if &*m.name == "boxByte" {
                    "Ljava/lang/Byte;"
                } else {
                    class
                })?;
                self.set(&boxed, "value", N(*n))?;
                return Ok(boxed);
            }
            ("Ljava/lang/Number;" | "Ljava/lang/Byte;", "byteValue", [r]) => {
                return Ok(N(self.field(r, "value", "unbox")?.num()? as i8 as i64))
            }
            ("Ljava/lang/Long;", "parseLong", [S(s)]) => {
                return Ok(N(s
                    .parse::<i64>()
                    .map_err(|_| GuestException::BadNumber)?))
            }
            (
                "Ljava/util/concurrent/atomic/AtomicBoolean;"
                | "Ljava/util/concurrent/atomic/AtomicInteger;"
                | "Ljava/util/concurrent/atomic/AtomicLong;",
                "<init>",
                [r, val @ ..],
            ) => self.set(r, "value", val.first().cloned().unwrap_or(N(0)))?,
            (
                "Ljava/util/concurrent/atomic/AtomicInteger;"
                | "Ljava/util/concurrent/atomic/AtomicBoolean;",
                "compareAndSet",
                [r, N(expected), N(next)],
            ) => {
                if self.get(r)?.fields.get("value") != Some(&N(*expected)) {
                    return Ok(N(0));
                }
                self.set(r, "value", N(*next))?;
                return Ok(N(1));
            }
            (
                "Ljava/util/concurrent/atomic/AtomicInteger;"
                | "Ljava/util/concurrent/atomic/AtomicLong;"
                | "Ljava/util/concurrent/atomic/AtomicBoolean;",
                "get",
                [r],
            ) => return self.field(r, "value", "atomic value").cloned(),
            (
                "Ljava/util/concurrent/atomic/AtomicInteger;"
                | "Ljava/util/concurrent/atomic/AtomicBoolean;",
                "set",
                [r, N(v)],
            ) => self.set(r, "value", N(*v))?,
            (
                "Ljava/util/concurrent/atomic/AtomicInteger;"
                | "Ljava/util/concurrent/atomic/AtomicLong;",
                name @ ("incrementAndGet" | "decrementAndGet" | "addAndGet" | "getAndIncrement"
                | "getAndDecrement" | "getAndAdd"),
                [r, by @ ..],
            ) => {
                let old = self.field(r, "value", "atomic value")?.num()?;
                let by = match by {
                    [by, ..] => by.num()?,
                    [] if name.contains("ncrement") => 1,
                    [] => -1,
                };
                let n = old.wrapping_add(by);
                let long = class.ends_with("AtomicLong;");
                let n = if long { n } else { n as i32 as i64 };
                self.set(r, "value", N(n))?;
                return Ok(N(if name.starts_with("getAnd") { old } else { n }));
            }
            // shortcut: a BigInteger is its magnitude, never negative; add a sign
            // and arithmetic when a package computes with one.
            ("Ljava/math/BigInteger;", "<init>", [r, N(sign @ (0 | 1)), bytes]) => {
                let mut bytes = self.copy_items(bytes)?;
                let zeros = bytes.iter().take_while(|b| **b == N(0)).count();
                bytes.drain(..if *sign == 0 { bytes.len() } else { zeros });
                self.edit(r)?.items = bytes;
            }
            ("Ljava/math/BigInteger;", "toByteArray", [r]) => {
                let mut bytes = self.copy_items(r)?;
                if !matches!(bytes.first(), Some(N(0..))) {
                    bytes.insert(0, N(0));
                }
                return self.collection("[B", bytes);
            }
            ("Ljava/security/SecureRandom;", "<init>", [_]) => (),
            ("Lkotlin/random/Random$Default;", "nextBytes", [_, N(size)]) => {
                ensure!((0..=65536).contains(size), "array limit {size}");
                let array = self.collection("[B", vec![N(0); *size as usize])?;
                let fill = Member::host("Ljava/security/SecureRandom;", "nextBytes");
                self.numbers(&fill, &[N(0), array.clone()], depth)?;
                return Ok(array);
            }
            ("Ljava/security/SecureRandom;", "nextBytes", [_, array])
                if &*self.get(array)?.class == "[B" =>
            {
                let items = &mut self.edit(array)?.items;
                let mut bytes = vec![0; items.len()];
                getrandom::fill(&mut bytes).map_err(|_| anyhow::anyhow!("random unavailable"))?;
                for (slot, b) in items.iter_mut().zip(bytes) {
                    *slot = N(b as i8 as i64);
                }
            }
            ("Lkotlin/math/MathKt;", "truncate", [N(bits), _]) => {
                return Ok(N(f64::from_bits(*bits as u64).trunc().to_bits() as i64));
            }
            ("Ljava/text/NumberFormat;", "getIntegerInstance", [_]) => {
                return self.alloc("Ljava/text/NumberFormat;");
            }
            ("Ljava/text/NumberFormat;", "format", [_, N(n), _]) => {
                return self.string(strings::grouped(&n.to_string()));
            }
            ("Lkotlin/math/MathKt;", "roundToInt", [N(bits)] | [N(bits), _]) => {
                let x = if args.len() == 1 {
                    f32::from_bits(*bits as u32) as f64
                } else {
                    f64::from_bits(*bits as u64)
                };
                ensure!(!x.is_nan(), "cannot round NaN");
                let lower = x.floor();
                return Ok(N(
                    (if x - lower >= 0.5 { lower + 1.0 } else { lower }) as i32 as i64,
                ));
            }
            ("Ljava/lang/Boolean;", "parseBoolean", [text]) => {
                let yes = matches!(text, S(text) if text.eq_ignore_ascii_case("true"));
                return Ok(N(yes as i64));
            }
            ("Ljava/lang/Integer;", "parseInt", [text, radix @ ..]) => {
                let radix = radix.first().unwrap_or(&N(10)).num()?;
                ensure!((2..=36).contains(&radix), GuestException::BadNumber);
                let number = text.text().ok();
                let number = number.and_then(|t| i32::from_str_radix(t, radix as u32).ok());
                return Ok(N(number.context(GuestException::BadNumber)?.into()));
            }
            ("Ljava/lang/Long;", "compareTo", [a, b]) => return Ok(N(self.compare_values(a, b)?)),
            ("Lkotlin/coroutines/jvm/internal/Boxing;", "boxFloat", [value]) => {
                return self.object("Ljava/lang/Float;", "value", value.clone());
            }
            ("Ljava/lang/Float;", "parseFloat", [S(text)]) => {
                let f = text.trim().parse::<f32>().context("invalid float")?;
                return Ok(N(f.to_bits() as i64));
            }
            ("Ljava/lang/Double;", "parseDouble", [S(text)]) => {
                let f = text.trim().parse::<f64>();
                return Ok(N(f.map_err(|_| GuestException::BadNumber)?.to_bits() as i64));
            }
            ("Ljava/lang/Double;", "valueOf", [value @ N(_), _])
            | ("Lkotlin/coroutines/jvm/internal/Boxing;", "boxDouble", [value @ N(_), _]) => {
                return self.object("Ljava/lang/Double;", "value", value.clone());
            }
            ("Ljava/lang/Number;" | "Ljava/lang/Double;", "doubleValue", [r]) => {
                let boxed = self.get(r)?;
                let n = boxed.fields.get("value").context("number")?.num()?;
                return Ok(N(match &*boxed.class {
                    "Ljava/lang/Double;" => n,
                    "Ljava/lang/Float;" => (f32::from_bits(n as u32) as f64).to_bits() as i64,
                    _ => (n as f64).to_bits() as i64,
                }));
            }
            ("Ljava/lang/Number;" | "Ljava/lang/Float;", "floatValue", [r]) => {
                return self.field(r, "value", "float").cloned()
            }
            ("Ljava/lang/Long;", "valueOf", [N(n), _])
            | ("Lkotlin/coroutines/jvm/internal/Boxing;", "boxLong", [N(n), _]) => {
                return self.object("Ljava/lang/Long;", "value", N(*n));
            }
            ("Ljava/lang/Long;" | "Ljava/lang/Number;", "longValue", [r]) => {
                return self.field(r, "value", "long").cloned()
            }
            ("Ljava/math/BigDecimal;", "<init>", [r, S(text)]) => self.set(
                r,
                "decimal",
                S(crate::decimal::plain(text, None, false)?.into()),
            )?,
            ("Ljava/math/BigDecimal;", "<init>", [r, N(n)] | [r, N(n), _])
                if matches!(m.shorty.as_deref(), Some("VD" | "VI" | "VJ")) =>
            {
                let text = if m.shorty.as_deref() == Some("VD") {
                    f64::from_bits(*n as u64).to_string()
                } else {
                    n.to_string()
                };
                self.set(
                    r,
                    "decimal",
                    S(crate::decimal::plain(&text, None, false)?.into()),
                )?
            }
            ("Ljava/math/BigDecimal;", "<init>", [r, num, N(scale)])
                if self.class_tokens.get("Ljava/math/BigInteger;:ZERO") == Some(num) =>
            {
                self.set(
                    r,
                    "decimal",
                    S(crate::decimal::plain("0", Some(*scale), false)?.into()),
                )?
            }
            ("Ljava/math/BigDecimal;", "divide", [r, by, N(scale), mode])
                if self.class_tokens.get("Ljava/math/RoundingMode;:HALF_UP") == Some(mode) =>
            {
                let decimal =
                    |v: &V| -> Result<&str> { self.field(v, "decimal", "missing decimal")?.text() };
                let value = crate::decimal::divide(decimal(r)?, decimal(by)?, *scale)?;
                return self.object(class, "decimal", S(value.into()));
            }
            ("Ljava/math/BigDecimal;", "intValue", [r]) => {
                let text = self.field(r, "decimal", "missing decimal")?.text()?;
                let whole = text.split('.').next().unwrap_or_default();
                return Ok(N(whole.parse::<i128>().context("decimal")? as i32 as i64));
            }
            (
                "Ljava/math/BigDecimal;",
                name @ ("setScale" | "toPlainString" | "stripTrailingZeros" | "signum"),
                [r, rest @ ..],
            ) => {
                let text = self.field(r, "decimal", "missing decimal")?.text()?;
                let value = match (name, rest) {
                    ("toPlainString", []) => return Ok(S(text.into())),
                    ("signum", []) => {
                        return Ok(N(if text.starts_with('-') {
                            -1
                        } else {
                            i64::from(text.contains(['1', '2', '3', '4', '5', '6', '7', '8', '9']))
                        }))
                    }
                    ("stripTrailingZeros", []) => crate::decimal::plain(text, None, true)?,
                    ("setScale", [N(scale), mode])
                        if self.class_tokens.get("Ljava/math/RoundingMode;:HALF_UP")
                            == Some(mode) =>
                    {
                        crate::decimal::plain(text, Some(*scale), false)?
                    }
                    _ => bail!("unsupported decimal operation"),
                };
                return self.object(class, "decimal", S(value.into()));
            }
            ("Ljava/lang/Math;", "abs" | "ceil" | "floor", [N(n), _])
                if m.shorty.as_deref() == Some("DD") =>
            {
                let v = f64::from_bits(*n as u64);
                return Ok(N(match &*m.name {
                    "abs" => v.abs(),
                    "ceil" => v.ceil(),
                    _ => v.floor(),
                }
                .to_bits() as i64));
            }
            ("Ljava/lang/Math;", "random", []) => {
                let n = getrandom::u32().map_err(|_| anyhow::anyhow!("random unavailable"))?;
                return Ok(N((f64::from(n) / 4294967296.0).to_bits() as i64));
            }
            ("Ljava/lang/Math;", "pow", [N(base), _, N(power), _]) => {
                let v = f64::from_bits(*base as u64).powf(f64::from_bits(*power as u64));
                return Ok(N(v.to_bits() as i64));
            }
            ("Ljava/lang/Math;", "min", [N(a), _, N(b), _])
                if m.shorty.as_deref() == Some("JJJ") =>
            {
                return Ok(N(*a.min(b)))
            }
            ("Ljava/lang/Math;", "min", [N(a), N(b)]) => return Ok(N(*a.min(b))),
            ("Ljava/lang/Math;", "abs", [N(n)]) if m.shorty.as_deref() == Some("II") => {
                return Ok(N((*n as i32).wrapping_abs().into()))
            }
            ("Ljava/lang/Math;", "abs", [N(n), _]) if m.shorty.as_deref() == Some("JJ") => {
                return Ok(N(n.wrapping_abs()))
            }
            ("Ljava/lang/Math;", "abs", [N(n)]) if m.shorty.as_deref() == Some("FF") => {
                return Ok(N(f32::from_bits(*n as u32).abs().to_bits().into()))
            }
            ("Ljava/lang/Math;", "abs", [N(n), _]) if m.shorty.as_deref() == Some("DD") => {
                return Ok(N(f64::from_bits(*n as u64).abs().to_bits() as i64))
            }
            ("Ljava/lang/Math;", "max", [N(a), N(b)])
                if m.shorty.as_deref().is_none_or(|s| s == "III") =>
            {
                return Ok(N(*a.max(b)))
            }
            ("Ljava/lang/Math;", "max", [N(a), _, N(b), _])
                if m.shorty.as_deref() == Some("JJJ") =>
            {
                return Ok(N(*a.max(b)))
            }
            ("Ljava/lang/Double;", "compare", [N(a), _, N(b), _]) => {
                let (a, b) = (f64::from_bits(*a as u64), f64::from_bits(*b as u64));
                return Ok(N(a.total_cmp(&b) as i64));
            }
            ("Ljava/lang/Float;", "compare", [N(a), N(b)]) => {
                return Ok(N(float_cmp(*a, *b) as i64))
            }
            ("Ljava/lang/Float;", "valueOf", [v]) => {
                return self.object(class, "value", v.clone());
            }
            ("Ljava/util/concurrent/atomic/AtomicReference;", "<init>", [r]) => {
                self.set(r, "value", N(0))?
            }
            ("Ljava/util/concurrent/atomic/AtomicReference;", "<init>" | "set", [r, v]) => {
                self.set(r, "value", v.clone())?
            }
            ("Ljava/util/concurrent/atomic/AtomicReference;", "get", [r]) => {
                return self.nullable(r, "value")
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }
}
