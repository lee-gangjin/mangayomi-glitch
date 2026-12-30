use crate::{
    dex::{Dex, Member},
    vm::{GuestException, Object, Vm, V, V::*},
};
use anyhow::{bail, ensure, Context, Result};
use std::{cmp::Ordering, collections::HashSet, sync::Arc};

const HEAP_LIMIT: usize = 128 << 20;
const RECEIVED_LIMIT: usize = 40 << 20;
/// Answers up to this size keep the fixed limits.
const SMALL: usize = 256 << 10;
/// Steps a received byte earns: unpacking a page of scripts takes twenty, and a reader page matched bracket by bracket over fifty.
const STEPS: usize = 64;
/// Where the steps small answers earn end.
const STEPS_ROOM: usize = 6 << 20;

/// Sorted by name: a list of a hundred thousand rows cannot afford a hash table per row.
#[derive(Clone, Default, PartialEq)]
pub struct Fields(Vec<(Arc<str>, V)>);
impl Fields {
    fn find(&self, key: &str) -> std::result::Result<usize, usize> {
        self.0.binary_search_by(|(name, _)| (**name).cmp(key))
    }
    pub fn get(&self, key: &str) -> Option<&V> {
        self.find(key).ok().map(|i| &self.0[i].1)
    }
    pub fn get_mut(&mut self, key: &str) -> Option<&mut V> {
        self.find(key).ok().map(|i| &mut self.0[i].1)
    }
    pub fn contains_key(&self, key: &str) -> bool {
        self.find(key).is_ok()
    }
    pub fn insert(&mut self, key: Arc<str>, value: V) -> Option<V> {
        match self.find(&key) {
            Ok(i) => Some(std::mem::replace(&mut self.0[i].1, value)),
            Err(i) => {
                if self.0.len() == self.0.capacity() {
                    self.0.reserve_exact(self.0.len() / 2 + 1);
                }
                self.0.insert(i, (key, value));
                None
            }
        }
    }
    pub fn remove(&mut self, key: &str) -> Option<V> {
        self.find(key).ok().map(|i| self.0.remove(i).1)
    }
    pub fn len(&self) -> usize {
        self.0.len()
    }
    pub fn is_empty(&self) -> bool {
        self.0.is_empty()
    }
    pub fn values(&self) -> impl Iterator<Item = &V> {
        self.0.iter().map(|(_, v)| v)
    }
    pub fn iter(&self) -> impl Iterator<Item = (&Arc<str>, &V)> {
        self.into_iter()
    }
}
impl std::ops::Index<&str> for Fields {
    type Output = V;
    fn index(&self, key: &str) -> &V {
        self.get(key).expect("missing field")
    }
}
impl IntoIterator for Fields {
    type Item = (Arc<str>, V);
    type IntoIter = std::vec::IntoIter<Self::Item>;
    fn into_iter(self) -> Self::IntoIter {
        self.0.into_iter()
    }
}
impl<'a> IntoIterator for &'a Fields {
    type Item = (&'a Arc<str>, &'a V);
    type IntoIter =
        std::iter::Map<std::slice::Iter<'a, (Arc<str>, V)>, fn(&'a (Arc<str>, V)) -> Self::Item>;
    fn into_iter(self) -> Self::IntoIter {
        self.0.iter().map(|(k, v)| (k, v))
    }
}

#[derive(Default)]
pub struct Serial(Vec<Option<Box<serde_json::Value>>>);
impl Serial {
    pub fn get(&self, i: &usize) -> Option<&serde_json::Value> {
        self.0.get(*i)?.as_deref()
    }
    pub fn get_mut(&mut self, i: &usize) -> Option<&mut serde_json::Value> {
        self.0.get_mut(*i)?.as_deref_mut()
    }
    pub fn insert(&mut self, i: usize, value: serde_json::Value) {
        if i >= self.0.len() {
            if i >= self.0.capacity() {
                self.0.reserve_exact(i / 4 + 64);
            }
            self.0.resize_with(i + 1, || None);
        }
        self.0[i] = Some(Box::new(value));
    }
    pub fn remove(&mut self, i: &usize) -> Option<serde_json::Value> {
        self.0.get_mut(*i)?.take().map(|v| *v)
    }
}

/// Text of a builder. Most objects have none, and pay one pointer for it.
#[derive(Clone, Default)]
pub struct Text(Option<Box<String>>);
impl std::ops::Deref for Text {
    type Target = String;
    fn deref(&self) -> &String {
        static EMPTY: String = String::new();
        self.0.as_deref().unwrap_or(&EMPTY)
    }
}
impl std::ops::DerefMut for Text {
    fn deref_mut(&mut self) -> &mut String {
        self.0.get_or_insert_default()
    }
}

#[derive(Default)]
pub struct Reclaim {
    names: HashSet<Arc<str>>,
    /// The oldest object written to since the innermost call began.
    low: usize,
    /// Whether a map outside the heap has taken a reference since then.
    pinned: bool,
    /// Everything below this index was in use when it was last looked at.
    pub(crate) clean: usize,
    pub received: usize,
    /// Steps a received byte may earn past the small room, when more than the usual four.
    pub work: usize,
    /// How long this request has been matching patterns.
    pub(crate) matching: std::time::Duration,
    audit: usize,
    /// The two sides of the last comparison, while sort keys are collected.
    compared: Option<Option<(Key, Key)>>,
}

#[derive(Clone)]
pub enum Key {
    Null,
    Whole(i64),
    Real(f64),
    Text(Arc<str>),
}
impl Key {
    fn order(&self, other: &Self) -> Result<Ordering> {
        Ok(match (self, other) {
            (Key::Null, Key::Null) => Ordering::Equal,
            (Key::Null, _) => Ordering::Less,
            (_, Key::Null) => Ordering::Greater,
            (Key::Whole(a), Key::Whole(b)) => a.cmp(b),
            (Key::Real(a), Key::Real(b)) => {
                let canonical = |n: f64| if n.is_nan() { f64::NAN } else { n };
                canonical(*a).total_cmp(&canonical(*b))
            }
            (Key::Text(a), Key::Text(b)) => a.encode_utf16().cmp(b.encode_utf16()),
            _ => bail!("not comparable"),
        })
    }
}

impl<'a> Vm<'a> {
    pub(crate) fn method(
        &self,
        r: &V,
        name: &str,
        missing: &'static str,
    ) -> Result<(&'a crate::dex::Dex, &'a crate::dex::Member)> {
        let class = &self.get(r)?.class;
        let found = match self.dex.find(class, name)? {
            // A property reference is a function that reads the property.
            None if name == "invoke" => self.dex.find(class, "get")?,
            found => found,
        };
        found.context(missing)
    }
    pub(crate) fn collection(&mut self, class: &str, items: Vec<V>) -> Result<V> {
        let out = self.alloc(class)?;
        self.edit(&out)?.items = items;
        Ok(out)
    }
    pub(crate) fn object(&mut self, class: &str, key: &str, value: V) -> Result<V> {
        let out = self.alloc(class)?;
        self.set(&out, key, value)?;
        Ok(out)
    }
    pub(crate) fn pair(&mut self, first: V, second: V) -> Result<V> {
        let out = self.object("Lkotlin/Pair;", "getFirst", first)?;
        self.set(&out, "getSecond", second)?;
        Ok(out)
    }
    pub(crate) fn nullable(&self, r: &V, key: &str) -> Result<V> {
        Ok(self.get(r)?.fields.get(key).cloned().unwrap_or(V::N(0)))
    }
    pub(crate) fn with_fields(&mut self, class: &str, from: &V) -> Result<V> {
        let out = self.alloc(class)?;
        self.edit(&out)?.fields = self.get(from)?.fields.clone();
        Ok(out)
    }
    pub(crate) fn name(&mut self, text: &str) -> Arc<str> {
        if let Some(known) = self.gc.names.get(text) {
            return known.clone();
        }
        let name: Arc<str> = text.into();
        self.gc.names.insert(name.clone());
        name
    }
    pub(crate) fn room(&self, base: usize) -> usize {
        if self.gc.received <= SMALL {
            base
        } else {
            base.max(self.gc.received / 64)
        }
    }
    /// One piece of text put together from an answer is no longer than what was received.
    pub(crate) fn text_room(&self) -> usize {
        16384.max(self.gc.received)
    }
    pub(crate) fn object_room(&self) -> usize {
        if self.calls == 0 && self.gc.received == 0 {
            16384
        } else {
            81920.max(self.gc.received / 32)
        }
    }
    pub(crate) fn receive(&mut self, size: usize) -> Result<()> {
        self.gc.received += size;
        ensure!(self.gc.received <= RECEIVED_LIMIT, "response limit");
        let room = STEPS_ROOM.max(self.gc.received * self.gc.work.max(4));
        self.steps = (self.steps + size * STEPS).min(room);
        // Counted over the whole call: fifty pages just under the size earn what one page of their sum would.
        if self.gc.received > SMALL {
            self.bytes += size * 4;
        }
        self.spend(size, "response limit")?;
        Ok(())
    }
    pub(crate) fn charge_walk(&mut self, method: &str, args: &[V]) -> Result<()> {
        let direct = matches!(
            method,
            "add" | "get" | "set" | "size" | "isEmpty" | "iterator" | "hasNext" | "next"
        );
        if self.gc.received > SMALL && !direct {
            let longest = args.iter().filter_map(|v| self.get(v).ok());
            let longest = longest.map(|o| o.items.len()).max().unwrap_or(0);
            if longest > 4096 {
                self.tick(longest / 64, "collection budget")?;
            }
        }
        Ok(())
    }
    pub(crate) fn audit(&mut self) -> Result<()> {
        // Only a request that was granted extra steps runs long enough to matter.
        self.gc.audit += 1;
        if self.gc.audit & 0xfffff == 0 {
            let cells: usize = self
                .heap
                .iter()
                .map(|o| o.fields.0.capacity() * 40 + o.items.capacity() * 24)
                .sum();
            let size = cells + self.heap.len() * std::mem::size_of::<Object>();
            ensure!(size <= HEAP_LIMIT, "memory limit");
        }
        Ok(())
    }
    /// Small objects take a hundred times the room of their text, so the tree is costed before it is built.
    pub(crate) fn parse_json(text: &str) -> Result<serde_json::Value> {
        let cost = |b| match b {
            b'{' => 640,
            b',' | b'[' => 64,
            _ => 0,
        };
        ensure!(
            text.bytes().map(cost).sum::<usize>() <= HEAP_LIMIT,
            "memory limit"
        );
        Ok(serde_json::from_str(text).map_err(GuestException::bad_json)?)
    }
    pub(crate) fn string(&mut self, text: impl AsRef<str> + Into<Arc<str>>) -> Result<V> {
        self.spend(text.as_ref().len(), "text limit")?;
        Ok(V::S(text.into()))
    }
    /// Where a collection holds this value: boxed numbers are equal by what they hold.
    pub(crate) fn place_of<'v>(
        &self,
        mut items: impl Iterator<Item = &'v V>,
        wanted: &V,
    ) -> Option<usize> {
        let value = self.plain(wanted);
        items.position(|v| v == wanted || value.is_some() && self.plain(v) == value)
    }
    /// What makes two boxed numbers or dates the same one.
    pub(crate) fn plain(&self, v: &V) -> Option<(&Arc<str>, &V)> {
        let object = self.get(v).ok()?;
        let key = match &*object.class {
            class if class.starts_with("Ljava/lang/") => "value",
            class if class.starts_with("Ljava/time/") => "ms",
            _ => return None,
        };
        Some((&object.class, object.fields.get(key)?))
    }
    /// Where a map keeps the value of a key.
    pub(crate) fn slot(&self, map: &V, key: &V) -> Result<Option<usize>> {
        let keys = self.get(map)?.items.iter().step_by(2);
        Ok(self.place_of(keys, key).map(|i| i * 2 + 1))
    }
    pub(crate) fn field(&self, r: &V, key: &str, missing: &'static str) -> Result<&V> {
        self.get(r)?.fields.get(key).context(missing)
    }
    pub(crate) fn spend(&mut self, size: usize, limit: &'static str) -> Result<()> {
        self.bytes = self.bytes.checked_sub(size).context(limit)?;
        Ok(())
    }
    pub(crate) fn tick(&mut self, steps: usize, limit: &'static str) -> Result<()> {
        self.steps = self.steps.checked_sub(steps).context(limit)?;
        Ok(())
    }
    pub(crate) fn wrote(&mut self, index: usize) {
        self.gc.low = self.gc.low.min(index);
    }
    pub(crate) fn pin(&mut self) {
        self.gc.pinned = true;
    }
    /// Drops what the call made and nothing reaches: no older object was written to, so only the result can refer to it.
    pub(crate) fn scoped(&mut self, run: impl FnOnce(&mut Self) -> Result<V>) -> Result<V> {
        let mark = self.heap.len();
        let outer = std::mem::replace(&mut self.gc.low, usize::MAX);
        let held = std::mem::replace(&mut self.gc.pinned, false);
        let result = run(self);
        let (low, pinned) = (self.gc.low, self.gc.pinned);
        self.gc.low = outer.min(low);
        self.gc.pinned |= held;
        let mut result = result?;
        if low >= mark
            && !pinned
            && self.heap.len() > mark
            && self.pending.is_none()
            && self.graphics.is_none()
        {
            self.reclaim(mark, &mut result);
        }
        Ok(result)
    }
    pub(crate) fn reclaim(&mut self, mark: usize, result: &mut V) {
        let size = self.heap.len() - mark;
        let top = match result {
            R(i) if *i >= mark => *i - mark,
            _ => return self.shorten(mark),
        };
        let clean = self.gc.clean.clamp(mark, self.heap.len());
        if size > 1024 && (self.heap.len() - clean) * 4 < size {
            return;
        }
        let mut moved = vec![usize::MAX; size];
        moved[top] = 0;
        let mut left = vec![top];
        while let Some(i) = left.pop() {
            let object = &self.heap[mark + i];
            for v in object.fields.values().chain(&object.items) {
                if let R(k) = v {
                    if *k >= mark && moved[k - mark] == usize::MAX {
                        moved[k - mark] = 0;
                        left.push(k - mark);
                    }
                }
            }
        }
        let mut end = mark;
        for (i, to) in moved.iter_mut().enumerate() {
            if *to != usize::MAX {
                *to = end;
                if end != mark + i {
                    self.heap.swap(end, mark + i);
                    if let Some(json) = self.serial.remove(&(mark + i)) {
                        self.serial.insert(end, json);
                    } else {
                        self.serial.remove(&end);
                    }
                }
                end += 1;
            }
        }
        self.shorten(end);
        if end - mark < size {
            for object in &mut self.heap[mark..] {
                let cells = object.fields.0.iter_mut().map(|(_, v)| v);
                for v in cells.chain(&mut object.items) {
                    if let R(k) = v {
                        if *k >= mark {
                            *k = moved[*k - mark];
                        }
                    }
                }
            }
        }
        *result = R(moved[top]);
        for (index, object) in self.heap.iter().enumerate().skip(mark) {
            if let Some(node) = &object.dom {
                node.register(index);
            }
        }
        self.gc.clean = end;
    }
    fn shorten(&mut self, end: usize) {
        self.heap.truncate(end);
        self.serial.0.truncate(end);
        self.gc.clean = self.gc.clean.min(end);
    }

    pub(crate) fn sort_key(&self, v: &V) -> Result<Key> {
        Ok(match v {
            N(0) => Key::Null,
            S(text) => Key::Text(text.clone()),
            v => {
                let boxed = self.get(v)?;
                let held = ["value", "ordinal", "ms"];
                let held = held.iter().find_map(|key| boxed.fields.get(*key));
                let n = held.context("not comparable")?.num()?;
                match &*boxed.class {
                    "Ljava/lang/Float;" => Key::Real(f32::from_bits(n as u32) as f64),
                    "Ljava/lang/Double;" => Key::Real(f64::from_bits(n as u64)),
                    _ => Key::Whole(n),
                }
            }
        })
    }
    pub(crate) fn natural(&self, a: &V, b: &V) -> Result<Ordering> {
        self.sort_key(a)?.order(&self.sort_key(b)?)
    }
    pub(crate) fn compare_values(&mut self, a: &V, b: &V) -> Result<i64> {
        let (a, b) = (self.sort_key(a)?, self.sort_key(b)?);
        let order = a.order(&b)?;
        if let Some(pair) = &mut self.gc.compared {
            *pair = Some((a, b));
        }
        Ok(order as i64)
    }
    pub(crate) fn sort_guest(
        &mut self,
        unit: &Dex,
        method: &Member,
        comparator: &V,
        items: &[V],
        depth: usize,
    ) -> Result<Vec<V>> {
        let swapped = match items.len() > 64 {
            true => self.compares_keys(unit, method, comparator)?,
            false => None,
        };
        if let Some(swapped) = swapped {
            if let Some(keys) = self.sort_keys(unit, method, comparator, items, depth)? {
                let order = merge_sort(items.len(), |a, b| {
                    let (a, b) = if swapped { (b, a) } else { (a, b) };
                    keys[a].0.order(&keys[b].1)
                })?;
                return Ok(order.into_iter().map(|i| items[i].clone()).collect());
            }
        }
        sorted(items, |a, b| {
            let args = [comparator.clone(), a.clone(), b.clone()];
            Ok(self.execute(unit, method, &args, depth + 1)?.num()?.cmp(&0))
        })
    }
    fn sort_keys(
        &mut self,
        unit: &Dex,
        method: &Member,
        comparator: &V,
        items: &[V],
        depth: usize,
    ) -> Result<Option<Vec<(Key, Key)>>> {
        let calls = self.calls;
        let mark = self.heap.len();
        let outer = std::mem::replace(&mut self.gc.low, usize::MAX);
        let mut keys = Vec::with_capacity(items.len());
        for item in items {
            self.gc.compared = Some(None);
            let args = [comparator.clone(), item.clone(), item.clone()];
            let result = self.execute(unit, method, &args, depth + 1);
            let pair = self.gc.compared.take().flatten();
            if result.is_err() {
                self.wrote(outer);
            }
            result?;
            keys.extend(pair);
        }
        let low = self.gc.low;
        self.wrote(outer);
        // A key that changes something is not a key.
        Ok((keys.len() == items.len() && low >= mark && calls == self.calls).then_some(keys))
    }
    /// Whether `compare(a, b)` is `compareValues` of a part of `a` alone and a part of `b` alone, like `compareBy`; says if the sides are swapped.
    fn compares_keys(&self, unit: &Dex, m: &Member, comparator: &V) -> Result<Option<bool>> {
        #[derive(Clone, PartialEq)]
        enum From {
            Known(V),
            Other,
            Left,
            Right,
            Order(bool),
        }
        use crate::apk::{u16at, u32at};
        let code = m.code.context("missing comparator")?;
        let count = u16at(&unit.data, code)?;
        let size = u32at(&unit.data, code + 12)?;
        let words = unit
            .data
            .get(code + 16..code + 16 + size * 2)
            .context("short method")?;
        if !(3..=256).contains(&count) || u16at(&unit.data, code + 2)? != 3 {
            return Ok(None);
        }
        let mut regs = vec![From::Other; count];
        regs[count - 3] = From::Known(comparator.clone());
        regs[count - 2] = From::Left;
        regs[count - 1] = From::Right;
        let mut result = From::Other;
        let mut pc = 0;
        for _ in 0..256 {
            let start = pc;
            let word = |i: usize| u16at(words, (start + i) * 2);
            let first = word(0)?;
            let (op, hi) = (first & 255, first >> 8);
            let (a, b) = (hi & 15, hi >> 4);
            // Every register index below comes from the package.
            macro_rules! at {
                ($i:expr) => {
                    match regs.get($i) {
                        Some(v) => v.clone(),
                        None => return Ok(None),
                    }
                };
            }
            let (to, value, length) = match op {
                0 if hi == 0 => {
                    pc = start + 1;
                    continue;
                }
                0x01 | 0x04 | 0x07 => (a, at!(b), 1),
                0x02 | 0x05 | 0x08 => (hi, at!(word(1)?), 2),
                0x03 | 0x06 | 0x09 => (word(1)?, at!(word(2)?), 3),
                0x0a..=0x0c => (hi, result.clone(), 1),
                0x0f => {
                    return Ok(match at!(hi) {
                        From::Order(swapped) => Some(swapped),
                        _ => None,
                    })
                }
                0x12 => (a, From::Known(N(((b as i64) << 60) >> 60)), 1),
                0x13 | 0x16 => (hi, From::Known(N(word(1)? as i16 as i64)), 2),
                0x15 | 0x19 | 0x1a | 0x1c => (hi, From::Other, 2),
                0x14 | 0x17 => (hi, From::Other, 3),
                0x18 => (hi, From::Other, 5),
                0x1f => (hi, at!(hi), 2),
                0x28 => {
                    pc = start.wrapping_add_signed(hi as i8 as isize);
                    continue;
                }
                0x29 => {
                    pc = start.wrapping_add_signed(word(1)? as i16 as isize);
                    continue;
                }
                0x2b | 0x2c => {
                    let From::Known(N(key)) = at!(hi) else {
                        return Ok(None);
                    };
                    let jump = switch_target(words, size, start, op, key as i32)?;
                    pc = jump.unwrap_or(start + 3);
                    continue;
                }
                0x52..=0x58 => {
                    let field = unit.fields.get(word(1)?).context("bad field")?;
                    let value = match at!(b) {
                        From::Known(object) => From::Known(self.nullable(&object, &field.key)?),
                        From::Order(_) => return Ok(None),
                        side => side,
                    };
                    (a, value, 2)
                }
                0x60..=0x66 => (hi, From::Other, 2),
                0x6e..=0x72 | 0x74..=0x78 => {
                    let target = unit.methods.get(word(1)?).context("bad method")?;
                    let list = word(2)?;
                    let mut args = vec![];
                    if op < 0x74 {
                        for i in 0..b.min(5) {
                            args.push(at!(if i == 4 { a } else { (list >> (4 * i)) & 15 }));
                        }
                    } else {
                        for i in list..list + hi {
                            args.push(at!(i));
                        }
                    }
                    let compares = &*target.class == "Lkotlin/comparisons/ComparisonsKt;"
                        && &*target.name == "compareValues";
                    result = match &args[..] {
                        [From::Left, From::Right] if compares => From::Order(false),
                        [From::Right, From::Left] if compares => From::Order(true),
                        args => {
                            let left = args.contains(&From::Left);
                            let right = args.contains(&From::Right);
                            if left && right || args.iter().any(|v| matches!(v, From::Order(_))) {
                                return Ok(None);
                            }
                            match (left, right) {
                                (true, _) => From::Left,
                                (_, true) => From::Right,
                                _ => From::Other,
                            }
                        }
                    };
                    pc = start + 3;
                    continue;
                }
                _ => return Ok(None),
            };
            // A long takes two registers, and the second loses what it held.
            let wide = matches!(op, 0x04..=0x06 | 0x0b | 0x16..=0x19 | 0x53 | 0x61);
            for i in to..=to + wide as usize {
                match regs.get_mut(i) {
                    Some(slot) => *slot = value.clone(),
                    None => return Ok(None),
                }
            }
            pc = start + length;
        }
        Ok(None)
    }
}

pub(crate) fn switch_target(
    words: &[u8],
    size: usize,
    start: usize,
    op: usize,
    key: i32,
) -> Result<Option<usize>> {
    use crate::apk::{u16at, u32at};
    let offset = u32at(words, (start + 1) * 2)? as i32;
    let addr = start
        .checked_add_signed(offset as isize)
        .context("bad switch")?;
    ensure!(
        addr < size && u16at(words, addr * 2)? == if op == 0x2b { 0x100 } else { 0x200 },
        "bad switch table"
    );
    let len = u16at(words, addr * 2 + 2)?;
    let entry = |i: usize| Ok::<_, anyhow::Error>(u32at(words, addr * 2 + 4 + i * 4)? as i32);
    let jump = if op == 0x2b {
        let i = key.wrapping_sub(entry(0)?) as u32 as usize;
        if i >= len {
            return Ok(None);
        }
        entry(i + 1)?
    } else {
        let mut case = 0;
        while case < len && entry(case)? != key {
            case += 1;
        }
        if case == len {
            return Ok(None);
        }
        entry(len + case)?
    };
    Ok(Some(start.wrapping_add_signed(jump as isize)))
}

pub(crate) fn sorted(
    items: &[V],
    mut order: impl FnMut(&V, &V) -> Result<Ordering>,
) -> Result<Vec<V>> {
    let places = merge_sort(items.len(), |a, b| order(&items[a], &items[b]))?;
    Ok(places.into_iter().map(|i| items[i].clone()).collect())
}

/// An item moves ahead of an earlier one only when strictly less, so equal items keep their order.
fn merge_sort(
    len: usize,
    mut order: impl FnMut(usize, usize) -> Result<Ordering>,
) -> Result<Vec<usize>> {
    let mut from: Vec<usize> = (0..len).collect();
    let mut to = Vec::with_capacity(len);
    let mut width = 1;
    while width < len {
        to.clear();
        for part in from.chunks(width * 2) {
            let (left, right) = part.split_at(width.min(part.len()));
            let (mut l, mut r) = (0, 0);
            if let (Some(a), Some(b)) = (left.last(), right.first()) {
                if order(*b, *a)?.is_ge() {
                    to.extend_from_slice(part);
                    continue;
                }
            }
            while l < left.len() && r < right.len() {
                if order(right[r], left[l])?.is_lt() {
                    to.push(right[r]);
                    r += 1;
                } else {
                    to.push(left[l]);
                    l += 1;
                }
            }
            to.extend_from_slice(&left[l..]);
            to.extend_from_slice(&right[r..]);
        }
        std::mem::swap(&mut from, &mut to);
        width *= 2;
    }
    Ok(from)
}
