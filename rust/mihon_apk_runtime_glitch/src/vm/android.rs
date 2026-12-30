use super::*;

impl Vm<'_> {
    pub(super) fn android(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        if let Some(value) = self.webview(m, args, depth)? {
            return Ok(value);
        }
        let class = &*m.class;
        match (class, &*m.name, args) {
            (c, "getKey" | "getTitle" | "getSummary" | "getEntries" | "getEntryValues", [r])
                if self.preference(c) =>
            {
                return self.nullable(r, &m.name.replacen('g', "s", 1))
            }
            (c, "findIndexOfValue", [r, value]) if self.preference(c) => {
                let wanted = value.text().ok();
                let keys = self.nullable(r, "setEntryValues")?;
                let at = match keys {
                    N(0) => None,
                    keys => self
                        .get(&keys)?
                        .items
                        .iter()
                        .position(|v| v.text().ok() == wanted),
                };
                return Ok(N(at.map_or(-1, |i| i as i64)));
            }
            ("Landroid/widget/Toast;", "makeText", [_, S(text), N(_)]) => {
                ensure!(text.len() <= 4096, "message limit");
                return self.object(class, "text", S(text.clone()));
            }
            ("Landroid/widget/Toast;", "show", [message]) => {
                let text = self.field(message, "text", "message")?.clone();
                self.pin();
                self.cache.insert("android.widget.Toast".to_string(), text);
            }
            ("Landroidx/preference/PreferenceScreen;", "addPreference", [screen, setting]) => {
                ensure!(
                    self.get(screen)?.items.len() < self.room(4096),
                    "preference limit"
                );
                self.edit(screen)?.items.push(setting.clone());
                return Ok(N(1));
            }
            (c, key, [r, v]) if self.preference(c) => {
                ensure!(
                    matches!(
                        key,
                        "<init>"
                            | "setEnabled"
                            | "setTitle"
                            | "setKey"
                            | "setSummary"
                            | "setVisible"
                            | "setValue"
                            | "setValues"
                            | "setText"
                            | "setSummaryOn"
                            | "setSummaryOff"
                            | "setDefaultValue"
                            | "setEntries"
                            | "setEntryValues"
                            | "setDialogMessage"
                            | "setDialogTitle"
                            | "setOnPreferenceChangeListener"
                            | "setOnPreferenceClickListener"
                            | "setOnBindEditTextListener"
                    ),
                    "unsupported preference property {key}"
                );
                self.set(r, key, v.clone())?
            }
            ("Landroid/content/Context;" | "Landroid/app/Application;", "getPackageName", [_]) => {
                return Ok(S(self
                    .host
                    .and_then(|h| h.package_name())
                    .context("host package unavailable")?
                    .into()))
            }
            (
                "Landroid/content/Context;" | "Landroid/app/Application;",
                "getCacheDir" | "getExternalCacheDir" | "getFilesDir",
                [_],
            ) => {
                let dir = self.object("Ljava/io/File;", "path", S(crate::store::CACHE.into()))?;
                self.set(&dir, "directory", N(1))?;
                return Ok(dir);
            }
            (
                "Landroid/preference/PreferenceManager;"
                | "Landroidx/preference/PreferenceManager;",
                "getDefaultSharedPreferences",
                [_],
            ) => {
                let package = self
                    .host
                    .and_then(|h| h.package_name())
                    .context("host package unavailable")?;
                ensure!(package.len() <= 240, "preference namespace");
                let prefs = self.alloc(crate::store::PREF)?;
                self.set(
                    &prefs,
                    "namespace",
                    S(format!("{package}_preferences").into()),
                )?;
                return Ok(prefs);
            }
            (
                "Landroid/content/Context;"
                | "Landroid/content/ContextWrapper;"
                | "Landroid/app/Application;",
                "getContentResolver",
                [_],
            ) => {
                return self.alloc("Landroid/content/ContentResolver;");
            }
            // The guest has no device name: the APK uses its own fallback, and host settings stay unexposed.
            ("Landroid/provider/Settings$Global;", "getString", [r, S(key)])
                if &**key == "device_name"
                    && &*self.get(r)?.class == "Landroid/content/ContentResolver;" =>
            {
                return Ok(N(0))
            }
            (
                "Landroid/content/Context;"
                | "Landroid/content/ContextWrapper;"
                | "Landroid/app/Application;",
                "getSharedPreferences",
                [_, S(name), N(0)],
            ) => {
                ensure!(name.len() <= 256, "preference namespace");
                let r = self.alloc(crate::store::PREF)?;
                self.set(&r, "namespace", S(name.clone()))?;
                return Ok(r);
            }
            (
                "Landroid/content/SharedPreferences;",
                "getString" | "getBoolean" | "getStringSet",
                [_, S(key), default],
            ) => {
                let Some(pref) = self.prefs.iter().find(|v| v["key"] == **key) else {
                    return Ok(default.clone());
                };
                if &*m.name == "getStringSet" {
                    let Some(values) = pref["multiSelectListPreference"]["values"].as_array()
                    else {
                        return Ok(default.clone());
                    };
                    ensure!(values.len() <= 256, "preference set limit");
                    let mut items = Vec::new();
                    for value in values {
                        let v = value.as_str().context("string preference")?;
                        self.spend(v.len(), "preference limit")?;
                        let item = S(v.into());
                        if !items.contains(&item) {
                            items.push(item);
                        }
                    }
                    return self.collection("Ljava/util/Set;", items);
                }
                if &*m.name == "getBoolean" {
                    return Ok(pref["switchPreferenceCompat"]["value"]
                        .as_bool()
                        .or_else(|| pref["checkBoxPreference"]["value"].as_bool())
                        .map(|v| N(v as i64))
                        .unwrap_or_else(|| default.clone()));
                }
                if let Some(value) = ["editTextPreference", "listPreference"]
                    .iter()
                    .find_map(|&k| pref[k]["value"].as_str())
                    .or_else(|| {
                        let list = &pref["listPreference"];
                        let index = usize::try_from(list["valueIndex"].as_u64()?).ok()?;
                        list["entryValues"].get(index)?.as_str()
                    })
                {
                    self.spend(value.len(), "preference limit")?;
                    return Ok(S(value.into()));
                }
                return Ok(default.clone());
            }
            ("Landroid/util/Log;", "v" | "d" | "i" | "w" | "e", _) => return Ok(N(0)),
            ("Landroid/graphics/Typeface;", "create", [family, N(style)]) => {
                ensure!((0..=3).contains(style), "invalid typeface style");
                let name = match family {
                    N(0) => S("DEFAULT".into()),
                    S(_) => family.clone(),
                    _ => self.field(family, "name", "typeface family").cloned()?,
                };
                let face = self.object("Landroid/graphics/Typeface;", "name", name)?;
                self.set(&face, "style", N(*style))?;
                return Ok(face);
            }
            ("Landroid/graphics/Typeface;", "getStyle", [face]) => {
                return self.nullable(face, "style")
            }
            _ => return self.extension(m, args, depth),
        }
        Ok(N(0))
    }
}

impl Vm<'_> {
    /// A setting row of any kind, the plain one included; the screen that holds them is not one.
    fn preference(&self, class: &str) -> bool {
        const ROW: &str = "Landroidx/preference/Preference;";
        class != "Landroidx/preference/PreferenceScreen;"
            && (class == ROW || self.dex.derives(class, ROW))
    }
}
