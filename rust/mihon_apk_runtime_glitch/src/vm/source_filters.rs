use super::*;

impl Vm<'_> {
    pub(super) fn source_filters(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            (
                "Leu/kanade/tachiyomi/source/model/FilterList;"
                | "Leu/kanade/tachiyomi/animesource/model/AnimeFilterList;",
                "getList",
                [r],
            ) => return Ok(self.get(r)?.fields.get("list").unwrap_or(r).clone()),
            (class, "setState", [r, value])
                if class.starts_with("Leu/kanade/tachiyomi/animesource/model/AnimeFilter")
                    || class.starts_with("Leu/kanade/tachiyomi/source/model/Filter") =>
            {
                let state = self
                    .get(value)
                    .ok()
                    .and_then(|v| v.fields.get("value"))
                    .unwrap_or(value)
                    .clone();
                let picks = self.get(r)?.fields.contains_key("state");
                self.set(r, if picks { "state" } else { "value" }, state)?;
            }
            (class, name @ ("getName" | "getState"), [r])
                if class.starts_with("Leu/kanade/tachiyomi/animesource/model/AnimeFilter")
                    || class.starts_with("Leu/kanade/tachiyomi/source/model/Filter") =>
            {
                let props = self.get(r)?.fields.clone();
                if name == "getName" {
                    return props.get("name").cloned().context("missing filter name");
                }
                let state = props
                    .get("state")
                    .or_else(|| props.get("value"))
                    .context("filter state")?;
                if *state == N(0) && class.ends_with("Filter$Sort;") {
                    return Ok(N(0));
                }
                if let N(n) = state {
                    let obj = self.alloc(
                        if matches!(props.get("kind"),Some(S(k))if &**k=="CheckBox;") {
                            "Ljava/lang/Boolean;"
                        } else {
                            "Ljava/lang/Integer;"
                        },
                    )?;
                    self.set(&obj, "value", N(*n))?;
                    return Ok(obj);
                }
                return Ok(state.clone());
            }
            ("Leu/kanade/tachiyomi/animesource/model/AnimeFilterList;", "<init>", [r, array]) => {
                self.edit(r)?.items = self.copy_items(array)?
            }
            (
                "Leu/kanade/tachiyomi/animesource/model/AnimeFilter$Sort$Selection;"
                | "Leu/kanade/tachiyomi/source/model/Filter$Sort$Selection;",
                "<init>",
                [r, index, ascending],
            ) => {
                self.set(r, "index", index.clone())?;
                self.set(r, "ascending", ascending.clone())?
            }
            (
                "Leu/kanade/tachiyomi/animesource/model/AnimeFilter$Text;"
                | "Leu/kanade/tachiyomi/source/model/Filter$Text;",
                "<init>",
                [r, name, N(0), N(mask), N(0)],
            ) if mask & 2 != 0 => {
                self.set(r, "name", name.clone())?;
                self.set(r, "value", S("".into()))?;
                self.set(r, "kind", S("Text;".into()))?;
            }
            (
                "Leu/kanade/tachiyomi/animesource/model/AnimeFilter$Separator;"
                | "Leu/kanade/tachiyomi/source/model/Filter$Separator;",
                "<init>",
                [r, N(0), N(1), N(0)],
            ) => {
                self.set(r, "kind", S("Separator;".into()))?;
                self.set(r, "name", S("".into()))?;
                self.set(r, "value", N(0))?;
            }
            (class, "<init>", [r, name, value, tail @ ..])
                if class.starts_with("Leu/kanade/tachiyomi/animesource/model/AnimeFilter$")
                    || class.starts_with("Leu/kanade/tachiyomi/source/model/Filter$") =>
            {
                let kind = class.rsplit('$').next().context("bad filter")?;
                self.set(r, "kind", S(kind.into()))?;
                self.set(r, "name", name.clone())?;
                self.set(r, "value", value.clone())?;
                if matches!(kind, "Sort;" | "Select;") {
                    let state = tail.first().context("missing filter selection")?;
                    self.set(r, "state", state.clone())?
                }
            }
            (
                "Leu/kanade/tachiyomi/animesource/model/AnimeFilter$Sort$Selection;"
                | "Leu/kanade/tachiyomi/source/model/Filter$Sort$Selection;",
                "getIndex" | "getAscending",
                [r],
            ) => {
                return self
                    .get(r)?
                    .fields
                    .get(if &*m.name == "getIndex" {
                        "index"
                    } else {
                        "ascending"
                    })
                    .cloned()
                    .context("sort selection")
            }
            ("Leu/kanade/tachiyomi/source/model/FilterList;", "<init>", [r, array]) => {
                self.set(r, "list", array.clone())?;
                let class = self.get(array)?.class.clone();
                if let (Some((u, size)), Some((v, get))) = (
                    self.dex.find(&class, "size")?,
                    self.dex.find(&class, "get")?,
                ) {
                    let len = self
                        .execute(u, size, std::slice::from_ref(array), depth + 1)?
                        .num()?;
                    ensure!((0..=256).contains(&len), "filter limit");
                    for i in 0..len {
                        let item = self.execute(v, get, &[array.clone(), N(i)], depth + 1)?;
                        self.edit(r)?.items.push(item);
                    }
                } else {
                    self.edit(r)?.items = self.copy_items(array)?
                }
            }
            (
                "Leu/kanade/tachiyomi/animesource/model/AnimeFilter$Header;"
                | "Leu/kanade/tachiyomi/source/model/Filter$Header;",
                "<init>",
                [r, S(name)],
            ) => {
                self.set(r, "name", S(name.clone()))?;
                self.set(r, "kind", S("Header;".into()))?;
                self.set(r, "value", N(0))?
            }
            _ => return self.extension(m, args, depth),
        }
        Ok(N(0))
    }
}
