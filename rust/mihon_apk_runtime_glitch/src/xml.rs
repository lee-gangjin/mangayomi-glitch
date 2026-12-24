use crate::vm::{Vm, V, V::*};
use anyhow::{ensure, Context, Result};
use xml::reader::{ParserConfig, XmlEvent};

impl Vm<'_> {
    // The host already decoded the body; XML keeps namespaced tags, CDATA and non-void <link> that HTML would lose.
    pub(crate) fn xml_document(&mut self, text: &str, base: &V) -> Result<V> {
        ensure!(
            !text.contains("<!DOCTYPE") && !text.contains("<!ENTITY"),
            "XML DTD denied"
        );
        self.spend(text.len(), "XML budget")?;
        let mut config = ParserConfig::new();
        config.max_name_length = 256;
        config.max_attributes = 64;
        config.max_attribute_length = 16384;
        config.max_data_length = 1 << 20;
        config.allow_multiple_root_elements = false;
        config.override_encoding = Some(xml::Encoding::Utf8);
        let doc = self.object("Lorg/jsoup/nodes/Document;", "xml", N(1))?;
        self.set(&doc, "base", base.clone())?;
        let mut stack = vec![(doc.clone(), String::new(), String::new())];
        for event in config.create_reader(text.as_bytes()) {
            self.tick(1, "XML limit")?;
            match event.context("invalid XML")? {
                XmlEvent::StartElement {
                    name, attributes, ..
                } => {
                    ensure!(stack.len() <= 64, "XML depth");
                    let node = self.object("Lorg/jsoup/nodes/Element;", "xml", N(1))?;
                    self.set(&node, "base", base.clone())?;
                    self.set(&node, "tagName", S(name.borrow().to_repr().into()))?;
                    for attr in attributes {
                        self.set(
                            &node,
                            &format!("@{}", attr.name.borrow().to_repr()),
                            S(attr.value.into()),
                        )?;
                    }
                    let parent = &stack.last().context("XML root")?.0;
                    self.edit(parent)?.items.push(node.clone());
                    stack.push((node, String::new(), String::new()));
                }
                XmlEvent::Characters(s) | XmlEvent::CData(s) | XmlEvent::Whitespace(s) => {
                    let (_, all, own) = stack.last_mut().context("XML text")?;
                    all.push_str(&s);
                    own.push_str(&s);
                }
                XmlEvent::EndElement { .. } | XmlEvent::EndDocument => {
                    let (node, all, own) = stack.pop().context("XML end")?;
                    self.spend(all.len() + own.len(), "XML text budget")?;
                    if let Some((_, parent, _)) = stack.last_mut() {
                        parent.push_str(&all);
                    }
                    for (k, s) in [("text", all), ("ownText", own)] {
                        self.set(
                            &node,
                            k,
                            S(s.split_whitespace().collect::<Vec<_>>().join(" ").into()),
                        )?;
                    }
                }
                _ => (),
            }
        }
        ensure!(stack.is_empty(), "incomplete XML");
        Ok(doc)
    }

    pub(crate) fn xml_select(&mut self, doc: &V, query: &str, first: bool) -> Result<V> {
        ensure!(
            !query.is_empty()
                && query.len() <= 256
                && query
                    .chars()
                    .all(|c| c.is_alphanumeric() || "-_|*".contains(c)),
            "unsupported XML selector"
        );
        let name = query.replace('|', ":");
        let result = self.alloc("Lorg/jsoup/select/Elements;")?;
        let mut todo = self.copy_items(doc)?;
        todo.reverse();
        while let Some(node) = todo.pop() {
            self.tick(1, "XML limit")?;
            let tag = self.get(&node)?.fields["tagName"].text()?;
            if name == "*" || tag.eq_ignore_ascii_case(&name) {
                if first {
                    return Ok(node);
                }
                ensure!(
                    self.get(&result)?.items.len() < self.room(4096),
                    "selection limit"
                );
                self.edit(&result)?.items.push(node.clone());
            }
            todo.extend(self.copy_items(&node)?.into_iter().rev());
        }
        Ok(if first { N(0) } else { result })
    }
}
