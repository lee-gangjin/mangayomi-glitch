use crate::vm::{Vm, V, V::*};
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

pub(crate) type Store = BTreeMap<String, BTreeMap<String, (String, Value)>>;
/// What one source may keep in its preferences. A package that remembers what it has
/// listed keeps a key for each row: measured 2026-12-23, 2.2 KiB for a page of thirty and
/// 47 KiB for a series of a thousand episodes, each key committed on its own.
/// The directory an extension's files are in, whichever name it asks for it by.
pub(crate) const CACHE: &str = "cache";
pub const STORE_LIMIT: usize = 4 << 20;
struct Count(usize);
impl std::io::Write for Count {
    fn write(&mut self, bytes: &[u8]) -> std::io::Result<usize> {
        self.0 += bytes.len();
        Ok(bytes.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}
/// The files a source keeps, by the path its package gave: what each holds and when it was
/// written. They live here and not on a disk, so no path leads outside them.
pub(crate) type Files = BTreeMap<String, (String, i64)>;
/// What those files may hold in all. A package keeps the filters it fetched this way,
/// taken out of one page of its site: the page fetched 2026-12-23 was 150 KiB.
pub const FILES_LIMIT: usize = 1 << 20;
pub(crate) const PREF: &str = "Landroid/content/SharedPreferences;";
pub(crate) const EDIT: &str = "Landroid/content/SharedPreferences$Editor;";

impl Vm<'_> {
    pub(crate) fn write_file(&mut self, path: &str, text: String) -> Result<()> {
        let others = self.files.iter().filter(|(known, _)| *known != path);
        let held: usize = others.map(|(name, file)| name.len() + file.0.len()).sum();
        ensure!(
            held + path.len() + text.len() <= FILES_LIMIT && self.files.len() < 64,
            crate::vm::GuestException::Raised("Ljava/io/IOException;", "No space left on device")
        );
        self.spend(text.len(), "file budget")?;
        let now = self.wall();
        self.files.insert(path.to_owned(), (text, now));
        Ok(())
    }
    pub(crate) fn read_file(&mut self, file: &V) -> Result<V> {
        let path = self.field(file, "path", "file path")?.text()?;
        let text = self.files.get(path).map(|held| held.0.clone());
        let text = text.context(crate::vm::GuestException::Raised(
            "Ljava/io/FileNotFoundException;",
            "No such file or directory",
        ))?;
        self.string(text)
    }
    pub(crate) fn preference_op(
        &mut self,
        class: &str,
        method: &str,
        args: &[V],
    ) -> Result<Option<V>> {
        let (r, params) = args.split_first().context("preferences receiver")?;
        let namespace = self.field(r, "namespace", "preferences name")?.clone();
        let name = namespace.text()?;
        if let (PREF, "getString" | "contains", [key, ..], Some(edit)) = (
            class,
            method,
            params,
            self.cache.get("androidx.preference.edited"),
        ) {
            let fields = &self.get(edit)?.fields;
            if fields.get("setKey") == Some(key) {
                return Ok(Some(if method == "contains" {
                    N(1)
                } else {
                    fields.get("setText").context("edited preference")?.clone()
                }));
            }
        }
        let out = match (class, method, params) {
            (PREF, "getAll", []) => {
                let result = self.alloc("Ljava/util/LinkedHashMap;")?;
                let entries = self.store.get(name).cloned().unwrap_or_default();
                for (key, (op, _)) in entries {
                    let (method, boxed) = match op.as_str() {
                        "putInt" => ("getInt", "Integer"),
                        "putBoolean" => ("getBoolean", "Boolean"),
                        "putFloat" => ("getFloat", "Float"),
                        "putLong" => ("getLong", "Long"),
                        "putString" => ("getString", "String"),
                        "putStringSet" => ("getStringSet", "StringSet"),
                        _ => bail!("invalid preference type"),
                    };
                    let k = S(key.into());
                    let mut v = self
                        .preference_op(PREF, method, &[r.clone(), k.clone(), N(0)])?
                        .context("preference value")?;
                    if let N(n) = v {
                        let object = self.alloc(&format!("Ljava/lang/{};", boxed))?;
                        self.set(&object, "value", N(n))?;
                        v = object;
                    }
                    self.edit(&result)?.items.extend([k, v]);
                }
                result
            }
            (PREF, "edit", []) => self.object(EDIT, "namespace", namespace)?,
            (EDIT, "clear", []) => {
                self.set(r, "clear", N(1))?;
                r.clone()
            }
            (EDIT, "remove", [S(key)])
            | (
                EDIT,
                "putString" | "putInt" | "putLong" | "putFloat" | "putStringSet" | "putBoolean",
                [S(key), _, ..],
            ) => {
                ensure!(
                    key.len() <= 256 && self.get(r)?.items.len() < 3 * self.room(4096),
                    "editor limit"
                );
                let val = params.get(1).cloned().unwrap_or(N(0));
                let op = if val == N(0) && matches!(method, "putString" | "putStringSet") {
                    "remove"
                } else {
                    method
                };
                let val = if op == "putStringSet" {
                    let copy = self.alloc("Ljava/util/Set;")?;
                    self.edit(&copy)?.items = self.copy_items(&val)?;
                    copy
                } else {
                    val
                };
                self.edit(r)?
                    .items
                    .extend([S(key.clone()), S(op.into()), val]);
                r.clone()
            }
            (EDIT, "commit" | "apply", []) => {
                let mut map = self.store.get(name).cloned().unwrap_or_default();
                let editor = self.get(r)?;
                if editor.fields.contains_key("clear") {
                    map.clear()
                }
                let mut budget = STORE_LIMIT;
                for triple in editor.items.as_chunks::<3>().0 {
                    let key = triple[0].text()?;
                    let op = triple[1].text()?;
                    let v = &triple[2];
                    let value = match op {
                        "remove" => {
                            map.remove(key);
                            continue;
                        }
                        "putString" => {
                            budget = budget
                                .checked_sub(v.text()?.len())
                                .context("preference size")?;
                            json!(v.text()?)
                        }
                        "putStringSet" => {
                            let mut values = vec![];
                            for item in &self.get(v)?.items {
                                let text = item.text()?;
                                budget = budget
                                    .checked_sub(text.len() + 1)
                                    .context("preference size")?;
                                ensure!(values.len() < 256, "preference set limit");
                                if !values.contains(&text) {
                                    values.push(text);
                                }
                            }
                            json!(values)
                        }
                        _ => json!(v.num()?),
                    };
                    map.insert(key.to_owned(), (op.to_owned(), value));
                }
                let before = self.store.insert(name.to_owned(), map);
                let mut size = Count(0);
                serde_json::to_writer(&mut size, &self.store)?;
                if size.0 > STORE_LIMIT {
                    // A job may fail alone while its call goes on, so what was kept stays.
                    match before {
                        Some(before) => self.store.insert(name.to_owned(), before),
                        None => self.store.remove(name),
                    };
                    bail!("preference size");
                }
                self.spend(STORE_LIMIT - budget, "preference budget")?;
                self.edit(r)?.items.clear();
                self.edit(r)?.fields.remove("clear");
                N((method == "commit") as i64)
            }
            (PREF, "contains", [S(key)]) => N((self
                .store
                .get(name)
                .is_some_and(|map| map.contains_key(&**key))
                || self.prefs.iter().any(|v| v["key"] == **key))
                as i64),
            (
                PREF,
                "getString" | "getBoolean" | "getInt" | "getLong" | "getFloat" | "getStringSet",
                [S(key), default, ..],
            ) => {
                if self.prefs.iter().any(|v| v["key"] == **key)
                    && matches!(method, "getString" | "getBoolean" | "getStringSet")
                {
                    return Ok(None);
                }
                let Some((op, value)) = self.store.get(name).and_then(|m| m.get(&**key)) else {
                    return Ok(Some(default.clone()));
                };
                ensure!(
                    op.strip_prefix("put") == method.strip_prefix("get"),
                    "preference type mismatch"
                );
                match method {
                    "getString" => {
                        let text = value.as_str().context("string preference")?;
                        self.bytes = self
                            .bytes
                            .checked_sub(text.len())
                            .context("preference budget")?;
                        S(text.into())
                    }
                    "getStringSet" => {
                        let mut values = vec![];
                        for item in value.as_array().context("set preference")? {
                            let text = item.as_str().context("string preference")?;
                            self.bytes = self
                                .bytes
                                .checked_sub(text.len() + 1)
                                .context("preference budget")?;
                            values.push(S(text.into()));
                        }
                        self.collection("Ljava/util/Set;", values)?
                    }
                    _ => N(value.as_i64().context("numeric preference")?),
                }
            }
            _ => bail!("unsupported preferences method {method}"),
        };
        Ok(Some(out))
    }
}
