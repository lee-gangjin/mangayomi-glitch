use super::*;
use fancy_regex::{CaptureMatches, Captures, Input};
use std::{
    cell::Cell,
    panic::{catch_unwind, resume_unwind, AssertUnwindSafe},
    rc::Rc,
    time::{Duration, Instant},
};

/// Writes a pattern as Java reads it: the Unicode blocks packages name become the ranges they stand for, and
/// `\w`, `\d` and `\s` cover ASCII only, which also keeps a counted run of them from growing with all of Unicode.
pub(crate) fn java_syntax(pattern: &str) -> String {
    let pattern = pattern
        .replace(r"\p{InCombiningDiacriticalMarks}", r"[\u0300-\u036f]")
        .replace(r"\p{InHangul_Syllables}", r"[\uac00-\ud7a3]");
    let mut out = String::with_capacity(pattern.len());
    let (mut depth, mut quoted) = (0usize, false);
    let mut rest = pattern.chars();
    while let Some(c) = rest.next() {
        if c != '\\' {
            match c {
                '[' if !quoted => depth += 1,
                ']' if !quoted => depth = depth.saturating_sub(1),
                _ => (),
            }
            out.push(c);
            continue;
        }
        let Some(next) = rest.next() else {
            out.push(c);
            break;
        };
        let set = match next.to_ascii_lowercase() {
            _ if quoted && next != 'E' => None,
            'w' => Some("0-9A-Za-z_"),
            'd' => Some("0-9"),
            's' => Some(r" \t\n\x0B\f\r"),
            _ => None,
        };
        match set {
            Some(set) if next.is_ascii_uppercase() => out.extend(["[^", set, "]"]),
            Some(set) if depth > 0 => out.push_str(set),
            Some(set) => out.extend(["[", set, "]"]),
            None => {
                quoted = next == 'Q' || quoted && next != 'E';
                out.extend([c, next]);
            }
        }
    }
    out
}

/// The busiest of 314 packages spends 21 ms of this, and a pattern that backtracks without end all of it.
const PATIENCE: Duration = Duration::from_secs(1);
const KEPT: usize = 16;

/// The engine cannot be told to stop, but it reads its input at every step, so the read is where a late match leaves it.
pub(crate) struct Timed<'a> {
    text: &'a str,
    until: Cell<Instant>,
    reads: Cell<u8>,
}
struct Late;
impl Timed<'_> {
    fn read(&self) -> &str {
        self.reads.set(self.reads.get().wrapping_add(1));
        if cfg!(panic = "unwind") && self.reads.get() == 0 && Instant::now() >= self.until.get() {
            // Not a failure of the program: nothing is printed, and `next_match` is waiting for it.
            resume_unwind(Box::new(Late))
        }
        self.text
    }
}
impl Input for Timed<'_> {
    type Match<'t>
        = fancy_regex::Match<'t>
    where
        Self: 't;
    fn len(&self) -> usize {
        self.read().len()
    }
    fn as_bytes(&self) -> &[u8] {
        self.read().as_bytes()
    }
    fn is_char_boundary(&self, at: usize) -> bool {
        self.text.is_char_boundary(at)
    }
    fn is_ascii(&self) -> bool {
        self.text.is_ascii()
    }
    fn prev_codepoint_ix(&self, at: usize) -> usize {
        Input::prev_codepoint_ix(self.text, at)
    }
    fn make_match<'t>(&'t self, start: usize, end: usize) -> Self::Match<'t> {
        Input::make_match(self.text, start, end)
    }
    fn advance_position(&self, at: usize) -> usize {
        Input::advance_position(self.text, at)
    }
}

impl Vm<'_> {
    fn next_match<'t>(
        &mut self,
        all: &mut CaptureMatches<'_, 't, Timed<'t>>,
        timed: &Timed,
    ) -> Result<Option<Captures<'t, Timed<'t>>>> {
        let started = Instant::now();
        let left = PATIENCE.saturating_sub(self.gc.matching);
        timed.until.set(started + left);
        let found = catch_unwind(AssertUnwindSafe(|| all.next()));
        self.gc.matching += started.elapsed();
        match found {
            Ok(found) => Ok(found.transpose()?),
            Err(why) if why.is::<Late>() => bail!("pattern time limit"),
            Err(why) => resume_unwind(why),
        }
    }
    fn pattern(&mut self, expr: String, flags: [bool; 3]) -> Result<Rc<fancy_regex::Regex>> {
        let known = |(e, f, _): &(String, [bool; 3], _)| *e == expr && *f == flags;
        if let Some(at) = self.patterns.iter().position(known) {
            let hit = self.patterns.remove(at);
            self.patterns.push(hit);
        } else {
            let re = fancy_regex::RegexBuilder::new(&expr)
                .case_insensitive(flags[0])
                .multi_line(flags[1])
                .dot_matches_new_line(flags[2])
                .delegate_size_limit(REGEX_SIZE)
                .delegate_dfa_size_limit(262144)
                // Time ends a match that backtracks too much. Without unwinding nothing can end it.
                .backtrack_limit(if cfg!(panic = "unwind") {
                    usize::MAX
                } else {
                    100000
                })
                .max_prog_size(65536)
                .build()?;
            if self.patterns.len() == KEPT {
                self.patterns.remove(0);
            }
            self.patterns.push((expr, flags, Rc::new(re)));
        }
        Ok(self.patterns.last().context("pattern")?.2.clone())
    }
    pub(super) fn patterns(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            ("Lkotlin/text/MatchResult;", "getGroupValues" | "getGroups", [r]) => {
                return Ok(r.clone())
            }
            ("Lkotlin/text/MatchGroupCollection;", "get", [r, N(i)]) => {
                let result = self.get(r)?;
                let i = usize::try_from(*i)?;
                let text = result.items.get(i).context("group index")?.clone();
                let absent = result.fields.get("absent").map_or(Ok(0), V::num)?;
                if absent >> i & 1 == 1 {
                    return Ok(N(0));
                }
                return self.object("Lkotlin/text/MatchGroup;", "value", text);
            }
            ("Lkotlin/text/MatchGroup;", "getValue", [r]) => {
                return self.field(r, "value", "group").cloned()
            }
            ("Lkotlin/text/MatchResult;", "getDestructured", [r]) => {
                return self.object("Lkotlin/text/MatchResult$Destructured;", "match", r.clone());
            }
            ("Lkotlin/text/MatchResult$Destructured;", "getMatch", [r]) => {
                return self.field(r, "match", "missing match").cloned();
            }
            ("Lkotlin/text/MatchResult$Destructured;", "toList", [r]) => {
                let groups = self.field(r, "match", "missing match")?.clone();
                let groups = self.copy_items(&groups)?.split_off(1);
                return self.collection("Ljava/util/List;", groups);
            }
            ("Lkotlin/text/Regex;", "<init>", [r, S(pattern), opt]) => {
                // One option, or a set of them.
                let options = if self.get(opt)?.fields.contains_key("name") {
                    vec![opt.clone()]
                } else {
                    self.copy_items(opt)?
                };
                for option in options {
                    let flag = match self.field(&option, "name", "regex flag")?.text()? {
                        "IGNORE_CASE" => "ignore",
                        "MULTILINE" => "multi",
                        "DOT_MATCHES_ALL" => "dot",
                        _ => bail!("unsupported pattern flag"),
                    };
                    self.set(r, flag, N(1))?;
                }
                self.set(r, "pattern", S(pattern.clone()))?
            }
            ("Lkotlin/text/Regex;", "replace" | "replaceFirst" | "split", [r, S(text), _])
            | (
                "Lkotlin/text/Regex;",
                "containsMatchIn" | "matches" | "matchEntire",
                [r, S(text)],
            )
            | (
                "Lkotlin/text/Regex;",
                "find$default" | "findAll$default",
                [r, S(text), N(0), _, _],
            ) => {
                let fields = self.get(r)?.fields.clone();
                let expr = java_syntax(fields.get("pattern").context("missing pattern")?.text()?);
                ensure!(expr.len() < 4096, "pattern length");
                self.tick(128 + text.len() / 8, "regex budget")?;
                let expr = if matches!(&*m.name, "matches" | "matchEntire") {
                    format!(r"\A(?:{expr})\z")
                } else {
                    expr
                };
                let flags = ["ignore", "multi", "dot"].map(|flag| fields.contains_key(flag));
                let re = self.pattern(expr, flags)?;
                let timed = Timed {
                    text,
                    until: Cell::new(Instant::now()),
                    reads: Cell::new(0),
                };
                let mut all = re.captures_iter(&timed);
                if &*m.name == "split" {
                    let limit = usize::try_from(args[2].num()?).context("negative split limit")?;
                    let list = self.alloc("Ljava/util/ArrayList;")?;
                    self.spend(text.len(), "split budget")?;
                    let mut start = 0;
                    for _ in 0..limit.wrapping_sub(1) {
                        let Some(found) = self.next_match(&mut all, &timed)? else {
                            break;
                        };
                        let found = found.get(0).context("missing match")?;
                        self.tick(1, "regex budget")?;
                        ensure!(self.get(&list)?.items.len() < 4095, "split limit");
                        self.edit(&list)?
                            .items
                            .push(S(text[start..found.start()].into()));
                        start = found.end();
                    }
                    self.edit(&list)?.items.push(S(text[start..].into()));
                    return Ok(list);
                }
                if matches!(&*m.name, "replace" | "replaceFirst") {
                    let mut out = String::new();
                    let mut previous = 0;
                    while let Some(capture) = self.next_match(&mut all, &timed)? {
                        self.tick(1, "regex budget")?;
                        let hit = capture.get(0).context("missing match")?;
                        out.push_str(&text[previous..hit.start()]);
                        match &args[2] {
                            S(replacement) => {
                                ensure!(
                                    replacement.len() <= 1024
                                        && replacement.matches('$').count() <= 4,
                                    "replacement limit"
                                );
                                if replacement.contains('$') {
                                    // Only a match in plain text can write its groups, so this one is found again where it is.
                                    re.captures_from_pos(&**text, hit.start())?
                                        .context("missing match")?
                                        .expand(replacement, &mut out)
                                } else {
                                    out.push_str(replacement)
                                }
                            }
                            lambda => {
                                let arg = self.match_result(text, &capture)?;
                                let (unit, method) =
                                    self.method(lambda, "invoke", "regex lambda")?;
                                let value =
                                    self.execute(unit, method, &[lambda.clone(), arg], depth + 1)?;
                                out.push_str(value.text()?);
                            }
                        }
                        ensure!(out.len() <= self.bytes, "replacement size");
                        previous = hit.end();
                        if &*m.name == "replaceFirst" {
                            break;
                        }
                    }
                    out.push_str(&text[previous..]);
                    return self.string(out);
                }
                if &*m.name == "findAll$default" {
                    let seq = self.alloc("Lkotlin/sequences/Sequence;")?;
                    while let Some(captures) = self.next_match(&mut all, &timed)? {
                        ensure!(self.get(&seq)?.items.len() < 256, "match count");
                        let found = self.match_result(text, &captures)?;
                        self.edit(&seq)?.items.push(found)
                    }
                    return Ok(seq);
                }
                if matches!(&*m.name, "find$default" | "matchEntire") {
                    let Some(captures) = self.next_match(&mut all, &timed)? else {
                        return Ok(N(0));
                    };
                    return self.match_result(text, &captures);
                }
                return Ok(N(self.next_match(&mut all, &timed)?.is_some() as i64));
            }
            ("Lkotlin/text/Regex;", "<init>", [r, S(pattern)]) => {
                self.set(r, "pattern", S(pattern.clone()))?
            }
            ("Lkotlin/text/Regex$Companion;", "escape", [_, S(text)]) => {
                let escaped = regex::escape(text);
                self.spend(escaped.len(), "escaped regex limit")?;
                return Ok(S(escaped.into()));
            }
            ("Ljava/util/regex/Pattern;", "compile", [S(pattern), flags @ ..]) => {
                let flags = flags.first().map(V::num).transpose()?.unwrap_or(0);
                ensure!(
                    pattern.len() < 4096 && flags & !42 == 0,
                    "unsupported pattern"
                );
                let pattern = java_syntax(pattern);
                regex::RegexBuilder::new(&pattern)
                    .size_limit(REGEX_SIZE)
                    .dfa_size_limit(262144)
                    .build()?;
                let r = self.object(class, "pattern", S(pattern.into()))?;
                for (bit, key) in [(2, "ignore"), (8, "multi"), (32, "dot")] {
                    if flags & bit != 0 {
                        self.set(&r, key, N(1))?;
                    }
                }
                return Ok(r);
            }
            ("Ljava/util/regex/Pattern;", "matcher", [pattern, S(text)]) => {
                let r = self.object("Ljava/util/regex/Matcher;", "of", pattern.clone())?;
                self.set(&r, "text", S(text.clone()))?;
                return Ok(r);
            }
            ("Ljava/util/regex/Matcher;", "find" | "matches", [r]) => {
                let fields = self.get(r)?.fields.clone();
                let text = fields.get("text").context("matcher text")?.text()?;
                let of = self.get(fields.get("of").context("matcher pattern")?)?;
                let expr = of.fields.get("pattern").context("missing pattern")?.text()?;
                let whole = &*m.name == "matches";
                let expr = if whole {
                    format!(r"\A(?:{expr})\z")
                } else {
                    expr.to_owned()
                };
                let flags = ["ignore", "multi", "dot"].map(|flag| of.fields.contains_key(flag));
                self.tick(128 + text.len() / 8, "regex budget")?;
                let re = self.pattern(expr, flags)?;
                let next = if whole { None } else { fields.get("next") };
                let from = next.map_or(Ok(0), V::num)? as usize;
                self.edit(r)?.fields.remove("match");
                // Only a match in plain text can start past the beginning.
                let found = if from <= text.len() {
                    re.captures_from_pos(text, from)?
                } else {
                    None
                };
                let Some(found) = found else {
                    return Ok(N(0));
                };
                let hit = found.get(0).context("missing match")?;
                // An empty match moves on by a letter, as Java's does.
                let step = text[hit.end()..].chars().next().map_or(1, char::len_utf8);
                let next = hit.end() + if hit.range().is_empty() { step } else { 0 };
                let mut groups = vec![];
                for group in found.iter().take(64) {
                    groups.push(match group {
                        Some(group) => self.string(group.as_str())?,
                        None => N(0),
                    });
                }
                let held = self.collection("Lkotlin/text/MatchResult;", groups)?;
                self.set(r, "match", held)?;
                self.set(r, "next", N(next as i64))?;
                return Ok(N(1));
            }
            ("Ljava/util/regex/Matcher;", "group", [r] | [r, N(_)]) => {
                let at = args.get(1).map_or(Ok(0), V::num)?;
                let held = self.get(r)?.fields.get("match").cloned();
                let held = held.context(GuestException::Raised(
                    "Ljava/lang/IllegalStateException;",
                    "No match found",
                ))?;
                let group = self.get(&held)?.items.get(usize::try_from(at)?).cloned();
                return group.context(GuestException::Raised(
                    "Ljava/lang/IndexOutOfBoundsException;",
                    "No group",
                ));
            }
            ("Lkotlin/text/MatchResult;", "getValue", [r]) => {
                return self.get(r)?.items.first().cloned().context("empty match")
            }
            ("Lkotlin/text/MatchResult;", "getRange", [r]) => {
                let fields = &self.get(r)?.fields;
                let input = fields.get("input").context("match input")?.text()?;
                let from = fields.get("from").context("match start")?.num()? as usize;
                let to = fields.get("to").context("match end")?.num()? as usize;
                let first = input[..from].encode_utf16().count() as i64;
                let last = first + input[from..to].encode_utf16().count() as i64 - 1;
                self.tick(to / 8, "match range budget")?;
                let range = self.object("Lkotlin/ranges/IntRange;", "first", N(first))?;
                self.set(&range, "last", N(last))?;
                return Ok(range);
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }
}
