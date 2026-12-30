use super::*;

/// What a video holds after its address and title, in the order its constructor takes them.
const VIDEO_PARTS: [&str; 13] = [
    "resolution",
    "bitrate",
    "headers",
    "preferred",
    "subtitleTracks",
    "audioTracks",
    "timestamps",
    "mpvArgs",
    "ffmpegVideoArgs",
    "ffmpegStreamArgs",
    "internalData",
    "initialized",
    "memo",
];

impl Vm<'_> {
    pub(super) fn source_models(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            (
                MANGA | SANIME,
                "getThumbnail_url" | "getBanner" | "getArtist" | "getAuthor" | "getStatus"
                | "getContentRating" | "getDescription" | "getGenre" | "getGenres"
                | "getReadingMode" | "getInitialized" | "getFetch_type" | "getSeason_number"
                | "getBackground_url",
                [r],
            ) => {
                let key = m.name[3..4].to_lowercase() + &m.name[4..];
                return self.nullable(r, key.as_str());
            }
            (
                "Leu/kanade/tachiyomi/animesource/model/TimeStamp;",
                "<init>",
                [r, start, _, end, _, name, kind],
            ) => {
                for (key, value) in [
                    ("start", start),
                    ("end", end),
                    ("name", name),
                    ("type", kind),
                ] {
                    self.set(r, key, value.clone())?;
                }
            }
            (MANGA, "getTrackers", [_]) => return self.alloc("Ljava/util/Map;"),
            (MANGA, "getUpdate_strategy", [r]) => {
                if let Some(v) = self.get(r)?.fields.get("setUpdate_strategy") {
                    return Ok(v.clone());
                }
                let value = self.object(
                    "Leu/kanade/tachiyomi/source/model/UpdateStrategy;",
                    "name",
                    S("ALWAYS_UPDATE".into()),
                )?;
                self.set(&value, "ordinal", N(0))?;
                return Ok(value);
            }
            (
                CHAPTER,
                "getChapter_number" | "getDate_upload" | "getScanlator" | "getThumbnail",
                [r],
            ) => {
                let key = &m.name[3..];
                let key = key[..1].to_lowercase() + &key[1..];
                return Ok(self.get(r)?.fields.get(key.as_str()).cloned().unwrap_or(N(
                    if &*m.name == "getChapter_number" {
                        (-1f32).to_bits() as i64
                    } else {
                        0
                    },
                )));
            }
            (CHAPTER | MANGA | SANIME | EPISODE, "getMemo", [r]) => {
                if let Some(value) = self.get(r)?.fields.get("setMemo") {
                    return Ok(value.clone());
                }
                return self.json_element(serde_json::json!({}));
            }
            (CHAPTER, "getName", [r]) => {
                return Ok(self
                    .get(r)?
                    .fields
                    .get("name")
                    .cloned()
                    .unwrap_or_else(|| S("".into())))
            }
            (MANGA | SANIME, "setInitialized", [r, v]) => self.set(r, "initialized", v.clone())?,
            (MANGA | SANIME, "setMemo" | "setUpdate_strategy", [r, v]) => {
                self.set(r, &m.name, v.clone())?
            }
            ("Leu/kanade/tachiyomi/source/model/UpdateStrategy;", "values", []) => {
                let arr = self.alloc("[Leu/kanade/tachiyomi/source/model/UpdateStrategy;")?;
                for (i, key) in ["ALWAYS_UPDATE", "ONLY_FETCH_ONCE"].iter().enumerate() {
                    let obj = self.object(class, "name", S((*key).into()))?;
                    self.set(&obj, "ordinal", N(i as i64))?;
                    self.edit(&arr)?.items.push(obj)
                }
                return Ok(arr);
            }
            ("Leu/kanade/tachiyomi/source/model/UpdateStrategy;", "ordinal", [r]) => {
                let v = self.field(r, "name", "missing strategy")?.text()?;
                return Ok(N((v == "ONLY_FETCH_ONCE") as i64));
            }
            (
                "Leu/kanade/tachiyomi/source/model/SMangaUpdate;"
                | "Leu/kanade/tachiyomi/animesource/model/SAnimeEpisodeUpdate;"
                | "Leu/kanade/tachiyomi/animesource/model/SAnimeSeasonUpdate;",
                "<init>",
                [r, manga, chapters],
            ) => {
                self.set(r, "manga", manga.clone())?;
                self.set(r, "chapters", chapters.clone())?;
            }
            (CHAPTER | EPISODE, "setMemo", [r, value]) => self.set(r, "setMemo", value.clone())?,
            (EPISODE, "getEpisode_number", [r]) => {
                return Ok(self
                    .get(r)?
                    .fields
                    .get("episode_number")
                    .cloned()
                    .unwrap_or(N((-1f32).to_bits() as i64)))
            }
            (
                "Leu/kanade/tachiyomi/animesource/model/Hoster;",
                "<init>",
                [r, url, name, list, data, lazy, tail @ ..],
            ) => {
                let memo = match tail {
                    [] | [N(_), N(0)] => &N(0),
                    [v] | [v, N(_), N(0)] => v,
                    _ => bail!("unsupported hoster arguments"),
                };
                for (k, v) in [
                    ("getMemo", memo),
                    ("getHosterUrl", url),
                    ("getHosterName", name),
                    ("getVideoList", list),
                    ("getInternalData", data),
                    ("getLazy", lazy),
                ] {
                    self.set(r, k, v.clone())?;
                }
            }
            ("Leu/kanade/tachiyomi/animesource/model/Hoster;", name, [r])
                if name.starts_with("get") =>
            {
                return self.field(r, name, "hoster property").cloned()
            }
            (EPISODE, "getScanlator" | "getName" | "getPreview_url" | "getSummary", [r]) => {
                let key = m.name[3..4].to_lowercase() + &m.name[4..];
                return self.nullable(r, key.as_str());
            }
            (
                "Leu/kanade/tachiyomi/animesource/model/AnimesPage;",
                "getAnimes" | "getHasNextPage",
                [r],
            ) => {
                let key = if &*m.name == "getAnimes" {
                    "animes"
                } else {
                    "hasNextPage"
                };
                return self.field(r, key, "page field").cloned();
            }
            (
                "Leu/kanade/tachiyomi/animesource/model/Hoster$Companion;",
                "toHosterList",
                [_, videos],
            ) => {
                let hoster = self.object(
                    "Leu/kanade/tachiyomi/animesource/model/Hoster;",
                    "getVideoList",
                    videos.clone(),
                )?;
                self.set(&hoster, "getHosterName", S("".into()))?;
                self.set(&hoster, "getHosterUrl", S("".into()))?;
                self.set(&hoster, "getLazy", N(0))?;
                self.set(&hoster, "getInternalData", N(0))?;
                let list = self.alloc("Ljava/util/List;")?;
                self.edit(&list)?.items.push(hoster);
                return Ok(list);
            }
            ("Leu/kanade/tachiyomi/source/model/Page;", "setMusicKey", [page, v]) => {
                self.set(page, "musicKey", v.clone())?
            }
            ("Leu/kanade/tachiyomi/source/model/SManga$Companion;", "create", [_]) => {
                return self.alloc(MANGA)
            }
            ("Leu/kanade/tachiyomi/source/model/SChapter$Companion;", "create", [_]) => {
                return self.alloc(CHAPTER)
            }
            ("Leu/kanade/tachiyomi/animesource/model/SAnime$Companion;", "create", [_]) => {
                return self.alloc(SANIME)
            }
            ("Leu/kanade/tachiyomi/animesource/model/SEpisode$Companion;", "create", [_]) => {
                return self.alloc(EPISODE)
            }
            (MANGA | SANIME, "getTitle", [r]) => {
                return Ok(self
                    .get(r)?
                    .fields
                    .get("title")
                    .cloned()
                    .unwrap_or(S("".into())))
            }
            (MANGA | CHAPTER | SANIME | EPISODE, "getUrl", [r]) => {
                return self.field(r, "url", "missing URL").cloned()
            }
            (MANGA | CHAPTER | SANIME | EPISODE, name, [r, v, ..])
                if matches!(
                    name,
                    "setTitle"
                        | "setDescription"
                        | "setUrl"
                        | "setName"
                        | "setThumbnail_url"
                        | "setDate_upload"
                        | "setStatus"
                        | "setArtist"
                        | "setAuthor"
                        | "setGenre"
                        | "setFetch_type"
                        | "setBackground_url"
                        | "setSeason_number"
                        | "setEpisode_number"
                        | "setChapter_number"
                        | "setSummary"
                        | "setVisible"
                        | "setSummaryOn"
                        | "setSummaryOff"
                        | "setFillermark"
                        | "setPreview_url"
                        | "setScanlator"
                ) =>
            {
                let key = name[3..4].to_lowercase() + &name[4..];
                self.set(r, &key, v.clone())?;
            }
            ("Leu/kanade/tachiyomi/animesource/model/AnimesPage;", "<init>", [r, list, next]) => {
                self.set(r, "animes", list.clone())?;
                self.set(r, "hasNextPage", next.clone())?;
            }
            (TRACK, "<init>", [r, S(url), S(lang)]) => {
                ensure!(url.len() <= 16384 && lang.len() <= 256, "track length");
                self.set(r, "url", S(url.clone()))?;
                self.set(r, "lang", S(lang.clone()))?;
            }
            (TRACK, "copy$default", [r, url, lang, N(mask), _]) => {
                let copy = self.with_fields(TRACK, r)?;
                for (bit, key, value) in [(1, "url", url), (2, "lang", lang)] {
                    if mask & bit == 0 {
                        ensure!(value.text()?.len() <= 16384, "track length");
                        self.set(&copy, key, value.clone())?;
                    }
                }
                return Ok(copy);
            }
            (TRACK, name @ ("getUrl" | "component1" | "getLang" | "component2"), [r]) => {
                let key = if matches!(name, "getUrl" | "component1") {
                    "url"
                } else {
                    "lang"
                };
                return self.field(r, key, "missing track property").cloned();
            }
            (VIDEO, "<init>", [r, S(url), S(title), link, tail @ ..]) if tail.len() <= 6 => {
                let masked = m.shorty.as_ref().is_some_and(|s| s.ends_with("IL"));
                let rest = if masked {
                    tail.get(..tail.len().checked_sub(2).context("video mask")?)
                        .context("video mask")?
                } else {
                    tail
                };
                let target = if *link == N(0) {
                    url.clone()
                } else {
                    link.text()?.into()
                };
                self.set(r, "videoUrl", S(target))?;
                self.set(r, "videoTitle", S(title.clone()))?;
                self.set(r, "url", S(url.clone()))?;
                self.set(r, "quality", S(title.clone()))?;
                if let Some(h) = rest.get(usize::from(rest.len() == 2)) {
                    self.set(r, "headers", h.clone())?
                }
                for (i, key) in ["subtitleTracks", "audioTracks"].iter().enumerate() {
                    let list = if rest.len() >= 3 && rest[i + 1] != N(0) {
                        rest[i + 1].clone()
                    } else {
                        self.alloc("Ljava/util/List;")?
                    };
                    self.set(r, key, list)?;
                }
            }
            (VIDEO, "<init>", [r, url, title, extra @ ..]) if (12..=15).contains(&extra.len()) => {
                let fields = 12 + extra.len() % 2;
                let mask = extra.get(fields).map_or(Ok(0), V::num)?;
                for (bit, value, keys) in [
                    (1, url, ["videoUrl", "url"]),
                    (2, title, ["videoTitle", "quality"]),
                ] {
                    let text = if mask & bit == 0 { value.text()? } else { "" };
                    let text = S(text.into());
                    for key in keys {
                        self.set(r, key, text.clone())?;
                    }
                }
                for (i, name) in VIDEO_PARTS.iter().take(fields).enumerate() {
                    let v = if mask & (1 << (i + 2)) == 0 {
                        extra[i].clone()
                    } else if (4..=9).contains(&i) {
                        self.alloc("Ljava/util/List;")?
                    } else {
                        N(0)
                    };
                    self.set(r, name, v)?;
                }
            }
            (VIDEO, "copy$default", [r, url, title, parts @ .., N(mask), _])
                if parts.len() == 12 =>
            {
                let copy = self.alloc(VIDEO)?;
                self.edit(&copy)?.fields = self.get(r)?.fields.clone();
                let given = [("videoUrl", url), ("videoTitle", title)];
                let parts = VIDEO_PARTS.into_iter().zip(parts);
                for (i, (key, value)) in given.into_iter().chain(parts).enumerate() {
                    if mask >> i & 1 == 0 {
                        self.set(&copy, key, value.clone())?;
                    }
                }
                for (old, key) in [("url", "videoUrl"), ("quality", "videoTitle")] {
                    let value = self.field(&copy, key, "video text")?.clone();
                    self.set(&copy, old, value)?;
                }
                return Ok(copy);
            }
            (VIDEO, "setVideoUrl", [r, v]) => self.set(r, "videoUrl", v.clone())?,
            (VIDEO, name, [r]) if name.starts_with("get") && name.len() > 3 && name.is_ascii() => {
                let key = name[3..4].to_lowercase() + &name[4..];
                return self
                    .get(r)?
                    .fields
                    .get(key.as_str())
                    .cloned()
                    .context("unknown video property");
            }
            (
                "Leu/kanade/tachiyomi/source/model/Page;",
                name @ ("getIndex" | "getUrl" | "getImageUrl" | "getMusicKey"),
                [r],
            ) => {
                let field = match name {
                    "getIndex" => "index",
                    "getUrl" => "url",
                    "getImageUrl" => "imageUrl",
                    _ => "musicKey",
                };
                return self.nullable(r, field);
            }
            ("Leu/kanade/tachiyomi/source/model/MangasPage;", "<init>", [r, list, next]) => {
                self.set(r, "mangas", list.clone())?;
                self.set(r, "hasNextPage", next.clone())?;
            }
            (
                "Leu/kanade/tachiyomi/source/model/Page;",
                "<init>",
                [r, index, url, image, N(0), defaults @ ..],
            ) if matches!(defaults, [] | [N(_), N(0)]) => {
                // Kotlin marks each argument left to its default: the URL is empty and the image unknown.
                let left = defaults.first().map_or(Ok(0), V::num)?;
                self.set(r, "index", index.clone())?;
                self.set(
                    r,
                    "url",
                    if left & 2 != 0 {
                        S("".into())
                    } else {
                        url.clone()
                    },
                )?;
                self.set(
                    r,
                    "imageUrl",
                    if left & 4 != 0 { N(0) } else { image.clone() },
                )?;
            }
            (EPISODE, "getDate_upload", [r]) => return self.nullable(r, "date_upload"),
            _ => return self.extension(m, args, depth),
        }
        Ok(N(0))
    }
}
