use super::*;

macro_rules! map_class {
    () => {
        "Ljava/util/Map;"
            | "Ljava/util/AbstractMap;"
            | "Ljava/util/SortedMap;"
            | "Ljava/util/HashMap;"
            | "Ljava/util/LinkedHashMap;"
            | "Ljava/util/concurrent/ConcurrentHashMap;"
            | "Ljava/util/concurrent/ConcurrentMap;"
    };
}

impl Vm<'_> {
    pub(super) fn maps(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            ("Lkotlin/collections/MapsKt;", "mapCapacity", [N(n)]) => {
                return Ok(N(if *n < 3 {
                    *n + 1
                } else {
                    (*n * 4 / 3 + 1).min(i32::MAX.into())
                }))
            }
            ("Ljava/util/LinkedHashMap;" | "Ljava/util/HashMap;", "<init>", [_] | [_, N(0..)]) => {}
            ("Ljava/util/LinkedHashMap;" | "Ljava/util/HashMap;", "<init>", [r, map @ R(_)]) => {
                self.edit(r)?.items = self.map_pairs(map)?;
            }
            ("Ljava/util/LinkedHashMap;" | "Ljava/util/HashMap;", "<init>", [_, N(0..), N(f)])
                if f32::from_bits(*f as u32) > 0.0 => {}
            ("Ljava/util/LinkedHashMap;", "<init>", [r, N(0..), N(f), order @ N(_)])
                if f32::from_bits(*f as u32) > 0.0 =>
            {
                self.set(r, "accessOrder", order.clone())?
            }
            (
                "Ljava/util/Map;" | "Ljava/util/HashMap;" | "Ljava/util/LinkedHashMap;",
                "putAll",
                [map, other],
            ) => {
                if map != other {
                    let entries = self.map_pairs(other)?;
                    ensure!(
                        entries.len() % 2 == 0 && entries.len() <= 8192,
                        "invalid map entries"
                    );
                    let put = Member::host(m.class.clone(), "put");
                    for pair in entries.as_chunks::<2>().0 {
                        self.tick(self.get(map)?.items.len() / 2 + 1, "map budget")?;
                        self.builtin(
                            &put,
                            &[map.clone(), pair[0].clone(), pair[1].clone()],
                            depth,
                        )?;
                    }
                }
            }
            (
                "Lkotlinx/serialization/json/JsonObject;" | "Ljava/util/Map;",
                "get" | "containsKey",
                [r, S(key)],
            )
            | ("Lkotlin/collections/MapsKt;", "getValue", [r, S(key)])
                if &*self.get(r)?.class == "Lkotlinx/serialization/json/JsonObject;" =>
            {
                let item = self.serial.get(&r.index()?).and_then(|v| v.get(&**key));
                if &*m.name == "containsKey" {
                    return Ok(N(item.is_some() as i64));
                }
                return match item {
                    Some(value) => self.json_element(value.clone()),
                    None if &*m.name == "getValue" => bail!("missing map key"),
                    None => Ok(N(0)),
                };
            }
            (map_class!(), "containsKey", [map, key]) => {
                return Ok(N(self.slot(map, key)?.is_some() as i64))
            }
            (map_class!(), "clear", [map]) => self.edit(map)?.items.clear(),
            (map_class!(), "containsValue", [map, value]) => {
                for pair in self.map_pairs(map)?.as_chunks::<2>().0 {
                    if self.same(&pair[1], value, depth + 1)? {
                        return Ok(N(1));
                    }
                }
                return Ok(N(0));
            }
            (map_class!(), "remove", [map, key, value]) => {
                let Some(at) = self.slot(map, key)? else {
                    return Ok(N(0));
                };
                let held = self.get(map)?.items[at].clone();
                if !self.same(&held, value, depth + 1)? {
                    return Ok(N(0));
                }
                self.edit(map)?.items.drain(at - 1..=at);
                return Ok(N(1));
            }
            // Access order only decides what a cache built on the map drops first.
            ("Ljava/util/LinkedHashMap;", "<init>", [_, N(0..), N(_), N(_)]) => {}
            (map_class!(), "remove", [map, key]) => {
                let Some(at) = self.slot(map, key)? else {
                    return Ok(N(0));
                };
                let old = self.edit(map)?.items.drain(at - 1..=at).next_back();
                return old.context("map entry");
            }
            (map_class!(), "merge", [map, key, value, block]) => {
                let old = self.slot(map, key)?;
                let old = old.map(|at| anyhow::Ok(self.get(map)?.items[at].clone()));
                let made = match old.transpose()?.filter(|old| *old != N(0)) {
                    Some(old) => self.call(block, "apply", &[old, value.clone()])?,
                    None => value.clone(),
                };
                let step = if made == N(0) { "remove" } else { "put" };
                let args = [map.clone(), key.clone(), made.clone()];
                self.maps(
                    &Member::host(class, step),
                    &args[..2 + (made != N(0)) as usize],
                    depth,
                )?;
                return Ok(made);
            }
            (map_class!(), "getOrDefault", [map, key, default]) => {
                let at = self.slot(map, key)?;
                return Ok(match at {
                    Some(i) => self.get(map)?.items[i].clone(),
                    None => default.clone(),
                });
            }
            (map_class!(), "putIfAbsent" | "computeIfAbsent", [map, key, value]) => {
                if let Some(i) = self.slot(map, key)? {
                    let old = self.get(map)?.items[i].clone();
                    if old != N(0) {
                        return Ok(old);
                    }
                }
                let value = if &*m.name == "computeIfAbsent" {
                    self.call(value, "apply", std::slice::from_ref(key))?
                } else {
                    value.clone()
                };
                if &*m.name == "putIfAbsent" || value != N(0) {
                    self.insert(map, key, &value)?;
                }
                if &*m.name == "computeIfAbsent" {
                    return Ok(value);
                }
            }
            (map_class!(), "get", [r, k])
            | ("Lkotlin/collections/MapsKt;", "getValue", [r, k])
            | (map_class!(), "put", [r, k, _]) => {
                let map = self.get(r)?.fields.get("map").unwrap_or(r).clone();
                if let Some(at) = self.slot(&map, k)? {
                    let obj = self.edit(&map)?;
                    let old = obj.items[at].clone();
                    if let [_, _, value] = args {
                        obj.items[at] = value.clone();
                    }
                    if obj.fields.get("accessOrder") == Some(&N(1)) {
                        obj.items[at - 1..].rotate_left(2);
                    }
                    return Ok(old);
                }
                if &*m.name == "getValue" {
                    let block = self.field(r, "default", "missing map key").cloned()?;
                    let (unit, f) = self.method(&block, "invoke", "map default")?;
                    return self.execute(unit, f, &[block, k.clone()], depth + 1);
                }
                if let [_, _, value] = args {
                    self.insert(&map, k, value)?;
                }
            }
            (map_class!() | "Lkotlinx/serialization/json/JsonObject;", "keySet", [r]) => {
                let pairs = self.map_pairs(r)?;
                let keys = pairs.into_iter().step_by(2).collect();
                return self.collection("Ljava/util/Set;", keys);
            }
            (map_class!() | "Lkotlinx/serialization/json/JsonObject;", "values", [r]) => {
                let pairs = self.map_pairs(r)?;
                let values = pairs.into_iter().skip(1).step_by(2).collect();
                return self.collection("Ljava/util/List;", values);
            }
            ("Lkotlinx/serialization/json/JsonObject;", "<init>", [r, map]) => {
                let mut fields = serde_json::Map::new();
                for [key, v] in self.copy_items(map)?.as_chunks::<2>().0 {
                    fields.insert(key.text()?.to_owned(), self.copy_json(v)?);
                }
                self.serial
                    .insert(r.index()?, serde_json::Value::Object(fields));
                self.set(r, "map", map.clone())?
            }
            ("Ljava/util/concurrent/ConcurrentHashMap;", "newKeySet", []) => {
                return self.alloc("Ljava/util/concurrent/ConcurrentHashMap$KeySetView;")
            }
            ("Lkotlin/collections/MapsKt;", "plus", [left, right]) => {
                let pairs = self.map_pairs(left)?;
                let map = self.collection("Ljava/util/LinkedHashMap;", pairs)?;
                let added = if &*self.get(right)?.class == "Lkotlin/Pair;" {
                    let fields = &self.get(right)?.fields;
                    vec![fields["getFirst"].clone(), fields["getSecond"].clone()]
                } else {
                    self.map_pairs(right)?
                };
                self.tick(added.len() * self.get(&map)?.items.len() / 64, "map budget")?;
                for [key, value] in added.as_chunks::<2>().0 {
                    self.insert(&map, key, value)?;
                }
                return Ok(map);
            }
            ("Lkotlin/collections/MapsKt;", "emptyMap", []) => {
                return self.alloc("Ljava/util/Map;")
            }
            (map_class!() | "Lkotlinx/serialization/json/JsonObject;", "size" | "isEmpty", [r]) => {
                let len = if let Some(serde_json::Value::Object(map)) = self.serial.get(&r.index()?)
                {
                    map.len()
                } else {
                    self.get(r)?.items.len() / 2
                };
                return Ok(N(if &*m.name == "isEmpty" {
                    (len == 0) as i64
                } else {
                    len as i64
                }));
            }
            (map_class!() | "Lkotlinx/serialization/json/JsonObject;", "entrySet", [map]) => {
                let set = self.alloc("Ljava/util/Set;")?;
                let pairs = self.map_pairs(map)?;
                for pair in pairs.as_chunks::<2>().0.iter() {
                    let e = self.object("Ljava/util/Map$Entry;", "getKey", pair[0].clone())?;
                    self.set(&e, "getValue", pair[1].clone())?;
                    self.edit(&set)?.items.push(e);
                }
                return Ok(set);
            }
            ("Ljava/util/Map$Entry;", "getKey" | "getValue", [e]) => {
                return self
                    .get(e)?
                    .fields
                    .get(&m.name)
                    .cloned()
                    .context("map entry")
            }
            ("Lkotlin/collections/MapsKt;", "createMapBuilder", [] | [N(0..)]) => {
                return self.alloc("Ljava/util/LinkedHashMap;")
            }
            ("Lkotlin/collections/MapsKt;", "build", [map]) => {
                let out = self.alloc("Ljava/util/Map;")?;
                self.edit(&out)?.items = self.copy_items(map)?;
                return Ok(out);
            }
            ("Lkotlin/collections/MapsKt;", "toList", [r]) => {
                let actual = self.get(r)?.fields.get("map").unwrap_or(r).clone();
                let list = self.alloc("Ljava/util/ArrayList;")?;
                for kv in self.map_pairs(&actual)?.as_chunks::<2>().0 {
                    let pair = self.pair(kv[0].clone(), kv[1].clone())?;
                    self.edit(&list)?.items.push(pair);
                }
                return Ok(list);
            }
            ("Lkotlin/collections/MapsKt;", "withDefault", [map, block]) => {
                let wrapped =
                    self.object("Lkotlin/collections/MapWithDefault;", "map", map.clone())?;
                self.set(&wrapped, "default", block.clone())?;
                return Ok(wrapped);
            }
            (
                "Lkotlin/collections/MapsKt;",
                name @ ("mapOf" | "hashMapOf" | "mutableMapOf" | "linkedMapOf" | "sortedMapOf"
                | "toMap"),
                [values],
            ) => {
                let list = if &*self.get(values)?.class == "Lkotlin/Pair;" {
                    vec![values.clone()]
                } else {
                    self.copy_items(values)?
                };
                ensure!(list.len() <= self.room(4096), "map limit");
                self.tick(list.len() * list.len() / 64, "map budget")?;
                let map = self.alloc("Ljava/util/LinkedHashMap;")?;
                for item in list {
                    let fields = &self.get(&item)?.fields;
                    let key = fields.get("getFirst").context("pair key")?.clone();
                    let val = fields.get("getSecond").context("pair value")?.clone();
                    self.insert(&map, &key, &val)?;
                }
                if name == "sortedMapOf" {
                    let sort = Member::host(class, "toSortedMap");
                    return self.maps(&sort, &[map], depth);
                }
                return Ok(map);
            }
            ("Landroid/util/LruCache;", "<init>", [r, N(size)]) => {
                ensure!(*size > 0, "invalid cache size");
                self.set(r, "size", N((*size).min(64)))?
            }
            ("Landroid/util/LruCache;", "get", [r, k]) => {
                let items = &mut self.edit(r)?.items;
                if let Some(i) = items.as_chunks::<2>().0.iter().position(|p| p[0] == *k) {
                    let key = items.remove(2 * i);
                    let value = items.remove(2 * i);
                    items.push(key);
                    items.push(value.clone());
                    return Ok(value);
                }
                return Ok(N(0));
            }
            ("Landroid/util/LruCache;", "put", [r, k, v]) => {
                let cap = self.field(r, "size", "cache size")?.num()? as usize;
                let items = &mut self.edit(r)?.items;
                let mut old = N(0);
                if let Some(i) = items.as_chunks::<2>().0.iter().position(|p| p[0] == *k) {
                    items.remove(2 * i);
                    old = items.remove(2 * i)
                }
                if items.len() == cap * 2 {
                    items.drain(..2);
                }
                items.extend_from_slice(&[k.clone(), v.clone()]);
                return Ok(old);
            }
            ("Lkotlin/collections/MapsKt;", "toMutableMap" | "toSortedMap", [map]) => {
                let pairs = self.map_pairs(map)?;
                let mut pairs: Vec<Vec<V>> = pairs.chunks(2).map(<[V]>::to_vec).collect();
                if &*m.name == "toSortedMap" {
                    self.sort_values(&mut pairs, |pair| &pair[0])?;
                }
                return self.collection("Ljava/util/LinkedHashMap;", pairs.concat());
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }

    fn insert(&mut self, map: &V, key: &V, value: &V) -> Result<()> {
        let at = self.slot(map, key)?;
        let room = 2 * self.room(4096);
        let items = &mut self.edit(map)?.items;
        if let Some(i) = at {
            items[i] = value.clone();
            return Ok(());
        }
        ensure!(items.len() < room, "map limit");
        items.extend_from_slice(&[key.clone(), value.clone()]);
        Ok(())
    }
}
