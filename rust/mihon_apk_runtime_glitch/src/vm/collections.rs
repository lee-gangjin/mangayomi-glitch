use super::*;

impl Vm<'_> {
    /// A loop the compiler unrolled reads the ends of a range even when nothing is in it.
    fn empty_range(&mut self, range: &V, from: i64, to: i64, empty: bool) -> Result<()> {
        if empty {
            self.set(range, "from", N(from))?;
            self.set(range, "to", N(to))?;
        }
        Ok(())
    }
    pub(super) fn collections(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        if let [set, rest @ ..] = args {
            if matches!(
                class,
                "Ljava/util/Set;"
                    | "Ljava/util/HashSet;"
                    | "Ljava/util/LinkedHashSet;"
                    | "Ljava/util/concurrent/ConcurrentHashMap$KeySetView;"
            ) || matches!(
                class,
                "Ljava/util/Collection;" | "Lkotlin/collections/CollectionsKt;"
            ) && self.dex.derives(&self.get(set)?.class, "Ljava/util/Set;")
            {
                if matches!(
                    &*m.name,
                    "addAll" | "remove" | "removeAll" | "retainAll" | "clear"
                ) {
                    self.check_set_mutable(set)?;
                }
                match (&*m.name, rest) {
                    ("<init>", []) => return Ok(N(0)),
                    ("<init>", [N(n)]) if *n >= 0 => return Ok(N(0)),
                    ("<init>", [N(_)]) => bail!(GuestException::Raised(
                        "Ljava/lang/IllegalArgumentException;",
                        "negative capacity"
                    )),
                    ("<init>", [N(n), N(f)]) if *n >= 0 && f32::from_bits(*f as u32) > 0.0 => {
                        return Ok(N(0))
                    }
                    ("<init>" | "addAll", [other @ R(_)]) => {
                        let mut changed = false;
                        for item in self.copy_items(other)? {
                            changed |= self.add_set(set, &item)?;
                        }
                        return Ok(N(changed as i64));
                    }
                    ("add", [v]) => return Ok(N(self.add_set(set, v)? as i64)),
                    ("contains", [v]) => {
                        return Ok(N(
                            self.place_of(self.get(set)?.items.iter(), v).is_some() as i64
                        ))
                    }
                    ("remove", [v]) => {
                        let found = self.place_of(self.get(set)?.items.iter(), v);
                        if let Some(i) = found {
                            self.edit(set)?.items.remove(i);
                        }
                        return Ok(N(found.is_some() as i64));
                    }
                    (op @ ("removeAll" | "retainAll"), [other]) => {
                        let values = self.copy_items(other)?;
                        let mut items = self.copy_items(set)?;
                        self.tick(items.len() * values.len(), "set budget")?;
                        let before = items.len();
                        items.retain(|v| {
                            self.place_of(values.iter(), v).is_some() == (op == "retainAll")
                        });
                        self.edit(set)?.items = items;
                        return Ok(N((self.get(set)?.items.len() != before) as i64));
                    }
                    ("size" | "getSize", []) => return Ok(N(self.get(set)?.items.len() as i64)),
                    ("isEmpty", []) => return Ok(N(self.get(set)?.items.is_empty() as i64)),
                    ("clear", []) => {
                        self.edit(set)?.items.clear();
                        return Ok(N(0));
                    }
                    _ => {}
                }
            }
        }
        match (class, &*m.name, args) {
            ("Ljava/util/Iterator;", "remove", [r]) => {
                let source = self.field(r, "source", "bad iterator")?.clone();
                self.check_set_mutable(&source)?;
                return self.common(m, args, depth);
            }
            ("Ljava/util/List;" | "Ljava/util/Collection;", "stream" | "parallelStream", [r]) => {
                let items = self.copy_items(r)?;
                return self.collection("Ljava/util/stream/Stream;", items);
            }
            ("Ljava/util/stream/Stream;", "map", [r, f]) => {
                let (unit, apply) = self.method(f, "apply", "missing stream function")?;
                let mut out = vec![];
                for v in self.copy_items(r)? {
                    out.push(self.execute(unit, apply, &[f.clone(), v], depth + 1)?);
                }
                return self.collection("Ljava/util/stream/Stream;", out);
            }
            ("Ljava/util/stream/Collectors;", "toList", []) => {
                return self.alloc("Ljava/util/stream/Collector;")
            }
            ("Ljava/util/stream/Stream;", "collect", [r, _]) => {
                let items = self.copy_items(r)?;
                return self.collection("Ljava/util/ArrayList;", items);
            }
            ("Ljava/util/List;" | "Ljava/util/ArrayList;", "set", [r, N(index), item]) => {
                let slot = self
                    .edit(r)?
                    .items
                    .get_mut(usize::try_from(*index)?)
                    .context("bad list index")?;
                return Ok(std::mem::replace(slot, item.clone()));
            }
            ("Ljava/util/Arrays;", "binarySearch", [array, N(ch)])
                if &*self.get(array)?.class == "[C" =>
            {
                let result = self
                    .get(array)?
                    .items
                    .binary_search_by_key(ch, |v| v.num().unwrap_or_default());
                return Ok(N(match result {
                    Ok(i) => i as i64,
                    Err(i) => -1 - i as i64,
                }));
            }
            ("Ljava/util/Objects;", "requireNonNull", [value, ..]) => {
                ensure!(*value != N(0), "NullPointerException");
                return Ok(value.clone());
            }

            ("Lkotlin/TuplesKt;", "to", [a, b]) => {
                return self.pair(a.clone(), b.clone());
            }
            ("Lkotlin/Pair;", "<init>", [r, a, b]) => {
                self.set(r, "getFirst", a.clone())?;
                self.set(r, "getSecond", b.clone())?
            }
            ("Lkotlin/Pair;", "getFirst" | "getSecond" | "component1" | "component2", [r]) => {
                return self
                    .get(r)?
                    .fields
                    .get(if matches!(&*m.name, "component1" | "getFirst") {
                        "getFirst"
                    } else {
                        "getSecond"
                    })
                    .cloned()
                    .context("uninitialized pair")
            }
            (
                "Ljava/util/List;"
                | "Ljava/util/ArrayList;"
                | "Lkotlin/collections/ArrayDeque;"
                | "Ljava/util/Collection;"
                | "Lkotlin/collections/CollectionsKt;",
                "addAll",
                [r, other],
            ) => {
                let values = self.copy_items(other)?;
                if values.is_empty() {
                    return Ok(N(0));
                }
                ensure!(
                    self.get(r)?.items.len() + values.len() <= self.room(4096),
                    "list limit"
                );
                self.spend(std::mem::size_of::<V>() * values.len(), "list budget")?;
                self.edit(r)?.items.extend(values);
                return Ok(N(1));
            }

            (
                "Ljava/util/List;"
                | "Ljava/util/ArrayList;"
                | "Ljava/util/Collection;"
                | "Ljava/util/Set;"
                | "Lkotlin/collections/CollectionsKt;",
                "contains",
                [list, v],
            ) => {
                return Ok(N(
                    self.place_of(self.get(list)?.items.iter(), v).is_some() as i64
                ))
            }
            ("Ljava/util/ArrayList;" | "Ljava/util/Collection;", "toArray", [r, array]) => {
                let out = self.alloc(&self.get(array)?.class.clone())?;
                self.edit(&out)?.items = self.copy_items(r)?;
                return Ok(out);
            }
            (
                "Ljava/util/AbstractCollection;"
                | "Ljava/util/Collection;"
                | "Ljava/util/List;"
                | "Lkotlinx/serialization/json/JsonArray;"
                | "Ljava/util/ArrayList;",
                "size",
                [r],
            ) => return Ok(N(self.get(r)?.items.len() as i64)),
            (
                "Ljava/util/List;"
                | "Ljava/util/ArrayList;"
                | "Ljava/util/AbstractList;"
                | "Lkotlinx/serialization/json/JsonArray;",
                "get",
                [r, N(n)],
            ) => {
                return self
                    .get(r)?
                    .items
                    .get(usize::try_from(*n)?)
                    .cloned()
                    .context("bad list index")
            }
            ("Ljava/util/List;" | "Ljava/util/ArrayList;", "remove", [r, v])
                if !matches!(v, N(_)) =>
            {
                if let Some(i) = self.place_of(self.get(r)?.items.iter(), v) {
                    self.edit(r)?.items.remove(i);
                    return Ok(N(1));
                }
                return Ok(N(0));
            }
            ("Ljava/util/List;" | "Ljava/util/ArrayList;", "remove", [r, N(n)]) => {
                let n = usize::try_from(*n)?;
                ensure!(n < self.get(r)?.items.len(), "bad list index");
                return Ok(self.edit(r)?.items.remove(n));
            }
            (
                "Lkotlin/ranges/RangesKt;",
                "coerceAtLeast",
                [N(n), N(limit)] | [N(n), _, N(limit), _],
            ) => return Ok(N(*n.max(limit))),
            (
                "Lkotlin/ranges/RangesKt;",
                "coerceAtMost",
                [N(n), N(limit)] | [N(n), _, N(limit), _],
            ) => return Ok(N(*n.min(limit))),
            (
                "Lkotlin/internal/ProgressionUtilKt;",
                "getProgressionLastElement",
                [N(start), N(end), N(step)] | [N(start), _, N(end), _, N(step), _],
            ) => {
                ensure!(
                    *step != 0,
                    GuestException::Raised("Ljava/lang/IllegalArgumentException;", "Step is zero.")
                );
                // Kotlin's own form: the two remainders are taken apart, so no difference overflows.
                let (from, to, by) = if *step > 0 {
                    (start, end, *step)
                } else {
                    (end, start, step.wrapping_neg())
                };
                if from >= to {
                    return Ok(N(*end));
                }
                let gap = (to.rem_euclid(by) - from.rem_euclid(by)).rem_euclid(by);
                return Ok(N(if *step > 0 { end - gap } else { end + gap }));
            }
            ("Lkotlin/ranges/RangesKt;", "step", [range, N(stride)]) => {
                ensure!(*stride > 0, "step must be positive");
                let values = self.copy_items(range)?;
                let made = self.collection(
                    "Lkotlin/ranges/IntProgression;",
                    values.into_iter().step_by(*stride as usize).collect(),
                )?;
                let fields = &self.get(range)?.fields;
                let back = fields.get("step").map_or(Ok(1), V::num)? < 0;
                let ends = ["from", "to"].map(|end| fields.get(end).cloned());
                self.set(&made, "step", N(if back { -stride } else { *stride }))?;
                for (end, value) in ["from", "to"].into_iter().zip(ends) {
                    if let Some(value) = value {
                        self.set(&made, end, value)?;
                    }
                }
                return Ok(made);
            }
            ("Lkotlin/ranges/RangesKt;", "downTo", [N(from), N(to)]) => {
                ensure!(
                    from.saturating_sub(*to) < self.room(4096) as i64,
                    "range limit"
                );
                self.tick(
                    from.saturating_sub(*to).max(0) as usize / 64,
                    "range budget",
                )?;
                let range = self.object("Lkotlin/ranges/IntProgression;", "step", N(-1))?;
                self.empty_range(&range, *from, *to, from < to)?;
                for n in (*to..=*from).rev() {
                    let num = self.object("Ljava/lang/Integer;", "value", N(n))?;
                    self.edit(&range)?.items.push(num)
                }
                return Ok(range);
            }
            (
                "Lkotlin/ranges/RangesKt;",
                "coerceIn",
                [N(v), N(lo), N(hi)] | [N(v), _, N(lo), _, N(hi), _],
            ) if m.shorty.as_deref() != Some("DDDD") => {
                ensure!(lo <= hi, "empty range");
                return Ok(N((*v).clamp(*lo, *hi)));
            }
            ("Lkotlin/ranges/RangesKt;", "until", [N(from), N(to)]) => {
                ensure!(
                    to.saturating_sub(*from) <= self.room(4096) as i64,
                    "range limit"
                );
                self.tick(
                    to.saturating_sub(*from).max(0) as usize / 64,
                    "range budget",
                )?;
                let range = self.alloc("Lkotlin/ranges/IntRange;")?;
                self.empty_range(&range, *from, to - 1, from >= to)?;
                for n in *from..*to {
                    let obj = self.object("Ljava/lang/Integer;", "value", N(n))?;
                    self.edit(&range)?.items.push(obj)
                }
                return Ok(range);
            }
            ("Ljava/util/Arrays;", "copyOf", [r, N(n)]) => {
                ensure!((0..=256).contains(n), "array limit {n}");
                let array = self.alloc(&self.get(r)?.class.clone())?;
                let mut items = self.copy_items(r)?;
                items.resize(*n as usize, N(0));
                self.edit(&array)?.items = items;
                return Ok(array);
            }
            ("Ljava/util/ArrayList;", "<init>", [_] | [_, N(_)]) => (),
            (
                "Ljava/util/ArrayList;"
                | "Ljava/util/ArrayDeque;"
                | "Lkotlin/collections/ArrayDeque;",
                "<init>",
                [r, from @ R(_)],
            ) => self.edit(r)?.items = self.drain(from, depth)?,
            ("Ljava/util/List;" | "Ljava/util/ArrayList;", "add", [r, N(index), entry]) => {
                let i = usize::try_from(*index)?;
                ensure!(
                    i <= self.get(r)?.items.len() && self.get(r)?.items.len() < 256,
                    "bad insertion index"
                );
                self.edit(r)?.items.insert(i, entry.clone());
            }
            (
                "Ljava/util/Collection;" | "Ljava/util/List;" | "Ljava/util/ArrayList;",
                "add",
                [r, item],
            ) => {
                // A list can hold every letter of one text.
                ensure!(self.get(r)?.items.len() < self.text_room(), "list limit");
                self.spend(std::mem::size_of::<V>(), "list limit")?;
                self.edit(r)?.items.push(item.clone());
                return Ok(N(1));
            }
            (
                "Lkotlin/ranges/RangesKt;"
                | "Lkotlin/collections/CollectionsKt;"
                | "Lkotlin/collections/ArraysKt;",
                "random",
                [range, rng],
            ) => {
                ensure!(
                    (class != "Lkotlin/ranges/RangesKt;"
                        || matches!(
                            &*self.get(range)?.class,
                            "Lkotlin/ranges/CharRange;" | "Lkotlin/ranges/IntRange;"
                        ))
                        && &*self.get(rng)?.class == "Lkotlin/random/Random;",
                    "unsupported random range"
                );
                let items = &self.get(range)?.items;
                let count = items.len() as u32;
                ensure!(count > 0, "empty range");
                let limit = u32::MAX - u32::MAX % count;
                for _ in 0..8 {
                    let n = getrandom::u32().map_err(|_| anyhow::anyhow!("random unavailable"))?;
                    if n < limit {
                        let item = &items[(n % count) as usize];
                        if class == "Lkotlin/ranges/RangesKt;"
                            && &*self.get(range)?.class == "Lkotlin/ranges/IntRange;"
                        {
                            return self.field(item, "value", "integer range").cloned();
                        }
                        return Ok(item.clone());
                    }
                }
                bail!("random limit")
            }
            ("Lkotlin/ranges/CharRange;", "<init>", [r, N(lo), N(hi)]) => {
                ensure!(
                    (0..=65535).contains(lo) && (0..=65535).contains(hi) && hi - lo < 256,
                    "character range limit"
                );
                self.spend(
                    (hi - lo + 1).max(0) as usize * std::mem::size_of::<V>(),
                    "range limit",
                )?;
                self.edit(r)?.items = (*lo..=*hi).map(N).collect();
            }
            (
                "Ljava/util/Iterator;"
                | "Lkotlin/collections/IntIterator;"
                | "Lkotlin/collections/CharIterator;",
                "hasNext" | "next" | "nextInt" | "nextChar",
                [r],
            ) => {
                let it = self.get(r)?;
                let index = it.fields.get("position").context("bad iterator")?.num()? as usize;
                let source = it.fields.get("source").context("bad list")?.clone();
                if index == self.get(&source)?.items.len() {
                    self.grow(&source)?;
                }
                let list = self.get(&source)?;
                if &*m.name == "hasNext" {
                    return Ok(N((index < list.items.len()) as i64));
                }
                let item = list.items.get(index).context("end of iterator")?.clone();
                self.set(r, "position", N(index as i64 + 1))?;
                if &*m.name == "nextInt" {
                    return self.field(&item, "value", "bad integer").cloned();
                }
                return Ok(item);
            }
            ("Ljava/util/List;", "replaceAll", [list, block]) => {
                let (unit, f) = self.method(block, "apply", "missing unary operator")?;
                for (i, item) in self.copy_items(list)?.into_iter().enumerate() {
                    let next = self.execute(unit, f, &[block.clone(), item], depth + 1)?;
                    *self.edit(list)?.items.get_mut(i).context("list modified")? = next;
                }
            }
            ("Ljava/util/Arrays;", "sort", [r]) if &*self.get(r)?.class == "[C" => {
                self.edit(r)?
                    .items
                    .sort_unstable_by_key(|v| v.num().unwrap_or_default() as u16);
            }
            ("Ljava/util/Collections;", "synchronizedMap", [r]) => {
                // The owning session already serializes every access to the VM.
                self.get(r)?;
                return Ok(r.clone());
            }
            (
                "Ljava/util/ArrayList;" | "Ljava/util/List;" | "Ljava/util/Collection;",
                "clear",
                [r],
            ) => self.edit(r)?.items.clear(),
            ("Lkotlin/collections/CollectionsKt;" | "Ljava/util/Collections;", "reverse", [r]) => {
                self.edit(r)?.items.reverse()
            }
            (
                "Lkotlin/collections/CollectionsKt;" | "Lkotlin/ranges/RangesKt;",
                "reversed" | "asReversed" | "asReversedMutable",
                [r],
            ) => {
                let list = self.alloc(if class == "Lkotlin/ranges/RangesKt;" {
                    "Lkotlin/ranges/IntProgression;"
                } else {
                    "Ljava/util/List;"
                })?;
                self.edit(&list)?.items = self.get(r)?.items.iter().rev().cloned().collect();
                if class == "Lkotlin/ranges/RangesKt;" {
                    let fields = &self.get(r)?.fields;
                    let step = fields.get("step").map_or(Ok(1), V::num)?;
                    let ends = fields.get("from").cloned().zip(fields.get("to").cloned());
                    self.set(&list, "step", N(-step))?;
                    if let Some((from, to)) = ends {
                        self.empty_range(&list, to.num()?, from.num()?, true)?;
                    }
                }
                return Ok(list);
            }
            ("Lkotlinx/serialization/json/JsonArray;", "<init>", [r, values]) => {
                let items = self.copy_items(values)?;
                let data = items
                    .iter()
                    .map(|v| self.copy_json(v))
                    .collect::<Result<Vec<_>>>()?;
                self.serial
                    .insert(r.index()?, serde_json::Value::Array(data));
                self.edit(r)?.items = items;
            }
            (
                "Ljava/util/List;" | "Ljava/util/ArrayList;" | "Ljava/util/AbstractList;",
                "subList",
                [r, N(from), N(to)],
            ) => {
                let values = self
                    .get(r)?
                    .items
                    .get(*from as usize..*to as usize)
                    .context("invalid sublist")?
                    .to_vec();
                return self.collection("Ljava/util/List;", values);
            }
            ("Lkotlin/ranges/IntRange;", "<init>", [r, N(from), N(to)]) => {
                ensure!(
                    to.saturating_sub(*from) < self.room(4096) as i64,
                    "range limit"
                );
                self.tick(
                    to.saturating_sub(*from).max(0) as usize / 64,
                    "range budget",
                )?;
                self.empty_range(r, *from, *to, from > to)?;
                for n in *from..=*to {
                    let obj = self.object("Ljava/lang/Integer;", "value", N(n))?;
                    self.edit(r)?.items.push(obj);
                }
            }
            ("Ljava/util/ArrayDeque;" | "Lkotlin/collections/ArrayDeque;", "size", [r]) => {
                return Ok(N(self.get(r)?.items.len() as i64))
            }
            (
                "Ljava/util/ArrayDeque;" | "Lkotlin/collections/ArrayDeque;",
                "addLast" | "add",
                [r, v],
            ) => {
                ensure!(self.get(r)?.items.len() < 256, "queue limit");
                self.edit(r)?.items.push(v.clone());
                return Ok(N(1));
            }
            ("Ljava/util/ArrayDeque;" | "Lkotlin/collections/ArrayDeque;", "removeFirst", [r]) => {
                ensure!(!self.get(r)?.items.is_empty(), "empty queue");
                return Ok(self.edit(r)?.items.remove(0));
            }
            ("Lkotlin/comparisons/ComparisonsKt;", "maxOf", [_, _, _]) => {
                let mut best = (i64::MIN, N(0));
                for item in args {
                    let n = self.field(item, "value", "comparable")?.num()?;
                    if n >= best.0 {
                        best = (n, item.clone())
                    }
                }
                return Ok(best.1);
            }
            ("Lkotlin/comparisons/ComparisonsKt;", "maxOf" | "minOf", [a, b]) => {
                let order = self.compare_values(a, b)?;
                let first = if &*m.name == "maxOf" {
                    order >= 0
                } else {
                    order <= 0
                };
                return Ok(if first { a } else { b }.clone());
            }
            (
                "Lkotlin/collections/CollectionsKt;",
                "throwCountOverflow" | "throwIndexOverflow",
                [],
            ) => {
                bail!(GuestException::Raised(
                    "Ljava/lang/ArithmeticException;",
                    "Count or index overflow has happened."
                ))
            }
            ("Lkotlin/collections/CollectionsKt;", "randomOrNull", [list, _])
                if self.get(list)?.items.is_empty() =>
            {
                return Ok(N(0))
            }
            ("Lkotlin/collections/CollectionsKt;", "randomOrNull", [_, _]) => {
                return self.collections(&m.named("random"), args, depth)
            }
            ("Ljava/util/Arrays;", "equals", [a, b]) => {
                if a == &N(0) || b == &N(0) {
                    return Ok(N((a == b) as i64));
                }
                let (left, right) = (self.copy_items(a)?, self.copy_items(b)?);
                if left.len() != right.len() {
                    return Ok(N(0));
                }
                for (x, y) in left.iter().zip(&right) {
                    if !self.same(x, y, depth + 1)? {
                        return Ok(N(0));
                    }
                }
                return Ok(N(1));
            }
            ("Ljava/util/Arrays;", "toString", [N(0)]) => return Ok(S("null".into())),
            ("Ljava/util/Arrays;", "toString", [array]) => {
                let kind = self.get(array)?.class.clone();
                let items = self.copy_items(array)?;
                self.tick(items.len() / 64, "text limit")?;
                let mut parts = Vec::with_capacity(items.len());
                for item in &items {
                    parts.push(match (&*kind, item) {
                        ("[Z", N(n)) => (*n != 0).to_string(),
                        ("[C", N(n)) => String::from_utf16_lossy(&[*n as u16]),
                        ("[F", N(n)) => format!("{:?}", f32::from_bits(*n as u32)),
                        ("[D", N(n)) => format!("{:?}", f64::from_bits(*n as u64)),
                        ("[B" | "[S" | "[I" | "[J", N(n)) => n.to_string(),
                        _ => self.text_of(item, depth + 1)?,
                    });
                }
                return self.string(format!("[{}]", parts.join(", ")));
            }
            ("Ljava/util/Arrays;", "hashCode", [array]) => {
                if array == &N(0) {
                    return Ok(N(0));
                }
                let mut hash = 1i32;
                for item in self.copy_items(array)? {
                    hash = hash
                        .wrapping_mul(31)
                        .wrapping_add(self.value_hash(&item, depth + 1)?);
                }
                return Ok(N(hash.into()));
            }
            ("Ljava/util/Collections;", name, [r]) if name.starts_with("unmodifiable") => {
                return Ok(r.clone())
            }
            ("Ljava/util/Objects;", "equals", [a, b]) => {
                return Ok(N(self.same(a, b, depth)? as i64))
            }
            ("Lkotlin/comparisons/ComparisonsKt;", "compareValues", [a, b]) => {
                return Ok(N(self.compare_values(a, b)?))
            }
            ("Lkotlin/comparisons/ComparisonsKt;", "compareBy", [selectors]) => {
                let by = self.alloc(COMPARE_BY)?;
                self.edit(&by)?.items = if self.get(selectors)?.class.starts_with('[') {
                    self.copy_items(selectors)?
                } else {
                    vec![selectors.clone()]
                };
                return Ok(by);
            }
            ("Ljava/util/Comparator;", "reversed", [comparator]) => {
                return self.object(REVERSED, "of", comparator.clone())
            }
            ("Ljava/util/Comparator;", "compare", [comparator, a, b]) => {
                return Ok(N(self.host_compare(comparator, a, b)?))
            }
            (
                "Lkotlin/collections/CollectionsKt;"
                | "Lkotlin/collections/ArraysKt;"
                | "Ljava/util/List;"
                | "Ljava/util/ArrayList;",
                "indexOf",
                [r, value],
            ) => {
                let at = self.place_of(self.get(r)?.items.iter(), value);
                return Ok(N(at.map_or(-1, |i| i as i64)));
            }
            ("Ljava/util/Collections;", "newSetFromMap", [_]) => {
                return self.alloc("Ljava/util/LinkedHashSet;")
            }
            ("Ljava/util/Collections;", "synchronizedSet" | "synchronizedList", [r]) => {
                return Ok(r.clone())
            }
            ("Lkotlin/Triple;", "<init>", [r, a, b, c]) => {
                self.set(r, "getFirst", a.clone())?;
                self.set(r, "getSecond", b.clone())?;
                self.set(r, "getThird", c.clone())?
            }
            (
                "Lkotlin/Triple;",
                "getFirst" | "getSecond" | "getThird" | "component1" | "component2" | "component3",
                [r],
            ) => {
                let key = match &*m.name {
                    "component1" => "getFirst",
                    "component2" => "getSecond",
                    "component3" => "getThird",
                    name => name,
                };
                return self.field(r, key, "triple field").cloned();
            }
            (
                "Ljava/util/Set;" | "Ljava/util/List;" | "Ljava/util/Collection;",
                "retainAll",
                [r, other],
            ) => {
                let keep = self.copy_items(other)?;
                let mut items = self.copy_items(r)?;
                self.tick(items.len() * keep.len(), "set budget")?;
                let before = items.len();
                items.retain(|x| self.place_of(keep.iter(), x).is_some());
                let changed = items.len() != before;
                self.edit(r)?.items = items;
                return Ok(N(changed as i64));
            }
            ("Ljava/lang/Comparable;", "compareTo", [a, b]) => {
                return Ok(N(self.compare_values(a, b)?))
            }
            ("Lkotlin/ranges/IntRange;" | "Lkotlin/ranges/IntProgression;", "getStep", [r]) => {
                return Ok(self.get(r)?.fields.get("step").cloned().unwrap_or(N(1)))
            }
            (
                "Lkotlin/ranges/IntRange;" | "Lkotlin/ranges/IntProgression;",
                "getFirst" | "getLast",
                [r],
            ) => {
                let range = self.get(r)?;
                let first = &*m.name == "getFirst";
                let known = if first {
                    ["first", "from"]
                } else {
                    ["last", "to"]
                };
                if let Some(n) = known.iter().find_map(|key| range.fields.get(*key)) {
                    return Ok(n.clone());
                }
                let edge = if first {
                    range.items.first()
                } else {
                    range.items.last()
                };
                return self
                    .field(edge.context("empty range")?, "value", "integer range")
                    .cloned();
            }
            ("Ljava/util/List;" | "Ljava/util/ArrayList;", "listIterator", [r] | [r, N(_)]) => {
                let start = args.get(1).map_or(Ok(0), V::num)?;
                ensure!(
                    (0..=self.get(r)?.items.len() as i64).contains(&start),
                    "list index"
                );
                let iter = self.object("Ljava/util/ListIterator;", "source", r.clone())?;
                self.set(&iter, "position", N(start))?;
                return Ok(iter);
            }
            (
                "Ljava/util/ListIterator;",
                "hasNext" | "next" | "hasPrevious" | "previous" | "nextIndex" | "previousIndex",
                [r],
            ) => {
                let it = self.get(r)?;
                let at = it.fields.get("position").context("bad iterator")?.num()?;
                let items = &self
                    .get(it.fields.get("source").context("bad list")?)?
                    .items;
                let (index, after) = match &*m.name {
                    "hasNext" => return Ok(N(((at as usize) < items.len()) as i64)),
                    "hasPrevious" => return Ok(N((at > 0) as i64)),
                    "nextIndex" => return Ok(N(at)),
                    "previousIndex" => return Ok(N(at - 1)),
                    "next" => (at, at + 1),
                    _ => (at - 1, at - 1),
                };
                let item = usize::try_from(index).ok().and_then(|i| items.get(i));
                let item = item.cloned().context("end of iterator")?;
                self.set(r, "position", N(after))?;
                return Ok(item);
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }
}
