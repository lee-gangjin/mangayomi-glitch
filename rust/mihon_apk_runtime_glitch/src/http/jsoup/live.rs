use super::*;
use std::sync::{Arc, Mutex};
#[cfg(test)]
thread_local! { pub(crate) static CANCEL_AFTER: std::cell::Cell<Option<usize>> = const { std::cell::Cell::new(None) }; }

pub(crate) struct Document {
    pub html: Html,
    handles: std::collections::HashMap<ego_tree::NodeId, usize>,
}
impl std::ops::Deref for Document {
    type Target = Html;
    fn deref(&self) -> &Html {
        &self.html
    }
}
impl std::ops::DerefMut for Document {
    fn deref_mut(&mut self) -> &mut Html {
        &mut self.html
    }
}

#[derive(Clone)]
pub(crate) struct Node {
    pub document: Arc<Mutex<Document>>,
    pub id: ego_tree::NodeId,
}

impl Node {
    pub(crate) fn register(&self, index: usize) {
        self.document
            .lock().unwrap()
            .handles
            .insert(self.id, index);
    }
    pub fn contains(&self, html: &Html, id: ego_tree::NodeId) -> bool {
        id == self.id
            || html
                .tree
                .get(id)
                .is_some_and(|n| n.ancestors().any(|n| n.id() == self.id))
    }
}

impl Vm<'_> {
    pub(crate) fn isolate_dom(&mut self) -> Result<()> {
        let mut documents = std::collections::HashMap::new();
        for index in 0..self.heap.len() {
            let Some(mut node) = self.heap[index].dom.clone() else {
                continue;
            };
            let key = Arc::as_ptr(&node.document);
            if !documents.contains_key(&key) {
                let source = node.document.lock().unwrap();
                for item in source.tree.nodes() {
                    self.dom_charge_node(item.value())?;
                }
                documents.insert(
                    key,
                    Arc::new(Mutex::new(Document {
                        html: source.html.clone(),
                        handles: Default::default(),
                    })),
                );
            }
            node.document = documents[&key].clone();
            node.register(index);
            self.heap[index].dom = Some(node);
        }
        Ok(())
    }

    fn dom_ready(&mut self, count: usize) -> Result<()> {
        #[cfg(test)]
        CANCEL_AFTER.with(|remaining| {
            if let Some(n) = remaining.get() {
                if n == 0 {
                    self.cancel.store(true, Ordering::Relaxed);
                    remaining.set(None);
                } else {
                    remaining.set(Some(n - 1));
                }
            }
        });
        self.tick(count, "DOM limit")?;
        ensure!(!self.cancel.load(Ordering::Relaxed), "cancelled");
        Ok(())
    }

    fn dom_copy_nodes(
        &mut self,
        root: ego_tree::NodeRef<'_, scraper::Node>,
    ) -> Result<Vec<(Option<ego_tree::NodeId>, ego_tree::NodeId, scraper::Node)>> {
        let mut nodes = Vec::new();
        for node in root.descendants() {
            self.dom_charge_node(node.value())?;
            nodes.push((
                node.parent().map(|p| p.id()),
                node.id(),
                node.value().clone(),
            ));
        }
        Ok(nodes)
    }

    pub(super) fn dom_charge_node(&mut self, node: &scraper::Node) -> Result<()> {
        self.dom_ready(1)?;
        let payload = match node {
            scraper::Node::Text(t) => t.len(),
            scraper::Node::Comment(t) => t.len(),
            scraper::Node::Element(e) => {
                e.name().len()
                    + e.attrs
                        .iter()
                        .map(|(k, v)| {
                            k.local.len() + v.len() + std::mem::size_of::<html5ever::Attribute>()
                        })
                        .sum::<usize>()
            }
            _ => 0,
        };
        self.spend(
            std::mem::size_of::<scraper::Node>() + 8 * std::mem::size_of::<usize>() + payload,
            "DOM allocation limit",
        )?;
        Ok(())
    }

    pub(super) fn live_mutate(&mut self, m: &Member, args: &[V]) -> Result<Option<V>> {
        let mark = self.heap.len();
        let result = self.live_mutate_inner(m, args);
        if result.is_err() {
            self.heap.truncate(mark);
        }
        result
    }

    fn live_mutate_inner(&mut self, m: &Member, args: &[V]) -> Result<Option<V>> {
        if !matches!(
            &*m.name,
            "addClass"
                | "before"
                | "appendElement"
                | "remove"
                | "clone"
                | "attr"
                | "text"
                | "appendChild"
        ) {
            return Ok(None);
        }
        if &*m.name == "attr" && args.len() != 3 {
            return Ok(None);
        }
        if &*m.name == "text" && args.len() != 2 {
            return Ok(None);
        }
        let Some(value @ R(_)) = args.first() else {
            return Ok(None);
        };
        let values = if &*m.class == "Lorg/jsoup/select/Elements;" {
            self.copy_items(value)?
        } else {
            vec![value.clone()]
        };
        let mut nodes = vec![];
        for value in &values {
            let Some(node) = self.live_node(value)? else {
                return Ok(None);
            };
            nodes.push(node);
        }
        self.dom_ready(1)?;
        match (&*m.name, &args[1..]) {
            ("text", [S(text)]) if nodes.len() == 1 => {
                let node = &nodes[0];
                let doc = node.document.lock().unwrap();
                let element = element_at(&doc, Some(node.id)).context("DOM element")?;
                let children: Vec<_> = element.children().map(|n| n.id()).collect();
                self.spend(
                    text.len()
                        + std::mem::size_of::<scraper::Node>()
                        + children.len() * std::mem::size_of::<ego_tree::NodeId>(),
                    "DOM allocation limit",
                )?;
                let text = scraper::Node::Text(scraper::node::Text {
                    text: text.as_ref().into(),
                });
                drop(doc);
                self.dom_ready(children.len() + 1)?;
                let mut doc = node.document.lock().unwrap();
                for child in children {
                    doc.tree.get_mut(child).unwrap().detach();
                }
                doc.tree.get_mut(node.id).unwrap().append(text);
                Ok(Some(value.clone()))
            }
            ("remove", []) => {
                self.dom_ready(nodes.len())?;
                for node in nodes {
                    node.document
                        .lock().unwrap()
                        .tree
                        .get_mut(node.id)
                        .unwrap()
                        .detach();
                }
                Ok(Some(if &*m.class == "Lorg/jsoup/select/Elements;" {
                    value.clone()
                } else {
                    N(0)
                }))
            }
            ("addClass", [S(class)]) | ("attr", [S(_), S(class)]) => {
                let key = if &*m.name == "attr" {
                    args[1].text()?.to_ascii_lowercase()
                } else {
                    "class".to_owned()
                };
                let mut changes = vec![];
                for node in &nodes {
                    self.dom_ready(1)?;
                    let doc = node.document.lock().unwrap();
                    let element = element_at(&doc, Some(node.id)).context("DOM element")?;
                    let old = element.attr(&key).unwrap_or_default();
                    self.spend(
                        old.len()
                            + class.len()
                            + key.len()
                            + std::mem::size_of::<html5ever::Attribute>(),
                        "DOM allocation limit",
                    )?;
                    let text = if &*m.name == "attr" {
                        class.to_string()
                    } else {
                        let mut classes: Vec<&str> = old.split_whitespace().collect();
                        for part in class.split_whitespace() {
                            if !classes.contains(&part) {
                                classes.push(part);
                            }
                        }
                        classes.join(" ")
                    };
                    self.spend(
                        element
                            .value()
                            .attrs
                            .iter()
                            .map(|(k, v)| {
                                k.local.len()
                                    + v.len()
                                    + std::mem::size_of::<html5ever::Attribute>()
                            })
                            .sum(),
                        "DOM allocation limit",
                    )?;
                    let mut attrs: Vec<_> = element
                        .value()
                        .attrs
                        .iter()
                        .filter(|(k, _)| k.local.as_ref() != key)
                        .map(|(name, value)| html5ever::Attribute {
                            name: name.clone(),
                            value: value.as_ref().into(),
                        })
                        .collect();
                    attrs.push(html5ever::Attribute {
                        name: html5ever::QualName::new(None, html5ever::ns!(), key.as_str().into()),
                        value: text.into(),
                    });
                    changes.push(scraper::node::Element::new(
                        element.value().name.clone(),
                        attrs,
                    ));
                }
                self.dom_ready(nodes.len())?;
                for (node, replacement) in nodes.iter().zip(changes) {
                    let mut doc = node.document.lock().unwrap();
                    *doc.tree.get_mut(node.id).unwrap().value() =
                        scraper::Node::Element(replacement);
                }
                Ok(Some(value.clone()))
            }
            ("appendElement", [S(tag)]) if nodes.len() == 1 => {
                ensure!(
                    !tag.is_empty()
                        && tag
                            .chars()
                            .all(|c| c.is_alphanumeric() || matches!(c, '-' | ':' | '_')),
                    "invalid tag"
                );
                self.spend(
                    tag.len()
                        + std::mem::size_of::<scraper::Node>()
                        + 8 * std::mem::size_of::<usize>(),
                    "DOM allocation limit",
                )?;
                let element = scraper::Node::Element(scraper::node::Element::new(
                    html5ever::QualName::new(
                        None,
                        html5ever::ns!(html),
                        tag.to_ascii_lowercase().into(),
                    ),
                    vec![],
                ));
                let out = self.alloc("Lorg/jsoup/nodes/Element;")?;
                let base = self.nullable(value, "base")?;
                if base != N(0) {
                    self.set(&out, "base", base)?;
                }
                self.dom_ready(1)?;
                let node = &nodes[0];
                let id = node
                    .document
                    .lock().unwrap()
                    .tree
                    .get_mut(node.id)
                    .context("DOM node")?
                    .append(element)
                    .id();
                let made = Node {
                    document: node.document.clone(),
                    id,
                };
                made.register(out.index()?);
                self.edit(&out)?.dom = Some(made);
                Ok(Some(out))
            }
            ("before" | "appendChild", [other @ R(_)]) if nodes.len() == 1 => {
                let append = &*m.name == "appendChild";
                let target = &nodes[0];
                let source = self.live_node(other)?.context("DOM insertion node")?;
                ensure!(
                    !matches!(
                        source
                            .document
                            .lock().unwrap()
                            .tree
                            .get(source.id)
                            .context("DOM node")?
                            .value(),
                        scraper::Node::Document | scraper::Node::Fragment
                    ),
                    "cannot insert document"
                );
                ensure!(
                    append
                        || target
                            .document
                            .lock().unwrap()
                            .tree
                            .get(target.id)
                            .context("DOM node")?
                            .parent()
                            .filter(|n| !matches!(n.value(), scraper::Node::Fragment))
                            .is_some(),
                    "detached node"
                );
                if Arc::ptr_eq(&target.document, &source.document) {
                    ensure!(
                        !source.contains(&target.document.lock().unwrap(), target.id),
                        "DOM cycle"
                    );
                    self.dom_ready(1)?;
                    let mut doc = target.document.lock().unwrap();
                    if append {
                        doc.tree.get_mut(target.id).unwrap().append_id(source.id);
                    } else {
                        doc.tree
                            .get_mut(target.id)
                            .unwrap()
                            .insert_id_before(source.id);
                    }
                } else {
                    let copy = self.dom_copy_nodes(
                        source
                            .document
                            .lock().unwrap()
                            .tree
                            .get(source.id)
                            .context("DOM node")?,
                    )?;
                    self.dom_ready(copy.len() + self.heap.len())?;
                    let mut doc = target.document.lock().unwrap();
                    let mut ids = std::collections::HashMap::new();
                    for (parent, old, payload) in copy {
                        let id = if let Some(parent) = parent.and_then(|p| ids.get(&p).copied()) {
                            doc.tree.get_mut(parent).unwrap().append(payload).id()
                        } else if append {
                            doc.tree.get_mut(target.id).unwrap().append(payload).id()
                        } else {
                            doc.tree
                                .get_mut(target.id)
                                .unwrap()
                                .insert_before(payload)
                                .id()
                        };
                        ids.insert(old, id);
                    }
                    drop(doc);
                    source
                        .document
                        .lock().unwrap()
                        .tree
                        .get_mut(source.id)
                        .unwrap()
                        .detach();
                    for (index, object) in self.heap.iter_mut().enumerate() {
                        if let Some(node) = &mut object.dom {
                            if Arc::ptr_eq(&node.document, &source.document) {
                                if let Some(id) = ids.get(&node.id) {
                                    *node = Node {
                                        document: target.document.clone(),
                                        id: *id,
                                    };
                                    node.register(index);
                                }
                            }
                        }
                    }
                }
                Ok(Some(value.clone()))
            }
            ("before", [S(source)]) if nodes.len() == 1 => {
                let node = &nodes[0];
                let doc = node.document.lock().unwrap();
                let parent = doc
                    .tree
                    .get(node.id)
                    .context("DOM node")?
                    .parent()
                    .filter(|n| !matches!(n.value(), scraper::Node::Fragment))
                    .context("detached node")?;
                let context = parent.value().as_element().map_or("body", |e| e.name());
                self.spend(source.len(), "DOM parse limit")?;
                let fragment = html5ever::driver::parse_fragment(
                    scraper::HtmlTreeSink::new(Html::new_fragment()),
                    Default::default(),
                    html5ever::QualName::new(None, html5ever::ns!(html), context.into()),
                    vec![],
                    false,
                )
                .one(source.as_ref());
                let mut copies = vec![];
                for child in fragment.root_element().children() {
                    copies.push(self.dom_copy_nodes(child)?);
                }
                drop(doc);
                self.dom_ready(copies.iter().map(Vec::len).sum())?;
                let mut doc = node.document.lock().unwrap();
                for copy in copies {
                    let mut ids = std::collections::HashMap::new();
                    for (parent, old, payload) in copy {
                        let new = if let Some(parent) = parent.and_then(|p| ids.get(&p).copied()) {
                            doc.tree.get_mut(parent).unwrap().append(payload).id()
                        } else {
                            doc.tree
                                .get_mut(node.id)
                                .unwrap()
                                .insert_before(payload)
                                .id()
                        };
                        ids.insert(old, new);
                    }
                }
                Ok(Some(value.clone()))
            }
            ("clone", []) if nodes.len() == 1 => {
                let doc = nodes[0].document.lock().unwrap();
                let copy = self.dom_copy_nodes(doc.tree.get(nodes[0].id).context("DOM node")?)?;
                let mut copy = copy.into_iter();
                let (_, root, payload) = copy.next().context("DOM root")?;
                let mut html = Html::new_document();
                let id = if payload.is_element() {
                    html = Html::new_fragment();
                    html.tree.root_mut().append(payload).id()
                } else {
                    html.tree = ego_tree::Tree::new(payload);
                    html.tree.root().id()
                };
                let mut ids = std::collections::HashMap::from([(root, id)]);
                for (parent, old, payload) in copy {
                    let parent = ids[&parent.context("DOM parent")?];
                    let new = html.tree.get_mut(parent).unwrap().append(payload).id();
                    ids.insert(old, new);
                }
                let class = self.get(value)?.class.clone();
                let out = self.alloc(&class)?;
                let base = self.nullable(value, "base")?;
                if base != N(0) {
                    self.set(&out, "base", base)?;
                }
                self.dom_ready(1)?;
                let made = Node {
                    id,
                    document: Arc::new(Mutex::new(Document {
                        html,
                        handles: Default::default(),
                    })),
                };
                made.register(out.index()?);
                self.edit(&out)?.dom = Some(made);
                Ok(Some(out))
            }
            _ => Ok(None),
        }
    }

    pub(crate) fn live_node(&mut self, value: &V) -> Result<Option<Node>> {
        let object = self.get(value)?;
        if let Some(node) = &object.dom {
            return Ok(Some(node.clone()));
        }
        if object.fields.contains_key("xml") {
            return Ok(None);
        }
        if &*object.class == "Lorg/jsoup/nodes/Element;"
            || &*object.class == "Lorg/jsoup/nodes/TextNode;"
        {
            let payload = if &*object.class == "Lorg/jsoup/nodes/TextNode;" {
                let Some(S(text)) = object.fields.get("text") else {
                    return Ok(None);
                };
                scraper::Node::Text(scraper::node::Text {
                    text: text.as_ref().into(),
                })
            } else {
                let Some(S(tag)) = object.fields.get("tagName") else {
                    return Ok(None);
                };
                let attrs = object
                    .fields
                    .iter()
                    .filter_map(|(key, value)| {
                        key.strip_prefix('@').and_then(|key| {
                            value.text().ok().map(|value| html5ever::Attribute {
                                name: html5ever::QualName::new(None, html5ever::ns!(), key.into()),
                                value: value.into(),
                            })
                        })
                    })
                    .collect();
                scraper::Node::Element(scraper::node::Element::new(
                    html5ever::QualName::new(None, html5ever::ns!(html), tag.as_ref().into()),
                    attrs,
                ))
            };
            let mut html = Html::new_fragment();
            let id = html.tree.root_mut().append(payload).id();
            let node = Node {
                id,
                document: Arc::new(Mutex::new(Document {
                    html,
                    handles: Default::default(),
                })),
            };
            node.register(value.index()?);
            self.edit(value)?.dom = Some(node.clone());
            return Ok(Some(node));
        }
        if &*object.class != "Lorg/jsoup/nodes/Document;" {
            return Ok(None);
        }
        let source = self.field(value, "source", "document")?.clone();
        self.spend(source.text()?.len(), "parse limit")?;
        let html = parse_html(source.text()?);
        let node = Node {
            id: html.tree.root().id(),
            document: Arc::new(Mutex::new(Document {
                html,
                handles: Default::default(),
            })),
        };
        node.register(value.index()?);
        self.edit(value)?.dom = Some(node.clone());
        Ok(Some(node))
    }

    pub(super) fn live_wrap(&mut self, origin: &V, node: &Node, id: ego_tree::NodeId) -> Result<V> {
        if id == node.id {
            return Ok(origin.clone());
        }
        if let Some(index) = node.document.lock().unwrap().handles.get(&id).copied() {
            if self
                .heap
                .get(index)
                .and_then(|o| o.dom.as_ref())
                .is_some_and(|n| n.id == id && Arc::ptr_eq(&n.document, &node.document))
            {
                return Ok(R(index));
            }
        }
        let html = node.document.lock().unwrap();
        let found = html.tree.get(id).context("DOM node")?;
        let base = self.nullable(origin, "base")?;
        let class = match found.value() {
            scraper::Node::Element(_) => "Lorg/jsoup/nodes/Element;",
            scraper::Node::Document | scraper::Node::Fragment => "Lorg/jsoup/nodes/Document;",
            scraper::Node::Text(_) => "Lorg/jsoup/nodes/TextNode;",
            scraper::Node::Comment(_) => "Lorg/jsoup/nodes/Comment;",
            _ => "Lorg/jsoup/nodes/Node;",
        };
        let value = self.alloc(class)?;
        if base != N(0) {
            self.set(&value, "base", base)?;
        }
        drop(html);
        let made = Node {
            document: node.document.clone(),
            id,
        };
        made.register(value.index()?);
        self.edit(&value)?.dom = Some(made);
        Ok(value)
    }

    pub(crate) fn live_jsoup(&mut self, m: &Member, args: &[V]) -> Result<Option<V>> {
        if &*m.class == "Lorg/jsoup/select/Elements;"
            && matches!(&*m.name, "text" | "eachText" | "html" | "hasText")
            && args.len() == 1
        {
            let mut texts = vec![];
            let method = if &*m.name == "html" { "html" } else { "text" };
            for value in self.copy_items(&args[0])? {
                let text = self.http_builtin("Lorg/jsoup/nodes/Element;", method, &[value])?;
                if !text.text()?.is_empty() {
                    texts.push(text);
                }
            }
            return Ok(Some(match &*m.name {
                "hasText" => N(!texts.is_empty() as i64),
                "eachText" => self.collection("Ljava/util/ArrayList;", texts)?,
                _ => self.string(
                    texts
                        .iter()
                        .map(V::text)
                        .collect::<Result<Vec<_>>>()?
                        .join(if method == "html" { "\n" } else { " " }),
                )?,
            }));
        }
        if !m.class.starts_with("Lorg/jsoup/nodes/") {
            return Ok(None);
        }
        let Some(value @ R(_)) = args.first() else {
            return Ok(None);
        };
        let Some(node) = self.live_node(value)? else {
            return Ok(None);
        };
        let html = node.document.lock().unwrap();
        let found = html.tree.get(node.id).context("DOM node")?;
        let element = scraper::ElementRef::wrap(found);
        let root = element.or_else(|| {
            html.tree
                .root()
                .children()
                .find_map(scraper::ElementRef::wrap)
        });
        let text = match (&*m.name, &args[1..]) {
            ("text", []) => Some(if element.is_some() || found.value().is_document() {
                text_of(root.context("DOM element")?)
            } else {
                found
                    .value()
                    .as_text()
                    .map(|t| t.to_string())
                    .unwrap_or_default()
            }),
            ("ownText", []) => Some(own_text(root.context("DOM element")?)),
            ("wholeText" | "getWholeText", []) => {
                Some(if element.is_some() || found.value().is_document() {
                    whole_text(root.context("DOM element")?)
                } else {
                    found
                        .value()
                        .as_text()
                        .map(|t| t.to_string())
                        .unwrap_or_default()
                })
            }
            ("html", []) => Some(if element.is_some() {
                inner_source(root.context("DOM element")?)
            } else {
                html.html()
            }),
            ("outerHtml", []) => Some(match found.value() {
                scraper::Node::Text(text) if !found.parent().is_some_and(data_holder) => text
                    .replace('&', "&amp;")
                    .replace('<', "&lt;")
                    .replace('>', "&gt;"),
                scraper::Node::Text(text) => text.to_string(),
                scraper::Node::Comment(text) => format!("<!--{}-->", &**text),
                scraper::Node::Element(_) => root.context("DOM element")?.html(),
                _ => html.html(),
            }),
            ("data", []) => Some(
                root.context("DOM element")?
                    .descendants()
                    .filter(|n| n.parent().is_some_and(data_holder))
                    .filter_map(|n| n.value().as_text())
                    .map(|t| &**t)
                    .collect(),
            ),
            ("tagName" | "normalName", []) => {
                Some(element.map_or("#root", |e| e.value().name()).to_owned())
            }
            ("className", []) => Some(
                root.context("DOM element")?
                    .attr("class")
                    .unwrap_or_default()
                    .to_owned(),
            ),
            ("id", []) => Some(
                root.context("DOM element")?
                    .attr("id")
                    .unwrap_or_default()
                    .to_owned(),
            ),
            ("attr", [S(key)]) if !key.starts_with("abs:") => Some(
                root.context("DOM element")?
                    .attr(key)
                    .unwrap_or_default()
                    .to_owned(),
            ),
            _ => None,
        };
        if let Some(text) = text {
            return self.string(text).map(Some);
        }
        let result = match (&*m.name, &args[1..]) {
            ("hasClass", [S(class)]) => N(root
                .context("DOM element")?
                .attr("class")
                .is_some_and(|v| v.split_whitespace().any(|c| c.eq_ignore_ascii_case(class)))
                as i64),
            ("hasAttr", [S(key)]) => N(root.context("DOM element")?.attr(key).is_some() as i64),
            ("hasText", []) => N(!text_of(root.context("DOM element")?).trim().is_empty() as i64),
            ("isBlock", []) => {
                N(BLOCK_TAGS.contains(&root.context("DOM element")?.value().name()) as i64)
            }
            ("documentPosition", []) => N(html
                .tree
                .root()
                .descendants()
                .position(|n| n.id() == node.id)
                .context("detached node")? as i64),
            (
                "parent"
                | "nextSibling"
                | "previousSibling"
                | "nextElementSibling"
                | "previousElementSibling"
                | "ownerDocument",
                [],
            ) => {
                let target = match &*m.name {
                    "parent" => found
                        .parent()
                        .filter(|n| !matches!(n.value(), scraper::Node::Fragment)),
                    "nextSibling" => found.next_sibling(),
                    "previousSibling" => found.prev_sibling(),
                    "nextElementSibling" => found.next_siblings().find(|n| n.value().is_element()),
                    "previousElementSibling" => {
                        found.prev_siblings().find(|n| n.value().is_element())
                    }
                    _ => std::iter::once(found)
                        .chain(found.ancestors())
                        .find(|n| n.value().is_document()),
                }
                .map(|n| n.id());
                drop(html);
                return target
                    .map(|id| self.live_wrap(value, &node, id))
                    .transpose()
                    .map(|v| Some(v.unwrap_or(N(0))));
            }
            ("closest", [S(query)]) => {
                let selector = Selector::parse(query)
                    .map_err(|_| anyhow::anyhow!("invalid ancestor selector"))?;
                let target = std::iter::once(found)
                    .chain(found.ancestors())
                    .filter_map(scraper::ElementRef::wrap)
                    .find(|e| selector.matches(e))
                    .map(|e| e.id());
                drop(html);
                return target
                    .map(|id| self.live_wrap(value, &node, id))
                    .transpose()
                    .map(|v| Some(v.unwrap_or(N(0))));
            }
            ("childNodes" | "children" | "textNodes" | "parents", []) => {
                let mut ids = vec![];
                let iter: Box<dyn Iterator<Item = _>> = if &*m.name == "parents" {
                    Box::new(found.ancestors())
                } else {
                    Box::new(found.children())
                };
                for child in iter {
                    if match &*m.name {
                        "children" | "parents" => child.value().is_element(),
                        "textNodes" => child.value().is_text(),
                        _ => true,
                    } {
                        self.tick(1, "DOM traversal limit")?;
                        ensure!(ids.len() < self.room(4096), "child node limit");
                        ids.push(child.id());
                    }
                }
                drop(html);
                let mut items = vec![];
                for id in ids {
                    items.push(self.live_wrap(value, &node, id)?);
                }
                return self
                    .collection(
                        if matches!(&*m.name, "children" | "parents") {
                            "Lorg/jsoup/select/Elements;"
                        } else {
                            "Ljava/util/ArrayList;"
                        },
                        items,
                    )
                    .map(Some);
            }
            ("not", _) => return Ok(None),
            _ => return Ok(None),
        };
        Ok(Some(result))
    }
}
