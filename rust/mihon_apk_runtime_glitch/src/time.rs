use crate::vm::{GuestException, Vm, V, V::*};
use anyhow::{bail, ensure, Context, Result};
use chrono::{
    format::StrftimeItems, DateTime, Datelike, NaiveDate, NaiveDateTime, TimeZone, Timelike, Utc,
};
use chrono_tz::Tz;

pub(crate) fn chrono_pattern(
    src: &str,
    strict: bool,
    token: fn(char, usize) -> Result<&'static str>,
) -> Result<String> {
    ensure!(src.len() <= 128, "date pattern length");
    let mut chars = src.chars().peekable();
    let mut out = String::new();
    let mut quoted = false;
    while let Some(c) = chars.next() {
        if c == '\u{3}' && !quoted {
            for c in chars.by_ref() {
                if c == '\u{4}' {
                    break;
                }
                if c == '%' {
                    out.push(c);
                }
                out.push(c);
            }
        } else if c == '\u{1}' && !quoted {
            out.push(c);
            for c in chars.by_ref() {
                out.push(c);
                if c == '\u{2}' {
                    break;
                }
            }
        } else if c == '\'' {
            if (strict || !quoted) && chars.next_if_eq(&c).is_some() {
                out.push(c)
            } else {
                quoted = !quoted
            }
        } else if quoted || !c.is_ascii_alphabetic() {
            if c == '%' {
                out.push('%')
            }
            out.push(c)
        } else {
            let mut width = 1;
            while chars.next_if_eq(&c).is_some() {
                width += 1
            }
            out.push_str(token(c, width)?)
        }
    }
    ensure!(!strict || !quoted, "invalid date pattern");
    Ok(out)
}

fn pattern(src: &str) -> Result<String> {
    chrono_pattern(src, true, |c, width| {
        Ok(match (c, width) {
            ('y' | 'u', 1 | 3 | 4) => "%Y",
            ('y', 2) => "%y",
            ('M', 1) => "%-m",
            ('M', 2) => "%m",
            ('M', 3) => "%b",
            ('M', 4) => "%B",
            ('d', 1) => "%-d",
            ('d', 2) => "%d",
            ('H', 1 | 2) => "%H",
            ('h', 1 | 2) => "%I",
            ('m', 1) => "%-M",
            ('m', 2) => "%M",
            ('s', 1) => "%-S",
            ('s', 2) => "%S",
            ('a', 1) => "%p",
            ('X', 1..=3) => "%#z",
            ('Z', 1..=3) => "%z",
            ('z', 1..=3) => "%Z",
            ('S', 3) => "%3f",
            ('S', 6) => "%6f",
            ('S', 9) => "%9f",
            ('E', 3) => "%a",
            ('E', 4) => "%A",
            _ => bail!("unsupported date token {c}"),
        })
    })
}

fn reduced_range(field: &str) -> Result<(i64, i64)> {
    Ok(match field {
        "YEAR" => (-999_999_999, 999_999_999),
        "YEAR_OF_ERA" => (1, 1_000_000_000),
        "MONTH_OF_YEAR" => (1, 12),
        "DAY_OF_MONTH" => (1, 31),
        "DAY_OF_YEAR" => (1, 366),
        "HOUR_OF_DAY" => (0, 23),
        "MINUTE_OF_HOUR" | "SECOND_OF_MINUTE" => (0, 59),
        _ => bail!("unsupported reduced date field {field}"),
    })
}

fn reduced_value(at: NaiveDateTime, field: &str) -> Result<i64> {
    Ok(match field {
        "YEAR" => at.year().into(),
        "YEAR_OF_ERA" => at.year_ce().1.into(),
        "MONTH_OF_YEAR" => at.month().into(),
        "DAY_OF_MONTH" => at.day().into(),
        "DAY_OF_YEAR" => at.ordinal().into(),
        "HOUR_OF_DAY" => at.hour().into(),
        "MINUTE_OF_HOUR" => at.minute().into(),
        "SECOND_OF_MINUTE" => at.second().into(),
        _ => bail!("unsupported reduced date field {field}"),
    })
}

/// Characters the builder uses to mark its own parts of a pattern.
fn unreserved(text: &str) -> Result<()> {
    ensure!(
        !text.contains(['\u{1}', '\u{2}', '\u{3}', '\u{4}']),
        "reserved date token"
    );
    Ok(())
}

struct Reduced<'a> {
    field: &'a str,
    width: usize,
    max: usize,
    base: i64,
    date_only: bool,
    absolute: bool,
}

impl<'a> Reduced<'a> {
    fn decode(text: &'a str) -> Result<(Self, &'a str)> {
        let (spec, tail) = text.split_once('\u{2}').context("reduced date token")?;
        let mut parts = spec.split(',');
        let field = parts.next().context("reduced field")?;
        let width = parts.next().context("reduced width")?.parse()?;
        let max = parts.next().context("reduced max width")?.parse()?;
        let base = parts.next().context("reduced base")?.parse()?;
        let mode = parts.next();
        let date_only = mode == Some("date");
        let absolute = mode == Some("absolute");
        Ok((
            Self {
                field,
                width,
                max,
                base,
                date_only,
                absolute,
            },
            tail,
        ))
    }

    fn read<'b>(
        &self,
        text: &'b str,
        parsed: &mut chrono::format::Parsed,
        reserve: usize,
    ) -> Result<&'b str> {
        ensure!(!self.date_only, "date has no time field");
        let count = text
            .bytes()
            .take_while(u8::is_ascii_digit)
            .count()
            .saturating_sub(reserve)
            .min(self.max);
        ensure!(count >= self.width, "reduced date width");
        let mut value: i64 = text[..count].parse()?;
        if count == self.width && !self.absolute {
            let range = 10_i64.pow(self.width as u32);
            let base = self.base - self.base % range;
            value = if self.base > 0 {
                base + value
            } else {
                base - value
            };
            if value < self.base {
                value += range;
            }
        }
        match self.field {
            "YEAR" | "YEAR_OF_ERA" => {
                ensure!(
                    self.field != "YEAR_OF_ERA" || value > 0,
                    "invalid year of era"
                );
                parsed.set_year(value)
            }
            "MONTH_OF_YEAR" => parsed.set_month(value),
            "DAY_OF_MONTH" => parsed.set_day(value),
            "DAY_OF_YEAR" => parsed.set_ordinal(value),
            "HOUR_OF_DAY" => parsed.set_hour(value),
            "MINUTE_OF_HOUR" => parsed.set_minute(value),
            "SECOND_OF_MINUTE" => parsed.set_second(value),
            _ => bail!("unsupported reduced date field"),
        }?;
        Ok(&text[count..])
    }

    fn print(&self, at: NaiveDateTime) -> Result<String> {
        ensure!(
            !self.date_only,
            GuestException::Raised(
                "Ljava/time/temporal/UnsupportedTemporalTypeException;",
                "date has no time field"
            )
        );
        let value = reduced_value(at, self.field)?;
        if self.absolute {
            ensure!(
                value >= 0 && value.to_string().len() <= self.width,
                GuestException::Raised("Ljava/time/DateTimeException;", "date value exceeds width")
            );
            return Ok(format!("{value:0width$}", width = self.width));
        }
        let width = if (self.base..self.base + 10_i64.pow(self.width as u32)).contains(&value) {
            self.width
        } else {
            self.max
        };
        Ok(format!(
            "{:0min$}",
            value.abs() % 10_i64.pow(width as u32),
            min = self.width
        ))
    }
}

fn parse_reduced(parsed: &mut chrono::format::Parsed, mut text: &str, mut fmt: &str) -> Result<()> {
    while let Some((prefix, tail)) = fmt.split_once('\u{1}') {
        text = chrono::format::parse_and_remainder(parsed, text, StrftimeItems::new(prefix))?;
        let (reduced, tail) = Reduced::decode(tail)?;
        let mut adjacent = tail;
        let mut reserve = 0;
        if reduced.width != reduced.max {
            loop {
                if let Some(tail) = adjacent.strip_prefix('\u{1}') {
                    let (next, tail) = Reduced::decode(tail)?;
                    if next.width != next.max {
                        break;
                    }
                    reserve += next.width;
                    adjacent = tail;
                    continue;
                }
                if !adjacent.starts_with('%') {
                    break;
                }
                let width = match adjacent.as_bytes().get(1) {
                    Some(b'm' | b'd' | b'H' | b'I' | b'M' | b'S' | b'y') => 2,
                    Some(b'Y') => 4,
                    _ => break,
                };
                reserve += width;
                adjacent = &adjacent[2..];
            }
        }
        text = reduced.read(text, parsed, reserve)?;
        fmt = tail;
    }
    chrono::format::parse(parsed, text, StrftimeItems::new(fmt))?;
    Ok(())
}

fn format_reduced(mut fmt: &str, at: NaiveDateTime) -> Result<String> {
    let mut out = String::new();
    while let Some((prefix, tail)) = fmt.split_once('\u{1}') {
        out.push_str(prefix);
        let (reduced, tail) = Reduced::decode(tail)?;
        out.push_str(&reduced.print(at)?);
        fmt = tail;
    }
    out.push_str(fmt);
    Ok(out)
}

/// Fields the text leaves out are filled from `defaults`, as `parseDefaulting` does.
/// The offset in seconds comes along when the text states one.
fn parse_local(
    text: &str,
    fmt: &str,
    date: bool,
    defaults: &[(&str, i64)],
) -> Result<(i64, Option<i32>)> {
    let mut variants = vec![fmt.to_string()];
    while let Some(template) = variants.pop() {
        if let Some((prefix, tail)) = template.rsplit_once('[') {
            let (opt, end) = tail
                .split_once(']')
                .context("unclosed optional date token")?;
            ensure!(fmt.matches('[').count() <= 4, "optional date patterns");
            variants.push(format!("{prefix}{end}"));
            variants.push(format!("{prefix}{opt}{end}"));
            continue;
        }
        let read = || -> Option<(NaiveDateTime, Option<i32>)> {
            let mut parsed = chrono::format::Parsed::new();
            parse_reduced(&mut parsed, text, &template).ok()?;
            for (field, value) in defaults {
                // A field the text already has refuses another value and keeps its own.
                let _ = match *field {
                    "YEAR" | "YEAR_OF_ERA" if parsed.year_mod_100().is_none() => {
                        parsed.set_year(*value)
                    }
                    "MONTH_OF_YEAR" => parsed.set_month(*value),
                    "DAY_OF_MONTH" => parsed.set_day(*value),
                    "HOUR_OF_DAY" => parsed.set_hour(*value),
                    "MINUTE_OF_HOUR" => parsed.set_minute(*value),
                    "SECOND_OF_MINUTE" => parsed.set_second(*value),
                    _ => Ok(()),
                };
            }
            // Java reads "yyyy" from four digits, chrono from one.
            if template.contains("%Y") && parsed.year().is_some_and(|year| year < 1000) {
                return None;
            }
            if template.contains('\u{1}') {
                if let (Some(year), Some(month), Some(day)) =
                    (parsed.year(), parsed.month(), parsed.day())
                {
                    let first = NaiveDate::from_ymd_opt(year, month, 1)?;
                    parsed.day = Some(day.min(first.num_days_in_month().into()));
                }
            }
            let at = if date {
                parsed.to_naive_date().ok()?.and_hms_opt(0, 0, 0)?
            } else {
                parsed.to_naive_datetime_with_offset(0).ok()?
            };
            Some((at, parsed.offset()))
        };
        if let Some((at, offset)) = read() {
            return Ok((at.and_utc().timestamp_millis(), offset));
        }
    }
    bail!("invalid local date")
}

pub(crate) const DAYS: [&str; 7] = [
    "MONDAY",
    "TUESDAY",
    "WEDNESDAY",
    "THURSDAY",
    "FRIDAY",
    "SATURDAY",
    "SUNDAY",
];
const KOREAN_DAYS: [&str; 7] = ["월", "화", "수", "목", "금", "토", "일"];
/// Days of a week that starts on Sunday, counted from one.
const SUNDAY_FIRST: &str = "DAY_OF_SUNDAY_WEEK";

fn millis_now() -> i64 {
    DateTime::<Utc>::from(std::time::SystemTime::now()).timestamp_millis()
}

fn unit_millis(name: &str) -> Result<i64> {
    Ok(match name {
        "MILLIS" => 1,
        "SECONDS" => 1000,
        "MINUTES" => 60_000,
        "HOURS" => 3_600_000,
        "DAYS" => 86_400_000,
        "WEEKS" => 604_800_000,
        _ => bail!("unsupported time unit"),
    })
}

/// How far a zone's wall clock runs ahead of UTC at an instant.
pub(crate) fn zone_shift(zone: &str, ms: i64) -> Result<i64> {
    let tz = zone.parse::<Tz>().ok().context("unknown time zone")?;
    let at = DateTime::from_timestamp_millis(ms).context("date range")?;
    let wall = at.with_timezone(&tz).naive_local();
    Ok(wall.and_utc().timestamp_millis() - ms)
}

impl Vm<'_> {
    fn append_pattern(&mut self, builder: &V, part: &str) -> Result<V> {
        let next = format!("{}{part}", self.field(builder, "pattern", "bad date")?.text()?);
        ensure!(next.len() <= 128, "date pattern length");
        self.set(builder, "pattern", S(next.into()))?;
        Ok(builder.clone())
    }
    fn zoned(&mut self, instant: i64, zone: &V) -> Result<V> {
        let tz = self.field(zone, "name", "time zone")?.text()?;
        let tz = tz.parse::<Tz>().context("unknown time zone")?;
        let at = DateTime::from_timestamp_millis(instant).context("date range")?;
        let wall = at.with_timezone(&tz).naive_local();
        let out = self.object("Ljava/time/ZonedDateTime;", "instant", N(instant))?;
        self.set(&out, "ms", N(wall.and_utc().timestamp_millis()))?;
        self.set(&out, "zone", zone.clone())?;
        Ok(out)
    }

    pub fn java_time(&mut self, class: &str, method: &str, args: &[V]) -> Result<V> {
        let field = |r: &V, key: &str| self.get(r)?.fields.get(key).context("missing time value");
        let millis = |r: &V| field(r, "ms")?.num();
        let local = |r: &V| {
            Ok::<_, anyhow::Error>(
                DateTime::from_timestamp_millis(millis(r)?)
                    .context("date outside range")?
                    .naive_utc(),
            )
        };
        let zone = |r: &V| {
            field(r, "name")?
                .text()?
                .parse::<Tz>()
                .context("unknown time zone")
        };
        let now_in = |z: Option<&V>| {
            let tz = z.map(zone).transpose()?.unwrap_or(chrono_tz::UTC);
            anyhow::Ok(DateTime::<Utc>::from(std::time::SystemTime::now()).with_timezone(&tz))
        };
        let (kind, ms) = match (class, method, args) {
            ("Ljava/time/format/DateTimeFormatterBuilder;", "<init>", [r]) => {
                self.set(r, "pattern", S("".into()))?;
                return Ok(N(0));
            }
            ("Ljava/time/format/DateTimeFormatterBuilder;", "parseCaseInsensitive", [r]) => {
                return Ok(r.clone())
            }
            ("Ljava/time/format/DateTimeFormatterBuilder;", "appendPattern", [r, S(p)]) => {
                unreserved(p)?;
                return self.append_pattern(r, p);
            }
            ("Ljava/time/format/DateTimeFormatterBuilder;", "appendLiteral", [r, literal]) => {
                let text = match literal {
                    S(s) => s.to_string(),
                    N(n) => char::from_u32(*n as u32)
                        .context("invalid date literal")?
                        .to_string(),
                    _ => bail!("invalid date literal"),
                };
                unreserved(&text)?;
                return self.append_pattern(r, &format!("\u{3}{text}\u{4}"));
            }
            ("Ljava/time/format/DateTimeFormatterBuilder;", "appendValue", [r, of, N(width)]) => {
                if *of == N(0) {
                    bail!(GuestException::Null("field"));
                }
                ensure!(
                    (1..=19).contains(width),
                    GuestException::Raised(
                        "Ljava/lang/IllegalArgumentException;",
                        "invalid date width"
                    )
                );
                let name = field(of, "name")?.text()?;
                reduced_range(name)?;
                let part = format!("\u{1}{name},{width},{width},0,absolute\u{2}");
                return self.append_pattern(r, &part);
            }
            (
                "Ljava/time/format/DateTimeFormatterBuilder;",
                "appendValueReduced",
                [r, of, N(width), N(max), base],
            ) => {
                if *of == N(0) {
                    bail!(GuestException::Null("field"));
                }
                let name = field(of, "name")?.text()?;
                ensure!(
                    (1..=10).contains(width) && (*width..=10).contains(max),
                    GuestException::Raised(
                        "Ljava/lang/IllegalArgumentException;",
                        "invalid reduced width"
                    )
                );
                let (low, high) = reduced_range(name)?;
                let date_only = matches!(base, R(_))
                    && matches!(name, "HOUR_OF_DAY" | "MINUTE_OF_HOUR" | "SECOND_OF_MINUTE");
                let base = match base {
                    N(value) => {
                        ensure!(
                            (low..=high).contains(value),
                            GuestException::Raised(
                                "Ljava/lang/IllegalArgumentException;",
                                "invalid reduced base"
                            )
                        );
                        ensure!(
                            *value + 10_i64.pow(*max as u32) <= i32::MAX as i64,
                            GuestException::Raised(
                                "Ljava/time/DateTimeException;",
                                "reduced range exceeds int"
                            )
                        );
                        *value
                    }
                    R(_) => {
                        ensure!(
                            &*self.get(base)?.class == "Ljava/time/LocalDate;",
                            "unsupported reduced chronology"
                        );
                        if date_only {
                            0
                        } else {
                            reduced_value(local(base)?, name)?
                        }
                    }
                    _ => bail!("unsupported reduced base"),
                };
                let date_only = if date_only { ",date" } else { "" };
                let part = format!("\u{1}{name},{width},{max},{base}{date_only}\u{2}");
                return self.append_pattern(r, &part);
            }
            (
                "Ljava/time/format/DateTimeFormatterBuilder;",
                "parseDefaulting",
                [r, of, value, _],
            ) => {
                let name = field(of, "name")?.clone();
                self.edit(r)?.items.extend([name, value.clone()]);
                return Ok(r.clone());
            }
            ("Ljava/time/format/DateTimeFormatterBuilder;", "toFormatter", [r, ..])
            | ("Ljava/time/format/DateTimeFormatter;", "ofPattern", [r, ..]) => {
                let p = if matches!(r, S(_)) {
                    let p = r.text()?;
                    unreserved(p)?;
                    p
                } else {
                    field(r, "pattern")?.text()?
                };
                let fmt = S(pattern(p)?.into());
                let defaults = self.get(r).map_or(vec![], |b| b.items.clone());
                let made = self.collection("Ljava/time/format/DateTimeFormatter;", defaults)?;
                self.set(&made, "pattern", fmt)?;
                return Ok(made);
            }
            ("Ljava/time/format/DateTimeFormatter;", "withZone", [r, z]) => {
                zone(z)?;
                let fmt = self.with_fields(class, r)?;
                self.edit(&fmt)?.items = self.get(r)?.items.clone();
                self.set(&fmt, "zone", z.clone())?;
                return Ok(fmt);
            }
            ("Ljava/time/format/DateTimeFormatter;", "getZone", [r]) => {
                return self.nullable(r, "zone")
            }
            ("Ljava/time/ZoneId;", "of", [S(_)]) | ("Ljava/time/ZoneId;", "systemDefault", []) => {
                let name = args.first().map(V::text).transpose()?.unwrap_or("UTC");
                let tz = name.parse::<Tz>().context("unknown time zone")?;
                return self.object(class, "name", S(tz.name().into()));
            }
            (
                "Ljava/time/LocalDate;" | "Ljava/time/LocalDateTime;" | "Ljava/time/ZonedDateTime;",
                "parse",
                [S(s), fmt],
            ) => {
                ensure!(s.len() <= 256, "date text length");
                let defaults = self.get(fmt)?.items.as_chunks::<2>().0;
                let defaults = defaults.iter().map(|d| Ok((d[0].text()?, d[1].num()?)));
                let defaults = defaults.collect::<Result<Vec<_>>>()?;
                let (ms, offset) = parse_local(
                    s,
                    field(fmt, "pattern")?.text()?,
                    class.ends_with("/LocalDate;"),
                    &defaults,
                )
                .map_err(|_| GuestException::BadDate)?;
                if class.ends_with("/ZonedDateTime;") {
                    let Some(offset) = offset else {
                        let zone = field(fmt, "zone").map_err(|_| GuestException::BadDate)?;
                        let zone = zone.clone();
                        let at = self.object("Ljava/time/LocalDateTime;", "ms", N(ms))?;
                        return self.java_time("Ljava/time/LocalDateTime;", "atZone", &[at, zone]);
                    };
                    let instant = ms - i64::from(offset) * 1000;
                    let out = self.object(class, "instant", N(instant))?;
                    self.set(&out, "ms", N(ms))?;
                    return Ok(out);
                }
                (class, ms)
            }
            ("Ljava/time/LocalDate;", "now", []) | ("Ljava/time/LocalDate;", "now", [_]) => {
                let now = now_in(args.first())?;
                (
                    class,
                    now.date_naive()
                        .and_hms_opt(0, 0, 0)
                        .context("date range")?
                        .and_utc()
                        .timestamp_millis(),
                )
            }
            ("Ljava/time/LocalDate;", "of", [N(year), N(month), N(day)]) => {
                let at = i32::try_from(*year)
                    .ok()
                    .and_then(|y| {
                        NaiveDate::from_ymd_opt(
                            y,
                            u32::try_from(*month).ok()?,
                            u32::try_from(*day).ok()?,
                        )
                    })
                    .and_then(|d| d.and_hms_opt(0, 0, 0))
                    .ok_or(GuestException::Raised(
                        "Ljava/time/DateTimeException;",
                        "invalid date",
                    ))?;
                (class, at.and_utc().timestamp_millis())
            }
            ("Ljava/time/LocalDate;", "atStartOfDay", [r]) => {
                ("Ljava/time/LocalDateTime;", millis(r)?)
            }
            (_, "getYear" | "getMonthValue" | "getDayOfMonth" | "lengthOfMonth", [r]) => {
                let at = local(r)?;
                return Ok(N(match method {
                    "getYear" => at.year().into(),
                    "getMonthValue" => at.month().into(),
                    "getDayOfMonth" => at.day().into(),
                    _ => at.date().num_days_in_month().into(),
                }));
            }
            ("Ljava/time/YearMonth;", "from" | "now", of) => {
                let at = of.first().map_or(Ok(millis_now()), millis)?;
                let at = DateTime::from_timestamp_millis(at).context("date range")?;
                let of = [N(at.year().into()), N(at.month().into())];
                return self.java_time(class, "of", &of);
            }
            ("Ljava/time/YearMonth;", "of", [N(year), N(month)]) => {
                let first = NaiveDate::from_ymd_opt(*year as i32, *month as u32, 1);
                let first = first.and_then(|day| day.and_hms_opt(0, 0, 0));
                let first = first.context("date range")?.and_utc();
                (class, first.timestamp_millis())
            }
            ("Ljava/time/YearMonth;", "atDay", [r, N(day)]) => {
                let at = local(r)?.with_day(*day as u32).context("date range")?;
                ("Ljava/time/LocalDate;", at.and_utc().timestamp_millis())
            }
            (
                "Ljava/time/LocalDate;" | "Ljava/time/YearMonth;",
                "compareTo" | "isAfter" | "isBefore",
                [a, b],
            ) => {
                let order = millis(a)?.cmp(&millis(b)?);
                return Ok(N(match method {
                    "isAfter" => order.is_gt() as i64,
                    "isBefore" => order.is_lt() as i64,
                    _ => order as i64,
                }));
            }
            (
                "Ljava/time/LocalDate;" | "Ljava/time/LocalDateTime;" | "Ljava/time/ZonedDateTime;",
                "getDayOfWeek",
                [r],
            ) => {
                let day = local(r)?.weekday();
                let name = DAYS[day.num_days_from_monday() as usize];
                let made = self.constant("Ljava/time/DayOfWeek;", name)?;
                self.set(&made, "ordinal", N(day.num_days_from_monday().into()))?;
                return Ok(made);
            }
            ("Ljava/time/DayOfWeek;", "getValue", [r]) => {
                return Ok(N(field(r, "ordinal")?.num()? + 1))
            }
            ("Ljava/time/DayOfWeek;", "ordinal", [r]) => return Ok(field(r, "ordinal")?.clone()),
            ("Ljava/time/DayOfWeek;", "values", []) => {
                let mut values = Vec::new();
                for name in DAYS {
                    let value = self.constant(class, name)?;
                    values.push(value);
                }
                return self.collection("[Ljava/time/DayOfWeek;", values);
            }
            ("Ljava/time/DayOfWeek;", "getDisplayName", [r, style, locale]) => {
                let name = field(r, "name")?.text()?;
                let day = field(r, "ordinal")?.num()? as usize;
                let short = field(style, "name")?.text()?.starts_with("SHORT");
                return self.string(match (field(locale, "name")?.text()?, short) {
                    ("ko" | "ko-KR" | "KOREAN" | "KOREA", true) => KOREAN_DAYS[day].to_owned(),
                    ("ko" | "ko-KR" | "KOREAN" | "KOREA", _) => format!("{}요일", KOREAN_DAYS[day]),
                    (tag, _) if !matches!(tag, "ENGLISH" | "US" | "ROOT" | "en" | "en-US") => {
                        bail!("unsupported day name locale")
                    }
                    (_, true) => format!("{}{}", &name[..1], name[1..3].to_lowercase()),
                    (_, _) => format!("{}{}", &name[..1], name[1..].to_lowercase()),
                });
            }
            ("Ljava/time/temporal/WeekFields;", "dayOfWeek", [r]) => {
                let sunday = field(r, "name")?.text()? == "SUNDAY_START";
                let name = if sunday { SUNDAY_FIRST } else { "DAY_OF_WEEK" };
                return self.constant("Ljava/time/temporal/ChronoField;", name);
            }
            ("Ljava/time/LocalDate;", "get", [r, of]) => {
                let at = local(r)?;
                return Ok(N(match field(of, "name")?.text()? {
                    "YEAR" => at.year().into(),
                    "MONTH_OF_YEAR" => at.month().into(),
                    "DAY_OF_MONTH" => at.day().into(),
                    "DAY_OF_WEEK" => at.weekday().number_from_monday().into(),
                    SUNDAY_FIRST => at.weekday().number_from_sunday().into(),
                    _ => bail!("unsupported date field"),
                }));
            }
            ("Ljava/time/Year;", "now", []) => return self.object(class, "ms", N(millis_now())),
            ("Ljava/time/Year;", "getValue", [r]) => return Ok(N(local(r)?.year().into())),
            (
                "Ljava/time/Duration;",
                "ofDays" | "ofHours" | "ofMinutes" | "ofSeconds" | "ofMillis",
                [N(n), _],
            ) => {
                let scale = match method {
                    "ofDays" => 86_400_000,
                    "ofHours" => 3_600_000,
                    "ofMinutes" => 60_000,
                    "ofSeconds" => 1000,
                    _ => 1,
                };
                let ms = n.checked_mul(scale).context("duration range")?;
                return self.object(class, "ms", N(ms));
            }
            ("Ljava/time/Duration;", "multipliedBy", [r, N(n), _]) => {
                let ms = millis(r)?.checked_mul(*n).context("duration range")?;
                return self.object(class, "ms", N(ms));
            }
            ("Ljava/time/Duration;", "toMillis", [r]) => return Ok(N(millis(r)?)),
            ("Ljava/time/Instant;", "minus" | "plus", [r, by]) => {
                let by = millis(by)?;
                let by = if method == "minus" { -by } else { by };
                (class, millis(r)?.checked_add(by).context("time range")?)
            }
            ("Ljava/time/Instant;", "now", []) => (class, millis_now()),
            (
                "Ljava/time/chrono/ChronoZonedDateTime;" | "Ljava/time/ZonedDateTime;",
                "toEpochSecond",
                [r],
            ) => return Ok(N(field(r, "instant")?.num()?.div_euclid(1000))),
            ("Lkotlin/time/Instant;", "getEpochSeconds", [r])
            | ("Ljava/time/Instant;", "getEpochSecond", [r]) => {
                return Ok(N(millis(r)?.div_euclid(1000)))
            }
            ("Lkotlin/time/Instant$Companion;", "fromEpochSeconds$default", [_, N(s), ..]) => (
                "Lkotlin/time/Instant;",
                s.checked_mul(1000).context("instant range")?,
            ),
            ("Lkotlin/time/Instant$Companion;", "getDISTANT_PAST", [_]) => {
                ("Lkotlin/time/Instant;", -3_217_862_419_201_000)
            }
            ("Lkotlin/time/Instant$Companion;", "getDISTANT_FUTURE", [_]) => {
                ("Lkotlin/time/Instant;", 3_093_527_980_800_000)
            }
            ("Ljava/time/LocalDate;", "toEpochDay", [r]) => {
                return Ok(N(millis(r)?.div_euclid(86400000)))
            }
            (
                _,
                "minusYears" | "minusMonths" | "minusWeeks" | "minusDays" | "minusHours"
                | "minusMinutes" | "minusSeconds" | "minusMillis" | "plusYears" | "plusMonths"
                | "plusWeeks" | "plusDays" | "plusHours" | "plusMinutes" | "plusSeconds"
                | "plusMillis",
                [r, n, wide],
            ) => {
                let (way, unit) = method.split_at(if method.starts_with("minus") { 5 } else { 4 });
                let unit = unit.to_uppercase();
                let unit = self.constant("Ljava/time/temporal/ChronoUnit;", &unit)?;
                let by = [r.clone(), n.clone(), wide.clone(), unit];
                return self.java_time(class, way, &by);
            }
            ("Ljava/time/ZonedDateTime;", "truncatedTo", [r, unit]) => {
                let step = unit_millis(field(unit, "name")?.text()?)?;
                ensure!(step <= 86_400_000, "unsupported time unit");
                let past = millis(r)?.rem_euclid(step);
                let by = [r.clone(), N(past), N(0)];
                return self.java_time(class, "minusMillis", &by);
            }
            ("Ljava/time/LocalDateTime;" | "Ljava/time/ZonedDateTime;", "toLocalDate", [r]) => (
                "Ljava/time/LocalDate;",
                local(r)?
                    .date()
                    .and_hms_opt(0, 0, 0)
                    .context("date range")?
                    .and_utc()
                    .timestamp_millis(),
            ),
            ("Ljava/time/LocalDate;", "toString", [r]) => {
                return Ok(S(local(r)?.date().to_string().into()))
            }
            (
                "Ljava/time/LocalDate;" | "Ljava/time/LocalDateTime;" | "Ljava/time/ZonedDateTime;",
                "format",
                [r, fmt],
            )
            | ("Ljava/time/format/DateTimeFormatter;", "format", [fmt, r]) => {
                let fields = &self.get(r)?.fields;
                let own = if &*self.get(r)?.class == "Ljava/time/Instant;" {
                    self.get(fmt)?.fields.get("zone")
                } else {
                    fields.get("zone")
                };
                let fmt = field(fmt, "pattern")?.text()?.replace(['[', ']'], "");
                let mut text = String::new();
                use std::fmt::Write;
                match own {
                    Some(own) => {
                        let at = fields.get("instant").map_or(millis(r), V::num)?;
                        let at = DateTime::from_timestamp_millis(at).context("date range")?;
                        let at = at.with_timezone(&zone(own)?);
                        let fmt = format_reduced(&fmt, at.naive_local())?;
                        write!(&mut text, "{}", at.format(&fmt))
                    }
                    None => {
                        let at = local(r)?;
                        let fmt = format_reduced(&fmt, at)?;
                        write!(&mut text, "{}", at.format(&fmt))
                    }
                }
                .context("invalid date output")?;
                self.spend(text.len(), "date output limit")?;
                return Ok(S(text.into()));
            }
            ("Ljava/time/LocalDate;", "atStartOfDay", [r, z])
            | ("Ljava/time/LocalDateTime;", "atZone", [r, z]) => {
                let dt = zone(z)?
                    .from_local_datetime(&local(r)?)
                    .earliest()
                    .context("time zone gap")?;
                return self.zoned(dt.timestamp_millis(), z);
            }
            ("Ljava/time/ZoneOffset;", "ofHours", [N(hours)]) => {
                ensure!((-12..=14).contains(hours), "zone offset range");
                let r = self.alloc(class)?;
                // The zone database names fixed offsets with the sign reversed.
                let name = match *hours {
                    0 => "UTC".to_owned(),
                    h => format!("Etc/GMT{:+}", -h),
                };
                self.set(&r, "name", S(name.into()))?;
                return Ok(r);
            }
            ("Ljava/time/ZonedDateTime;", "now", [])
            | ("Ljava/time/ZonedDateTime;", "now", [_]) => {
                let zone = match args {
                    [zone] => zone.clone(),
                    _ => self.java_time("Ljava/time/ZoneId;", "systemDefault", &[])?,
                };
                return self.zoned(millis_now(), &zone);
            }
            (
                "Ljava/time/ZonedDateTime;"
                | "Ljava/time/LocalDateTime;"
                | "Ljava/time/LocalDate;"
                | "Ljava/time/YearMonth;"
                | "Ljava/time/Instant;",
                "minus" | "plus",
                [r, N(n), _, unit],
            ) => {
                let n = if method == "minus" {
                    n.checked_neg().context("time range")?
                } else {
                    *n
                };
                let delta = match field(unit, "name")?.text()? {
                    // Calendar months and years as a wall clock sees them.
                    name @ ("MONTHS" | "YEARS") => {
                        let months = if name == "YEARS" { 12 } else { 1 };
                        let months = n.checked_mul(months).context("time range")?;
                        let size = chrono::Months::new(months.unsigned_abs() as u32);
                        let to = if months < 0 {
                            local(r)?.checked_sub_months(size)
                        } else {
                            local(r)?.checked_add_months(size)
                        };
                        let moved = to.context("date range")?.and_utc().timestamp_millis();
                        moved.checked_sub(millis(r)?).context("time range")?
                    }
                    name => n.checked_mul(unit_millis(name)?).context("time range")?,
                };
                let ms = millis(r)?.checked_add(delta).context("time range")?;
                let instant = match self.get(r)?.fields.get("instant") {
                    Some(at) => Some(at.num()?.checked_add(delta).context("time range")?),
                    None => None,
                };
                let out = self.with_fields(class, r)?;
                self.set(&out, "ms", N(ms))?;
                if let Some(at) = instant {
                    self.set(&out, "instant", N(at))?;
                }
                return Ok(out);
            }
            ("Ljava/time/Instant;", "atZone", [r, z]) => {
                return self.zoned(millis(r)?, z);
            }
            (
                "Ljava/time/chrono/ChronoZonedDateTime;" | "Ljava/time/ZonedDateTime;",
                "toInstant",
                [r],
            ) => (
                "Ljava/time/Instant;",
                self.get(r)?
                    .fields
                    .get("instant")
                    .unwrap_or(field(r, "ms")?)
                    .num()?,
            ),
            ("Lkotlin/time/Clock$System;", "now", [_]) => ("Lkotlin/time/Instant;", millis_now()),
            ("Lkotlin/time/Instant$Companion;", "parse", [_, S(text)]) => (
                "Lkotlin/time/Instant;",
                DateTime::parse_from_rfc3339(text)?.timestamp_millis(),
            ),
            ("Lkotlin/time/Instant$Companion;", "fromEpochMilliseconds", [_, N(ms), ..]) => {
                ("Lkotlin/time/Instant;", *ms)
            }
            ("Lkotlin/time/Instant;", "compareTo", [a, b]) => {
                return Ok(N(millis(a)?.cmp(&millis(b)?) as i64))
            }
            ("Lkotlin/time/Instant;", "minus-UwyO8pc", [a, b]) => {
                let delta = millis(a)?
                    .checked_sub(millis(b)?)
                    .context("instant range")?;
                return Ok(N(delta.checked_mul(2_000_000).unwrap_or((delta << 1) | 1)));
            }
            ("Lkotlin/time/Instant;", "plus-LRDsOJo" | "minus-LRDsOJo", [r, N(duration), _]) => {
                let delta = if duration & 1 == 0 {
                    duration / 2_000_000
                } else {
                    duration >> 1
                };
                let delta = if method.starts_with("minus") {
                    -delta
                } else {
                    delta
                };
                (
                    class,
                    millis(r)?.checked_add(delta).context("instant overflow")?,
                )
            }
            ("Lkotlin/time/Instant$Companion;", "parseOrNull", [_, S(text)]) => {
                let Ok(t) = DateTime::parse_from_rfc3339(text) else {
                    return Ok(N(0));
                };
                ("Lkotlin/time/Instant;", t.timestamp_millis())
            }
            ("Lkotlin/time/Instant;", "toEpochMilliseconds", [r])
            | ("Ljava/time/Instant;", "toEpochMilli", [r]) => return Ok(N(millis(r)?)),
            ("Ljava/time/Instant;", "ofEpochMilli", [N(ms), _]) => (class, *ms),
            ("Ljava/time/Instant;", "ofEpochSecond", [N(s), _]) => {
                (class, s.checked_mul(1000).context("time range")?)
            }
            ("Ljava/time/LocalDateTime;", "now", [] | [_]) => {
                let now = now_in(args.first())?.naive_local();
                (class, now.and_utc().timestamp_millis())
            }
            ("Ljava/time/format/DateTimeFormatter;", "parse", [fmt, text @ S(_), query]) => {
                let read = [text.clone(), fmt.clone()];
                let at = self.java_time("Ljava/time/LocalDate;", "parse", &read)?;
                return self.call(query, "queryFrom", &[at]);
            }
            ("Ljava/time/LocalDate;", "from", [r]) => (class, millis(r)?),
            _ => bail!("unsupported host call {class}.{method}"),
        };
        DateTime::from_timestamp_millis(ms).context("date range")?;
        self.object(kind, "ms", N(ms))
    }
}

#[test]
fn quotes_follow_each_formatter() -> Result<()> {
    assert_eq!(pattern("yyyy 'a''b' ''")?, "%Y a'b '");
    assert!(pattern("yyyy 'open").is_err() && pattern("yyyyy").is_err());
    let lenient = |src| chrono_pattern(src, false, |_, _| Ok("%Y"));
    assert_eq!(lenient("y 'a''b' '' 'open 5%")?, "%Y ab ' open 5%%");
    Ok(())
}
