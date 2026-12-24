use super::*;

const MARK: &str = "Lkotlin/time/TimeSource$Monotonic$ValueTimeMark;";

impl Vm<'_> {
    pub(super) fn dates(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            ("Lkotlin/time/DurationKt;", "toDuration", [N(t), _, unit] | [N(t), unit]) => {
                let name = self.field(unit, "name", "duration unit")?;
                let scale = crate::http::time_unit(Some(name))
                    .map_err(|_| anyhow::anyhow!("unsupported duration unit"))?;
                return Ok(N(t.checked_mul(2 * scale).context("duration overflow")?));
            }
            ("Ljava/util/Calendar;", "getInstance", [] | [R(_)]) => {
                let now = std::time::SystemTime::now()
                    .duration_since(std::time::UNIX_EPOCH)?
                    .as_millis() as i64;
                let made = self.object(class, "ms", N(now))?;
                // A locale given here picks no zone.
                let zone = args.first().and_then(|zone| self.get(zone).ok());
                if let Some(id @ S(_)) = zone.and_then(|zone| zone.fields.get("id")).cloned() {
                    self.set(&made, "zone", id)?;
                }
                return Ok(made);
            }
            (
                "Ljava/util/Calendar;",
                "get" | "getTimeInMillis" | "getTime" | "add" | "set",
                [r, rest @ ..],
            ) => {
                let ms = self.field(r, "ms", "calendar")?.num()?;
                let wall = match self.get(r)?.fields.get("zone") {
                    Some(S(id)) => ms + crate::time::zone_shift(id, ms)?,
                    _ => ms,
                };
                match (&*m.name, rest) {
                    ("get", [N(field)]) => return Ok(N(calendar_get(wall, *field)?)),
                    ("getTimeInMillis", []) => return Ok(N(ms)),
                    ("getTime", []) => {
                        return self.object("Ljava/util/Date;", "ms", N(ms));
                    }
                    ("add", [N(field), N(n)]) => {
                        self.set(r, "ms", N(calendar_add(ms, *field, *n)?))?
                    }
                    ("set", [N(field), N(n)]) => {
                        let by = n - calendar_get(wall, *field)?;
                        self.set(r, "ms", N(calendar_add(ms, *field, by)?))?
                    }
                    _ => bail!("unsupported host call {class}.{}", m.name),
                }
            }
            ("Landroid/os/LocaleList;", "getDefault", []) => {
                let list = self.alloc(class)?;
                let locale = self.object("Ljava/util/Locale;", "name", S("en".into()))?;
                self.edit(&list)?.items.push(locale);
                return Ok(list);
            }
            ("Landroid/os/LocaleList;", "size", [r]) => {
                return Ok(N(self.get(r)?.items.len() as i64))
            }
            ("Landroid/os/LocaleList;", "get", [r, N(i)]) => {
                return Ok(self.get(r)?.items.get(*i as usize).cloned().unwrap_or(N(0)))
            }
            ("Ljava/util/Locale$Builder;", "<init>", [r]) => self.set(r, "name", S("".into()))?,
            ("Ljava/util/Locale$Builder;", "setLanguage", [r, lang]) => {
                let code = if *lang == N(0) { "" } else { lang.text()? };
                ensure!(
                    code.is_empty()
                        || ((2..=8).contains(&code.len())
                            && code.bytes().all(|b| b.is_ascii_alphabetic())),
                    "ill-formed language"
                );
                self.set(r, "name", S(code.to_ascii_lowercase().into()))?;
                return Ok(r.clone());
            }
            ("Ljava/util/Locale$Builder;", "build", [r]) => {
                let lang = self.field(r, "name", "language")?.clone();
                return self.object("Ljava/util/Locale;", "name", lang);
            }
            ("Ljava/util/Locale;", "<init>", [r, S(lang)] | [r, S(lang), _]) => {
                self.set(r, "name", S(lang.to_lowercase().into()))?
            }
            ("Ljava/util/Locale;", "forLanguageTag", [S(_)])
            | ("Ljava/util/Locale;", "getDefault", []) => {
                let locale = self.alloc("Ljava/util/Locale;")?;
                self.set(
                    &locale,
                    "name",
                    args.first().cloned().unwrap_or(S("en".into())),
                )?;
                return Ok(locale);
            }
            ("Ljava/util/Locale;", "getDisplayLanguage" | "getDisplayName", [r, locale]) => {
                let tag = self.field(r, "name", "locale")?.text()?;
                let display = self.field(locale, "name", "display locale")?.text()?;
                let mut parts = tag.split(['-', '_']);
                let code = parts.next().unwrap_or_default();
                let name = match (display, code) {
                    ("ko" | "KOREAN", "en") => "영어",
                    ("ko" | "KOREAN", "ko") => "한국어",
                    ("ko" | "KOREAN", "ja") => "일본어",
                    ("ko" | "KOREAN", "zh") => "중국어",
                    (_, "en" | "ENGLISH") => "English",
                    (_, "ko" | "KOREAN") => "Korean",
                    (_, "ja") => "Japanese",
                    (_, "zh") => "Chinese",
                    (_, "es") => "Spanish",
                    (_, "fr") => "French",
                    (_, "de") => "German",
                    (_, "hi") => "Hindi",
                    (_, "ru") => "Russian",
                    (_, "it") => "Italian",
                    (_, "vi") => "Vietnamese",
                    (_, "id") => "Indonesian",
                    (_, "pt") => "Portuguese",
                    (_, "ar") => "Arabic",
                    (_, "th") => "Thai",
                    (_, "tr") => "Turkish",
                    (_, "ms") => "Malay",
                    (_, "tl") => "Tagalog",
                    _ => code,
                };
                let region = parts.next().filter(|_| &*m.name == "getDisplayName");
                return Ok(S(if let Some(region) = region {
                    format!("{name} ({region})").into()
                } else {
                    name.into()
                }));
            }
            ("Ljava/util/Locale;", "getLanguage" | "toLanguageTag" | "getCountry", [r]) => {
                let tag = self.field(r, "name", "locale")?.text()?;
                let tag = match tag {
                    "ROOT" => "",
                    "ENGLISH" => "en",
                    "US" => "en-US",
                    "KOREA" => "ko-KR",
                    "KOREAN" => "ko",
                    t => t,
                };
                let mut parts = tag.split(['-', '_']);
                return Ok(S(match &*m.name {
                    "getLanguage" => parts.next().unwrap_or_default().to_lowercase(),
                    "getCountry" => parts.nth(1).unwrap_or_default().to_uppercase(),
                    _ => tag.replace('_', "-"),
                }
                .into()));
            }
            ("Landroid/os/SystemClock;", "elapsedRealtime", []) => {
                return Ok(N(self.clock() / 1_000_000));
            }
            ("Lkotlin/time/Duration;", "box-impl", [N(n), _]) => {
                return self.object(class, "value", N(*n));
            }
            ("Lkotlin/time/Duration;", "unbox-impl", [r]) => {
                return self.field(r, "value", "duration").cloned()
            }
            ("Lkotlin/time/Duration;", "minus-LRDsOJo", [N(a), _, N(b), _]) => {
                return Ok(N(a.checked_sub(*b).context("duration overflow")?))
            }
            ("Lkotlin/time/Duration;", "compareTo-LRDsOJo", [N(a), _, N(b), _]) => {
                return Ok(N(a.cmp(b) as i64))
            }
            ("Lkotlin/time/Duration;", "equals-impl0", [N(a), _, N(b), _]) => {
                return Ok(N((a == b) as i64))
            }
            ("Lkotlin/time/Duration;", "getInWholeMilliseconds-impl", [N(n), _]) => {
                return Ok(N(if n & 1 == 0 { n / 2_000_000 } else { n >> 1 }))
            }
            ("Lkotlin/time/Duration;", "getInWholeNanoseconds-impl", [N(n), _]) => {
                return Ok(N(n / 2))
            }
            ("Ljava/text/SimpleDateFormat;", "<init>", [r, S(pattern)] | [r, S(pattern), _]) => {
                self.set(r, "pattern", S(pattern.clone()))?
            }
            ("Ljava/text/ParsePosition;", "<init>", [_, N(0)]) => (),
            ("Ljava/util/TimeZone;", "getTimeZone", [S(name)]) => {
                return self.object(class, "id", S(name.clone()));
            }
            (
                "Ljava/text/DateFormat;" | "Ljava/text/SimpleDateFormat;",
                "setTimeZone",
                [r, zone],
            ) => self.set(r, "zone", zone.clone())?,
            ("Ljava/text/DateFormat;" | "Ljava/text/SimpleDateFormat;", "format", [r, date]) => {
                let pattern = self.field(r, "pattern", "date pattern")?.text()?;
                let fmt = match pattern {
                    "yyyy-MM" => "%Y-%m",
                    "yyyy-MM-dd" => "%Y-%m-%d",
                    "yyyy-MM-dd'T'HH:mm:ss" => "%Y-%m-%dT%H:%M:%S",
                    "MMMM d, yyyy" => "%B %-d, %Y",
                    "E, d MMM yyyy HH:mm:ss 'GMT'" => "%a, %-d %b %Y %H:%M:%S GMT",
                    _ => &date_pattern(pattern)?,
                };
                let ms = self.field(date, "ms", "timestamp")?.num()?;
                let ms = ms + zone_shift(&self.format_zone(r)?, ms, false);
                let out = chrono::DateTime::from_timestamp_millis(ms)
                    .context("date range")?
                    .format(fmt)
                    .to_string();
                self.spend(out.len(), "date limit")?;
                return Ok(S(out.into()));
            }
            (
                "Ljava/text/DateFormat;" | "Ljava/text/SimpleDateFormat;",
                "parse",
                [r, S(text), ..],
            ) => {
                let pattern = self.field(r, "pattern", "date pattern")?.text()?;
                let date = match pattern {
                    "yyyy-MM-dd'T'HH:mm:ssZ" => {
                        chrono::DateTime::parse_from_rfc3339(text).map(|v| v.timestamp_millis())
                    }
                    "yyyy-MM-dd'T'HH:mm:ss" => {
                        chrono::NaiveDateTime::parse_from_str(text, "%Y-%m-%dT%H:%M:%S")
                            .map(|v| v.and_utc().timestamp_millis())
                    }
                    "yyyy-MM-dd'T'HH:mm:ss.SSSSSSS" => {
                        // Java reads the whole fraction as a millisecond count.
                        let (base, fraction) = text.split_once('.').unwrap_or((text, ""));
                        let digits = fraction
                            .bytes()
                            .take_while(u8::is_ascii_digit)
                            .take(9)
                            .fold(0i64, |n, b| n * 10 + i64::from(b - b'0'));
                        chrono::NaiveDateTime::parse_from_str(base, "%Y-%m-%dT%H:%M:%S")
                            .map(|v| v.and_utc().timestamp_millis() + digits)
                    }
                    "MMMM d, yyyy" | "yyyy-MM-dd" => {
                        let fmt = if pattern == "yyyy-MM-dd" {
                            "%Y-%m-%d"
                        } else {
                            "%B %e, %Y"
                        };
                        chrono::NaiveDate::parse_from_str(text, fmt).map(|v| {
                            v.and_time(chrono::NaiveTime::MIN)
                                .and_utc()
                                .timestamp_millis()
                        })
                    }
                    "E, dd MMM yyyy HH:mm:ss Z" | "E, d MMM yyyy HH:mm:ss 'GMT'" => {
                        chrono::DateTime::parse_from_rfc2822(text).map(|v| v.timestamp_millis())
                    }
                    _ => {
                        let Some(ms) = parse_date(text, &date_pattern(pattern)?) else {
                            return Ok(N(0));
                        };
                        Ok(ms)
                    }
                };
                let Ok(mut ms) = date else { return Ok(N(0)) };
                if !has_offset(pattern) {
                    ms -= zone_shift(&self.format_zone(r)?, ms, true);
                }
                return self.object("Ljava/util/Date;", "ms", N(ms));
            }
            ("Ljava/util/Date;", "<init>", [r] | [r, N(_), _]) => {
                let ms = match args {
                    [_, N(ms), _] => *ms,
                    _ => std::time::SystemTime::now()
                        .duration_since(std::time::UNIX_EPOCH)?
                        .as_millis() as i64,
                };
                self.set(r, "ms", N(ms))?;
            }
            ("Ljava/util/Date;", "getTime", [r]) => {
                return self.field(r, "ms", "invalid date").cloned()
            }
            ("Lkotlin/time/Duration$Companion;", "getZERO-UwyO8pc", [_]) => return Ok(N(0)),
            // A mark is nanoseconds; a Duration holds them doubled, or milliseconds when odd.
            ("Lkotlin/time/TimeSource$Monotonic;", "markNow-z9LOYto", [_]) => {
                return Ok(N(self.clock()))
            }
            (MARK, "elapsedNow-UwyO8pc", [N(mark), _]) => {
                return Ok(N((self.clock() - mark)
                    .checked_mul(2)
                    .context("time range")?))
            }
            (MARK, "elapsedNow-UwyO8pc" | "hasNotPassedNow" | "hasPassedNow", [r]) => {
                let left = self.field(r, "value", "time mark")?.num()? - self.clock();
                return Ok(N(match &*m.name {
                    "elapsedNow-UwyO8pc" => (-left).checked_mul(2).context("time range")?,
                    "hasNotPassedNow" => (left > 0) as i64,
                    _ => (left <= 0) as i64,
                }));
            }
            (MARK, "plus-LRDsOJo", [N(mark), _, N(duration), _]) => {
                let nanos = if duration & 1 == 0 {
                    duration / 2
                } else {
                    (duration >> 1).saturating_mul(1_000_000)
                };
                return Ok(N(mark.saturating_add(nanos)));
            }
            (MARK, "minus-6eNON_k", [N(a), _, N(b), _]) => {
                return Ok(N((a - b).checked_mul(2).context("time range")?))
            }
            (MARK, "compareTo-6eNON_k", [N(a), _, N(b), _]) => return Ok(N(a.cmp(b) as i64)),
            (MARK, "box-impl", [N(mark), _]) => return self.object(class, "value", N(*mark)),
            (MARK, "unbox-impl", [r]) => return self.field(r, "value", "time mark").cloned(),
            ("Ljava/util/concurrent/TimeUnit;", "toMillis", [unit, N(n), _]) => {
                let scale = match self.field(unit, "name", "unit")?.text()? {
                    "MILLISECONDS" => 1,
                    "SECONDS" => 1000,
                    "MINUTES" => 60_000,
                    "HOURS" => 3_600_000,
                    "DAYS" => 86_400_000,
                    _ => bail!("unsupported time unit"),
                };
                return Ok(N(n.checked_mul(scale).context("duration range")?));
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }
}
