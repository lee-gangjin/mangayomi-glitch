use crate::{
    apk::{u16at, u32at},
    dex::*,
    heap::{sorted, Fields, Reclaim, Serial, Text},
};
use anyhow::{bail, ensure, Context, Result};
use std::{
    collections::HashMap,
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
};

fn float_cmp(x: i64, y: i64) -> std::cmp::Ordering {
    let canonical = |n: i64| {
        let f = f32::from_bits(n as u32);
        if f.is_nan() {
            f32::NAN
        } else {
            f
        }
    };
    canonical(x).total_cmp(&canonical(y))
}

#[derive(Clone, PartialEq)]
#[cfg_attr(test, derive(Debug))]
pub enum V {
    N(i64),
    R(usize),
    S(Arc<str>),
    /// Bytes a stream or a body holds; only ever a field of a platform object.
    B(Arc<Vec<u8>>),
}
use V::*;

mod android;
mod calls;
mod collections;
mod common;
mod coroutines;
mod crypto;
pub(crate) use crypto::hmac_sha256;
mod dates;
mod extension;
mod java_io;
mod json;
mod kotlin_collections;
mod kotlin_text;
mod lang;
mod maps;
mod numbers;
mod patterns;
pub(crate) use patterns::java_syntax;
mod sockets;
mod source_filters;
mod source_models;
mod strings;
pub(crate) mod threads;
mod web;
mod webview;
impl V {
    pub fn num(&self) -> Result<i64> {
        match self {
            N(n) => Ok(*n),
            _ => bail!("expected number"),
        }
    }
    pub fn text(&self) -> Result<&str> {
        match self {
            S(s) => Ok(s),
            _ => bail!("expected string"),
        }
    }
    pub(crate) fn index(&self) -> Result<usize> {
        match self {
            R(i) => Ok(*i),
            _ => bail!("expected object"),
        }
    }
}

#[derive(Clone, Default)]
pub struct Object {
    pub(crate) browser: Option<crate::browser::BrowserHandle>,
    pub(crate) dom: Option<crate::http::jsoup::live::Node>,
    pub class: Arc<str>,
    pub fields: Fields,
    pub items: Vec<V>,
    pub(crate) buffer: Text,
}
pub struct Vm<'a> {
    pub utf16: Option<(Arc<str>, Vec<u16>)>,
    pub(crate) graphics: Option<crate::graphics::Drawing>,
    pub(crate) pace: Option<i64>,
    /// The status a refused request answers with, zero for no answer, and what was asked so far.
    pub(crate) refused: Option<(i64, Vec<V>)>,
    /// The request that came to the network while the clock was a made-up one.
    pub(crate) reached: Option<V>,
    /// A picture as the package's interceptors left it, kept out of the answer so it is never text.
    pub(crate) picture: Option<Vec<u8>>,
    /// Leaves each answer unasked until the package reads it, so the one it hands back unread is never fetched here.
    pub(crate) held: bool,
    pub store: crate::store::Store,
    pub(crate) files: crate::store::Files,
    pub cache: HashMap<String, V>,
    pub(crate) patterns: Vec<(String, [bool; 3], std::rc::Rc<fancy_regex::Regex>)>,
    pub class_tokens: HashMap<Arc<str>, V>,
    pub serial: Serial,
    pub(crate) gc: Reclaim,
    pub prefs: &'a [serde_json::Value],
    pub host: Option<&'a dyn crate::Host>,
    pub(crate) responses: Option<&'a std::cell::RefCell<crate::cache::Cache>>,
    pub resumes: usize,
    pub pending: Option<(V, V, bool)>,
    /// Guest threads that wait for a connection.
    pub(crate) threads: Vec<threads::Thread>,
    /// The frames of the thread that is being unwound.
    pub(crate) parked: Vec<threads::Frame>,
    pub calls: usize,
    pub status: u16,
    pub(crate) partial: bool,
    /// Steps kept back for a call that gathers from several places, as a video list does from its hosts: the place that runs out fails alone, once.
    pub(crate) spare_steps: usize,
    pub dex: &'a Program,
    pub statics: HashMap<Arc<str>, V>,
    pub heap: Vec<Object>,
    pub cancel: &'a AtomicBool,
    pub steps: usize,
    pub bytes: usize,
}
#[derive(Debug)]
pub(crate) enum GuestException {
    MissingMethod,
    MissingClassField,
    MissingField,
    BadDate,
    BadNumber,
    BadJson(String),
    Null(&'static str),
    Raised(&'static str, &'static str),
    Thrown {
        class: Arc<str>,
        object: usize,
        message: String,
    },
}
impl GuestException {
    pub(crate) fn bad_json(error: impl std::fmt::Display) -> Self {
        Self::BadJson(error.to_string())
    }
    fn class(&self) -> &str {
        match self {
            Self::MissingMethod => "Ljava/lang/NoSuchMethodException;",
            Self::MissingClassField => "Ljava/lang/NoSuchFieldException;",
            Self::MissingField => "Lkotlinx/serialization/MissingFieldException;",
            Self::BadDate => "Ljava/time/format/DateTimeParseException;",
            Self::BadNumber => "Ljava/lang/NumberFormatException;",
            Self::BadJson(_) => "Lkotlinx/serialization/json/internal/JsonDecodingException;",
            Self::Null(_) => "Ljava/lang/NullPointerException;",
            Self::Raised(class, _) => class,
            Self::Thrown { class, .. } => class,
        }
    }
}
impl std::fmt::Display for GuestException {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        f.write_str(match self {
            Self::MissingMethod => "NoSuchMethodException",
            Self::MissingClassField => "NoSuchFieldException",
            Self::MissingField => "missing required serialized field",
            Self::BadDate => "DateTimeParseException",
            Self::BadNumber => "NumberFormatException",
            Self::Null(message) | Self::Raised(_, message) => message,
            Self::BadJson(message) | Self::Thrown { message, .. } => message,
        })
    }
}
impl std::error::Error for GuestException {}
pub const SANIME: &str = "Leu/kanade/tachiyomi/animesource/model/SAnime;";
pub const EPISODE: &str = "Leu/kanade/tachiyomi/animesource/model/SEpisode;";
pub const TRACK: &str = "Leu/kanade/tachiyomi/animesource/model/Track;";
pub const VIDEO: &str = "Leu/kanade/tachiyomi/animesource/model/Video;";
pub const MANGA: &str = "Leu/kanade/tachiyomi/source/model/SManga;";
pub const CHAPTER: &str = "Leu/kanade/tachiyomi/source/model/SChapter;";
/// Calls inside calls. Packages in use nest up to 42 deep, and each level takes a few kilobytes of the thread's stack.
pub(crate) const DEPTH: usize = 64;
/// A compiled pattern. One Unicode `\w` is 50 KB, and patterns in use reach 250 KB.
pub(crate) const REGEX_SIZE: usize = 512 << 10;
pub(crate) const HTTP_EXCEPTION: &str = "Leu/kanade/tachiyomi/network/HttpException;";
const REVERSED: &str = "Lkotlin/comparisons/ReversedComparator;";
const IGNORE_CASE: &str = "Ljava/lang/String$CaseInsensitiveComparator;";
const COMPARE_BY: &str = "Lkotlin/comparisons/ComparisonsKt$compareBy;";

/// A default Collator's order: letters first without their case, then lowercase before uppercase.
// shortcut: accents and locale rules are not weighed; use ICU collation
// if an extension's result depends on them.
fn collate(a: &str, b: &str) -> i64 {
    a.to_lowercase().cmp(&b.to_lowercase()).then(b.cmp(a)) as i64
}

/// A TimeZone ID: a region, or GMT with an offset. Anything else is GMT, as in Java.
fn time_zone(id: &str) -> std::result::Result<chrono_tz::Tz, chrono::FixedOffset> {
    if let Ok(region) = id.parse() {
        return Ok(region);
    }
    let offset = id.strip_prefix("GMT").and_then(|text| {
        let sign = match text.as_bytes().first()? {
            b'+' => 1,
            b'-' => -1,
            _ => return None,
        };
        let (hours, minutes) = match &text[1..] {
            digits if digits.contains(':') => digits.split_once(':')?,
            digits if digits.len() > 2 => digits.split_at(digits.len() - 2),
            digits => (digits, "0"),
        };
        let (hours, minutes) = (hours.parse::<i32>().ok()?, minutes.parse::<i32>().ok()?);
        (hours < 24 && minutes < 60)
            .then(|| chrono::FixedOffset::east_opt(sign * (hours * 3600 + minutes * 60)))?
    });
    Err(offset.unwrap_or(chrono::FixedOffset::east_opt(0).unwrap()))
}
fn zone_shift(id: &str, ms: i64, wall: bool) -> i64 {
    use chrono::{Offset, TimeZone};
    let Some(at) = chrono::DateTime::from_timestamp_millis(ms).map(|v| v.naive_utc()) else {
        return 0;
    };
    let seconds = match time_zone(id) {
        Err(fixed) => fixed.local_minus_utc(),
        Ok(zone) if wall => zone
            .offset_from_local_datetime(&at)
            .earliest()
            .map_or(0, |v| v.fix().local_minus_utc()),
        Ok(zone) => zone.offset_from_utc_datetime(&at).fix().local_minus_utc(),
    };
    i64::from(seconds) * 1000
}
fn has_offset(pattern: &str) -> bool {
    pattern
        .split('\'')
        .step_by(2)
        .any(|part| part.contains(['Z', 'X', 'z']))
}
fn calendar_get(ms: i64, field: i64) -> Result<i64> {
    use chrono::{Datelike, Timelike};
    let at = chrono::DateTime::from_timestamp_millis(ms).context("calendar range")?;
    Ok(match field {
        1 => at.year().into(),
        2 => at.month0().into(),
        5 => at.day().into(),
        6 => at.ordinal().into(),
        7 => i64::from(at.weekday().num_days_from_sunday()) + 1,
        10 => i64::from(at.hour() % 12),
        11 => at.hour().into(),
        12 => at.minute().into(),
        13 => at.second().into(),
        14 => at.timestamp_subsec_millis().into(),
        _ => bail!("unsupported calendar field"),
    })
}
fn calendar_add(ms: i64, field: i64, n: i64) -> Result<i64> {
    let unit = match field {
        1 | 2 => {
            let at = chrono::DateTime::from_timestamp_millis(ms).context("calendar range")?;
            let months = n.checked_mul(if field == 1 { 12 } else { 1 });
            let count = chrono::Months::new(u32::try_from(
                months.context("calendar range")?.unsigned_abs(),
            )?);
            let moved = if n < 0 {
                at.checked_sub_months(count)
            } else {
                at.checked_add_months(count)
            };
            return Ok(moved.context("calendar range")?.timestamp_millis());
        }
        3 | 4 => 604_800_000,
        5..=7 => 86_400_000,
        10 | 11 => 3_600_000,
        12 => 60_000,
        13 => 1000,
        14 => 1,
        _ => bail!("unsupported calendar field"),
    };
    n.checked_mul(unit)
        .and_then(|n| ms.checked_add(n))
        .context("calendar range")
}
// shortcut: month and day names are English whatever the Locale; a date in
// another language does not parse and reads as missing.
fn date_pattern(pattern: &str) -> Result<String> {
    crate::time::chrono_pattern(pattern, false, |c, run| {
        Ok(match (c, run) {
            ('y', 2) => "%y",
            ('y', _) => "%Y",
            ('M' | 'L', 1) => "%-m",
            ('M' | 'L', 2) => "%m",
            ('M' | 'L', 3) => "%b",
            ('M' | 'L', _) => "%B",
            ('d', 1) => "%-d",
            ('d', _) => "%d",
            ('H', 1) => "%-H",
            ('H', _) => "%H",
            ('h', 1) => "%-I",
            ('h', _) => "%I",
            ('m', 1) => "%-M",
            ('m', _) => "%M",
            ('s', 1) => "%-S",
            ('s', _) => "%S",
            ('S', _) => "%3f",
            ('a', _) => "%p",
            ('E', 1..=3) => "%a",
            ('E', _) => "%A",
            ('Z', _) => "%z",
            ('X', _) => "%#z",
            ('z', _) => "%Z",
            _ => bail!("unsupported date format"),
        })
    })
}

/// As SimpleDateFormat: text after the pattern is ignored, and missing fields start at 1970-01-01 00:00 UTC.
fn parse_date(text: &str, pattern: &str) -> Option<i64> {
    let mut parsed = chrono::format::Parsed::new();
    let items = chrono::format::StrftimeItems::new(pattern);
    chrono::format::parse_and_remainder(&mut parsed, text.trim_start(), items).ok()?;
    if parsed.year().is_none() && parsed.year_mod_100().is_none() {
        parsed.set_year(1970).ok()?;
    }
    if parsed.month().is_none() {
        parsed.set_month(1).ok()?;
    }
    if parsed.day().is_none() {
        parsed.set_day(1).ok()?;
    }
    if parsed.hour_div_12().is_none() && parsed.hour_mod_12().is_some() {
        parsed.set_ampm(false).ok()?;
    }
    if parsed.hour_mod_12().is_some() && parsed.minute().is_none() {
        parsed.set_minute(0).ok()?;
    }
    let time = match parsed.hour_mod_12() {
        Some(_) => parsed.to_naive_time().ok()?,
        None => chrono::NaiveTime::MIN,
    };
    let local = parsed.to_naive_date().ok()?.and_time(time).and_utc();
    Some(local.timestamp_millis() - i64::from(parsed.offset().unwrap_or(0)) * 1000)
}

fn charset_name(name: &str) -> Result<&'static str> {
    ensure!(
        name.starts_with(|ch: char| ch.is_ascii_alphanumeric())
            && name
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b"-+._:".contains(&b)),
        "IllegalCharsetNameException"
    );
    Ok(match name.to_ascii_lowercase().as_str() {
        "utf-8" | "utf8" | "unicode-1-1-utf-8" => "UTF-8",
        "windows-31j" | "cswindows31j" | "ms932" | "windows-932" => "windows-31j",
        "shift_jis" | "shift-jis" | "sjis" | "ms_kanji" | "x-sjis" | "csshiftjis" => "Shift_JIS",
        "euc-kr" | "cseuckr" | "ks_c_5601-1987" | "euc_kr" | "euckr" | "5601" | "ksc5601_1987"
        | "ksc5601" | "ksc_5601" | "ksc5601-1987" => "EUC-KR",
        "iso-8859-1" | "iso_8859_1" | "iso8859_1" | "latin1" => "ISO-8859-1",
        "us-ascii" | "us_ascii" | "ascii" => "US-ASCII",
        "gbk" | "gb2312" | "gb18030" => "GB18030",
        "big5" => "Big5",
        "x-windows-949" | "ms949" | "ms_949" | "windows-949" | "windows949" => "x-windows-949",
        _ => bail!(GuestException::Raised(
            "Ljava/nio/charset/UnsupportedCharsetException;",
            "UnsupportedCharsetException"
        )),
    })
}
fn property_type(class: &str) -> Option<(i64, bool)> {
    let kind = class.strip_prefix("Lkotlin/jvm/internal/")?;
    let ty = kind.strip_prefix("Mutable").unwrap_or(kind);
    let arity = match ty
        .strip_prefix("PropertyReference")?
        .strip_suffix("Impl;")?
    {
        "0" => 0,
        "1" => 1,
        "2" => 2,
        _ => return None,
    };
    Some((arity, ty != kind))
}
impl<'a> Vm<'a> {
    /// An interpreter with nothing loaded and nobody to ask.
    pub(crate) fn idle(dex: &'a Program, cancel: &'a AtomicBool, steps: usize) -> Self {
        Self {
            utf16: None,
            graphics: None,
            pace: None,
            refused: None,
            reached: None,
            picture: None,
            held: false,
            store: Default::default(),
            files: Default::default(),
            cache: Default::default(),
            patterns: Default::default(),
            class_tokens: Default::default(),
            serial: Default::default(),
            gc: Default::default(),
            prefs: &[],
            host: None,
            responses: None,
            resumes: 0,
            pending: None,
            threads: vec![],
            parked: vec![],
            calls: 0,
            status: 0,
            partial: false,
            spare_steps: 0,
            dex,
            statics: Default::default(),
            heap: vec![],
            cancel,
            steps,
            bytes: crate::TEXT_LIMIT,
        }
    }
}
impl Vm<'_> {
    fn class_token(&mut self, class: Arc<str>) -> Result<V> {
        if let Some(token) = self.class_tokens.get(&class) {
            return Ok(token.clone());
        }
        let token = self.object("Ljava/lang/Class;", "name", S(class.clone()))?;
        self.pin();
        self.class_tokens.insert(class, token.clone());
        Ok(token)
    }
    /// The one object a platform class keeps under a static name.
    pub(crate) fn constant(&mut self, class: &str, name: &str) -> Result<V> {
        if class == "Lokhttp3/MultipartBody;"
            && matches!(
                name,
                "FORM" | "MIXED" | "ALTERNATIVE" | "DIGEST" | "PARALLEL"
            )
        {
            let kind = if name == "FORM" {
                "form-data".to_owned()
            } else {
                name.to_ascii_lowercase()
            };
            return self.object(
                "Lokhttp3/MediaType;",
                "value",
                S(format!("multipart/{kind}").into()),
            );
        }
        let key = format!("{class}:{name}");
        if let Some(existing) = self.class_tokens.get(key.as_str()) {
            return Ok(existing.clone());
        }
        let value = match class.strip_suffix(';').filter(|_| name == "Companion") {
            Some(outer) => self.alloc(&format!("{outer}$Companion;"))?,
            None => self.alloc(class)?,
        };
        self.pin();
        self.class_tokens.insert(key.into(), value.clone());
        self.set(&value, "name", S(name.into()))?;
        let (field, held) = match (class, name) {
            ("Ljava/time/DayOfWeek;", name) => {
                let ordinal = crate::time::DAYS.iter().position(|n| *n == name).context("invalid day of week")?;
                ("ordinal", N(ordinal as i64))
            }
            ("Ljava/time/format/DateTimeFormatter;", _) => {
                let pattern = match name {
                    "ISO_LOCAL_DATE" => "%Y-%m-%d",
                    "ISO_LOCAL_DATE_TIME" => "%Y-%m-%dT%H:%M[:%S%.f]",
                    _ => bail!("unsupported static field {class}.{name}"),
                };
                ("pattern", S(pattern.into()))
            }
            ("Ljava/lang/Boolean;", _) => ("value", N((name == "TRUE") as i64)),
            (
                "Leu/kanade/tachiyomi/source/model/UpdateStrategy;"
                | "Leu/kanade/tachiyomi/animesource/model/AnimeUpdateStrategy;",
                _,
            ) => ("ordinal", N((name == "ONLY_FETCH_ONCE") as i64)),
            ("Lkotlinx/serialization/protobuf/ProtoIntegerType;", _) => {
                let place = ["DEFAULT", "SIGNED", "FIXED"]
                    .iter()
                    .position(|n| *n == name);
                ("ordinal", N(place.context("integer type")? as i64))
            }
            _ => return Ok(value),
        };
        self.set(&value, field, held)?;
        Ok(value)
    }
    /// The one boxed object the JVM keeps for each truth value.
    fn boolean(&mut self, value: bool) -> Result<V> {
        self.constant("Ljava/lang/Boolean;", if value { "TRUE" } else { "FALSE" })
    }
    pub fn alloc(&mut self, class: &str) -> Result<V> {
        ensure!(
            self.heap.len() < self.object_room() && class.len() <= 512,
            "object limit"
        );
        let class = self.name(class);
        if self.heap.len() == self.heap.capacity() {
            // Doubling a heap of a hundred thousand objects is what a phone notices.
            self.heap.reserve_exact(self.heap.len() / 4 + 64);
        }
        self.heap.push(Object {
            class,
            ..Default::default()
        });
        Ok(R(self.heap.len() - 1))
    }
    pub fn get(&self, r: &V) -> Result<&Object> {
        self.heap.get(r.index()?).context("bad reference")
    }
    pub(crate) fn edit(&mut self, r: &V) -> Result<&mut Object> {
        let i = r.index()?;
        self.wrote(i);
        self.heap.get_mut(i).context("bad reference")
    }
    pub(crate) fn copy_items(&mut self, r: &V) -> Result<Vec<V>> {
        let size = self.get(r)?.items.len() * std::mem::size_of::<V>();
        self.spend(size, "collection budget")?;
        Ok(self.get(r)?.items.clone())
    }
    pub fn set(&mut self, r: &V, key: &str, v: V) -> Result<()> {
        ensure!(key.len() <= 128, "field limit");
        let key = self.name(key);
        self.set_named(r, key, v)
    }
    fn set_named(&mut self, r: &V, key: Arc<str>, v: V) -> Result<()> {
        let fields = &mut self.edit(r)?.fields;
        ensure!(
            fields.len() < 128 || fields.contains_key(&key),
            "field limit"
        );
        fields.insert(key, v);
        Ok(())
    }
    pub(crate) fn run_job(&mut self, job: &V, scope: &V, block: &V, depth: usize) -> Result<()> {
        let (unit, method) = self.method(block, "invoke", "missing launch body")?;

        let outcome = self
            .execute(
                unit,
                method,
                &[block.clone(), scope.clone(), N(0)],
                depth + 1,
            )
            .and_then(|value| self.complete(value));
        if let Err(error) = outcome {
            ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
            self.pending = None;
            if self.cache.contains_key("androidx.preference.edited") {
                // A failed child job is distinct from the listener's Boolean acceptance of the preference.
                self.cache
                    .insert("androidx.preference.jobFailed".into(), N(1));
            }
            self.set(job, "failure", S(error.to_string().into()))?;
        }
        Ok(())
    }
    pub fn dispatch_messages(&mut self) -> Result<()> {
        if let Some(queue) = self.cache.get("android.os.Looper").cloned() {
            ensure!(
                self.cache
                    .insert("android.os.dispatching".into(), N(1))
                    .is_none(),
                "reentrant handler dispatch"
            );
            let mut i = 0;
            let mut outcome = Ok(N(0));
            while let (true, Some(action)) = (outcome.is_ok(), self.get(&queue)?.items.get(i)) {
                outcome = self.call(&action.clone(), "run", &[]);
                i += 1;
            }
            self.edit(&queue)?.items.clear();
            self.cache.remove("android.os.dispatching");
            outcome?;
        }
        Ok(())
    }
    fn match_result(
        &mut self,
        text: &Arc<str>,
        found: &fancy_regex::Captures<patterns::Timed>,
    ) -> Result<V> {
        let whole = found.get(0).context("missing match")?;
        let out = self.alloc("Lkotlin/text/MatchResult;")?;
        let mut absent = 0;
        for (i, group) in found.iter().take(64).enumerate() {
            absent |= (group.is_none() as i64) << i;
            let part = group.map_or("", |g| g.as_str());
            self.spend(part.len(), "text limit")?;
            self.edit(&out)?.items.push(S(part.into()));
        }
        self.set(&out, "absent", N(absent))?;
        self.set(&out, "input", S(text.clone()))?;
        self.set(&out, "from", N(whole.start() as i64))?;
        self.set(&out, "to", N(whole.end() as i64))?;
        Ok(out)
    }
    fn sort_values<T>(&self, items: &mut [T], key: impl Fn(&T) -> &V) -> Result<()> {
        let mut failure = None;
        items.sort_by(|a, b| match self.natural(key(a), key(b)) {
            Ok(order) => order,
            Err(e) => {
                failure.get_or_insert(e);
                std::cmp::Ordering::Equal
            }
        });
        failure.map_or(Ok(()), Err)
    }
    fn host_compare(&mut self, comparator: &V, a: &V, b: &V) -> Result<i64> {
        match &*self.get(comparator)?.class.clone() {
            "Ljava/text/Collator;" => Ok(collate(a.text()?, b.text()?)),
            COMPARE_BY => {
                for selector in self.copy_items(comparator)? {
                    let x = self.call(&selector, "invoke", std::slice::from_ref(a))?;
                    let y = self.call(&selector, "invoke", std::slice::from_ref(b))?;
                    let order = self.compare_values(&x, &y)?;
                    if order != 0 {
                        return Ok(order);
                    }
                }
                Ok(0)
            }
            REVERSED => {
                let inner = self.field(comparator, "of", "comparator")?.clone();
                self.compare_by(&inner, b, a, 0)
            }
            IGNORE_CASE => {
                let fold = |v: &V| Ok::<_, anyhow::Error>(v.text()?.to_uppercase().to_lowercase());
                Ok(fold(a)?.encode_utf16().cmp(fold(b)?.encode_utf16()) as i64)
            }
            _ => bail!("missing comparator"),
        }
    }
    pub fn call(&mut self, this: &V, name: &str, args: &[V]) -> Result<V> {
        let class = self.get(this)?.class.clone();
        let (unit, m) = self
            .dex
            .find(&class, name)?
            .with_context(|| format!("missing {name}"))?;
        let mut input = vec![this.clone()];
        input.extend_from_slice(args);
        let result = self
            .execute(unit, m, &input, 0)
            .with_context(|| name.to_owned())?;
        self.complete(result)
    }
    fn format_zone(&self, format: &V) -> Result<Arc<str>> {
        let zone = self.get(format)?.fields.get("zone").filter(|z| **z != N(0));
        let id = zone.map(|z| self.get(z)).transpose()?;
        Ok(match id.and_then(|z| z.fields.get("id")) {
            Some(S(id)) => id.clone(),
            _ => "GMT".into(),
        })
    }
    fn await_deferred(&mut self, d: &V, depth: usize) -> Result<V> {
        let obj = self.get(d)?;
        if let Some(result) = obj.fields.get("result") {
            return Ok(result.clone());
        }
        let lambda = obj
            .fields
            .get("lambda")
            .context("missing deferred body")?
            .clone();
        let scope = obj
            .fields
            .get("scope")
            .context("missing deferred scope")?
            .clone();
        let (unit, method) = self.method(&lambda, "invoke", "missing deferred method")?;
        ensure!(self.pending.is_none(), "cannot await while suspended");
        let out = self.execute(unit, method, &[lambda, scope, N(0)], depth + 1)?;
        let value = self.complete(out)?;
        self.set(d, "result", value.clone())?;
        Ok(value)
    }
    fn complete(&mut self, result: V) -> Result<V> {
        ensure!(self.resumes < 8, "nested continuation limit");
        self.resumes += 1;
        let outcome = self.resume(result);
        self.resumes -= 1;
        outcome
    }
    fn resume(&mut self, mut result: V) -> Result<V> {
        while let Some((call, continuation, success)) = self.pending.take() {
            ensure!(result == N(i64::MIN), "lost suspended continuation");
            let mut outcome = self.answer(&call, success);
            let mut frame = continuation;
            while frame != N(0) {
                let obj = self.get(&frame)?;
                let parent = obj
                    .fields
                    .get("completion")
                    .cloned()
                    .context("missing parent continuation")?;
                let class = obj.class.clone();
                let (unit, m) = self
                    .dex
                    .find(&class, "invokeSuspend")?
                    .context("missing resume method")?;
                let input = outcome.or_else(|e| self.failure(e))?;
                outcome = self.execute(unit, m, &[frame, input], 0);
                if self.pending.is_some() {
                    break;
                }
                frame = parent
            }
            result = outcome?;
        }
        Ok(result)
    }
    fn answer(&mut self, call: &V, success: bool) -> Result<V> {
        let response = self.exchange(call, success)?;
        let Some(callback) = self.get(call)?.fields.get("callback").cloned() else {
            return Ok(response);
        };
        let (unit, method) = self.method(&callback, "onResponse", "missing callback")?;
        self.execute(unit, method, &[callback, call.clone(), response], 0)?;
        let state = self.field(call, "state", "missing continuation state")?;
        self.field(state, "result", "callback did not resume")
            .cloned()
    }
    /// The object a guest handler receives, or the error itself when it is not the guest's to catch.
    fn caught(&mut self, error: anyhow::Error) -> Result<V> {
        let Some(guest) = error.downcast_ref::<GuestException>() else {
            return Err(error);
        };
        if let GuestException::Thrown { object, .. } = guest {
            return Ok(R(*object));
        }
        let made = self.alloc(guest.class())?;
        *self.edit(&made)?.buffer = guest.to_string();
        Ok(made)
    }
    /// A suspended caller is handed the exception, so its own `try` sees it.
    fn failure(&mut self, error: anyhow::Error) -> Result<V> {
        let exception = self.caught(error)?;
        self.object("Lkotlin/Result$Failure;", "exception", exception)
    }
    pub(crate) fn thrown(&self, exception: &V) -> Result<GuestException> {
        let R(object) = *exception else {
            bail!("exception: null");
        };
        let value = self.get(exception)?;
        let message = if &*value.class == HTTP_EXCEPTION {
            let code = value.fields.get("code").context("missing HTTP code")?;
            format!("HTTP {}", code.num()?)
        } else {
            format!("exception: {}", &*value.buffer)
        };
        Ok(GuestException::Thrown {
            class: value.class.clone(),
            object,
            message,
        })
    }
    pub fn initialize(&mut self, class: &str, depth: usize) -> Result<()> {
        if self.statics.contains_key(class) {
            return Ok(());
        }
        let start = self.dex.find(class, "<clinit>")?;
        let given = self.dex.default_statics(class);
        if start.is_some() || given.is_some() {
            let fields = self.alloc(class)?;
            self.pin();
            for (name, value) in given.unwrap_or_default() {
                self.edit(&fields)?
                    .fields
                    .insert(name.clone(), value.clone());
            }
            self.statics.insert(class.into(), fields);
        }
        if let Some((unit, m)) = start {
            self.execute(unit, m, &[], depth + 1)?;
        }
        Ok(())
    }
    fn charset_label(&self, value: &V) -> Result<&'static str> {
        let name = if let S(s) = value {
            s.as_ref()
        } else {
            self.field(value, "name", "missing charset")?.text()?
        };
        if name == "UTF_8" {
            Ok("UTF-8")
        } else {
            charset_name(name)
        }
    }
    fn charset(&self, value: &V) -> Result<&'static encoding_rs::Encoding> {
        match self.charset_label(value)? {
            "UTF-8" => Ok(encoding_rs::UTF_8),
            "windows-31j" | "Shift_JIS" => Ok(encoding_rs::SHIFT_JIS),
            "EUC-KR" | "x-windows-949" => Ok(encoding_rs::EUC_KR),
            "GB18030" => Ok(encoding_rs::GB18030),
            "Big5" => Ok(encoding_rs::BIG5),
            _ => bail!("UnsupportedCharsetException"),
        }
    }
    fn decode_bytes(&self, bytes: &[u8], charset: &V) -> Result<String> {
        Ok(match self.charset_label(charset)? {
            "ISO-8859-1" => encoding_rs::mem::decode_latin1(bytes).into_owned(),
            "US-ASCII" => String::from_utf8_lossy(bytes).into_owned(),
            _ => {
                let codec = self.charset(charset)?;
                codec.decode_without_bom_handling(bytes).0.into_owned()
            }
        })
    }
    fn encode_text<'t>(&self, text: &'t str, charset: &V) -> Result<std::borrow::Cow<'t, [u8]>> {
        let last = match self.charset_label(charset)? {
            "ISO-8859-1" => 0xff,
            "US-ASCII" => 0x7f,
            _ => 0,
        };
        if last > 0 {
            let byte = |unit: char| {
                if unit as u32 <= last {
                    unit as u8
                } else {
                    b'?'
                }
            };
            return Ok(text.chars().map(byte).collect::<Vec<_>>().into());
        }
        let codec = self.charset(charset)?;
        if codec == encoding_rs::EUC_KR {
            // encoding_rs includes UHC extensions. Java EUC-KR only accepts KS X 1001.
            let strict = self.charset_label(charset)? == "EUC-KR";
            let mut out = Vec::with_capacity(text.len());
            for ch in text.chars() {
                if ch.is_ascii() {
                    out.push(ch as u8);
                    continue;
                }
                let mut buf = [0; 4];
                let (bytes, _, errors) = codec.encode(ch.encode_utf8(&mut buf));
                if errors || (strict && !bytes.iter().all(|b| (0xa1..=0xfe).contains(b))) {
                    out.push(b'?')
                } else {
                    out.extend_from_slice(&bytes)
                }
            }
            return Ok(out.into());
        }
        let (data, _, errors) = codec.encode(text);
        ensure!(!errors, "unmappable character");
        Ok(data)
    }
    fn fill_array(&mut self, target: &V, payload: &[u8]) -> Result<()> {
        let array = self.get(target)?;
        let width = match &*array.class {
            "[B" | "[Z" => 1,
            "[S" | "[C" => 2,
            "[I" | "[F" => 4,
            "[J" | "[D" => 8,
            _ => bail!("expected primitive array"),
        };
        ensure!(
            u16at(payload, 0)? == 0x0300 && u16at(payload, 2)? == width,
            "bad array payload"
        );
        let count = u32at(payload, 4)?;
        ensure!(count <= array.items.len(), "array payload too long");
        let size = count.checked_mul(width).context("array size")?;
        let data = payload
            .get(8..)
            .and_then(|p| p.get(..size.next_multiple_of(2)))
            .context("short array payload")?;
        let data = &data[..size];
        ensure!(
            &*array.class != "[Z" || data.iter().all(|v| *v <= 1),
            "invalid boolean"
        );
        self.tick(count, "array budget")?;
        let array = self.edit(target)?;
        for (slot, bytes) in array.items.iter_mut().zip(data.chunks_exact(width)) {
            *slot = N(match width {
                1 => bytes[0] as i8 as i64,
                2 if &*array.class == "[C" => u16::from_le_bytes(bytes.try_into()?) as i64,
                2 => i16::from_le_bytes(bytes.try_into()?) as i64,
                4 => i32::from_le_bytes(bytes.try_into()?) as i64,
                _ => i64::from_le_bytes(bytes.try_into()?),
            });
        }
        Ok(())
    }
    pub(crate) fn execute(
        &mut self,
        unit: &Dex,
        m: &Member,
        args: &[V],
        depth: usize,
    ) -> Result<V> {
        if m.code.is_none() {
            return self.interpret(unit, m, args, depth);
        }
        self.scoped(|vm| vm.interpret(unit, m, args, depth))
    }
    fn interpret(&mut self, unit: &Dex, m: &Member, args: &[V], depth: usize) -> Result<V> {
        ensure!(depth < DEPTH, "call depth exceeded {}.{}", m.class, m.name);
        let Some(code) = m.code else {
            if let Some((unit, callee)) = self.dex.find(&m.class, &m.name)? {
                return self.execute(unit, callee, args, depth);
            }
            self.charge_walk(&m.name, args)?;
            let owner = self.dex.outside(&m.class);
            if owner != &*m.class && !m.name.starts_with('<') {
                return self.host(&m.under(owner), args, depth);
            }
            return self.host(m, args, depth);
        };
        let b = &unit.data;
        let count = u16at(b, code)?;
        ensure!(
            count <= 1024 && args.len() <= count && u16at(b, code + 2)? == args.len(),
            "unsupported frame {}.{} registers {count}, arguments {} of {}",
            m.class,
            m.name,
            args.len(),
            u16at(b, code + 2)?
        );
        let size = u32at(b, code + 12)?;
        ensure!(size <= 65536, "method size limit");
        let mut regs = vec![N(0); count];
        regs[count - args.len()..].clone_from_slice(args);
        self.frame(unit, m, regs, 0, None, depth)
    }
    /// Runs a method from `pc`, where `returned` is what the invoke there came back with.
    fn frame(
        &mut self,
        unit: &Dex,
        m: &Member,
        mut regs: Vec<V>,
        mut pc: usize,
        mut returned: Option<Result<V>>,
        depth: usize,
    ) -> Result<V> {
        let b = &unit.data;
        let code = m.code.context("frame without code")?;
        let size = u32at(b, code + 12)?;
        let words = b
            .get(code + 16..code + 16 + size * 2)
            .context("short method")?;
        let mut result = None;
        let mut exception = None;
        macro_rules! get {
            ($i:expr) => {
                regs.get($i).context("bad register")?.clone()
            };
        }
        macro_rules! put {
            ($i:expr,$v:expr) => {{
                let value = $v;
                *regs.get_mut($i).context("bad register")? = value;
            }};
        }
        macro_rules! next {
            () => {{
                let word = u16at(words, pc * 2)?;
                pc += 1;
                word
            }};
        }
        loop {
            if let Some(outcome) = returned.take() {
                match outcome {
                    Ok(v) => {
                        result = Some(v);
                        // Every invoke is three units long.
                        pc += 3;
                    }
                    Err(e) => {
                        if e.is::<threads::Parked>() {
                            self.park_frame(unit, m, pc, regs, depth);
                            return Err(e);
                        }
                        // Only guest exceptions enter a DEX handler; host policy, cancellation and limits always escape.
                        let Some(guest) = e.downcast_ref::<GuestException>() else {
                            return Err(e);
                        };
                        let kind = guest.class();
                        let Some(to) = self.catches(unit, code, size, pc, kind)? else {
                            return Err(e);
                        };
                        pc = to;
                        exception = Some(self.caught(e)?)
                    }
                }
            }
            ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
            if let Err(limit) = self.tick(1, "instruction limit") {
                ensure!(self.spare_steps > 0, limit);
                self.steps = std::mem::take(&mut self.spare_steps);
                bail!(GuestException::Raised(
                    "Ljava/io/IOException;",
                    "instruction limit"
                ));
            }
            self.audit()?;
            ensure!(pc < size, "bad jump");
            let start = pc;
            let first = next!();
            let op = first & 255;
            let hi = first >> 8;
            let (a, b) = (hi & 15, hi >> 4);
            match op {
                0 if hi == 0 => (),
                0x03 | 0x06 | 0x09 => {
                    let dest = next!();
                    let src = next!();
                    put!(dest, get!(src))
                }
                0x01 | 0x04 | 0x07 => put!(a, get!(b)),
                0x02 | 0x05 | 0x08 => put!(hi, get!(next!())),
                0x0d => put!(hi, exception.take().context("no exception")?),
                0x15 => put!(hi, N((next!() as i16 as i64) << 16)),
                0x20 => {
                    let ty = unit.types.get(next!()).context("bad instanceof")?;
                    let is_type = match get!(b) {
                        N(_) => false,
                        S(_) => self.dex.derives("Ljava/lang/String;", ty),
                        v => self.dex.derives(&self.get(&v)?.class, ty),
                    };
                    put!(a, N(is_type as i64))
                }
                0x21 => put!(a, N(self.get(&get!(b))?.items.len() as i64)),
                0x25 => {
                    let ty = unit.types.get(next!()).context("bad array type")?;
                    let first = next!();
                    let array = self.alloc(ty)?;
                    for i in first..first + hi {
                        self.edit(&array)?.items.push(get!(i))
                    }
                    result = Some(array)
                }
                0x0a..=0x0c => put!(hi, result.take().context("no result")?),
                0x0e => return Ok(N(0)),
                0x0f..=0x11 => return Ok(get!(hi)),
                0x12 => put!(a, N(((b as i64) << 60) >> 60)),
                0x13 | 0x16 => put!(hi, N(next!() as i16 as i64)),
                0x14 | 0x17 => {
                    let lo = next!();
                    put!(hi, N((lo | (next!() << 16)) as i32 as i64))
                }
                0x18 => {
                    let mut n = 0i64;
                    for i in 0..4 {
                        n |= (next!() as i64) << (16 * i)
                    }
                    put!(hi, N(n))
                }
                0x19 => put!(hi, N((next!() as i64) << 48)),
                0x1a => put!(
                    hi,
                    S(unit.strings.get(next!()).context("bad string")?.clone())
                ),
                0x1f => {
                    let ty = unit.types.get(next!()).context("bad cast")?;
                    let v = get!(hi);
                    if matches!(v, R(_))
                        && &*self.get(&v)?.class == "Luy/kohesive/injekt/api/InjektScope;"
                        && matches!(
                            &**ty,
                            "Landroid/app/Application;"
                                | "Lkotlinx/serialization/json/Json;"
                                | "Lkotlinx/serialization/protobuf/ProtoBuf;"
                        )
                    {
                        self.edit(&v)?.class = ty.clone();
                        if ty.ends_with("/Json;") {
                            // The app hands out Json { explicitNulls = false }.
                            self.set(&v, "setExplicitNulls", N(0))?;
                        }
                    }
                    ensure!(
                        v == N(0)
                            || matches!(v, R(_))
                                && (self.dex.derives(&self.get(&v)?.class, ty)
                                    || &**ty == "Ljava/lang/Object;"
                                    || (&**ty == "[Ljava/lang/Comparable;"
                                        && &*self.get(&v)?.class == "[Ljava/lang/String;"))
                            || matches!(v, S(_)) && self.dex.derives("Ljava/lang/String;", ty),
                        "unsupported cast to {ty} from {}",
                        self.get(&v)
                            .map_or("text".to_owned(), |o| o.class.to_string())
                    );
                }
                0x1c => {
                    let class = unit.types.get(next!()).context("bad type")?;
                    put!(hi, self.class_token(class.clone())?)
                }
                0x22 => {
                    let class = unit.types.get(next!()).context("bad class")?;
                    self.initialize(class, depth)?;
                    put!(hi, self.alloc(class)?)
                }
                0x24 => {
                    let ty = unit.types.get(next!()).context("bad array type")?;
                    let list = next!();
                    ensure!(b <= 5, "bad array size");
                    let array = self.alloc(ty)?;
                    for i in 0..b {
                        self.edit(&array)?.items.push(get!(if i == 4 {
                            a
                        } else {
                            (list >> (4 * i)) & 15
                        }))
                    }
                    result = Some(array)
                }
                0x1d | 0x1e => {
                    let r = get!(hi);
                    let count = self.get(&r)?.fields.get("monitor").map_or(Ok(0), V::num)?;
                    if op == 0x1d {
                        self.set(&r, "monitor", N(count + 1))?;
                    } else {
                        ensure!(count > 0, "unmatched monitor exit");
                        self.set(&r, "monitor", N(count - 1))?;
                    }
                }
                0x2f | 0x30 => {
                    let pair = next!();
                    let x = f64::from_bits(get!(pair & 255).num()? as u64);
                    let y = f64::from_bits(get!(pair >> 8).num()? as u64);
                    let order = x
                        .partial_cmp(&y)
                        .map_or(if op == 0x2f { -1 } else { 1 }, |v| v as i64);
                    put!(hi, N(order))
                }
                0x2d | 0x2e => {
                    let pair = next!();
                    let x = f32::from_bits(get!(pair & 255).num()? as u32);
                    let y = f32::from_bits(get!(pair >> 8).num()? as u32);
                    let order = x
                        .partial_cmp(&y)
                        .map_or(if op == 0x2d { -1 } else { 1 }, |o| o as i64);
                    put!(hi, N(order))
                }
                0x2b | 0x2c => {
                    let key = get!(hi).num()? as i32;
                    let offset = u32at(words, (start + 1) * 2)? as i32;
                    pc += 2;
                    let addr = start
                        .checked_add_signed(offset as isize)
                        .context("bad switch")?;
                    ensure!(
                        addr < size
                            && u16at(words, addr * 2)? == if op == 0x2b { 0x100 } else { 0x200 },
                        "bad switch table"
                    );
                    let len = u16at(words, addr * 2 + 2)?;
                    if op == 0x2c {
                        self.tick(len, "switch budget")?;
                        for i in 0..len {
                            if u32at(words, addr * 2 + 4 + i * 4)? as i32 == key {
                                let off = u32at(words, addr * 2 + 4 + (len + i) * 4)? as i32;
                                pc = start.wrapping_add_signed(off as isize);
                                break;
                            }
                        }
                        continue;
                    }
                    let first = u32at(words, addr * 2 + 4)? as i32;
                    let i = key.wrapping_sub(first) as u32 as usize;
                    if i < len {
                        let jump = u32at(words, addr * 2 + 8 + i * 4)? as i32;
                        pc = start.wrapping_add_signed(jump as isize)
                    }
                }
                0x23 => {
                    let len = get!(b).num()?;
                    let class = unit.types.get(next!()).context("bad array type")?;
                    // An array of plain numbers can hold every letter of one text.
                    let room = if class.len() == 2 {
                        self.text_room()
                    } else {
                        self.room(4096)
                    };
                    ensure!(
                        (0..=room as i64).contains(&len),
                        "array limit {len} in {}.{}",
                        m.class,
                        m.name
                    );
                    let array = self.alloc(class)?;
                    self.spend(len as usize * std::mem::size_of::<V>(), "array budget")?;
                    self.edit(&array)?.items = vec![N(0); len as usize];
                    put!(a, array)
                }
                0x26 => {
                    let offset = u32at(words, pc * 2)? as i32;
                    pc += 2;
                    let at = start
                        .checked_add_signed(offset as isize)
                        .context("bad array offset")?;
                    ensure!(at < size && at % 2 == 0, "bad array alignment");
                    self.fill_array(&get!(hi), &words[at * 2..])?;
                }
                0x27 => {
                    let thrown = get!(hi);
                    let error = self.thrown(&thrown)?;
                    if let Some(to) = self.catches(unit, code, size, start, error.class())? {
                        pc = to;
                        exception = Some(thrown);
                        continue;
                    }
                    return Err(error.into());
                }
                0x28 => pc = start.wrapping_add_signed(hi as i8 as isize),
                0x29 => pc = start.wrapping_add_signed(u16at(words, pc * 2)? as i16 as isize),
                0x31 => {
                    let pair = next!();
                    put!(
                        hi,
                        N(get!(pair & 255).num()?.cmp(&get!(pair >> 8).num()?) as i64)
                    )
                }
                0x32..=0x3d => {
                    let offset = next!() as i16;
                    let (x, y) = if op < 0x38 {
                        (get!(a), get!(b))
                    } else {
                        (get!(hi), N(0))
                    };
                    let take = match (op - 0x32) % 6 {
                        0 => x == y,
                        1 => x != y,
                        2 => x.num()? < y.num()?,
                        3 => x.num()? >= y.num()?,
                        4 => x.num()? > y.num()?,
                        _ => x.num()? <= y.num()?,
                    };
                    if take {
                        pc = start.wrapping_add_signed(offset as isize)
                    }
                }
                0x44..=0x4a => {
                    let pair = next!();
                    let i = usize::try_from(get!(pair >> 8).num()?)?;
                    put!(
                        hi,
                        self.get(&get!(pair & 255))?
                            .items
                            .get(i)
                            .context("bad array index")?
                            .clone()
                    )
                }
                0x4b..=0x51 => {
                    let pair = next!();
                    let i = usize::try_from(get!(pair >> 8).num()?)?;
                    *self
                        .edit(&get!(pair & 255))?
                        .items
                        .get_mut(i)
                        .context("bad array index")? = get!(hi);
                }
                0x52..=0x5f => {
                    let f = unit.fields.get(next!()).context("bad field")?;
                    let object = get!(b);
                    ensure!(
                        self.dex.derives(&self.get(&object)?.class, &f.class),
                        "wrong field owner"
                    );
                    if op < 0x59 {
                        put!(a, self.nullable(&object, &f.key)?)
                    } else {
                        self.set_named(&object, f.key.clone(), get!(a))?
                    }
                }
                0x60..=0x6d => {
                    let f = unit.fields.get(next!()).context("bad static")?;
                    if op == 0x62
                        && &*f.class == "Landroid/os/Build;"
                        && matches!(&*f.name, "MANUFACTURER" | "MODEL" | "ID")
                    {
                        // A guest sees neither the host model and build nor its user-supplied device name.
                        put!(hi, S("unknown".into()));
                        continue;
                    }
                    if (op == 0x62 && &*f.name == "RELEASE" || op == 0x60 && &*f.name == "SDK_INT")
                        && &*f.class == "Landroid/os/Build$VERSION;"
                    {
                        // AndroidCompat uses zero and null on non-Android hosts.
                        put!(hi, N(0));
                        continue;
                    }
                    if op == 0x62 && &*f.class == "Ljava/lang/Integer;" && &*f.name == "TYPE" {
                        put!(hi, self.class_token("I".into())?);
                        continue;
                    }
                    if op == 0x62
                        && &*f.class == "Lkotlinx/serialization/json/JsonNull;"
                        && &*f.name == "INSTANCE"
                    {
                        let value = self.json_element(serde_json::Value::Null)?;
                        put!(hi, value);
                        continue;
                    }
                    if op == 0x62 && &*f.class == "Lokhttp3/Headers;" && &*f.name == "EMPTY" {
                        let value = self.alloc("Lokhttp3/Headers;")?;
                        put!(hi, value);
                        continue;
                    }
                    if op == 0x62
                        && ((&*f.name == "Companion"
                            && matches!(
                                &*f.class,
                                MANGA
                                    | SANIME
                                    | EPISODE
                                    | CHAPTER
                                    | "Lkotlinx/serialization/json/JsonElement;"
                                    | "Lkotlinx/serialization/json/JsonObject;"
                                    | "Lkotlinx/serialization/json/JsonArray;"
                                    | "Lokio/ByteString;"
                                    | "Lkotlin/Result;"
                                    | "Leu/kanade/tachiyomi/animesource/model/Hoster;"
                                    | "Lokhttp3/RequestBody;"
                                    | "Lokhttp3/MultipartBody$Part;"
                                    | "Lokhttp3/ResponseBody;"
                                    | "Lokhttp3/MediaType;"
                                    | "Lokhttp3/HttpUrl;"
                                    | "Lokhttp3/Headers;"
                                    | "Lkotlin/time/Instant;"
                                    | "Lkotlin/time/Duration;"
                                    | "Lkotlin/text/Regex;"
                            ))
                            || (&*f.class == "Leu/kanade/tachiyomi/AppInfo;"
                                && &*f.name == "INSTANCE")
                            || (&*f.class == "Ljava/math/RoundingMode;" && &*f.name == "HALF_UP")
                            || (&*f.class == "Ljava/math/BigInteger;" && &*f.name == "ZERO")
                            || (&*f.class == "Lokio/ByteString;" && &*f.name == "EMPTY")
                            || (&*f.class == "Lokhttp3/MultipartBody;"
                                && matches!(
                                    &*f.name,
                                    "FORM" | "MIXED" | "ALTERNATIVE" | "DIGEST" | "PARALLEL"
                                ))
                            || (f
                                .class
                                .strip_prefix("Lkotlinx/serialization/descriptors/")
                                .is_some_and(|kind| kind.contains("Kind$"))
                                && &*f.name == "INSTANCE")
                            || matches!(
                                (&*f.class, &*f.name),
                                (
                                    "Landroid/graphics/Typeface;",
                                    "SANS_SERIF"
                                        | "DEFAULT"
                                        | "SERIF"
                                        | "MONOSPACE"
                                        | "DEFAULT_BOLD"
                                ) | ("Landroid/graphics/Bitmap$Config;", "ARGB_8888")
                                    | ("Landroid/graphics/Bitmap$CompressFormat;", "JPEG" | "PNG")
                                    | (
                                        "Landroid/text/Layout$Alignment;",
                                        "ALIGN_CENTER" | "ALIGN_NORMAL" | "ALIGN_OPPOSITE"
                                    )
                            )
                            || (&*f.class == "Lokhttp3/Dns;" && &*f.name == "SYSTEM")
                            || (&*f.class == "Lkotlinx/serialization/json/Json;"
                                && &*f.name == "Default")
                            || (&*f.class == "Lkotlin/random/Random;" && &*f.name == "Default")
                            || matches!(
                                &*f.class,
                                "Ljava/util/Locale;"
                                    | "Lokhttp3/CacheControl;"
                                    | "Lokhttp3/Protocol;"
                                    | "Lokhttp3/CookieJar;"
                                    | "Lokhttp3/Gzip;"
                                    | "Lokhttp3/brotli/Brotli;"
                                    | "Lokhttp3/zstd/Zstd;"
                                    | "Leu/kanade/tachiyomi/animesource/model/FetchType;"
                                    | "Leu/kanade/tachiyomi/animesource/model/ChapterType;"
                                    | "Ljava/util/concurrent/TimeUnit;"
                                    | "Ljava/text/Normalizer$Form;"
                                    | "Leu/kanade/tachiyomi/animesource/model/AnimeUpdateStrategy;"
                                    | "Lkotlinx/serialization/internal/DoubleSerializer;"
                                    | "Lkotlinx/serialization/internal/FloatSerializer;"
                                    | "Ljava/time/ZoneOffset;"
                                    | "Lkotlinx/serialization/internal/StringSerializer;"
                                    | "Lkotlinx/serialization/internal/BooleanSerializer;"
                                    | "Lkotlinx/serialization/internal/LongSerializer;"
                                    | "Lkotlinx/serialization/internal/IntSerializer;"
                                    | "Lkotlinx/serialization/internal/ByteArraySerializer;"
                                    | "Lkotlinx/serialization/protobuf/ProtoIntegerType;"
                                    | "Lkotlinx/serialization/json/JsonElementSerializer;"
                                    | "Lkotlinx/serialization/json/JsonArraySerializer;"
                                    | "Lkotlinx/serialization/json/JsonPrimitiveSerializer;"
                                    | "Lkotlin/Unit;"
                                    | "Lkotlinx/coroutines/GlobalScope;"
                                    | "Lkotlinx/coroutines/CoroutineExceptionHandler;"
                                    | "Lkotlin/LazyThreadSafetyMode;"
                                    | "Lkotlin/jvm/internal/StringCompanionObject;"
                                    | "Lkotlin/io/encoding/Base64;"
                                    | "Lkotlin/time/Clock$System;"
                                    | "Lkotlin/time/DurationUnit;"
                                    | "Lkotlin/time/TimeSource$Monotonic;"
                                    | "Ljava/util/logging/Level;"
                                    | "Ljava/time/temporal/ChronoUnit;"
                                    | "Ljava/time/DayOfWeek;"
                                    | "Ljava/time/temporal/ChronoField;"
                                    | "Ljava/time/temporal/WeekFields;"
                                    | "Ljava/time/format/DateTimeFormatter;"
                                    | "Ljava/time/format/TextStyle;"
                                    | "Lkotlinx/serialization/internal/InstantSerializer;"
                                    | "Lkotlinx/serialization/internal/UnitSerializer;"
                                    | "Lkotlinx/serialization/json/JsonObjectSerializer;"
                                    | "Lkotlin/text/RegexOption;"
                                    | "Lkotlin/text/Charsets;"
                                    | "Ljava/nio/charset/StandardCharsets;"
                                    | "Lkotlin/io/encoding/Base64$PaddingOption;"
                                    | "Ljava/lang/Boolean;"
                                    | "Leu/kanade/tachiyomi/source/model/UpdateStrategy;"
                            ))
                    {
                        put!(hi, self.constant(&f.class, &f.name)?)
                    } else {
                        self.initialize(&f.class, depth)?;
                        let slot = self
                            .statics
                            .get(&f.class)
                            .with_context(|| {
                                format!("unsupported static field {}.{}", f.class, f.name)
                            })?
                            .clone();
                        if op >= 0x67 {
                            self.set(&slot, &f.name, get!(hi))?
                        } else {
                            put!(hi, self.nullable(&slot, &f.name)?)
                        }
                    }
                }
                0x6e..=0x72 | 0x74..=0x78 => {
                    let index = next!();
                    let target = unit.methods.get(index).context("bad method index")?;
                    let list = next!();
                    let mut input = vec![];
                    if op < 0x74 {
                        ensure!(b <= 5, "invoke arity");
                        for i in 0..b {
                            input.push(get!(if i == 4 { a } else { (list >> (4 * i)) & 15 }))
                        }
                    } else {
                        for i in list..list + hi {
                            input.push(get!(i))
                        }
                    }
                    if op == 0x71 || op == 0x77 {
                        self.initialize(&target.class, depth)?
                    }
                    let resolved = if matches!(op, 0x6e | 0x72 | 0x74 | 0x78)
                        && matches!(input.first(), Some(R(_)))
                    {
                        let receiver = self.get(&input[0])?.class.clone();
                        if receiver != target.class {
                            self.dex
                                .lookup(&receiver, &target.name, Some((unit, index)))?
                        } else {
                            None
                        }
                    } else {
                        None
                    };
                    let (callee, target) = resolved.unwrap_or((unit, target));
                    if &*target.class == "Ljava/lang/String;"
                        && &*target.name == "<init>"
                        && input
                            .get(1)
                            .and_then(|v| self.get(v).ok())
                            .is_some_and(|v| matches!(&*v.class, "[B" | "[C"))
                    {
                        let array = self.get(&input[1])?;
                        let items = &array.items;
                        let (slice, rest) = match &input[2..] {
                            [N(start), N(len), rest @ ..] => {
                                let range = items
                                    .get(usize::try_from(*start)?..)
                                    .and_then(|s| s.get(..usize::try_from(*len).ok()?))
                                    .context("string range")?;
                                (range, rest)
                            }
                            rest => (items.as_slice(), rest),
                        };
                        let text = match (&*array.class, rest) {
                            ("[B", [charset]) => {
                                let bytes = slice
                                    .iter()
                                    .map(|v| v.num().map(|n| n as u8))
                                    .collect::<Result<Vec<_>>>()?;
                                self.decode_bytes(&bytes, charset)?
                            }
                            ("[C", []) => {
                                let units = slice
                                    .iter()
                                    .map(|v| v.num().map(|n| n as u16))
                                    .collect::<Result<Vec<_>>>()?;
                                String::from_utf16_lossy(&units)
                            }
                            _ => bail!("invalid string constructor"),
                        };
                        self.spend(text.len(), "text limit")?;
                        let value = S(text.into());
                        for reg in &mut regs {
                            if *reg == input[0] {
                                *reg = value.clone()
                            }
                        }
                        continue;
                    }
                    returned = Some(self.execute(callee, target, &input, depth + 1));
                    pc = start;
                }
                0x8d..=0x8f => {
                    let n = get!(b).num()?;
                    put!(
                        a,
                        N(match op {
                            0x8d => n as i8 as i64,
                            0x8e => n as u16 as i64,
                            _ => n as i16 as i64,
                        })
                    )
                }
                0xa6..=0xaa | 0xc6..=0xca => {
                    let (dest, left, right) = if op < 0xc6 {
                        let pair = next!();
                        (hi, pair & 255, pair >> 8)
                    } else {
                        (a, a, b)
                    };
                    let x = f32::from_bits(get!(left).num()? as u32);
                    let y = f32::from_bits(get!(right).num()? as u32);
                    let z = match op & 15 {
                        6 => x + y,
                        7 => x - y,
                        8 => x * y,
                        9 => x / y,
                        _ => x % y,
                    };
                    put!(dest, N(z.to_bits() as i64))
                }
                0xab..=0xaf | 0xcb..=0xcf => {
                    let (dest, left, right) = if op < 0xcb {
                        let pair = next!();
                        (hi, pair & 255, pair >> 8)
                    } else {
                        (a, a, b)
                    };
                    let x = f64::from_bits(get!(left).num()? as u64);
                    let y = f64::from_bits(get!(right).num()? as u64);
                    let z = match op & 15 {
                        11 => x + y,
                        12 => x - y,
                        13 => x * y,
                        14 => x / y,
                        _ => x % y,
                    };
                    put!(dest, N(z.to_bits() as i64))
                }
                0x7b => put!(a, N((get!(b).num()? as i32).wrapping_neg() as i64)),
                0x7c => put!(a, N(!(get!(b).num()? as i32) as i64)),
                0x7d => put!(a, N(get!(b).num()?.wrapping_neg())),
                0x7e => put!(a, N(!get!(b).num()?)),
                0x7f => put!(a, N((get!(b).num()? as u32 ^ (1 << 31)) as i64)),
                0x80 => put!(a, N(get!(b).num()? ^ i64::MIN)),
                0x83 => put!(a, N((get!(b).num()? as i32 as f64).to_bits() as i64)),
                0x84 => put!(a, N(get!(b).num()? as i32 as i64)),
                0x85 => put!(a, N((get!(b).num()? as f32).to_bits() as i64)),
                0x86 => put!(a, N((get!(b).num()? as f64).to_bits() as i64)),
                0x88 => put!(a, N(f32::from_bits(get!(b).num()? as u32) as i64)),
                0x89 => put!(
                    a,
                    N((f32::from_bits(get!(b).num()? as u32) as f64).to_bits() as i64)
                ),
                0x8a => put!(a, N(f64::from_bits(get!(b).num()? as u64) as i32 as i64)),
                0x8b => put!(a, N(f64::from_bits(get!(b).num()? as u64) as i64)),
                0x8c => put!(
                    a,
                    N((f64::from_bits(get!(b).num()? as u64) as f32).to_bits() as i64)
                ),
                0x81 => put!(a, N(get!(b).num()? as i32 as i64)),
                0x9b..=0xa5 | 0xbb..=0xc5 => {
                    let (dest, x, y) = if op < 0xbb {
                        let pair = next!();
                        (hi, get!(pair & 255).num()?, get!(pair >> 8).num()?)
                    } else {
                        (a, get!(a).num()?, get!(b).num()?)
                    };
                    let value = match op & 0x1f {
                        27 => x.wrapping_add(y),
                        28 => x.wrapping_sub(y),
                        29 => x.wrapping_mul(y),
                        30 if y != 0 => x.wrapping_div(y),
                        31 if y != 0 => x.wrapping_rem(y),
                        0 => x & y,
                        1 => x | y,
                        2 => x ^ y,
                        3 => x.wrapping_shl(y as u32),
                        4 => x.wrapping_shr(y as u32),
                        5 => (x as u64).wrapping_shr(y as u32) as i64,
                        _ => bail!("division by zero"),
                    };
                    put!(dest, N(value))
                }
                0x82 => put!(a, N((get!(b).num()? as i32 as f32).to_bits() as i64)),
                0x87 => put!(a, N(f32::from_bits(get!(b).num()? as u32) as i32 as i64)),
                0x90..=0x9a | 0xb0..=0xba => {
                    let (dest, x, y) = if op < 0xb0 {
                        let pair = next!();
                        (
                            hi,
                            get!(pair & 255).num()? as i32,
                            get!(pair >> 8).num()? as i32,
                        )
                    } else {
                        (a, get!(a).num()? as i32, get!(b).num()? as i32)
                    };
                    let value = match op & 15 {
                        0 => x.wrapping_add(y),
                        1 => x.wrapping_sub(y),
                        2 => x.wrapping_mul(y),
                        3 if y != 0 => x.wrapping_div(y),
                        4 if y != 0 => x.wrapping_rem(y),
                        5 => x & y,
                        6 => x | y,
                        7 => x ^ y,
                        8 => x.wrapping_shl(y as u32),
                        9 => x.wrapping_shr(y as u32),
                        10 => (x as u32).wrapping_shr(y as u32) as i32,
                        _ => bail!("division by zero"),
                    };
                    put!(dest, N(value.into()))
                }
                0xd0..=0xd7 => {
                    let x = get!(b).num()? as i32;
                    let n = next!() as i16 as i32;
                    let val = match op {
                        0xd0 => x.wrapping_add(n),
                        0xd1 => n.wrapping_sub(x),
                        0xd2 => x.wrapping_mul(n),
                        0xd3 if n != 0 => x.wrapping_div(n),
                        0xd4 if n != 0 => x.wrapping_rem(n),
                        0xd5 => x & n,
                        0xd6 => x | n,
                        0xd7 => x ^ n,
                        _ => bail!("division by zero"),
                    };
                    put!(a, N(val.into()))
                }
                0xd8..=0xe2 => {
                    let pair = next!();
                    let n = get!(pair & 255).num()? as i32;
                    let value = (pair >> 8) as i8 as i32;
                    let out = match op {
                        0xd8 => n.wrapping_add(value),
                        0xd9 => value.wrapping_sub(n),
                        0xda => n.wrapping_mul(value),
                        0xdb if value != 0 => n.wrapping_div(value),
                        0xdc if value != 0 => n.wrapping_rem(value),
                        0xdb | 0xdc => bail!("division by zero"),
                        0xdd => n & value,
                        0xde => n | value,
                        0xdf => n ^ value,
                        0xe0 => n.wrapping_shl(value as u32),
                        0xe1 => n.wrapping_shr(value as u32),
                        _ => (n as u32).wrapping_shr(value as u32) as i32,
                    };
                    put!(hi, N(out.into()))
                }

                _ => bail!("unsupported instruction {op:#x}"),
            }
        }
    }
}
impl Vm<'_> {
    pub(crate) fn set_header(&mut self, r: &V, key: &str, val: &str) -> Result<()> {
        ensure!(
            !key.is_empty()
                && key.len() <= 128
                && val.len() <= 8192
                && key.bytes().all(|c| (0x21..=0x7e).contains(&c))
                && val.bytes().all(|c| c == b'\t' || (32..=126).contains(&c)),
            GuestException::Raised("Ljava/lang/IllegalArgumentException;", "bad header")
        );
        self.set(r, &key.to_ascii_lowercase(), S(val.into()))
    }

    fn catches(
        &self,
        unit: &Dex,
        code: usize,
        size: usize,
        at: usize,
        kind: &str,
    ) -> Result<Option<usize>> {
        unit.handler(code, size, at, |class| self.dex.derives(kind, class))
    }

    fn same(&mut self, a: &V, b: &V, depth: usize) -> Result<bool> {
        let (R(_), R(_)) = (a, b) else {
            return Ok(a == b);
        };
        if a == b {
            return Ok(true);
        }
        if let Some(value) = self.plain(a) {
            return Ok(self.plain(b) == Some(value));
        }
        let class = self.get(a)?.class.clone();
        let Some((unit, method)) = self.dex.find(&class, "equals")? else {
            return Ok(false);
        };
        let result = self.execute(unit, method, &[a.clone(), b.clone()], depth + 1)?;
        Ok(result.num()? != 0)
    }

    fn drain(&mut self, v: &V, depth: usize) -> Result<Vec<V>> {
        let class = self.get(v)?.class.clone();
        let Some((unit, method)) = self.dex.find(&class, "iterator")? else {
            while self.grow(v)? {}
            return self.copy_items(v);
        };
        let it = self.execute(unit, method, std::slice::from_ref(v), depth + 1)?;
        let class = self.get(&it)?.class.clone();
        let mut items = vec![];
        loop {
            let mut step = |name: &str| match self.dex.find(&class, name)? {
                Some((unit, method)) => {
                    self.execute(unit, method, std::slice::from_ref(&it), depth + 1)
                }
                None => self.host(
                    &Member::host("Ljava/util/Iterator;", name),
                    std::slice::from_ref(&it),
                    depth + 1,
                ),
            };
            if step("hasNext")?.num()? == 0 {
                return Ok(items);
            }
            items.push(step("next")?);
            ensure!(items.len() <= self.room(4096), "list size");
        }
    }

    fn collection_operand(&self, v: &V) -> bool {
        self.get(v).is_ok_and(|o| {
            o.class.starts_with('[') || self.dex.derives(&o.class, "Ljava/util/Collection;")
        })
    }

    fn value_hash(&mut self, v: &V, depth: usize) -> Result<i32> {
        ensure!(depth < DEPTH, "hash depth");
        self.tick(1, "hash budget")?;
        Ok(match v {
            N(n) => *n as i32,
            S(s) => s
                .encode_utf16()
                .fold(0i32, |acc, n| acc.wrapping_mul(31).wrapping_add(n as i32)),
            B(_) => bail!("expected object"),
            R(i) => {
                let o = self.get(v)?;
                match &*o.class {
                    "Lkotlin/Pair;" => {
                        let a = o.fields.get("getFirst").context("first")?.clone();
                        let b = o.fields.get("getSecond").context("second")?.clone();
                        self.value_hash(&a, depth + 1)?
                            .wrapping_mul(31)
                            .wrapping_add(self.value_hash(&b, depth + 1)?)
                    }
                    "Ljava/lang/Integer;" => {
                        o.fields.get("value").context("boxed int")?.num()? as i32
                    }
                    _ => {
                        let i = *i;
                        // The address of an object is its hash, so it has to stay.
                        self.pin();
                        i as i32
                    }
                }
            }
        })
    }
    pub(crate) fn add_set(&mut self, set: &V, value: &V) -> Result<bool> {
        self.check_set_mutable(set)?;
        self.tick(self.get(set)?.items.len().div_ceil(32), "set budget")?;
        let items = &self.get(set)?.items;
        if self.place_of(items.iter(), value).is_some() {
            return Ok(false);
        }
        ensure!(items.len() < self.room(4096), "set limit");
        self.spend(std::mem::size_of::<V>(), "set budget")?;
        self.edit(set)?.items.push(value.clone());
        Ok(true)
    }

    fn check_set_mutable(&self, set: &V) -> Result<()> {
        let obj = self.get(set)?;
        ensure!(
            &*obj.class != kotlin_collections::SET_BUILDER
                || obj.fields.get("built") != Some(&N(1)),
            GuestException::Raised(
                "Ljava/lang/UnsupportedOperationException;",
                "set builder is read-only"
            )
        );
        Ok(())
    }

    fn host(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        if matches!(class, crate::store::PREF | crate::store::EDIT) {
            if let Some(v) = self.preference_op(class, &m.name, args)? {
                return Ok(v);
            }
        }
        if class == "Lrx/Observable;" || class == "Lrx/observables/BlockingObservable;" {
            return self.rx(&m.name, args, depth);
        }
        if class.starts_with("Ljava/time/")
            || matches!(
                class,
                "Lkotlin/time/Instant;"
                    | "Lkotlin/time/Instant$Companion;"
                    | "Lkotlin/time/Clock$System;"
            )
        {
            if class == "Ljava/time/format/DateTimeFormatterBuilder;"
                && &*m.name == "appendValueReduced"
                && m.shorty.as_deref() == Some("LLIIL")
                && args.last() == Some(&N(0))
            {
                bail!(GuestException::Null("baseDate"));
            }
            return self.java_time(class, &m.name, args);
        }
        if class.starts_with("Lkotlinx/serialization/") {
            if let Some(v) = self.serialization(m, args, depth)? {
                return Ok(v);
            }
        }
        if self.graphics.is_some()
            && (class == "Lokio/Buffer;"
                || class.starts_with("Landroid/graphics/")
                || class.starts_with("Landroid/text/"))
        {
            if let Some(v) = self.draw(class, &m.name, args)? {
                return Ok(v);
            }
        }
        if let Some(v) = self.http(m, args, depth)? {
            return Ok(v);
        }
        self.builtin(m, args, depth)
    }

    pub(crate) fn map_pairs(&mut self, map: &V) -> Result<Vec<V>> {
        let Some(serde_json::Value::Object(fields)) = self.serial.get(&map.index()?) else {
            return self.copy_items(map);
        };
        ensure!(fields.len() <= self.room(4096), "JSON map limit");
        let mut items = vec![];
        for (key, value) in fields.clone() {
            items.push(S(key.into()));
            items.push(self.json_element(value)?);
        }
        Ok(items)
    }
}

#[cfg(test)]
mod tests;
