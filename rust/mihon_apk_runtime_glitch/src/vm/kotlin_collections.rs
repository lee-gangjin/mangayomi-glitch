use super::*;

const EMPTY: GuestException =
    GuestException::Raised("Ljava/util/NoSuchElementException;", "empty collection");

pub(super) const SET_BUILDER: &str = "Lkotlin/collections/builders/SetBuilder;";

/// A playlist joined again with every line rewritten is many times what arrived.
const JOINED: usize = 1 << 20;
impl Vm<'_> {
    pub(super) fn kotlin_collections(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        if let ("Lkotlin/sequences/SequencesKt;", [r @ R(_), ..]) = (class, args) {
            while self.grow(r)? {}
        }
        match (class, &*m.name, args) {
            ("Lkotlin/collections/SetsKt;", "createSetBuilder", [] | [N(0..)]) => {
                return self.alloc(SET_BUILDER);
            }
            ("Lkotlin/collections/SetsKt;", "createSetBuilder", [N(_)]) => {
                bail!(GuestException::Raised(
                    "Ljava/lang/IllegalArgumentException;",
                    "negative capacity"
                ));
            }
            ("Lkotlin/collections/SetsKt;" | SET_BUILDER, "build", [r]) => {
                ensure!(&*self.get(r)?.class == SET_BUILDER, "not a set builder");
                self.check_set_mutable(r)?;
                self.set(r, "built", N(1))?;
                return Ok(r.clone());
            }
            (SET_BUILDER, _, _) => {
                return self.host(&m.under("Ljava/util/Set;"), args, depth);
            }
            ("Lkotlin/collections/SetsKt;", "emptySet", []) => {
                return self.alloc("Ljava/util/Set;")
            }
            (
                "Lkotlin/collections/ArraysKt;" | "Lkotlin/collections/CollectionsKt;",
                "toList" | "toMutableList",
                [r],
            ) => {
                let list = self.alloc("Ljava/util/List;")?;
                self.edit(&list)?.items = self.boxed_items(r)?;
                return Ok(list);
            }
            ("Lkotlin/collections/CollectionsKt;", "shuffled", [r]) => {
                let mut items = self.copy_items(r)?;
                for i in (1..items.len()).rev() {
                    let n = getrandom::u32().map_err(|_| anyhow::anyhow!("random unavailable"))?;
                    items.swap(i, n as usize % (i + 1));
                }
                return self.collection("Ljava/util/List;", items);
            }
            ("Lkotlin/collections/CollectionsKt;", "getLastIndex", [r]) => {
                return Ok(N(self.get(r)?.items.len() as i64 - 1))
            }
            ("Lkotlin/collections/CollectionsKt;", op @ ("removeAll" | "retainAll"), [r, pred]) => {
                if self.dex.derives(&self.get(r)?.class, "Ljava/util/Set;")
                    && self
                        .dex
                        .derives(&self.get(pred)?.class, "Ljava/util/Collection;")
                {
                    return self.collections(&m.under("Ljava/util/Set;"), args, depth);
                }
                self.check_set_mutable(r)?;
                let items = self.copy_items(r)?;
                let n = items.len();
                let mut keep = vec![];
                for v in items {
                    let (unit, cb) = self.method(pred, "invoke", "missing predicate")?;
                    let matched = self.execute(unit, cb, &[pred.clone(), v.clone()], depth + 1)?;
                    let flag = self.field(&matched, "value", "predicate boolean")?.num()?;
                    if (flag != 0) == (op == "retainAll") {
                        keep.push(v);
                    }
                }
                let changed = keep.len() != n;
                self.edit(r)?.items = keep;
                return Ok(N(changed as i64));
            }
            ("Lkotlin/collections/SetsKt;", "setOf", [array]) => {
                let out = self.alloc("Ljava/util/Set;")?;
                for v in if matches!(array, R(_)) && self.get(array)?.class.starts_with('[') {
                    self.copy_items(array)?
                } else {
                    vec![array.clone()]
                } {
                    self.add_set(&out, &v)?;
                }
                return Ok(out);
            }
            ("Lkotlin/collections/CollectionsKt;", "createListBuilder", [] | [N(0..)]) => {
                return self.alloc("Ljava/util/ArrayList;")
            }
            ("Lkotlin/collections/CollectionsKt;", "build", [r]) => return Ok(r.clone()),
            (
                "Lkotlin/collections/ArraysKt;"
                | "Lkotlin/collections/CollectionsKt;"
                | "Lkotlin/collections/SetsKt;"
                | "Lkotlin/sequences/SequencesKt;",
                "toSet" | "mutableSetOf" | "hashSetOf" | "linkedSetOf",
                [r],
            ) => {
                let set = self.alloc("Ljava/util/LinkedHashSet;")?;
                for v in self.copy_items(r)? {
                    self.add_set(&set, &v)?;
                }
                return Ok(set);
            }
            (
                "Lkotlin/collections/ArraysKt;" | "Lkotlin/collections/CollectionsKt;",
                "zip",
                [a, b],
            ) => {
                let list = self.alloc("Ljava/util/List;")?;
                for (x, y) in self.copy_items(a)?.into_iter().zip(self.copy_items(b)?) {
                    let pair = self.pair(x, y)?;
                    self.edit(&list)?.items.push(pair);
                }
                return Ok(list);
            }
            ("Lkotlin/collections/CollectionsKt;", "zipWithNext", [r]) => {
                let items = self.copy_items(r)?;
                let list = self.alloc("Ljava/util/List;")?;
                for step in items.windows(2) {
                    let pair = self.pair(step[0].clone(), step[1].clone())?;
                    self.edit(&list)?.items.push(pair);
                }
                return Ok(list);
            }
            ("Lkotlin/collections/CollectionsKt;", "toByteArray" | "toIntArray", [r]) => {
                let mut items = self.copy_items(r)?;
                for item in &mut items {
                    if matches!(item, R(_)) {
                        *item = self.field(item, "value", "unbox").cloned()?;
                    }
                }
                let out = self.alloc(if &*m.name == "toByteArray" {
                    "[B"
                } else {
                    "[I"
                })?;
                self.edit(&out)?.items = items;
                return Ok(out);
            }
            ("Lkotlin/collections/CollectionsKt;", "collectionSizeOrDefault", [r, _]) => {
                return Ok(N(self.get(r)?.items.len() as i64))
            }
            (
                "Lkotlin/collections/CollectionsKt;"
                | "Lkotlin/collections/ArraysKt;"
                | "Lkotlin/sequences/SequencesKt;",
                operation @ ("joinToString$default" | "joinTo$default"),
                [r, params @ ..],
            ) => {
                let (buffer, params) = if operation == "joinTo$default" {
                    let (buf, remaining) = params.split_first().context("missing append target")?;
                    ensure!(
                        &*self.get(buf)?.class == "Ljava/lang/StringBuilder;",
                        "invalid append target"
                    );
                    (Some(buf), remaining)
                } else {
                    (None, params)
                };
                let [sep, prefix, postfix, N(limit), truncated, transform, N(mask), _] = params
                else {
                    bail!("invalid join")
                };
                let mask = if buffer.is_some() { mask >> 1 } else { *mask };
                let text = |arg: &V, flag: i64, fallback: &str| -> Result<String> {
                    Ok(if mask & flag != 0 {
                        fallback
                    } else {
                        arg.text()?
                    }
                    .to_owned())
                };
                let sep = text(sep, 1, ", ")?;
                let mut out = text(prefix, 2, "")?;
                let postfix = text(postfix, 4, "")?;
                let truncated = text(truncated, 16, "...")?;
                let limit = if mask & 8 != 0 { -1 } else { *limit };
                ensure!(
                    out.len() + postfix.len() + sep.len() + truncated.len() <= 16384,
                    "join limit"
                );
                let items = self.copy_items(r)?;
                let class = &self.get(r)?.class;
                let (bytes, primitive) = (&**class == "[B", class.len() == 2);
                let block = if mask & 32 != 0 || *transform == N(0) {
                    None
                } else {
                    Some(self.method(transform, "invoke", "missing transform")?)
                };
                for (i, item) in items.iter().enumerate() {
                    if i > 0 {
                        out.push_str(&sep)
                    }
                    if limit >= 0 && i as i64 >= limit {
                        out.push_str(&truncated);
                        break;
                    }
                    let transformed;
                    if let Some((unit, method)) = block {
                        let item = if bytes {
                            self.object("Ljava/lang/Byte;", "value", item.clone())?
                        } else {
                            item.clone()
                        };
                        transformed =
                            self.execute(unit, method, &[transform.clone(), item], depth + 1)?;
                        out.push_str(&self.text_of(&transformed, depth)?);
                    } else {
                        out.push_str(&match item {
                            N(n) if primitive => n.to_string(),
                            _ => self.text_of(item, depth)?,
                        });
                    }
                    ensure!(out.len() <= JOINED, "text limit")
                }
                out.push_str(&postfix);
                ensure!(out.len() <= JOINED, "join limit");
                self.spend(out.len(), "text limit")?;
                if let Some(target) = buffer {
                    let buf = &mut self.edit(target)?.buffer;
                    ensure!(buf.len() + out.len() <= JOINED, "string limit");
                    buf.push_str(&out);
                    return Ok(target.clone());
                }
                return Ok(S(out.into()));
            }
            (
                "Lkotlin/collections/CollectionsKt;",
                "emptyList" | "mutableListOf" | "arrayListOf",
                [],
            ) => return self.alloc("Ljava/util/List;"),
            ("Lkotlin/collections/ArraysKt;", "plus", [left, right]) => {
                let t = self.get(left)?.class.clone();
                ensure!(t.starts_with('['), "array operands");
                let mut values = self.copy_items(left)?;
                if self.collection_operand(right) {
                    values.extend(self.copy_items(right)?);
                } else {
                    values.push(right.clone())
                }
                ensure!(values.len() <= self.room(4096), "array length");
                let out = self.alloc(&t)?;
                self.edit(&out)?.items = values;
                return Ok(out);
            }
            (
                "Lkotlin/collections/CollectionsKt;" | "Lkotlin/collections/ArraysKt;",
                "getOrNull",
                [r, N(i)],
            ) => {
                let item = self.get(r)?.items.get(*i as usize).cloned();
                return self.nullable_item(r, item);
            }
            (
                "Lkotlin/collections/CollectionsKt;" | "Lkotlin/collections/ArraysKt;",
                "last",
                [r],
            ) => return self.get(r)?.items.last().cloned().context(EMPTY),
            ("Lkotlin/collections/ArraysKt;", "sortedArray", [r]) => {
                let mut items = self.copy_items(r)?;
                ensure!(
                    items.iter().all(|item| matches!(item, S(_))),
                    "unsupported sort type"
                );
                items.sort_by(|a, b| {
                    a.text()
                        .unwrap()
                        .encode_utf16()
                        .cmp(b.text().unwrap().encode_utf16())
                });
                let array = self.alloc(&self.get(r)?.class.clone())?;
                self.edit(&array)?.items = items;
                return Ok(array);
            }
            ("Lkotlin/collections/CollectionsKt;", "elementAt", [list, N(i)]) => {
                return self
                    .get(list)?
                    .items
                    .get(*i as usize)
                    .cloned()
                    .context("element index")
            }
            (
                "Lkotlin/collections/CollectionsKt;"
                | "Lkotlin/collections/ArraysKt;"
                | "Lkotlin/sequences/SequencesKt;",
                "filterNotNull",
                [list],
            ) => {
                let mut items = self.copy_items(list)?;
                items.retain(|item| *item != N(0));
                return self.collection("Ljava/util/ArrayList;", items);
            }
            ("Lkotlin/collections/CollectionsKt;", "sumOfInt", [list]) => {
                let mut sum = 0i32;
                for v in &self.get(list)?.items {
                    sum =
                        sum.wrapping_add(self.field(v, "value", "expected integer")?.num()? as i32);
                }
                return Ok(N(sum as i64));
            }
            ("Lkotlin/collections/CollectionsKt;", "any", [r]) => {
                return Ok(N(!self.get(r)?.items.is_empty() as i64))
            }
            ("Lkotlin/collections/CollectionsKt;", "intersect", [r, other]) => {
                let result = self.alloc("Ljava/util/LinkedHashSet;")?;
                for item in self.copy_items(r)? {
                    self.tick(1 + self.get(other)?.items.len() / 32, "set budget")?;
                    if self
                        .place_of(self.get(other)?.items.iter(), &item)
                        .is_some()
                    {
                        self.add_set(&result, &item)?;
                    }
                }
                return Ok(result);
            }
            (
                "Lkotlin/collections/SetsKt;" | "Lkotlin/collections/CollectionsKt;",
                "minus",
                [r, other],
            ) => {
                let result = self.alloc(if class == "Lkotlin/collections/SetsKt;" {
                    "Ljava/util/LinkedHashSet;"
                } else {
                    "Ljava/util/List;"
                })?;
                let mut items = self.copy_items(r)?;
                if self.collection_operand(other) {
                    let set = self.copy_items(other)?;
                    self.tick(items.len() * set.len(), "set budget")?;
                    items.retain(|x| self.place_of(set.iter(), x).is_none());
                } else {
                    items.retain(|x| self.place_of([x].into_iter(), other).is_none());
                }
                self.edit(&result)?.items = items;
                return Ok(result);
            }
            ("Lkotlin/collections/SetsKt;", "plus", [r, next]) => {
                let result = self.alloc("Ljava/util/LinkedHashSet;")?;
                self.edit(&result)?.items = self.copy_items(r)?;
                if self.collection_operand(next) {
                    for x in self.copy_items(next)? {
                        self.add_set(&result, &x)?;
                    }
                } else {
                    self.add_set(&result, next)?;
                }
                return Ok(result);
            }
            ("Lkotlin/collections/ArraysKt;", "asList", [array]) => {
                let list = self.alloc("Ljava/util/List;")?;
                self.edit(&list)?.items = self.copy_items(array)?;
                return Ok(list);
            }
            ("Lkotlin/collections/GroupingKt;", "eachCount", [group]) => {
                let class = self.get(group)?.class.clone();
                let (unit, method) = self
                    .dex
                    .find(&class, "sourceIterator")?
                    .context("missing sourceIterator")?;
                let it = self.execute(unit, method, std::slice::from_ref(group), depth + 1)?;
                let (unit, method) = self.dex.find(&class, "keyOf")?.context("missing keyOf")?;
                let source = self.field(&it, "source", "grouping iterator").cloned()?;
                let items = self.copy_items(&source)?;
                ensure!(items.len() <= self.room(4096), "grouping limit");
                let map = self.alloc("Ljava/util/LinkedHashMap;")?;
                for item in items {
                    self.tick(1, "grouping budget")?;
                    let key = self.execute(unit, method, &[group.clone(), item], depth + 1)?;
                    if let Some(at) = self.slot(&map, &key)? {
                        let count = self.get(&map)?.items[at].clone();
                        let n = self.get(&count)?.fields["value"].num()?;
                        self.set(&count, "value", N(n + 1))?;
                    } else {
                        let count = self.object("Ljava/lang/Integer;", "value", N(1))?;
                        self.edit(&map)?.items.extend([key, count]);
                    }
                }
                return Ok(map);
            }
            ("Lkotlin/collections/CollectionsKt;", "sorted" | "sortedDescending", [r]) => {
                let descending = &*m.name == "sortedDescending";
                let mut items = self.copy_items(r)?;
                let list = self.alloc("Ljava/util/List;")?;
                if items.iter().all(|v| matches!(v, S(_))) {
                    items.sort_by(|a, b| {
                        let order = a
                            .text()
                            .unwrap()
                            .encode_utf16()
                            .cmp(b.text().unwrap().encode_utf16());
                        if descending {
                            order.reverse()
                        } else {
                            order
                        }
                    })
                } else {
                    let mut keyed = items
                        .into_iter()
                        .map(|v| {
                            let n = self.field(&v, "value", "non-numeric sort")?.num()?;
                            Ok((n, v))
                        })
                        .collect::<Result<Vec<_>>>()?;
                    if descending {
                        keyed.sort_by_key(|(k, _)| std::cmp::Reverse(*k))
                    } else {
                        keyed.sort_by_key(|(k, _)| *k)
                    };
                    items = keyed.into_iter().map(|(_, v)| v).collect();
                }
                self.edit(&list)?.items = items;
                return Ok(list);
            }
            ("Lkotlin/collections/CollectionsKt;", "chunked", [list, N(width)]) => {
                ensure!(*width > 0, "invalid chunk size");
                let out = self.alloc("Ljava/util/ArrayList;")?;
                for chunk in self.copy_items(list)?.chunks(*width as usize) {
                    let sub = self.collection("Ljava/util/ArrayList;", chunk.to_vec())?;
                    self.edit(&out)?.items.push(sub);
                }
                return Ok(out);
            }
            ("Lkotlin/collections/CollectionsKt;", "flatten", [r]) => {
                let list = self.alloc("Ljava/util/ArrayList;")?;
                for item in self.copy_items(r)? {
                    let items = self.copy_items(&item)?;
                    ensure!(
                        self.get(&list)?.items.len() + items.len() <= self.room(4096),
                        "list size"
                    );
                    self.edit(&list)?.items.extend(items);
                }
                return Ok(list);
            }
            (
                "Lkotlin/collections/CollectionsKt;"
                | "Lkotlin/collections/ArraysKt;"
                | "Lkotlin/sequences/SequencesKt;",
                "drop" | "take",
                [r, N(n)],
            ) => {
                let offset = usize::try_from(*n)?;
                let list = self.alloc("Ljava/util/List;")?;
                let mut items = self.boxed_items(r)?;
                if &*m.name == "take" {
                    items.truncate(offset)
                } else {
                    items.drain(..offset.min(items.len()));
                }
                self.edit(&list)?.items = items;
                return Ok(list);
            }
            (
                "Lkotlin/collections/CollectionsKt;" | "Lkotlin/collections/ArraysKt;",
                "takeLast",
                [r, N(n)],
            ) => {
                let mut items = self.boxed_items(r)?;
                items.drain(..items.len().saturating_sub(usize::try_from(*n)?));
                return self.collection("Ljava/util/List;", items);
            }
            ("Lkotlin/sequences/SequencesKt;", "emptySequence", []) => {
                return self.alloc("Lkotlin/sequences/Sequence;")
            }
            ("Lkotlin/sequences/SequencesKt;", "lastOrNull", [r]) => {
                return Ok(self.get(r)?.items.last().cloned().unwrap_or(N(0)))
            }
            ("Lkotlin/collections/CollectionsKt;", "listOfNotNull", [r]) => {
                let list = self.alloc("Ljava/util/List;")?;
                if matches!(r, R(_)) && self.get(r)?.class.starts_with('[') {
                    self.edit(&list)?.items = self
                        .get(r)?
                        .items
                        .iter()
                        .filter(|v| **v != N(0))
                        .cloned()
                        .collect();
                } else if r != &N(0) {
                    self.edit(&list)?.items.push(r.clone());
                }
                return Ok(list);
            }
            (
                "Lkotlin/collections/CollectionsKt;" | "Lkotlin/collections/ArraysKt;",
                "singleOrNull",
                [r],
            ) => {
                let item = match self.get(r)?.items.as_slice() {
                    [only] => Some(only.clone()),
                    _ => None,
                };
                return self.nullable_item(r, item);
            }
            (
                "Lkotlin/collections/ArraysKt;" | "Lkotlin/collections/CollectionsKt;",
                "asSequence",
                [r],
            ) => {
                let items = self.drain(r, depth)?;
                return self.collection("Lkotlin/sequences/Sequence;", items);
            }
            ("Lkotlin/collections/ArraysKt;", "reversed", [r]) => {
                let mut items = self.copy_items(r)?;
                items.reverse();
                if &*self.get(r)?.class == "[C" {
                    for item in &mut items {
                        *item = self.object("Ljava/lang/Character;", "value", item.clone())?;
                    }
                }
                return self.collection("Ljava/util/ArrayList;", items);
            }
            (
                "Lkotlin/collections/CollectionsKt;" | "Lkotlin/collections/ArraysKt;",
                "lastOrNull",
                [r],
            ) => {
                let item = self.get(r)?.items.last().cloned();
                return self.nullable_item(r, item);
            }
            (
                "Lkotlin/collections/CollectionsKt;"
                | "Lkotlin/collections/ArraysKt;"
                | "Lkotlin/sequences/SequencesKt;",
                "firstOrNull",
                [r],
            ) => {
                let item = self.get(r)?.items.first().cloned();
                return self.nullable_item(r, item);
            }
            ("Lkotlin/sequences/SequencesKt;", "toList", [r]) => {
                let items = self.copy_items(r)?;
                return self.collection("Ljava/util/ArrayList;", items);
            }
            ("Lkotlin/sequences/SequencesKt;", "generateSequence", [seed @ .., next]) => {
                let first = seed.iter().filter(|seed| **seed != N(0)).cloned().collect();
                let made = self.collection("Lkotlin/sequences/Sequence;", first)?;
                if seed.is_empty() || !self.get(&made)?.items.is_empty() {
                    self.set(&made, "next", next.clone())?;
                    self.set(&made, "seeded", N(!seed.is_empty() as i64))?;
                }
                return Ok(made);
            }
            ("Lkotlin/sequences/SequencesKt;", "sequenceOf", [r]) => {
                let several = self.get(r).is_ok_and(|o| o.class.starts_with('['));
                let items = if several {
                    self.copy_items(r)?
                } else {
                    vec![r.clone()]
                };
                return self.collection("Lkotlin/sequences/Sequence;", items);
            }
            ("Lkotlin/sequences/SequencesKt;", "map", [r, block]) => {
                let (unit, method) = self.method(block, "invoke", "missing transform")?;
                let out = self.alloc("Lkotlin/sequences/Sequence;")?;
                for value in self.copy_items(r)? {
                    let item = self.execute(unit, method, &[block.clone(), value], depth + 1)?;
                    self.edit(&out)?.items.push(item);
                }
                return Ok(out);
            }
            ("Lkotlin/sequences/SequencesKt;", "filter" | "filterNot", [r, block]) => {
                let (unit, method) = self.method(block, "invoke", "missing predicate")?;
                let keep = &*m.name == "filter";
                let out = self.alloc("Lkotlin/sequences/Sequence;")?;
                for value in self.copy_items(r)? {
                    let verdict =
                        self.execute(unit, method, &[block.clone(), value.clone()], depth + 1)?;
                    let fields = &self.get(&verdict)?.fields;
                    let yes = fields
                        .get("value")
                        .cloned()
                        .unwrap_or(N((fields.get("name") == Some(&S("TRUE".into()))) as i64))
                        .num()?
                        != 0;
                    if yes == keep {
                        self.edit(&out)?.items.push(value);
                    }
                }
                return Ok(out);
            }
            (
                "Lkotlin/collections/CollectionsKt;" | "Lkotlin/sequences/SequencesKt;",
                "distinct",
                [r],
            ) => {
                let list = self.alloc("Ljava/util/List;")?;
                for v in self.copy_items(r)? {
                    if self.place_of(self.get(&list)?.items.iter(), &v).is_none() {
                        self.edit(&list)?.items.push(v)
                    }
                }
                return Ok(list);
            }

            (
                "Lkotlin/collections/CollectionsKt;" | "Lkotlin/sequences/SequencesKt;",
                "sortedWith",
                [r, comparator],
            ) => {
                // A comparator the platform supplies has no code in the package.
                let guest = self.dex.find(&self.get(comparator)?.class, "compare")?;
                let mut items = self.copy_items(r)?;
                ensure!(items.len() <= self.room(4096), "sort limit");
                items = match guest {
                    Some((unit, method)) => {
                        self.sort_guest(unit, method, comparator, &items, depth)?
                    }
                    None => sorted(&items, |a, b| {
                        Ok(self.host_compare(comparator, a, b)?.cmp(&0))
                    })?,
                };
                return self.collection("Ljava/util/List;", items);
            }
            (
                "Lkotlin/collections/CollectionsKt;"
                | "Lkotlin/collections/ArraysKt;"
                | "Lkotlin/sequences/SequencesKt;",
                "first",
                [r],
            ) => return self.get(r)?.items.first().cloned().context(EMPTY),
            (
                "Lkotlin/collections/CollectionsKt;" | "Lkotlin/collections/ArraysKt;",
                "single",
                [r],
            ) => {
                let [only] = self.get(r)?.items.as_slice() else {
                    bail!(EMPTY);
                };
                return Ok(only.clone());
            }
            ("Lkotlin/collections/CollectionsKt;", "withIndex", [r]) => {
                let mut items = vec![];
                for (i, value) in self.drain(r, depth)?.into_iter().enumerate() {
                    let item =
                        self.object("Lkotlin/collections/IndexedValue;", "index", N(i as i64))?;
                    self.set(&item, "value", value)?;
                    items.push(item);
                }
                return self.collection("Ljava/util/List;", items);
            }
            ("Lkotlin/collections/IndexedValue;", "getIndex" | "component1", [r]) => {
                return self.field(r, "index", "indexed value").cloned()
            }
            ("Lkotlin/collections/IndexedValue;", "getValue" | "component2", [r]) => {
                return self.field(r, "value", "indexed value").cloned()
            }
            ("Lkotlin/collections/CollectionsKt;", "averageOfInt" | "averageOfLong", [r]) => {
                let items = &self.get(r)?.items;
                let mut sum = 0.0;
                for v in items {
                    sum += self.field(v, "value", "expected integer")?.num()? as f64;
                }
                return Ok(N((sum / items.len() as f64).to_bits() as i64));
            }
            (
                "Lkotlin/collections/ArraysKt;",
                "copyInto" | "copyInto$default",
                [from, to, N(at), N(start), N(end), rest @ ..],
            ) => {
                let mask = rest.first().map_or(Ok(0), V::num)?;
                let source = &self.get(from)?.items;
                let at = if mask & 2 != 0 {
                    0
                } else {
                    usize::try_from(*at)?
                };
                let start = if mask & 4 != 0 {
                    0
                } else {
                    usize::try_from(*start)?
                };
                let end = if mask & 8 != 0 {
                    source.len()
                } else {
                    usize::try_from(*end)?
                };
                let part = source.get(start..end).context("array range")?.to_vec();
                let target = &mut self.edit(to)?.items;
                target
                    .get_mut(at..at + part.len())
                    .context("array range")?
                    .clone_from_slice(&part);
                return Ok(to.clone());
            }
            ("Lkotlin/collections/ArraysKt;", "copyOfRange", [r, N(from), N(to)]) => {
                let array = self.get(r)?;
                let class = array.class.clone();
                let range = usize::try_from(*from)?..usize::try_from(*to)?;
                let items = array.items.get(range).context("array range")?.to_vec();
                self.spend(std::mem::size_of_val(&items[..]), "array budget")?;
                return self.collection(&class, items);
            }
            ("Lkotlin/collections/CollectionsKt;", "getIndices", [list]) => {
                let range = self.alloc("Lkotlin/ranges/IntRange;")?;
                for i in 0..self.get(list)?.items.len() {
                    let boxed = self.object("Ljava/lang/Integer;", "value", N(i as i64))?;
                    self.edit(&range)?.items.push(boxed);
                }
                return Ok(range);
            }
            ("Lkotlin/collections/CollectionsKt;", "plus", [a, b]) => {
                let mut values = vec![];
                for iterable in [a, b] {
                    if self
                        .get(iterable)
                        .is_ok_and(|o| &*o.class == "Lkotlin/ranges/CharRange;")
                    {
                        for ch in self.copy_items(iterable)? {
                            let boxed = self.object("Ljava/lang/Character;", "value", ch)?;
                            values.push(boxed);
                        }
                    } else if iterable == a
                        || self.collection_operand(b)
                        || self.get(b).is_ok_and(|o| {
                            o.class.ends_with("Range;")
                                || self.dex.derives(&o.class, "Ljava/lang/Iterable;")
                        })
                    {
                        values.extend(self.drain(iterable, depth)?);
                    } else {
                        values.push(b.clone());
                    }
                }
                ensure!(values.len() <= self.room(4096), "list size");
                return self.collection("Ljava/util/ArrayList;", values);
            }
            (
                "Lkotlin/collections/CollectionsKt;",
                "listOf" | "mutableListOf" | "arrayListOf",
                [v],
            ) => {
                let items = if let R(_) = v {
                    let obj = self.get(v)?;
                    if obj.class.starts_with('[') {
                        obj.items.clone()
                    } else {
                        vec![v.clone()]
                    }
                } else {
                    vec![v.clone()]
                };
                return self.collection("Ljava/util/List;", items);
            }
            (
                "Lkotlin/sequences/SequencesKt;",
                "mapNotNull" | "flatMap" | "flatMapIterable",
                [r, block],
            ) => {
                let (unit, method) = self.method(block, "invoke", "missing transform")?;
                let out = self.alloc("Lkotlin/sequences/Sequence;")?;
                for value in self.copy_items(r)? {
                    let item = self.execute(unit, method, &[block.clone(), value], depth + 1)?;
                    if m.name.starts_with("flatMap") {
                        let items = self.copy_items(&item)?;
                        ensure!(
                            self.get(&out)?.items.len() + items.len() <= self.room(4096),
                            "list size"
                        );
                        self.edit(&out)?.items.extend(items);
                    } else if item != N(0) {
                        self.edit(&out)?.items.push(item);
                    }
                }
                return Ok(out);
            }
            ("Lkotlin/collections/CollectionsKt;", "sort", [r]) => {
                let mut items = self.copy_items(r)?;
                self.sort_values(&mut items, |v| v)?;
                self.edit(r)?.items = items;
            }
            (
                "Lkotlin/collections/CollectionsKt;",
                name @ ("maxOrNull" | "minOrNull" | "maxOrThrow" | "minOrThrow" | "maxWithOrNull"
                | "minWithOrNull" | "maxWithOrThrow" | "minWithOrThrow"),
                [r, by @ ..],
            ) => {
                let mut best = None;
                for item in self.copy_items(r)? {
                    let order = match (&best, by) {
                        (None, _) => 0,
                        (Some(old), [by]) => self.compare_by(by, &item, old, depth)?,
                        (Some(old), _) => self.compare_values(&item, old)?,
                    };
                    let order = if name.starts_with("max") {
                        order
                    } else {
                        -order
                    };
                    if best.is_none() || order > 0 {
                        best = Some(item);
                    }
                }
                return match best {
                    None if name.ends_with("OrThrow") => bail!(EMPTY),
                    best => Ok(best.unwrap_or(N(0))),
                };
            }
            ("Lkotlin/collections/CollectionsKt;", "sortWith", [r, _]) => {
                let sorted =
                    self.kotlin_collections(&Member::host(class, "sortedWith"), args, depth)?;
                self.edit(r)?.items = self.copy_items(&sorted)?;
            }
            ("Lkotlin/collections/ArraysKt;", "contains", [array, v]) => {
                return Ok(N(
                    self.place_of(self.get(array)?.items.iter(), v).is_some() as i64
                ))
            }
            (
                "Lkotlin/sequences/SequencesKt;" | "Lkotlin/collections/CollectionsKt;",
                "distinctBy",
                [r, block],
            ) => {
                let (unit, method) = self.method(block, "invoke", "missing selector")?;
                let out = self.alloc("Ljava/util/List;")?;
                let mut seen = vec![];
                for value in self.copy_items(r)? {
                    let key =
                        self.execute(unit, method, &[block.clone(), value.clone()], depth + 1)?;
                    if self.place_of(seen.iter(), &key).is_none() {
                        seen.push(key);
                        self.edit(&out)?.items.push(value);
                    }
                }
                return Ok(out);
            }
            (
                "Lkotlin/collections/CollectionsKt;" | "Lkotlin/collections/ArraysKt;",
                "dropLast",
                [r, N(n)],
            ) => {
                let mut items = self.boxed_items(r)?;
                items.truncate(items.len().saturating_sub(usize::try_from(*n)?));
                return self.collection("Ljava/util/List;", items);
            }
            _ => return self.collections(m, args, depth),
        }
        Ok(N(0))
    }

    /// The items of a collection as a list holds them: a primitive array's numbers become their boxes.
    fn boxed_items(&mut self, r: &V) -> Result<Vec<V>> {
        let Some(class) = box_of(&self.get(r)?.class) else {
            return self.copy_items(r);
        };
        let items = self.copy_items(r)?;
        let boxes = items.into_iter().map(|v| self.object(class, "value", v));
        boxes.collect()
    }

    /// One item of a collection where it may be missing: null, and a primitive array's number in its box.
    fn nullable_item(&mut self, r: &V, item: Option<V>) -> Result<V> {
        match (item, box_of(&self.get(r)?.class)) {
            (None, _) => Ok(N(0)),
            (Some(item), None) => Ok(item),
            (Some(item), Some(class)) => self.object(class, "value", item),
        }
    }

    /// Asks a generated sequence for one more item; every other collection is whole.
    pub(super) fn grow(&mut self, sequence: &V) -> Result<bool> {
        let made = self.get(sequence)?;
        let Some(next) = made.fields.get("next").cloned() else {
            return Ok(false);
        };
        if &*made.class != "Lkotlin/sequences/Sequence;" {
            return Ok(false);
        }
        let last = made.items.last().cloned();
        let last = last.filter(|_| made.fields.get("seeded") == Some(&N(1)));
        ensure!(made.items.len() < self.room(4096), "sequence limit");
        let item = self.call(&next, "invoke", last.as_slice())?;
        let made = self.edit(sequence)?;
        if item == N(0) {
            made.fields.remove("next");
            return Ok(false);
        }
        made.items.push(item);
        Ok(true)
    }

    pub(super) fn compare_by(&mut self, comparator: &V, a: &V, b: &V, depth: usize) -> Result<i64> {
        match self.dex.find(&self.get(comparator)?.class, "compare")? {
            Some((unit, method)) => {
                let args = [comparator.clone(), a.clone(), b.clone()];
                self.execute(unit, method, &args, depth + 1)?.num()
            }
            None => self.host_compare(comparator, a, b),
        }
    }
}

fn box_of(array: &str) -> Option<&'static str> {
    Some(match array {
        "[B" => "Ljava/lang/Byte;",
        "[S" => "Ljava/lang/Short;",
        "[I" => "Ljava/lang/Integer;",
        "[J" => "Ljava/lang/Long;",
        "[C" => "Ljava/lang/Character;",
        _ => return None,
    })
}
