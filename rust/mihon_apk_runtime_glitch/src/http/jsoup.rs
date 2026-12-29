use super::{streams::encoding_for, *};
use html5ever::tendril::TendrilSink;
use scraper::{Html, Selector};
pub(crate) mod live;

/// What a script or style holds is data to jsoup, never text.
fn data_holder(node: ego_tree::NodeRef<'_, scraper::Node>) -> bool {
    let element = node.value().as_element();
    element.is_some_and(|e| matches!(e.name(), "script" | "style"))
}
fn shown(node: ego_tree::NodeRef<'_, scraper::Node>) -> Option<&str> {
    let text = node.value().as_text()?;
    (!node.parent().is_some_and(data_holder)).then_some(&**text)
}
/// The tags jsoup lays out as blocks: text on either side of one is a word apart.
fn block(name: &str) -> bool {
    matches!(
        name,
        "html"
            | "head"
            | "body"
            | "frameset"
            | "script"
            | "noscript"
            | "style"
            | "meta"
            | "link"
            | "title"
            | "frame"
            | "noframes"
            | "section"
            | "nav"
            | "aside"
            | "hgroup"
            | "header"
            | "footer"
            | "p"
            | "h1"
            | "h2"
            | "h3"
            | "h4"
            | "h5"
            | "h6"
            | "ul"
            | "ol"
            | "pre"
            | "div"
            | "blockquote"
            | "hr"
            | "address"
            | "figure"
            | "figcaption"
            | "form"
            | "fieldset"
            | "ins"
            | "del"
            | "dl"
            | "dt"
            | "dd"
            | "li"
            | "table"
            | "caption"
            | "thead"
            | "tfoot"
            | "tbody"
            | "colgroup"
            | "col"
            | "tr"
            | "th"
            | "td"
            | "video"
            | "audio"
            | "canvas"
            | "details"
            | "menu"
            | "plaintext"
            | "template"
            | "article"
            | "main"
            | "svg"
            | "math"
            | "center"
            | "dir"
            | "applet"
            | "marquee"
            | "listing"
    )
}
/// Adds text as jsoup's `appendNormalisedText` does: a run of its white space is one space,
/// none is added after a space, the two invisible characters go, and `pre` keeps what it holds.
fn add_text(accum: &mut String, node: ego_tree::NodeRef<'_, scraper::Node>, text: &str) {
    let kept = node.ancestors().take(6).any(|n| {
        let name = n.value().as_element().map(|e| e.name());
        matches!(name, Some("pre" | "plaintext" | "title" | "textarea"))
    });
    if kept {
        return accum.push_str(text);
    }
    let mut white = accum.ends_with(' ');
    for c in text.chars() {
        if matches!(c, ' ' | '\t' | '\n' | '\x0c' | '\r' | '\u{a0}') {
            if !white {
                accum.push(' ');
                white = true;
            }
        } else if !matches!(c, '\u{200b}' | '\u{ad}') {
            accum.push(c);
            white = false;
        }
    }
}
fn add_space(accum: &mut String) {
    if !accum.is_empty() && !accum.ends_with(' ') {
        accum.push(' ')
    }
}
/// `Element.text()`: only a block, a line break or white space in the page parts two words.
fn text_of(element: scraper::ElementRef<'_>) -> String {
    let mut accum = String::new();
    for edge in element.traverse() {
        match edge {
            ego_tree::iter::Edge::Open(node) => {
                if let Some(text) = shown(node) {
                    add_text(&mut accum, node, text)
                } else if let Some(e) = node.value().as_element() {
                    if block(e.name()) || e.name() == "br" {
                        add_space(&mut accum)
                    }
                }
            }
            ego_tree::iter::Edge::Close(node) => {
                let closed = node.value().as_element().is_some_and(|e| block(e.name()));
                let next = node
                    .next_sibling()
                    .map(|n| n.value().is_text() || n.value().is_element());
                if closed && node.id() != element.id() && next == Some(true) {
                    add_space(&mut accum)
                }
            }
        }
    }
    accum.trim().to_owned()
}
/// `Element.ownText()`: the text the element holds itself, a line break counting as a space.
fn own_text(element: scraper::ElementRef<'_>) -> String {
    let mut accum = String::new();
    for node in element.children() {
        if let Some(text) = shown(node) {
            add_text(&mut accum, node, text)
        } else if node.value().as_element().is_some_and(|e| e.name() == "br") {
            add_space(&mut accum)
        }
    }
    accum.trim().to_owned()
}
fn whole_text(root: scraper::ElementRef<'_>) -> String {
    let mut text = String::new();
    for node in root.descendants() {
        if let Some(part) = shown(node) {
            text.push_str(part)
        } else if node.value().as_element().is_some_and(|e| e.name() == "br") {
            text.push('\n')
        }
    }
    text
}

/// Table rows and cells vanish unless they are parsed inside the part of the table that holds them.
fn parse_html(text: &str) -> Html {
    let tag = text.trim_start().strip_prefix('<').unwrap_or_default();
    let tag = tag.split(|c: char| !c.is_ascii_alphanumeric()).next();
    let context = match tag {
        Some("td" | "th") => "tr",
        Some("tr") => "tbody",
        Some("tbody" | "thead" | "tfoot" | "caption" | "colgroup") => "table",
        Some("col") => "colgroup",
        _ => return Html::parse_document(text),
    };
    html5ever::driver::parse_fragment(
        scraper::HtmlTreeSink::new(Html::new_fragment()),
        Default::default(),
        html5ever::QualName::new(None, html5ever::ns!(html), context.into()),
        vec![],
        false,
    )
    .one(text)
}
/// What an element holds, as source. The text of a script or style is not markup, so it stays as written.
fn inner_source(element: scraper::ElementRef<'_>) -> String {
    if matches!(element.value().name(), "script" | "style") {
        element.text().collect()
    } else {
        element.inner_html()
    }
}

/// Jsoup reads a text test with its backslashes taken off, but hands a pattern over as written.
fn unescaped(text: &str) -> String {
    let mut escaped = false;
    text.chars()
        .filter(|&c| {
            escaped = c == '\\' && !escaped;
            !escaped
        })
        .collect()
}

/// Where the bracket opened just before this text closes; an escaped bracket does not count.
fn closing(text: &str) -> Option<usize> {
    let (mut depth, mut escaped) = (1, false);
    text.find(|c| {
        depth += match c {
            _ if escaped => 0,
            '(' => 1,
            ')' => -1,
            _ => 0,
        };
        escaped = c == '\\' && !escaped;
        depth == 0
    })
}

fn top_level(query: &str) -> impl Iterator<Item = (usize, char)> + '_ {
    let (mut depth, mut quote) = (0, None);
    query.char_indices().filter(move |&(_, c)| {
        match (quote, c) {
            (Some(open), _) if open == c => quote = None,
            (Some(_), _) => (),
            (None, '"' | '\'') => quote = Some(c),
            (None, '(' | '[') => depth += 1,
            (None, ')' | ']') => depth -= 1,
            _ => return depth == 0,
        }
        false
    })
}

fn branches(query: &str) -> Vec<&str> {
    let (mut parts, mut start) = (vec![], 0);
    for (at, _) in top_level(query).filter(|&(_, c)| c == ',') {
        parts.push(query[start..at].trim());
        start = at + 1;
    }
    parts.push(query[start..].trim());
    parts
}

fn scoped_query(query: &str) -> String {
    branches(query)
        .into_iter()
        .map(|branch| {
            if branch.starts_with(['>', '+', '~']) {
                return format!(":scope {branch}");
            }
            let split = top_level(branch)
                .find(|(_, c)| c.is_whitespace() || matches!(c, '>' | '+' | '~'))
                .map_or(branch.len(), |(at, _)| at);
            format!(
                ":scope {branch}, :scope:is({}){}",
                &branch[..split],
                &branch[split..]
            )
        })
        .collect::<Vec<_>>()
        .join(",")
}

static TEXT_TEST: std::sync::LazyLock<regex::Regex> = std::sync::LazyLock::new(|| {
    regex::Regex::new(r":(?:contains(?:Own|Data)?|matches(?:Own)?)\(").unwrap()
});

/// Jsoup's attribute ~= is a regular expression; in CSS it tests membership in a whitespace-separated list.
static ATTR_PATTERN: std::sync::LazyLock<regex::Regex> =
    std::sync::LazyLock::new(|| regex::Regex::new(r"\[([a-zA-Z0-9_-]+)~=([^\]]+)\]").unwrap());

/// Jsoup's selector dialect, without its text tests, as CSS.
fn css(query: &str, page: &Html) -> String {
    // Jsoup's :eq(n) counts siblings from zero.
    static EQ: std::sync::LazyLock<regex::Regex> =
        std::sync::LazyLock::new(|| regex::Regex::new(r":eq\((\d{1,4})\)").unwrap());
    static UNQUOTED: std::sync::LazyLock<regex::Regex> = std::sync::LazyLock::new(|| {
        regex::Regex::new(r"=([a-zA-Z0-9.+_/:?&=#(),;%\p{L} -]+)\]").unwrap()
    });
    static NS_ATTR: std::sync::LazyLock<regex::Regex> =
        std::sync::LazyLock::new(|| regex::Regex::new(r"\[([a-zA-Z_-]+):([a-zA-Z_-]+)").unwrap());
    let query = EQ.replace_all(query, |c: &regex::Captures| {
        format!(":nth-child({})", c[1].parse::<u32>().unwrap_or(0) + 1)
    });
    let query = NS_ATTR.replace_all(&query, r"[$1\:$2");
    let query = UNQUOTED.replace_all(&query, "='$1']");
    if !query.trim_start().starts_with('>') {
        return query.into_owned();
    }
    let whole = page
        .root_element()
        .child_elements()
        .any(|e| e.value().name() == "body");
    let top = if whole { "body" } else { "html" };
    let parts = query.split(',').map(|q| {
        if q.trim_start().starts_with('>') {
            format!("{top} {}", q.trim())
        } else {
            q.to_owned()
        }
    });
    parts.collect::<Vec<_>>().join(",")
}

fn mark_elements(page: &mut Html, hits: Vec<ego_tree::NodeId>, mark: &str) -> Result<()> {
    for id in hits {
        let mut node = page.tree.get_mut(id).context("element")?;
        if let scraper::Node::Element(element) = node.value() {
            let name = html5ever::QualName::new(None, html5ever::ns!(), mark.into());
            element.attrs.push((name, "".into()));
            element.attrs.sort_unstable_by(|a, b| a.0.cmp(&b.0));
        }
    }
    Ok(())
}

fn element_at(page: &Html, at: Option<ego_tree::NodeId>) -> Option<scraper::ElementRef<'_>> {
    page.tree.get(at?).and_then(scraper::ElementRef::wrap)
}

impl Vm<'_> {
    /// An attribute as written, or as a full address when the key starts with "abs:".
    fn attribute(&mut self, node: &V, key: &str) -> Result<Option<V>> {
        if let Some(key) = key.strip_prefix("abs:") {
            let url = self.absolute(node, key)?;
            return Ok(Some(url).filter(|u| *u != S("".into())));
        }
        if let Some(live) = self.live_node(node)? {
            let html = live.document.lock().unwrap();
            return Ok(element_at(&html, Some(live.id))
                .and_then(|e| e.attr(key))
                .map(|v| S(v.into())));
        }
        Ok(self
            .get(node)?
            .fields
            .get(format!("@{key}").as_str())
            .cloned())
    }
    fn absolute(&mut self, node: &V, key: &str) -> Result<V> {
        let Some(link) = self.attribute(node, key)? else {
            return Ok(S("".into()));
        };
        let link = link.text()?;
        let base = self
            .get(node)?
            .fields
            .get("base")
            .map(V::text)
            .transpose()?;
        let url = base
            .and_then(|b| Url::parse(b).ok()?.join(link).ok())
            .or_else(|| Url::parse(link).ok());
        self.string(url.map_or(String::new(), String::from))
    }

    pub(super) fn jsoup(&mut self, m: &Member, args: &[V]) -> Result<Option<V>> {
        if let Some(value) = self.live_mutate(m, args)? {
            return Ok(Some(value));
        }
        if let Some(value) = self.live_jsoup(m, args)? {
            return Ok(Some(value));
        }
        match (&*m.name, args, self.jsoup_call(m, args)) {
            ("select" | "selectFirst", [doc, S(query)], Err(error))
                if (TEXT_TEST.is_match(query) || ATTR_PATTERN.is_match(query))
                    && &*m.class != "Lorg/jsoup/select/Elements;" =>
            {
                let found = self.select_marked(doc, query).map_err(|_| error)?;
                if &*m.name == "select" {
                    return Ok(Some(found));
                }
                Ok(Some(
                    self.get(&found)?.items.first().cloned().unwrap_or(N(0)),
                ))
            }
            (.., result) => result,
        }
    }

    /// Any mix of text and attribute tests: each one marks the elements it accepts on a copy of the page, and the marks stand in for it in the selector.
    fn select_marked(&mut self, doc: &V, query: &str) -> Result<V> {
        ensure!(query.len() <= 512, "selector limit");
        let live = self.live_node(doc)?.context("DOM document")?;
        for node in live.document.lock().unwrap().tree.nodes() {
            self.dom_charge_node(node.value())?;
        }
        let mut page = live.document.lock().unwrap().html.clone();
        let mut query = query.to_owned();
        for test in 0..8 {
            let mark = format!("data-text-test-{test}");
            if let Some(found) = ATTR_PATTERN.captures(&query) {
                let pattern = regex::RegexBuilder::new(&crate::vm::java_syntax(&found[2]))
                    .size_limit(crate::vm::REGEX_SIZE)
                    .dfa_size_limit(262144)
                    .build()?;
                let mut hits = vec![];
                for element in page.root_element().descendent_elements() {
                    let text = element.attr(&found[1]);
                    self.spend(text.map_or(0, str::len), "attribute limit")?;
                    if text.is_some_and(|text| pattern.is_match(text)) {
                        hits.push(element.id());
                    }
                }
                let place = found.get(0).context("attribute test")?.range();
                mark_elements(&mut page, hits, &mark)?;
                query.replace_range(place, &format!("[{mark}]"));
                continue;
            }
            let Some(at) = TEXT_TEST.find(&query) else {
                break;
            };
            let (name, open) = (at.as_str().to_owned(), at.end());
            let close = open + closing(&query[open..]).context("unterminated text test")?;
            let wanted = unescaped(query[open..close].trim()).to_lowercase();
            let pattern = if name.contains("matches") {
                Some(
                    regex::RegexBuilder::new(&crate::vm::java_syntax(&query[open..close]))
                        .size_limit(crate::vm::REGEX_SIZE)
                        .dfa_size_limit(262144)
                        .build()?,
                )
            } else {
                None
            };
            let own = name.contains("Own");
            let mut hits = vec![];
            let mut left = vec![page.root_element()];
            while let Some(element) = left.pop() {
                let text = match &*name {
                    ":containsData(" => inner_source(element),
                    _ if own => own_text(element),
                    _ => text_of(element),
                };
                self.spend(text.len(), "text limit")?;
                self.tick(1, "selector limit")?;
                let hit = match &pattern {
                    Some(pattern) => pattern.is_match(&text),
                    None => text.to_lowercase().contains(&wanted),
                };
                if hit {
                    hits.push(element.id());
                }
                // Text no element holds is in none of its children either.
                if hit || own || pattern.is_some() {
                    left.extend(element.child_elements());
                }
            }
            mark_elements(&mut page, hits, &mark)?;
            query.replace_range(at.start()..=close, &format!("[{mark}]"));
        }
        let scope = element_at(&page, Some(live.id));
        let query = if scope.is_some() {
            scoped_query(&query)
        } else {
            query
        };
        let query = css(&query, &page);
        let wanted =
            Selector::parse(&query).map_err(|_| anyhow::anyhow!("unsupported selector {query}"))?;
        let out = self.alloc("Lorg/jsoup/select/Elements;")?;
        for found in page
            .tree
            .get(live.id)
            .context("DOM root")?
            .descendants()
            .filter_map(scraper::ElementRef::wrap)
            .filter(|e| wanted.matches_with_scope(e, scope))
        {
            ensure!(
                self.get(&out)?.items.len() < self.room(4096),
                "selection limit"
            );
            let item = self.live_wrap(doc, &live, found.id())?;
            self.edit(&out)?.items.push(item);
        }
        Ok(out)
    }

    fn jsoup_call(&mut self, m: &Member, args: &[V]) -> Result<Option<V>> {
        let out = match (&*m.class, &*m.name, args) {
            ("Lorg/jsoup/nodes/Document;", "createShell", [base @ S(_)]) => self.http_builtin(
                "Lorg/jsoup/Jsoup;",
                "parse",
                &[
                    S("<html><head></head><body></body></html>".into()),
                    base.clone(),
                ],
            )?,
            ("Lorg/jsoup/select/Evaluator$Tag;", "<init>", [r, S(name)]) => {
                self.set(r, "query", S(name.clone()))?;
                N(0)
            }
            ("Lorg/jsoup/select/Evaluator$Class;", "<init>", [r, S(name)]) => {
                self.set(r, "query", S(format!(".{name}").into()))?;
                N(0)
            }
            ("Lorg/jsoup/select/Evaluator$Id;", "<init>", [r, S(name)]) => {
                self.set(r, "query", S(format!("#{name}").into()))?;
                N(0)
            }
            (_, "select" | "selectFirst", [doc, wanted @ R(_)])
                if self
                    .get(wanted)?
                    .class
                    .starts_with("Lorg/jsoup/select/Evaluator$") =>
            {
                let query = self.field(wanted, "query", "evaluator")?.clone();
                self.http_builtin(&m.class, &m.name, &[doc.clone(), query])?
            }
            (_, "getElementsByTag", [doc, tag @ S(_)]) => {
                self.http_builtin(&m.class, "select", &[doc.clone(), tag.clone()])?
            }
            (_, "getElementsByAttributeValue", [doc, S(key), S(value)]) => {
                let value = value.replace('\\', r"\\").replace('"', r#"\""#);
                let query = S(format!("[{key}=\"{value}\"]").into());
                self.http_builtin(&m.class, "select", &[doc.clone(), query])?
            }
            ("Lorg/jsoup/nodes/Document;", "setBaseUri", [doc, base]) => {
                self.set(doc, "base", base.clone())?;
                N(0)
            }
            ("Lorg/jsoup/select/Elements;", "hasAttr", [nodes, S(key)]) => {
                let mut any = false;
                for node in self.copy_items(nodes)? {
                    any |= self.attribute(&node, key)?.is_some();
                }
                N(any as i64)
            }
            ("Lorg/jsoup/nodes/Document;", "location", [doc]) => self
                .get(doc)?
                .fields
                .get("base")
                .cloned()
                .unwrap_or(S("".into())),
            ("Lorg/jsoup/nodes/Document;", "text", [doc])
                if self.get(doc)?.fields.contains_key("xml") =>
            {
                self.get(doc)?.fields["text"].clone()
            }
            ("Lorg/jsoup/nodes/Document;", "text", [doc]) => {
                let source = self.field(doc, "source", "document")?.text()?;
                let contents = text_of(Html::parse_fragment(source).root_element());
                self.spend(source.len() + contents.len(), "text limit")?;
                S(contents.into())
            }
            ("Lorg/jsoup/nodes/Element;", "<init>", [r, S(tag)]) => {
                self.set(r, "tagName", S(tag.to_ascii_lowercase().into()))?;
                self.set(r, "source", S("".into()))?;
                self.set(r, "text", S("".into()))?;
                N(0)
            }
            ("Lorg/jsoup/select/Elements;", "not", [nodes, S(query)]) => {
                ensure!(query.len() <= 256, "selector limit");
                let omit = Selector::parse(query)
                    .map_err(|_| anyhow::anyhow!("unsupported selector {query}"))?;
                let out = self.alloc("Lorg/jsoup/select/Elements;")?;
                for node in self.copy_items(nodes)? {
                    let live = self.live_node(&node)?.context("DOM node")?;
                    let html = live.document.lock().unwrap();
                    let element = element_at(&html, Some(live.id)).context("missing element")?;
                    if !omit.matches(&element) {
                        self.edit(&out)?.items.push(node);
                    }
                }
                out
            }
            (
                "Lorg/jsoup/nodes/Document;"
                | "Lorg/jsoup/nodes/Element;"
                | "Lorg/jsoup/nodes/Node;",
                "baseUri",
                [node],
            ) => self
                .get(node)?
                .fields
                .get("base")
                .cloned()
                .unwrap_or(S("".into())),
            ("Lorg/jsoup/nodes/Entities;", "unescape", [text @ S(_)]) => self.http_builtin(
                "Lorg/jsoup/parser/Parser;",
                "unescapeEntities",
                &[text.clone(), N(0)],
            )?,
            ("Lorg/jsoup/nodes/Document;", "outerHtml", [doc]) => self.http_builtin(
                "Lorg/jsoup/nodes/Document;",
                "html",
                std::slice::from_ref(doc),
            )?,
            ("Lorg/jsoup/nodes/Element;" | "Lorg/jsoup/nodes/Node;", "ownerDocument", [r]) => {
                let mut at = r.clone();
                loop {
                    let node = self.get(&at)?;
                    if &*node.class == "Lorg/jsoup/nodes/Document;" {
                        break at;
                    }
                    match node.fields.get("document") {
                        Some(up @ R(_)) => at = up.clone(),
                        _ => break N(0),
                    }
                }
            }
            ("Lorg/jsoup/parser/Parser;", "unescapeEntities", [S(text), N(attribute)]) => {
                self.spend(text.len() * 5, "entity decode budget")?;
                let output = if *attribute != 0 {
                    let markup =
                        format!(r#"<span title="{}"></span>"#, text.replace('"', "&quot;"));
                    let html = Html::parse_fragment(&markup);
                    let decoded = html
                        .root_element()
                        .child_elements()
                        .next()
                        .and_then(|n| n.attr("title"))
                        .context("attribute")?
                        .to_owned();
                    decoded
                } else {
                    let html = Html::parse_fragment(&text.replace('<', "&lt;"));
                    html.root_element().text().collect::<String>()
                };
                S(output.into())
            }
            (
                "Lorg/jsoup/nodes/Element;" | "Lorg/jsoup/nodes/Document;",
                "html" | "tagName" | "normalName",
                [r],
            ) => {
                let key = if &*m.name == "html" {
                    "source"
                } else {
                    "tagName"
                };
                self.field(r, key, "element property").cloned()?
            }
            ("Lorg/jsoup/nodes/Element;", "hasClass", [node, S(name)]) => N(self
                .get(node)?
                .fields
                .get("@class")
                .and_then(|v| v.text().ok())
                .is_some_and(|s| {
                    s.split_whitespace()
                        .any(|part| part.eq_ignore_ascii_case(name))
                })
                as i64),
            ("Lorg/jsoup/select/Elements;", "hasClass", [nodes, S(name)]) => {
                let known = self.copy_items(nodes)?;
                let one = Member::host("Lorg/jsoup/nodes/Element;", "hasClass");
                for node in known {
                    if self.jsoup(&one, &[node, S(name.clone())])? == Some(N(1)) {
                        return Ok(Some(N(1)));
                    }
                }
                N(0)
            }
            ("Lorg/jsoup/select/Elements;", "eachText", [nodes]) => {
                let out = self.alloc("Ljava/util/ArrayList;")?;
                for node in self.copy_items(nodes)? {
                    if let Some(S(text)) = self.get(&node)?.fields.get("text").cloned() {
                        if !text.trim().is_empty() {
                            self.edit(&out)?.items.push(S(text));
                        }
                    }
                }
                out
            }
            ("Lorg/jsoup/select/Elements;", "eq", [r, N(at)]) => {
                let found = usize::try_from(*at).ok();
                let found = found.and_then(|at| self.get(r).ok()?.items.get(at).cloned());
                let out = self.alloc("Lorg/jsoup/select/Elements;")?;
                self.edit(&out)?.items.extend(found);
                out
            }
            ("Lorg/jsoup/select/Elements;", "is", [nodes, S(query)]) => {
                let left = self.http_builtin(
                    "Lorg/jsoup/select/Elements;",
                    "not",
                    &[nodes.clone(), S(query.clone())],
                )?;
                N((self.get(&left)?.items.len() < self.get(nodes)?.items.len()) as i64)
            }
            ("Lorg/jsoup/select/Elements;", "outerHtml", [r]) => {
                let mut output = String::new();
                for item in self.copy_items(r)? {
                    let html =
                        self.http_builtin("Lorg/jsoup/nodes/Element;", "outerHtml", &[item])?;
                    if !output.is_empty() {
                        output.push('\n')
                    }
                    output.push_str(html.text()?)
                }
                S(output.into())
            }
            ("Lorg/jsoup/select/Elements;", "html", [r]) => {
                let mut output = String::new();
                for item in self.copy_items(r)? {
                    let html = self.field(&item, "source", "element content")?.text()?;
                    if !output.is_empty() {
                        output.push('\n')
                    }
                    ensure!(output.len() + html.len() <= self.bytes, "HTML limit");
                    output.push_str(html)
                }
                self.bytes -= output.len();
                S(output.into())
            }
            ("Lorg/jsoup/nodes/Element;", "child", [node, N(i)]) => {
                let children = self.http_builtin(
                    "Lorg/jsoup/nodes/Element;",
                    "select",
                    &[node.clone(), S("> *".into())],
                )?;
                let at = usize::try_from(*i).context("child index")?;
                self.get(&children)?
                    .items
                    .get(at)
                    .cloned()
                    .context("child index")?
            }
            ("Lorg/jsoup/nodes/Element;", "children", [node]) => self.http_builtin(
                "Lorg/jsoup/nodes/Element;",
                "select",
                &[node.clone(), S("> *".into())],
            )?,
            ("Lorg/jsoup/nodes/Document;", "body" | "head", [doc]) => self.http_builtin(
                "Lorg/jsoup/nodes/Document;",
                "selectFirst",
                &[doc.clone(), S(m.name.clone())],
            )?,
            ("Lorg/jsoup/nodes/Document;", "getElementById", [doc, S(id)]) => {
                let id = id.replace('\\', r"\\").replace('"', r#"\""#);
                self.http_builtin(
                    "Lorg/jsoup/nodes/Document;",
                    "selectFirst",
                    &[doc.clone(), S(format!("[id=\"{id}\"]").into())],
                )?
            }
            ("Lorg/jsoup/nodes/Document;", "title", [doc]) => {
                let title = self.http_builtin(
                    "Lorg/jsoup/nodes/Document;",
                    "selectFirst",
                    &[doc.clone(), S("title".into())],
                )?;
                if title == N(0) {
                    S("".into())
                } else {
                    self.http_builtin("Lorg/jsoup/nodes/Element;", "text", &[title])?
                }
            }
            ("Lorg/jsoup/select/Elements;", "selectFirst", [items, query]) => {
                for node in self.copy_items(items)? {
                    let first = self.http_builtin(
                        "Lorg/jsoup/nodes/Element;",
                        "selectFirst",
                        &[node, query.clone()],
                    )?;
                    if first != N(0) {
                        return Ok(Some(first));
                    }
                }
                N(0)
            }
            ("Lorg/jsoup/select/Elements;", "select", [items, query]) => {
                let out = self.alloc("Lorg/jsoup/select/Elements;")?;
                for node in self.copy_items(items)? {
                    let sub = self.http_builtin(
                        "Lorg/jsoup/nodes/Element;",
                        "select",
                        &[node, query.clone()],
                    )?;
                    let results = self.copy_items(&sub)?;
                    ensure!(
                        results.len() + self.get(&out)?.items.len() <= self.room(4096),
                        "selection limit"
                    );
                    for result in results {
                        if !self.get(&out)?.items.contains(&result) {
                            self.edit(&out)?.items.push(result);
                        }
                    }
                }
                out
            }
            ("Lorg/jsoup/nodes/Element;", "isBlock", [r]) => {
                let tag = self.field(r, "tagName", "tag")?;
                N(BLOCK_TAGS.contains(&tag.text()?) as i64)
            }
            ("Lorg/jsoup/Jsoup;", "parse", [stream @ R(_), charset @ (S(_) | N(0)), ..]) => {
                let bytes = self.read_all(stream, 0)?;
                let text = page_text(&bytes, charset.text().ok());
                let mut read = args.to_vec();
                read[0] = self.string(text)?;
                return self.jsoup(m, &read);
            }
            ("Lorg/jsoup/parser/Parser;", "xmlParser", []) => {
                self.alloc("Lorg/jsoup/parser/Parser;")?
            }
            (
                "Lorg/jsoup/Jsoup;",
                "parse",
                [S(text), base @ S(_), parser @ R(_)] | [S(text), _, base @ S(_), parser @ R(_)],
            ) if &*self.get(parser)?.class == "Lorg/jsoup/parser/Parser;" => {
                self.xml_document(text, base)?
            }
            (
                "Lorg/jsoup/nodes/Document;" | "Lorg/jsoup/nodes/Element;",
                "select" | "selectFirst",
                [doc, S(query)],
            ) if self.get(doc)?.fields.contains_key("xml") => {
                self.xml_select(doc, query, &*m.name == "selectFirst")?
            }
            ("Lorg/jsoup/Jsoup;", "parse" | "parseBodyFragment", [S(text), ..]) => {
                let doc = self.object("Lorg/jsoup/nodes/Document;", "source", S(text.clone()))?;
                if let Some(S(base)) = args.last().filter(|_| args.len() > 1) {
                    self.set(&doc, "base", S(base.clone()))?;
                }
                doc
            }
            (
                "Lorg/jsoup/nodes/Document;" | "Lorg/jsoup/nodes/Element;",
                "select" | "selectFirst",
                [doc, S(query)],
            ) if query.matches(":contains").count() > 1 && branches(query).len() > 1 => {
                let mut found = std::collections::BTreeMap::new();
                for branch in branches(query) {
                    let hit =
                        self.http_builtin(&m.class, &m.name, &[doc.clone(), S(branch.into())])?;
                    let hits = if &*m.name == "select" {
                        self.copy_items(&hit)?
                    } else {
                        vec![hit]
                    };
                    for node in hits.into_iter().filter(|node| *node != N(0)) {
                        let at = self.http_builtin(
                            "Lorg/jsoup/nodes/Element;",
                            "documentPosition",
                            std::slice::from_ref(&node),
                        )?;
                        found.entry(at.num()?).or_insert(node);
                    }
                }
                if &*m.name == "select" {
                    self.collection("Lorg/jsoup/select/Elements;", found.into_values().collect())?
                } else {
                    found.into_values().next().unwrap_or(N(0))
                }
            }
            (
                "Lorg/jsoup/nodes/Document;" | "Lorg/jsoup/nodes/Element;",
                "select" | "selectFirst",
                [doc, S(query)],
            ) => {
                ensure!(query.len() <= 256, "selector limit");
                let live = self.live_node(doc)?.context("DOM document")?;
                let html = live.document.lock().unwrap();
                self.tick(html.tree.nodes().count() / 64 + 1, "selector limit")?;
                // More tests after the first are left to select_marked.
                let (query, contains_data) = if let Some((selector, data)) = query
                    .split_once(":containsData(")
                    .filter(|(_, data)| closing(data).is_some_and(|at| at + 1 == data.len()))
                {
                    let data = unescaped(&data[..data.len() - 1]);
                    (selector, Some(data.to_lowercase()))
                } else {
                    (&**query, None)
                };
                let mut text_match = None;
                let match_own = query.contains(":matchesOwn(");
                let query = if let Some((prefix, pattern)) = query.strip_suffix(')').and_then(|s| {
                    s.rsplit_once(if match_own {
                        ":matchesOwn("
                    } else {
                        ":matches("
                    })
                }) {
                    text_match = Some(
                        regex::RegexBuilder::new(&crate::vm::java_syntax(pattern))
                            .size_limit(crate::vm::REGEX_SIZE)
                            .dfa_size_limit(262144)
                            .build()?,
                    );
                    prefix
                } else {
                    query
                };
                // Jsoup evaluates text predicates on the subject, before a sibling or descendant combinator; other branches stay independent.
                let mut contains = None;
                let mut child = None;
                let own = query.contains(":containsOwn(");
                let token = if own { ":containsOwn(" } else { ":contains(" };
                let query = if let Some((prefix, remaining)) = query.split_once(token) {
                    let (needle, tail) =
                        remaining.split_once(')').context("unterminated contains")?;
                    ensure!(!needle.contains('\\'), "escaped contains");
                    let (branches, left) = prefix
                        .rsplit_once(',')
                        .map_or(("", prefix), |(branches, left)| (branches, left.trim()));
                    // :has(> child:contains(..)) tests the direct child, :has(child:contains(..)) any descendant; combinators still start at the parent.
                    let (left, tail) = if let Some((outer, inner)) = left.rsplit_once(":has(") {
                        let inner = inner.trim();
                        let (inner, direct) = inner
                            .strip_prefix('>')
                            .map_or((inner, false), |rest| (rest, true));
                        child = Some((
                            Selector::parse(inner.trim())
                                .map_err(|_| anyhow::anyhow!("invalid child selector"))?,
                            direct,
                        ));
                        (outer, tail.strip_prefix(')').context("unterminated has")?)
                    } else {
                        (left, tail)
                    };
                    let (tail, branches) = if let Some((rest, after)) = tail.split_once(',') {
                        (
                            rest,
                            if branches.is_empty() {
                                after.to_owned()
                            } else {
                                format!("{branches}, {after}")
                            },
                        )
                    } else {
                        (tail, branches.to_owned())
                    };
                    let mut negate = false;
                    let mut relation = "";
                    let mut predecessor = None;
                    let subject = if let Some((outer, inner)) = left.rsplit_once(":not(") {
                        ensure!(
                            inner == outer.split_whitespace().last().unwrap_or("")
                                || inner.is_empty(),
                            "unsupported negated predicate"
                        );
                        negate = true;
                        format!(
                            "{outer}{}",
                            tail.strip_prefix(')').context("unterminated not")?
                        )
                    } else if tail.trim().is_empty() {
                        if left.is_empty() {
                            "*".to_owned()
                        } else {
                            left.to_owned()
                        }
                    } else {
                        let right = tail.trim();
                        relation = if right.starts_with('+') {
                            "+"
                        } else if right.starts_with('>') {
                            ">"
                        } else {
                            " "
                        };
                        predecessor = Some(
                            Selector::parse(left)
                                .map_err(|_| anyhow::anyhow!("invalid text selector"))?,
                        );
                        right.trim_start_matches(relation).trim().to_owned()
                    };
                    let alternatives = if branches.is_empty() {
                        None
                    } else {
                        Some(
                            Selector::parse(&branches)
                                .map_err(|_| anyhow::anyhow!("invalid selector branch"))?,
                        )
                    };
                    contains = Some((
                        predecessor,
                        relation,
                        alternatives,
                        needle.to_lowercase(),
                        negate,
                    ));
                    if branches.is_empty() {
                        subject
                    } else {
                        format!("{branches}, {subject}")
                    }
                } else {
                    query.to_owned()
                };
                ensure!(query.matches('(').count() <= 6, "selector nesting limit");
                let mut attr_regex = None;
                let query = if let Some(caps) = ATTR_PATTERN.captures(&query) {
                    ensure!(
                        ATTR_PATTERN.find_iter(&query).count() == 1 && !query.contains(','),
                        "complex regex selector"
                    );
                    let part = caps.get(0).context("attribute regex")?;
                    let negate =
                        query[..part.start()].ends_with(":not(") && query[part.end()..] == *")";
                    ensure!(
                        negate
                            || query[part.end()..]
                                .trim_start_matches('[')
                                .split(']')
                                .next_back()
                                .unwrap_or("")
                                .is_empty(),
                        "regex selector subject"
                    );
                    let re = regex::RegexBuilder::new(&crate::vm::java_syntax(&caps[2]))
                        .size_limit(crate::vm::REGEX_SIZE)
                        .dfa_size_limit(262144)
                        .build()?;
                    attr_regex = Some((caps[1].to_string(), re, negate));
                    if negate {
                        let subject = &query[..part.start() - 5];
                        if subject.is_empty()
                            || subject.ends_with(char::is_whitespace)
                            || subject.ends_with(['>', '+', '~'])
                        {
                            format!("{subject}*")
                        } else {
                            subject.to_owned()
                        }
                    } else {
                        ATTR_PATTERN.replace(&query, "[$1]").into_owned()
                    }
                } else {
                    query
                };
                let query = if element_at(&html, Some(live.id)).is_some() {
                    scoped_query(&query)
                } else {
                    query
                };
                let query = css(&query, &html);
                let selector = Selector::parse(&query)
                    .map_err(|_| anyhow::anyhow!("unsupported selector {query}"))?;
                let elements = self.alloc("Lorg/jsoup/select/Elements;")?;
                let mut selected = vec![];
                for element in html
                    .tree
                    .get(live.id)
                    .context("DOM root")?
                    .descendants()
                    .filter_map(scraper::ElementRef::wrap)
                    .filter(|e| selector.matches_with_scope(e, element_at(&html, Some(live.id))))
                {
                    if let Some((key, re, negate)) = &attr_regex {
                        let attr = element.attr(key).unwrap_or_default();
                        self.spend(attr.len(), "attribute limit")?;
                        if (element.attr(key).is_some() && re.is_match(attr)) == *negate {
                            continue;
                        }
                    }
                    if let Some(re) = &text_match {
                        let text = if match_own {
                            own_text(element)
                        } else {
                            text_of(element)
                        };
                        self.spend(text.len(), "text limit")?;
                        if !re.is_match(&text) {
                            continue;
                        }
                    }
                    if let Some((previous, relation, branches, needle, negate)) = &contains {
                        if !branches
                            .as_ref()
                            .is_some_and(|selector| selector.matches(&element))
                        {
                            let mut check_text = |node: scraper::ElementRef<'_>| -> Result<bool> {
                                let text = if own { own_text(node) } else { text_of(node) };
                                self.bytes =
                                    self.bytes.checked_sub(text.len()).context("text limit")?;
                                Ok(text.to_lowercase().contains(needle))
                            };
                            let mut matches_text = |node: scraper::ElementRef<'_>| -> Result<bool> {
                                let Some((child, direct)) = &child else {
                                    return check_text(node);
                                };
                                let inside: Box<dyn Iterator<Item = _>> = if *direct {
                                    Box::new(node.children())
                                } else {
                                    Box::new(node.descendants().skip(1))
                                };
                                for item in inside.filter_map(scraper::ElementRef::wrap) {
                                    self.steps =
                                        self.steps.checked_sub(1).context("selector limit")?;
                                    if child.matches(&item) && check_text(item)? {
                                        return Ok(true);
                                    }
                                }
                                Ok(false)
                            };
                            let mut hit = false;
                            if let Some(selector) = previous {
                                if *relation == "+" {
                                    if let Some(node) =
                                        element.prev_siblings().find_map(scraper::ElementRef::wrap)
                                    {
                                        hit = selector.matches(&node) && matches_text(node)?;
                                    }
                                } else {
                                    for node in
                                        element.ancestors().filter_map(scraper::ElementRef::wrap)
                                    {
                                        hit = selector.matches(&node) && matches_text(node)?;
                                        if hit || *relation == ">" {
                                            break;
                                        }
                                    }
                                }
                            } else {
                                hit = matches_text(element)?
                            }
                            if hit == *negate {
                                continue;
                            }
                        }
                    }
                    if let Some(ref needle) = contains_data {
                        let body = inner_source(element);
                        self.spend(body.len(), "data limit")?;
                        if !body.to_lowercase().contains(needle) {
                            continue;
                        }
                    }
                    ensure!(
                        selected.len() < self.room(4096),
                        "selection limit"
                    );
                    self.spend(std::mem::size_of::<ego_tree::NodeId>(), "selection limit")?;
                    selected.push(element.id());
                    if &*m.name == "selectFirst" {
                        break;
                    }
                }
                drop(html);
                for id in selected {
                    let item = self.live_wrap(doc, &live, id)?;
                    self.edit(&elements)?.items.push(item);
                }
                if &*m.name == "selectFirst" {
                    self.get(&elements)?.items.first().cloned().unwrap_or(N(0))
                } else {
                    elements
                }
            }
            ("Lorg/jsoup/nodes/Element;" | "Lorg/jsoup/nodes/Node;", "absUrl", [r, S(k)]) => {
                self.absolute(r, k)?
            }
            ("Lorg/jsoup/nodes/TextNode;", "<init>", [r, S(text)]) => {
                self.set(r, "text", S(text.clone()))?;
                N(0)
            }
            ("Lorg/jsoup/nodes/TextNode;", "text", [r]) => {
                let whole = self.field(r, "text", "missing text")?;
                let space = [' ', '\t', '\n', '\x0c', '\r', '\u{a0}'];
                let mut text = String::new();
                for ch in whole.text()?.chars() {
                    if !space.contains(&ch) {
                        if !['\u{200b}', '\u{ad}'].contains(&ch) {
                            text.push(ch)
                        }
                    } else if !text.ends_with(' ') {
                        text.push(' ')
                    }
                }
                self.spend(text.len(), "text limit")?;
                S(text.into())
            }
            ("Lorg/jsoup/nodes/Element;", "textNodes", [r]) => {
                let nodes = self.http_builtin(&m.class, "childNodes", std::slice::from_ref(r))?;
                let mut items = self.copy_items(&nodes)?;
                items.retain(|node| {
                    self.get(node)
                        .is_ok_and(|o| &*o.class == "Lorg/jsoup/nodes/TextNode;")
                });
                self.collection("Ljava/util/ArrayList;", items)?
            }
            ("Lorg/jsoup/nodes/TextNode;", "getWholeText", [r]) => {
                self.field(r, "text", "text node").cloned()?
            }
            (
                "Lorg/jsoup/nodes/Element;"
                | "Lorg/jsoup/nodes/Node;"
                | "Lorg/jsoup/nodes/TextNode;",
                "parent",
                [r],
            ) => self.nullable(r, "parent")?,
            (
                "Lorg/jsoup/nodes/Element;"
                | "Lorg/jsoup/nodes/Node;"
                | "Lorg/jsoup/nodes/TextNode;",
                "nextSibling",
                [_],
            ) => N(0),
            ("Lorg/jsoup/nodes/Element;", "className", [r]) => self
                .get(r)?
                .fields
                .get("@class")
                .cloned()
                .unwrap_or(S("".into())),
            ("Lorg/jsoup/nodes/Element;", "classNames", [_]) => {
                let names = self.http_builtin("Lorg/jsoup/nodes/Element;", "className", args)?;
                let set = self.alloc("Ljava/util/LinkedHashSet;")?;
                for name in names.text()?.split_whitespace() {
                    self.add_set(&set, &S(name.into()))?;
                }
                set
            }
            ("Lorg/jsoup/nodes/Element;", "firstElementChild", [node]) => {
                let children = self.http_builtin(
                    "Lorg/jsoup/nodes/Element;",
                    "select",
                    &[node.clone(), S("> *".into())],
                )?;
                self.get(&children)?.items.first().cloned().unwrap_or(N(0))
            }
            ("Lorg/jsoup/nodes/Element;", "parents", [node]) => {
                let out = self.alloc("Lorg/jsoup/select/Elements;")?;
                let mut at = node.clone();
                for _ in 0..64 {
                    at = self.http_builtin("Lorg/jsoup/nodes/Element;", "parent", &[at])?;
                    if at == N(0) {
                        break;
                    }
                    self.edit(&out)?.items.push(at.clone());
                }
                out
            }
            ("Lorg/jsoup/nodes/Element;", "hasText", [node]) => {
                let text = self.get(node)?.fields.get("text");
                N(text.is_some_and(|t| t.text().is_ok_and(|t| !t.trim().is_empty())) as i64)
            }
            ("Lorg/jsoup/select/Elements;", "hasText", [nodes]) => {
                let mut any = false;
                for node in &self.get(nodes)?.items {
                    let text = self.get(node)?.fields.get("text");
                    any |= text.is_some_and(|t| t.text().is_ok_and(|t| !t.trim().is_empty()));
                }
                N(any as i64)
            }
            ("Lorg/jsoup/select/Elements;", "eachAttr", [nodes, S(key)]) => {
                let out = self.alloc("Ljava/util/ArrayList;")?;
                for node in self.copy_items(nodes)? {
                    if let Some(value) = self.attribute(&node, key)? {
                        self.edit(&out)?.items.push(value);
                    }
                }
                out
            }
            ("Lorg/jsoup/select/Elements;", "last", [r]) => {
                self.get(r)?.items.last().cloned().unwrap_or(N(0))
            }
            ("Lorg/jsoup/select/Elements;", "first", [r]) => {
                self.get(r)?.items.first().cloned().unwrap_or(N(0))
            }
            ("Lorg/jsoup/nodes/Element;", "data", [r])
                if matches!(self.field(r, "tagName", "tag")?.text()?, "script" | "style")
                    && self.get(r)?.fields.contains_key("source") =>
            {
                self.field(r, "source", "data")?.clone()
            }
            ("Lorg/jsoup/nodes/Element;", "text" | "data" | "ownText", [r]) => {
                let fields = &self.get(r)?.fields;
                fields
                    .get(&m.name)
                    .or_else(|| fields.get("text"))
                    .context("no text")?
                    .clone()
            }
            ("Lorg/jsoup/nodes/Document;", "createElement", [doc, S(tag)]) => {
                let base = self.get(doc)?.fields.get("base").cloned();
                let made = self.object("Lorg/jsoup/nodes/Element;", "tagName", S(tag.clone()))?;
                if let Some(base) = base {
                    self.set(&made, "base", base)?;
                }
                made
            }
            // An element of a parsed page is read from its source, which a new attribute would not reach.
            ("Lorg/jsoup/nodes/Element;", "attr", [r, S(k), S(value)])
                if !self.get(r)?.fields.contains_key("document") =>
            {
                self.set(r, &format!("@{}", k.to_ascii_lowercase()), S(value.clone()))?;
                r.clone()
            }
            ("Lorg/jsoup/nodes/Element;" | "Lorg/jsoup/nodes/Node;", "attr", [r, S(k)]) => {
                self.attribute(r, k)?.unwrap_or(S("".into()))
            }
            ("Lorg/jsoup/select/Elements;", "text", [r]) => {
                let mut texts = vec![];
                for item in &self.get(r)?.items {
                    texts.push(self.field(item, "text", "text")?.text()?)
                }
                let combined = texts.join(" ");
                self.spend(combined.len(), "text limit")?;
                S(combined.into())
            }
            ("Lorg/jsoup/select/Elements;", "attr", [r, S(k)]) => {
                let mut value = S("".into());
                for item in self.copy_items(r)? {
                    if let Some(found) = self.attribute(&item, k)? {
                        value = found;
                        break;
                    }
                }
                value
            }
            _ => return Ok(None),
        };
        Ok(Some(out))
    }
}

/// The text of a page read as bytes, as jsoup finds it: the charset it was told, else a byte order mark, else what the page's own `meta` says, else UTF-8.
pub fn page_text(bytes: &[u8], charset: Option<&str>) -> String {
    let told = charset.and_then(|name| encoding_for(name.as_bytes()));
    let written = || {
        let head = &bytes[..bytes.len().min(5120)];
        let meta = regex::bytes::Regex::new(r#"(?i)<meta[^>]+charset\s*=\s*["']?([\w-]+)"#).ok()?;
        encoding_for(meta.captures(head)?.get(1)?.as_bytes())
    };
    let marked = encoding_rs::Encoding::for_bom(bytes).is_some();
    let codec = told.or_else(|| (!marked).then(written).flatten());
    codec
        .unwrap_or(encoding_rs::UTF_8)
        .decode(bytes)
        .0
        .into_owned()
}
