use crate::vm::{Vm, V, V::*};
use anyhow::{bail, Context, Result};
use serde_json::{json, Value};
impl Vm<'_> {
    pub fn preferences(&mut self, r: &V) -> Result<Value> {
        self.preference_screen(r, None)
    }

    pub fn preference_screen(&mut self, r: &V, change: Option<(&str, &str)>) -> Result<Value> {
        if self
            .dex
            .find(&self.get(r)?.class, "setupPreferenceScreen")?
            .is_none()
        {
            anyhow::ensure!(change.is_none(), "unknown text preference");
            return Ok(json!([]));
        }
        let screen = self.alloc("Landroidx/preference/PreferenceScreen;")?;
        self.call(r, "setupPreferenceScreen", std::slice::from_ref(&screen))?;
        if let Some((key, value)) = change {
            anyhow::ensure!(key.len() <= 256 && value.len() <= 8192, "preference size");
            let mut target = None;
            for item in &self.get(&screen)?.items {
                let object = self.get(item)?;
                if object.fields.get("setKey").and_then(|x| x.text().ok()) != Some(key) {
                    continue;
                }
                anyhow::ensure!(
                    target.is_none()
                        && &*object.class == "Landroidx/preference/EditTextPreference;"
                        && object.fields.get("setVisible") != Some(&N(0))
                        && object.fields.get("setEnabled") != Some(&N(0)),
                    "invalid text preference"
                );
                target = Some(item.clone());
            }
            let item = target.context("unknown text preference")?;
            if let Some(listener) = self
                .get(&item)?
                .fields
                .get("setOnPreferenceChangeListener")
                .cloned()
                .filter(|x| *x != N(0))
            {
                let queue = self.alloc("Ljava/util/ArrayList;")?;
                self.pin();
                self.cache
                    .insert("androidx.preference.changing".into(), queue.clone());
                self.edit(&item)?.fields.remove("setText");
                let accepted = self.call(
                    &listener,
                    "onPreferenceChange",
                    &[item.clone(), S(value.into())],
                )?;
                // A listener may store the text itself with setText and then decline: Android has kept it.
                let own = self.get(&item)?.fields.get("setText");
                anyhow::ensure!(
                    accepted.num()? != 0 || own.and_then(|text| text.text().ok()) == Some(value),
                    "preference rejected"
                );
                // Android persists accepted edits before posted callbacks run; the new text stays local to this request.
                self.cache.remove("androidx.preference.changing");
                self.set(&item, "setText", S(value.into()))?;
                self.pin();
                self.cache.insert("androidx.preference.edited".into(), item);
                for [job, scope, block] in self.copy_items(&queue)?.as_chunks::<3>().0 {
                    self.run_job(job, scope, block, 0)?;
                }
                self.dispatch_messages()?;
                if self.cache.contains_key("androidx.preference.jobFailed") {
                    return Ok(json!({"accepted":true,"refresh":false,"jobFailed":true}));
                }
                return Ok(json!({"accepted":true,"refresh":true}));
            }
            return Ok(json!({"accepted":true,"refresh":false}));
        }
        let mut out = vec![];
        for item in &self.get(&screen)?.items {
            let object = self.get(item)?;
            // A plain row holds no value, and the app has no row without one.
            if object.fields.get("setVisible") == Some(&N(0))
                || &*object.class == "Landroidx/preference/Preference;"
            {
                continue;
            }
            let field = |key: &str| {
                object
                    .fields
                    .get(key)
                    .context("missing preference property")
            };
            let key = field("setKey")?.text()?;
            let title = field("setTitle")?.text()?;
            let summary = object
                .fields
                .get("setSummary")
                .map(V::text)
                .transpose()?
                .unwrap_or_default();
            let default = object.fields.get("setDefaultValue");
            let pref = match &*object.class {
                "Landroidx/preference/ListPreference;"
                | "Landroidx/preference/MultiSelectListPreference;" => {
                    let values = |name: &str| {
                        self.get(field(name)?)?
                            .items
                            .iter()
                            .map(V::text)
                            .collect::<Result<Vec<_>>>()
                    };
                    let entries = values("setEntries")?;
                    let keys = values("setEntryValues")?;
                    if entries.is_empty() && keys.is_empty() {
                        continue;
                    }
                    anyhow::ensure!(
                        entries.len() == keys.len() && keys.len() <= 256,
                        "preference choices"
                    );
                    if object.class.ends_with("MultiSelectListPreference;") {
                        let mut selected = vec![];
                        if let Some(v) = default.filter(|v| **v != N(0)) {
                            for item in &self.get(v)?.items {
                                let key = item.text()?;
                                if keys.contains(&key) && !selected.contains(&key) {
                                    selected.push(key)
                                }
                            }
                        }
                        json!({"key":key,"multiSelectListPreference":{"title":title,"summary":summary,"values":selected,"entries":entries,"entryValues":keys}})
                    } else {
                        let index = keys
                            .iter()
                            .position(|v| Some(*v) == default.and_then(|v| v.text().ok()));
                        json!({"key":key,"listPreference":{"title":title,"summary":summary,"valueIndex":index,"entries":entries,"entryValues":keys}})
                    }
                }
                "Landroidx/preference/EditTextPreference;" => {
                    let value = default.map(V::text).transpose()?;
                    let dialog = |key: &str| {
                        object
                            .fields
                            .get(key)
                            .filter(|v| **v != N(0))
                            .map(V::text)
                            .transpose()
                    };
                    let message = dialog("setDialogMessage")?;
                    let caption = dialog("setDialogTitle")?;
                    json!({"key":key,"editTextPreference":{"title":title,"summary":summary,"value":value,"text":value,"dialogMessage":message,"dialogTitle":caption}})
                }
                "Landroidx/preference/SwitchPreferenceCompat;"
                | "Landroidx/preference/CheckBoxPreference;" => {
                    let enabled = if let Some(value) = default.filter(|d| **d != N(0)) {
                        let fields = &self.get(value)?.fields;
                        matches!(fields.get("value"), Some(N(1)))
                            || matches!(fields.get("name"),Some(S(s)) if &**s=="TRUE")
                    } else {
                        false
                    };
                    let summary = object
                        .fields
                        .get(if enabled {
                            "setSummaryOn"
                        } else {
                            "setSummaryOff"
                        })
                        .map(V::text)
                        .transpose()?
                        .unwrap_or(summary);
                    let kind = if object.class.ends_with("CheckBoxPreference;") {
                        "checkBoxPreference"
                    } else {
                        "switchPreferenceCompat"
                    };
                    json!({"key":key,(kind):{"title":title,"summary":summary,"value":enabled}})
                }
                _ => bail!("unsupported preference"),
            };
            out.push(pref)
        }
        Ok(Value::Array(out))
    }
}

impl Vm<'_> {
    pub fn filter_json(&mut self, list: &V, depth: usize, budget: &mut usize) -> Result<Value> {
        anyhow::ensure!(depth < 5, "filter depth limit");
        let mut items = vec![];
        for item in self.copy_items(list)? {
            let props = self.get(&item).context("filter object")?.fields.clone();
            let lookup = |key: &str| props.get(key).context("filter property");
            let name = lookup("name")?.text().context("filter name")?;
            *budget = budget
                .checked_sub(name.len() + 64)
                .context("filter limit")?;
            let value = lookup("value")?;
            let state = match lookup("kind")?.text()? {
                "Header;" | "Separator;" => json!(0),
                "Text;" => json!(value.text().context("filter text")?),
                "CheckBox;" => json!(value.num()? != 0),
                "TriState;" => {
                    let n = value.num()?;
                    anyhow::ensure!((0..=2).contains(&n), "tri-state range");
                    json!(n)
                }
                "Group;" => self.filter_json(value, depth + 1, budget)?,
                "Sort;" if *lookup("state")? == N(0) => Value::Null,
                "Sort;" => {
                    let obj = self.get(lookup("state")?)?;
                    json!({"index":obj.fields.get("index").context("sort index")?.num()?,"ascending":obj.fields.get("ascending").context("sort order")?.num()?!=0})
                }
                "Select;" => json!(lookup("state")?.num()?),
                _ => bail!("unsupported filter"),
            };
            let mut field = json!({"name":name,"state":state});
            if lookup("kind")?.text()? == "TriState;" {
                field["included"] = json!(value.num()? == 1);
                field["excluded"] = json!(value.num()? == 2);
                field["ignored"] = json!(value.num()? == 0);
            }
            if props.contains_key("state") {
                let mut values = vec![];
                for v in self.copy_items(value)? {
                    let label = if matches!(v, R(_)) {
                        self.call(&v, "toString", &[])?
                    } else {
                        v
                    };
                    let text = label.text()?;
                    *budget = budget.checked_sub(text.len() + 4).context("filter limit")?;
                    values.push(text.to_owned())
                }
                field["values"] = json!(values)
            }
            items.push(field)
        }
        Ok(Value::Array(items))
    }
}

impl Vm<'_> {
    pub fn apply_filters(&mut self, list: &V, updates: &Value, depth: usize) -> Result<()> {
        if updates.is_null() {
            return Ok(());
        }
        let updates = updates.as_array().context("expected filter list")?;
        anyhow::ensure!(depth < 5 && updates.len() <= 128, "filter limit");
        for change in updates {
            let name = change["name"].as_str().context("filter name")?;
            let mut matches = self.get(list)?.items.iter().filter(|item| {
                self.get(item)
                    .ok()
                    .and_then(|o| o.fields.get("name"))
                    .and_then(|v| v.text().ok())
                    == Some(name)
            });
            let item = matches.next().context("unknown filter")?.clone();
            anyhow::ensure!(matches.next().is_none(), "ambiguous filter");
            let fields = &self.get(&item)?.fields;
            let kind = fields.get("kind").context("filter kind")?.text()?;
            let value = fields.get("value").context("filter value")?.clone();
            let index = |n: &Value, max: usize| -> Result<V> {
                let i = n.as_u64().context("filter index")?;
                anyhow::ensure!(i < max as u64, "filter index out of bounds");
                Ok(N(i as i64))
            };
            let boolean =
                |v: &Value| -> Result<V> { Ok(N(v.as_bool().context("checkbox")? as i64)) };
            match (kind, change["type"].as_str()) {
                ("Group;", Some("GroupFilter")) => {
                    self.apply_filters(&value, &change["stateList"], depth + 1)?
                }
                ("Text;", Some("TextFilter")) => {
                    let v = change["stateString"].as_str().context("expected text")?;
                    anyhow::ensure!(v.len() < 16384, "filter text");
                    self.set(&item, "value", S(v.into()))?;
                }
                ("CheckBox;", Some("CheckBoxFilter")) => {
                    self.set(&item, "value", boolean(&change["stateBoolean"])?)?
                }
                ("TriState;", Some("TriStateFilter")) => {
                    self.set(&item, "value", index(&change["stateInt"], 3)?)?
                }
                ("Select;", Some("SelectFilter")) => {
                    let state = index(&change["stateInt"], self.get(&value)?.items.len())?;
                    self.set(&item, "state", state)?
                }
                ("Sort;", Some("SortFilter")) => {
                    let sort = &change["stateSort"];
                    let mut state = fields.get("state").context("sort state")?.clone();
                    if state == N(0) {
                        state =
                            self.alloc(if self.get(list)?.class.ends_with("AnimeFilterList;") {
                                "Leu/kanade/tachiyomi/animesource/model/AnimeFilter$Sort$Selection;"
                            } else {
                                "Leu/kanade/tachiyomi/source/model/Filter$Sort$Selection;"
                            })?;
                        self.set(&item, "state", state.clone())?;
                    }
                    let i = index(&sort["index"], self.get(&value)?.items.len())?;
                    self.set(&state, "index", i)?;
                    self.set(&state, "ascending", boolean(&sort["ascending"])?)?
                }
                _ => bail!("unsupported filter change"),
            }
        }
        Ok(())
    }
}
