use crate::vm::{GuestException, Vm, V, V::*};
use anyhow::{bail, ensure, Context, Result};
use chrono::{format::StrftimeItems, DateTime, Datelike, NaiveDate, NaiveDateTime, TimeZone, Utc};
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
        if c == '\'' {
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
            chrono::format::parse(&mut parsed, text, StrftimeItems::new(&template)).ok()?;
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

const DAYS: [&str; 7] = [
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
                let old = field(r, "pattern")?.text()?;
                ensure!(old.len() + p.len() <= 128, "date pattern length");
                self.set(r, "pattern", S(format!("{old}{p}").into()))?;
                return Ok(r.clone());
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
                    r.text()?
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
                        write!(&mut text, "{}", at.with_timezone(&zone(own)?).format(&fmt))
                    }
                    None => write!(&mut text, "{}", local(r)?.format(&fmt)),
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
