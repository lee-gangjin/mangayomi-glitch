use super::*;

impl Vm<'_> {
    pub(super) fn extension(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            (HTTP | ANIME | PARSED | PARSED_ANIME, name @ ("fetchPopularManga" | "fetchPopularAnime" | "fetchLatestUpdates"), [source, page]) => {
                let entry = match name {
                    "fetchPopularManga" => "getPopularManga",
                    "fetchPopularAnime" => "getPopularAnime",
                    _ => "getLatestUpdates",
                };
                let value = self.source_default(source, entry, &[page.clone(), N(0)])?;
                return self.collection("Lrx/Observable;", vec![value]);
            }
            (class, key @ ("isIncluded" | "isExcluded" | "isIgnored"), [r])
                if class.ends_with("Filter$TriState;") =>
            {
                let n = self.field(r, "value", "tri-state")?.num()?;
                return Ok(N((n
                    == match key {
                        "isIncluded" => 1,
                        "isExcluded" => 2,
                        _ => 0,
                    }) as i64));
            }
            (class, "getValues", [r])
                if class.ends_with("Filter$Select;") || class.ends_with("Filter$Sort;") =>
            {
                return self.field(r, "value", "filter options").cloned();
            }
            ("Leu/kanade/tachiyomi/AppInfo;", "getVersionName", [_]) => {
                return Ok(S(env!("CARGO_PKG_VERSION").into()))
            }
            (ty, "getContext", [_]) if self.dex.derives(ty, "Landroidx/preference/Preference;") => {
                return self.alloc("Landroid/content/Context;")
            }
            (HTTP | ANIME | PARSED | PARSED_ANIME, "getNetwork", [_]) => {
                return self.alloc("Leu/kanade/tachiyomi/network/NetworkHelper;")
            }
            (
                "Leu/kanade/tachiyomi/network/NetworkHelper;",
                "getClient" | "getCloudflareClient",
                [_],
            ) => return self.alloc("Lokhttp3/OkHttpClient;"),
            ("Luy/kohesive/injekt/InjektKt;", "getInjekt", []) => {
                return self.alloc("Luy/kohesive/injekt/api/InjektScope;")
            }
            ("Luy/kohesive/injekt/api/FullTypeReference;", "<init>", [_]) => (),
            (
                "Luy/kohesive/injekt/api/FullTypeReference;"
                | "Luy/kohesive/injekt/api/TypeReference;",
                "getType",
                [r],
            ) => return Ok(r.clone()),
            ("Luy/kohesive/injekt/api/InjektFactory;", "getInstance", [_, _]) => {
                return self.alloc("Luy/kohesive/injekt/api/InjektScope;")
            }
            (HTTP | ANIME | PARSED | PARSED_ANIME, "headersBuilder", [_]) => {
                return self.alloc("Lokhttp3/Headers$Builder;")
            }
            (HTTP | ANIME | PARSED | PARSED_ANIME, "getVersionId", [_]) => return Ok(N(1)),
            (HTTP | ANIME | PARSED | PARSED_ANIME, "getId", [r]) => {
                return Ok(N(self.source_id(r)?))
            }
            (ANIME | HTTP | PARSED | PARSED_ANIME, "setUrlWithoutDomain", [_, model, S(link)]) => {
                let url = if let Ok(parsed) = url::Url::parse(link) {
                    let path =
                        percent_encoding::percent_decode_str(&parsed[url::Position::BeforePath..])
                            .decode_utf8_lossy();
                    ensure!(!path.chars().any(char::is_control), "invalid URL");
                    self.spend(path.len(), "URL limit")?;
                    S(path.into_owned().into())
                } else {
                    S(link.clone())
                };
                self.set(model, "url", url)?;
            }
            ("Leu/kanade/tachiyomi/source/Source;", "getFilterList", [_]) => {
                return self.alloc("Leu/kanade/tachiyomi/source/model/FilterList;")
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }

    /// The ID Mihon derives from the name, language and version, worked out on the first read and kept.
    pub(crate) fn source_id(&mut self, source: &V) -> Result<i64> {
        use md5::{Digest, Md5};
        if let Some(N(id)) = self.get(source)?.fields.get("inheritedSourceId") {
            return Ok(*id);
        }
        let class = self.get(source)?.class.clone();
        let name = self.call(source, "getName", &[])?;
        let lang = self.call(source, "getLang", &[])?;
        let version = if self.dex.find(&class, "getVersionId")?.is_some() {
            self.call(source, "getVersionId", &[])?.num()?
        } else {
            1
        };
        let key = format!("{}/{}/{version}", name.text()?.to_lowercase(), lang.text()?);
        let id = i64::from_be_bytes(Md5::digest(key.as_bytes())[..8].try_into()?) & i64::MAX;
        self.set(source, "inheritedSourceId", N(id))?;
        Ok(id)
    }
}
