use crate::apk::{u16at, u32at};
use crate::vm::V;
use anyhow::{bail, ensure, Context, Result};
use std::{collections::HashMap, sync::Arc};

type Text = Arc<str>;
#[derive(Clone)]
pub struct Member {
    pub class: Text,
    pub name: Text,
    pub key: Text,
    pub code: Option<usize>,
    pub shorty: Option<Text>,
}
impl Member {
    pub(crate) fn host(class: impl Into<Text>, name: impl Into<Text>) -> Self {
        Self {
            key: Default::default(),
            class: class.into(),
            name: name.into(),
            code: None,
            shorty: None,
        }
    }
    /// The same call under another name of its class.
    pub(crate) fn named(&self, name: &str) -> Self {
        Self {
            name: name.into(),
            ..self.under(&self.class)
        }
    }
    /// The same call as a class it is inherited from answers it.
    pub(crate) fn under(&self, class: &str) -> Self {
        Self {
            class: class.into(),
            name: self.name.clone(),
            key: self.key.clone(),
            code: None,
            shorty: self.shorty.clone(),
        }
    }
}
pub struct Dex {
    pub data: Vec<u8>,
    pub strings: Vec<Text>,
    pub types: Vec<Text>,
    pub fields: Vec<Member>,
    /// Classes with static fields, and the values the file itself gives them.
    pub default_statics: HashMap<Text, Vec<(Text, V)>>,
    pub public_fields: HashMap<Text, Vec<Text>>,
    pub methods: Vec<Member>,
    pub bridges: std::collections::HashSet<usize>,
    pub(crate) javascript: std::collections::HashSet<usize>,
    pub(crate) bodies: HashMap<Text, HashMap<Text, Vec<usize>>>,
}
fn uleb(b: &[u8], p: &mut usize) -> Result<usize> {
    let mut value = 0;
    for shift in (0..=28).step_by(7) {
        let byte = *b.get(*p).context("short ULEB")? as usize;
        *p += 1;
        ensure!(shift != 28 || byte < 16, "oversize ULEB");
        value |= (byte & 127) << shift;
        if byte < 128 {
            return Ok(value);
        }
    }
    bail!("invalid ULEB")
}
fn table(b: &[u8], p: usize, size: usize) -> Result<impl Iterator<Item = usize>> {
    let count = u32at(b, p)?;
    let start = u32at(b, p + 4)?;
    ensure!(
        count <= 65536 && start <= b.len() && size * count <= b.len() - start,
        "invalid DEX table"
    );
    Ok((0..count).map(move |i| start + size * i))
}
fn javascript_methods(b: &[u8], directory: usize, types: &[Text], budget: &mut usize) -> Result<std::collections::HashSet<usize>> {
    let mut found = std::collections::HashSet::new();
    if directory == 0 { return Ok(found); }
    let fields = u32at(b, directory + 4)?;
    let methods = u32at(b, directory + 8)?;
    ensure!(fields <= 65536 && methods <= 65536, "annotation directory limit");
    *budget = budget.checked_sub(methods).context("annotation budget")?;
    let start = directory + 16 + fields * 8;
    for n in 0..methods {
        let method = u32at(b, start + n * 8)?;
        let set = u32at(b, start + n * 8 + 4)?;
        if set == 0 { continue; }
        let count = u32at(b, set)?;
        ensure!(count <= 256, "annotation set limit");
        *budget = budget.checked_sub(count).context("annotation budget")?;
        for a in 0..count {
            let annotation = u32at(b, set + 4 + a * 4)?;
            let visibility = *b.get(annotation).context("annotation visibility")?;
            let mut p = annotation + 1;
            let ty = types.get(uleb(b, &mut p)?).context("annotation type")?;
            if visibility == 1 && &**ty == "Landroid/webkit/JavascriptInterface;" {
                ensure!(uleb(b, &mut p)? == 0, "JavascriptInterface annotation elements");
                found.insert(method);
            }
        }
    }
    Ok(found)
}

/// The `encoded_array` a class starts its static fields with.
fn static_values(b: &[u8], mut p: usize, strings: &[Text]) -> Result<Vec<Option<V>>> {
    let mut out = vec![];
    for _ in 0..uleb(b, &mut p)? {
        let head = *b.get(p).context("short static value")?;
        let (kind, arg) = (head & 31, (head >> 5) as usize);
        p += 1;
        let size = match kind {
            0x1e | 0x1f => 0,
            0x00 | 0x02 | 0x03 | 0x04 | 0x06 | 0x10..=0x1b => arg + 1,
            _ => break,
        };
        let bytes = b.get(p..p + size).context("short static value")?;
        p += size;
        let bits = bytes.iter().rev().fold(0u64, |n, b| n << 8 | *b as u64);
        let unused = 64 - 8 * size as u32;
        out.push(match kind {
            0x1e => None,
            0x1f => Some(V::N(arg as i64)),
            0x03 => Some(V::N(bits as i64)),
            0x00 | 0x02 | 0x04 | 0x06 => Some(V::N((bits << unused) as i64 >> unused)),
            0x10 => Some(V::N((bits << unused >> 32) as i64)),
            0x11 => Some(V::N((bits << unused) as i64)),
            0x17 => Some(V::S(
                strings
                    .get(bits as usize)
                    .context("bad static string")?
                    .clone(),
            )),
            _ => None,
        });
    }
    Ok(out)
}
fn modified_utf8(data: &[u8], length: usize) -> Result<String> {
    let mut units = Vec::new();
    let mut it = data.iter().copied();
    while let Some(lead) = it.next() {
        let (mut value, n) = match lead {
            1..=127 => (lead as u16, 0),
            0xc0..=0xdf => ((lead & 31) as u16, 1),
            0xe0..=0xef => ((lead & 15) as u16, 2),
            _ => bail!("bad string lead"),
        };
        for _ in 0..n {
            let byte = it.next().context("short string unit")?;
            ensure!(byte & 0xc0 == 0x80, "bad continuation");
            value = (value << 6) | (byte & 63) as u16;
        }
        ensure!(
            n == 0 || n == 1 && (value == 0 || value >= 128) || n == 2 && value >= 2048,
            "overlong string"
        );
        units.push(value)
    }
    ensure!(units.len() == length, "bad string length");
    Ok(String::from_utf16(&units)?)
}
impl Dex {
    pub fn handler(
        &self,
        code: usize,
        size: usize,
        addr: usize,
        catches: impl Fn(&str) -> bool,
    ) -> Result<Option<usize>> {
        let b = &self.data;
        let count = u16at(b, code + 6)?;
        ensure!(count <= 256, "try count limit");
        let start = code + 16 + size.next_multiple_of(2) * 2;
        for i in 0..count {
            let p = start + i * 8;
            let begin = u32at(b, p)?;
            if addr < begin || addr - begin >= u16at(b, p + 4)? {
                continue;
            }
            let mut pos = start + count * 8 + u16at(b, p + 6)?;
            let len = *b.get(pos).context("bad catch")?;
            ensure!(len < 128, "large catch clause");
            pos += 1;
            let n = ((len << 1) as i8) >> 1;
            for _ in 0..n.unsigned_abs() {
                let class = self.types.get(uleb(b, &mut pos)?).context("catch type")?;
                let target = uleb(b, &mut pos)?;
                if catches(class) {
                    return Ok(Some(target));
                }
            }
            if n <= 0 {
                return Ok(Some(uleb(b, &mut pos)?));
            }
        }
        Ok(None)
    }
    pub fn parse(data: Vec<u8>) -> Result<Self> {
        let b = &data[..];
        ensure!(
            b.len() >= 112
                && b.starts_with(b"dex\n")
                && matches!(
                    &b[4..8],
                    b"035\0" | b"037\0" | b"038\0" | b"039\0" | b"040\0"
                )
                && u32at(b, 32)? == b.len()
                && u32at(b, 40)? == 0x12345678,
            "invalid DEX header"
        );
        let mut strings = vec![];
        let mut bytes = 0;
        for i in table(b, 56, 4)? {
            let mut p = u32at(b, i)?;
            let len = uleb(b, &mut p)?;
            let tail = &b[p..];
            let end = tail
                .iter()
                .take(65536)
                .position(|&x| x == 0)
                .context("bad DEX string")?;
            bytes += end;
            ensure!(bytes <= 8 << 20, "string limit");
            strings.push(Text::from(modified_utf8(&tail[..end], len)?))
        }
        let string =
            |i| -> Result<Text> { Ok(strings.get(u32at(b, i)?).context("invalid name")?.clone()) };
        let types = table(b, 64, 4)?.map(string).collect::<Result<Vec<_>>>()?;
        let protos = table(b, 72, 12)?.map(string).collect::<Result<Vec<_>>>()?;
        let members = |p| -> Result<Vec<Member>> {
            table(b, p, 8)?
                .map(|i| {
                    let class = types.get(u16at(b, i)?).context("invalid owner")?.clone();
                    let name = string(i + 4)?;
                    Ok(Member {
                        key: if p == 80 {
                            format!("{class}:{name}").into()
                        } else {
                            Text::default()
                        },
                        class,
                        name,
                        code: None,
                        shorty: if p == 88 {
                            Some(
                                protos
                                    .get(u16at(b, i + 2)?)
                                    .context("bad prototype")?
                                    .clone(),
                            )
                        } else {
                            None
                        },
                    })
                })
                .collect()
        };
        let fields = members(80)?;
        let mut default_statics: HashMap<Text, Vec<(Text, V)>> = HashMap::new();
        let mut public_fields: HashMap<Text, Vec<Text>> = HashMap::new();
        let mut methods = members(88)?;
        let mut bridges = std::collections::HashSet::new();
        let mut javascript = std::collections::HashSet::new();
        let mut annotation_budget = 262144usize;
        let mut remaining = 262144usize;
        for i in table(b, 96, 32)? {
            let owner = types.get(u32at(b, i)?).context("bad class")?;
            let annotated = javascript_methods(b, u32at(b, i + 20)?, &types, &mut annotation_budget)?;
            let mut p = u32at(b, i + 24)?;
            if p == 0 {
                continue;
            }
            let counts = [
                uleb(b, &mut p)?,
                uleb(b, &mut p)?,
                uleb(b, &mut p)?,
                uleb(b, &mut p)?,
            ];
            let given = match u32at(b, i + 28)? {
                0 => vec![],
                at => static_values(b, at, &strings)?,
            };
            let mut given = given.into_iter();
            if counts[0] > 0 {
                default_statics.insert(owner.clone(), vec![]);
            }
            for (kind, n) in counts.into_iter().enumerate() {
                remaining = remaining.checked_sub(n).context("class data limit")?;
                let mut idx = 0usize;
                for _ in 0..n {
                    idx = idx
                        .checked_add(uleb(b, &mut p)?)
                        .context("member index overflow")?;
                    let access = uleb(b, &mut p)?;
                    if kind < 2 {
                        let f = fields.get(idx).context("bad field index")?;
                        ensure!(&f.class == owner, "wrong field owner");
                        if let Some(value) = given.next().flatten().filter(|_| kind == 0) {
                            let known = default_statics.entry(owner.clone()).or_default();
                            known.push((f.name.clone(), value));
                        }
                        if access & 1 != 0 {
                            public_fields
                                .entry(owner.clone())
                                .or_default()
                                .push(f.name.clone());
                        }
                        continue;
                    }
                    let method = methods.get_mut(idx).context("bad method")?;
                    let code = uleb(b, &mut p)?;
                    ensure!(
                        method.class == *owner && method.code.is_none() && code < b.len(),
                        "bad method definition"
                    );
                    ensure!(access & 0x100 == 0, "unsupported native method");
                    if access & 1 != 0 && access & 8 == 0 && code != 0 && annotated.contains(&idx) {
                        javascript.insert(idx);
                    }
                    if access & 0x40 != 0 {
                        bridges.insert(idx);
                    }
                    if code != 0 {
                        method.code = Some(code)
                    }
                }
            }
        }
        let mut bodies: HashMap<Text, HashMap<Text, Vec<usize>>> = HashMap::new();
        for (i, m) in methods.iter().enumerate().filter(|(_, m)| m.code.is_some()) {
            let named = bodies.entry(m.class.clone()).or_default();
            named.entry(m.name.clone()).or_default().push(i);
        }
        Ok(Self {
            bodies,
            data,
            strings,
            types,
            fields,
            public_fields,
            default_statics,
            methods,
            bridges,
            javascript,
        })
    }
    // Shorties collapse arrays and objects to L, so full descriptors are compared, across DEX units too.
    pub(crate) fn prototype(&self, method: usize) -> Result<Vec<&str>> {
        let b = &self.data;
        let id = u16at(b, u32at(b, 92)? + method * 8 + 2)?;
        let proto = u32at(b, 76)? + id * 12;
        let ty = |i: usize| {
            self.types
                .get(i)
                .map(AsRef::as_ref)
                .context("bad prototype type")
        };
        let mut result = vec![ty(u32at(b, proto + 4)?)?];
        let params = u32at(b, proto + 8)?;
        if params != 0 {
            let count = u32at(b, params)?;
            ensure!(count <= 255, "parameter limit");
            for n in 0..count {
                result.push(ty(u16at(b, params + 4 + n * 2)?)?);
            }
        }
        Ok(result)
    }

    fn find(
        &self,
        class: &str,
        name: &str,
        signature: Option<(&Dex, usize)>,
    ) -> Result<Option<&Member>> {
        // A name-based Kotlin callback must reach the implementation, not the bridge that forwards to it.
        let named = self.bodies.get(class).and_then(|named| named.get(name));
        let mut matches = named.into_iter().flatten().map(|&i| (i, &self.methods[i]));
        let Some(first) = matches.next() else {
            return Ok(None);
        };
        if let Some((unit, index)) = signature {
            let signature = unit.prototype(index)?;
            for (idx, m) in std::iter::once(first).chain(matches) {
                if self.prototype(idx)? == signature {
                    return Ok(Some(m));
                }
            }
            return Ok(None);
        }
        let Some(second) = matches.next() else {
            return Ok(Some(first.1));
        };
        let mut concrete = [first, second]
            .into_iter()
            .chain(matches)
            .filter(|(i, _)| !self.bridges.contains(i));
        let found = concrete.next().context("ambiguous bridge")?.1;
        ensure!(concrete.next().is_none(), "ambiguous entry");
        Ok(Some(found))
    }
}

pub const HTTP: &str = "Leu/kanade/tachiyomi/source/online/HttpSource;";
pub const PARSED: &str = "Leu/kanade/tachiyomi/source/online/ParsedHttpSource;";
pub const PARSED_ANIME: &str = "Leu/kanade/tachiyomi/animesource/online/ParsedAnimeHttpSource;";
pub const ANIME: &str = "Leu/kanade/tachiyomi/animesource/online/AnimeHttpSource;";
pub const SOURCE: &str = "Leu/kanade/tachiyomi/source/Source;";
pub const FACTORY: &str = "Leu/kanade/tachiyomi/source/SourceFactory;";
pub const ANIME_FACTORY: &str = "Leu/kanade/tachiyomi/animesource/AnimeSourceFactory;";
pub const ANIME_SOURCE: &str = "Leu/kanade/tachiyomi/animesource/AnimeSource;";
pub struct Class {
    unit: usize,
    parent: Text,
    interfaces: Vec<Text>,
}
#[derive(Default)]
pub struct Program {
    pub resources: HashMap<String, Text>,
    pub units: Vec<Dex>,
    classes: HashMap<Text, Class>,
}
impl Program {
    #[cfg(test)]
    pub(crate) fn test_class(&mut self, class: &str, parent: &str, unit: usize) {
        self.classes.insert(
            class.into(),
            Class {
                unit,
                parent: parent.into(),
                interfaces: vec![],
            },
        );
    }
    pub fn load(files: Vec<Vec<u8>>) -> Result<Self> {
        let mut p = Self::default();
        for data in files {
            let dex = Dex::parse(data)?;
            let b = &dex.data;
            for i in table(b, 96, 32)? {
                let ty = |n: usize| dex.types.get(n).context("bad type").cloned();
                let class = ty(u32at(b, i)?)?;
                let parent = ty(u32at(b, i + 8)?)?;
                let offset = u32at(b, i + 12)?;
                let mut interfaces = Vec::new();
                if offset != 0 {
                    let n = u32at(b, offset)?;
                    ensure!(n <= 32, "too many interfaces");
                    for k in 0..n {
                        interfaces.push(ty(u16at(b, offset + 4 + k * 2)?)?)
                    }
                }
                ensure!(
                    p.classes.len() < 4096
                        && p.classes
                            .insert(
                                class,
                                Class {
                                    unit: p.units.len(),
                                    parent,
                                    interfaces
                                }
                            )
                            .is_none(),
                    "duplicate or excessive classes"
                );
            }
            p.units.push(dex)
        }
        Ok(p)
    }
    pub fn derives<'a>(&'a self, mut class: &'a str, mut base: &str) -> bool {
        while let (Some(item), Some(wanted)) = (class.strip_prefix('['), base.strip_prefix('[')) {
            if wanted == "Ljava/lang/Object;" {
                return item.starts_with(['L', '[']);
            }
            (class, base) = (item, wanted);
        }
        for _ in 0..32 {
            if (class == PARSED_ANIME && base == ANIME) || (class == PARSED && base == HTTP) {
                return true;
            }
            if base == "Landroidx/preference/Preference;"
                && matches!(
                    class,
                    "Landroidx/preference/EditTextPreference;"
                        | "Landroidx/preference/ListPreference;"
                        | "Landroidx/preference/MultiSelectListPreference;"
                        | "Landroidx/preference/SwitchPreferenceCompat;"
                        | "Landroidx/preference/CheckBoxPreference;"
                        | "Landroidx/preference/PreferenceScreen;"
                )
            {
                return true;
            }
            if base == "Lorg/jsoup/nodes/Node;"
                && matches!(
                    class,
                    "Lorg/jsoup/nodes/Element;"
                        | "Lorg/jsoup/nodes/Document;"
                        | "Lorg/jsoup/nodes/TextNode;"
                        | "Lorg/jsoup/nodes/Comment;"
                        | "Lorg/jsoup/nodes/DataNode;"
                )
                || class == "Lorg/jsoup/nodes/Document;" && base == "Lorg/jsoup/nodes/Element;"
            {
                return true;
            }
            if class == "Luy/kohesive/injekt/api/InjektScope;"
                && base == "Luy/kohesive/injekt/api/InjektFactory;"
            {
                return true;
            }
            if let Some(kind) = class.strip_prefix("Lkotlinx/serialization/descriptors/") {
                let family = kind.split_once('$').map_or(kind, |(family, _)| family);
                if base
                    .strip_prefix("Lkotlinx/serialization/descriptors/")
                    .is_some_and(|base| {
                        base == "SerialKind;" || base.strip_suffix(';') == Some(family)
                    })
                {
                    return true;
                }
            }
            if matches!(
                (class, base),
                (
                    "Lkotlinx/serialization/encoding/AbstractDecoder;",
                    "Lkotlinx/serialization/encoding/Decoder;"
                        | "Lkotlinx/serialization/encoding/CompositeDecoder;"
                ) | (
                    "Lkotlinx/serialization/encoding/AbstractEncoder;",
                    "Lkotlinx/serialization/encoding/Encoder;"
                        | "Lkotlinx/serialization/encoding/CompositeEncoder;"
                ) | (
                    "Lkotlinx/serialization/internal/ArrayListSerializer;"
                        | "Lkotlinx/serialization/internal/LinkedHashMapSerializer;"
                        | "Lkotlinx/serialization/internal/ByteArraySerializer;",
                    "Lkotlinx/serialization/internal/AbstractCollectionSerializer;"
                ) | (
                    "Lokio/InflaterSource;" | "Lokio/CipherSource;",
                    "Lokio/Source;" | "Ljava/io/Closeable;"
                )
            ) || class.starts_with("Lkotlinx/serialization/protobuf/Proto")
                && base == "Ljava/lang/annotation/Annotation;"
            {
                return true;
            }
            if base == "Lkotlin/coroutines/Continuation;"
                && matches!(
                    class,
                    "Lkotlin/coroutines/jvm/internal/ContinuationImpl;"
                        | "Lkotlin/coroutines/jvm/internal/SuspendLambda;"
                )
            {
                return true;
            }
            if matches!(
                class,
                "Ljava/util/ArrayList;"
                    | "Ljava/util/List;"
                    | "Lkotlin/collections/ArrayDeque;"
                    | "Lkotlin/ranges/IntProgression;"
                    | "Lkotlin/ranges/IntRange;"
            ) && matches!(base, "Ljava/lang/Iterable;" | "Ljava/util/Collection;")
            {
                return true;
            }
            if matches!(
                class,
                "Ljava/util/Set;"
                    | "Ljava/util/HashSet;"
                    | "Ljava/util/LinkedHashSet;"
                    | "Lkotlin/collections/builders/SetBuilder;"
            ) && matches!(
                base,
                "Ljava/util/Set;" | "Ljava/util/Collection;" | "Ljava/lang/Iterable;"
            ) || class == "Ljava/util/LinkedHashSet;" && base == "Ljava/util/HashSet;"
            {
                return true;
            }
            if matches!(
                class,
                "Lorg/jsoup/select/Elements;"
                    | "Leu/kanade/tachiyomi/source/model/FilterList;"
                    | "Lkotlinx/serialization/json/JsonArray;"
                    | "Leu/kanade/tachiyomi/animesource/model/AnimeFilterList;"
            ) && matches!(
                base,
                "Ljava/util/List;" | "Ljava/util/Collection;" | "Ljava/lang/Iterable;"
            ) {
                return true;
            }
            if matches!(
                class,
                "Ljava/util/LinkedHashMap;"
                    | "Ljava/util/HashMap;"
                    | "Ljava/util/concurrent/ConcurrentHashMap;"
                    | "Lkotlinx/serialization/json/JsonObject;"
            ) && base == "Ljava/util/Map;"
            {
                return true;
            }
            if base.starts_with("Ljava/time/")
                && matches!(
                    (class, base),
                    (
                        "Ljava/time/temporal/ChronoUnit;",
                        "Ljava/time/temporal/TemporalUnit;"
                    ) | (
                        "Ljava/time/temporal/ChronoField;",
                        "Ljava/time/temporal/TemporalField;"
                    ) | ("Ljava/time/ZoneOffset;", "Ljava/time/ZoneId;")
                        | (
                            "Ljava/time/ZonedDateTime;",
                            "Ljava/time/chrono/ChronoZonedDateTime;"
                        )
                )
            {
                return true;
            }
            if class == "Lkotlinx/serialization/json/JsonDecoder;"
                && matches!(
                    base,
                    "Lkotlinx/serialization/encoding/CompositeDecoder;"
                        | "Lkotlinx/serialization/encoding/Decoder;"
                )
            {
                return true;
            }
            if class == "Lkotlinx/serialization/json/JsonNull;"
                && matches!(
                    base,
                    "Lkotlinx/serialization/json/JsonElement;"
                        | "Lkotlinx/serialization/json/JsonPrimitive;"
                )
            {
                return true;
            }
            if class == "Ljava/text/Collator;" && base == "Ljava/util/Comparator;"
                || class == "Ljava/util/PropertyResourceBundle;"
                    && base == "Ljava/util/ResourceBundle;"
                || class == "Ljava/io/InputStreamReader;" && base == "Ljava/io/Reader;"
                || class == "Lkotlinx/coroutines/GlobalScope;"
                    && base == "Lkotlinx/coroutines/CoroutineScope;"
                || class == "Ljavax/net/ssl/X509TrustManager;"
                    && base == "Ljavax/net/ssl/TrustManager;"
            {
                return true;
            }
            if matches!(
                class,
                "Lkotlinx/serialization/json/JsonObject;"
                    | "Lkotlinx/serialization/json/JsonArray;"
                    | "Lkotlinx/serialization/json/JsonPrimitive;"
            ) && base == "Lkotlinx/serialization/json/JsonElement;"
            {
                return true;
            }
            if class == "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;"
                && base == "Lkotlinx/serialization/descriptors/SerialDescriptor;"
            {
                return true;
            }
            if class == "Lkotlinx/serialization/json/Json;"
                && base == "Lkotlinx/serialization/StringFormat;"
            {
                return true;
            }
            if class == "Ljavax/crypto/spec/SecretKeySpec;" && base == "Ljava/security/Key;" {
                return true;
            }
            if matches!(
                (class, base),
                (
                    "Ljava/security/interfaces/ECPrivateKey;",
                    "Ljava/security/PrivateKey;"
                ) | (
                    "Ljava/security/interfaces/ECPublicKey;",
                    "Ljava/security/PublicKey;"
                ) | (
                    "Ljava/security/interfaces/ECPrivateKey;"
                        | "Ljava/security/interfaces/ECPublicKey;",
                    "Ljava/security/Key;" | "Ljava/security/interfaces/ECKey;"
                ) | (
                    "Ljava/security/spec/ECGenParameterSpec;",
                    "Ljava/security/spec/AlgorithmParameterSpec;"
                ) | (
                    "Ljava/security/spec/PKCS8EncodedKeySpec;"
                        | "Ljava/security/spec/X509EncodedKeySpec;",
                    "Ljava/security/spec/KeySpec;" | "Ljava/security/spec/EncodedKeySpec;"
                )
            ) {
                return true;
            }
            if let Some(kind) = class.strip_prefix("Ljava/io/") {
                let base = base.strip_prefix("Ljava/io/");
                let kinds = ["InputStream;", "OutputStream;", "Reader;", "Writer;"];
                if kinds.iter().any(|end| {
                    kind.ends_with(end) && matches!(base, Some(b) if b == *end || b == "Closeable;")
                }) {
                    return true;
                }
            }
            if class == "Lokhttp3/FormBody;" && base == "Lokhttp3/RequestBody;" {
                return true;
            }
            if matches!(
                (class, base),
                (
                    "Lokio/Buffer;",
                    "Lokio/BufferedSource;"
                        | "Lokio/BufferedSink;"
                        | "Lokio/Source;"
                        | "Lokio/Sink;"
                ) | ("Lokio/ForwardingSource;", "Lokio/Source;")
                    | ("Ljava/io/ByteArrayInputStream;", "Ljava/io/InputStream;")
                    | ("Ljava/io/ByteArrayOutputStream;", "Ljava/io/OutputStream;")
                    | (
                        "Lokio/Buffer;"
                            | "Lokio/ForwardingSource;"
                            | "Ljava/io/InputStream;"
                            | "Ljava/io/ByteArrayInputStream;"
                            | "Ljava/io/ByteArrayOutputStream;",
                        "Ljava/io/Closeable;"
                    )
            ) {
                return true;
            }
            if matches!(class, "Lokhttp3/Response;" | "Lokhttp3/ResponseBody;")
                && base == "Ljava/io/Closeable;"
            {
                return true;
            }
            if matches!(
                (class, base),
                ("Ljava/util/ArrayList;", "Ljava/util/List;")
                    | ("Ljava/util/List;", "Lkotlin/sequences/Sequence;")
                    | (
                        "Lkotlin/text/Charsets;" | "Ljava/nio/charset/StandardCharsets;",
                        "Ljava/nio/charset/Charset;"
                    )
            ) {
                return true;
            }
            if matches!(
                base,
                "Leu/kanade/tachiyomi/animesource/model/AnimeFilter;"
                    | "Leu/kanade/tachiyomi/source/model/Filter;"
            ) && class.split_once('$').is_some_and(|(owner, ty)| {
                base.strip_suffix(';') == Some(owner)
                    && matches!(
                        ty,
                        "Header;"
                            | "CheckBox;"
                            | "Text;"
                            | "Separator;"
                            | "TriState;"
                            | "Group;"
                            | "Sort;"
                            | "Select;"
                    )
            }) {
                return true;
            }
            if base == "Lokhttp3/Interceptor;"
                && class.starts_with("Leu/kanade/tachiyomi/network/interceptor/")
            {
                return true;
            }
            if class == "[Ljava/lang/String;" && base == "[Ljava/lang/CharSequence;"
                || class == base
                || matches!(
                    class,
                    "Ljava/lang/Byte;"
                        | "Ljava/lang/Short;"
                        | "Ljava/lang/Integer;"
                        | "Ljava/lang/Long;"
                        | "Ljava/lang/Float;"
                        | "Ljava/lang/Double;"
                ) && matches!(
                    base,
                    "Ljava/lang/Number;" | "Ljava/io/Serializable;" | "Ljava/lang/Comparable;"
                )
                || class == "Ljava/lang/String;"
                    && matches!(
                        base,
                        "Ljava/io/Serializable;"
                            | "Ljava/lang/CharSequence;"
                            | "Ljava/lang/Object;"
                            | "Ljava/lang/Comparable;"
                    )
            {
                return true;
            }
            if class.starts_with("Lkotlinx/serialization/")
                && class.ends_with("Serializer;")
                && matches!(
                    base,
                    "Lkotlinx/serialization/DeserializationStrategy;"
                        | "Lkotlinx/serialization/SerializationStrategy;"
                        | "Lkotlinx/serialization/KSerializer;"
                )
            {
                return true;
            }
            let Some(info) = self.classes.get(class) else {
                let Some(parent) = throwable_parent(class) else {
                    return false;
                };
                class = parent;
                continue;
            };
            if matches!(
                base,
                "Lkotlinx/serialization/SerializationStrategy;"
                    | "Lkotlinx/serialization/DeserializationStrategy;"
                    | "Lkotlinx/serialization/KSerializer;"
            ) && info.interfaces.iter().any(|s| {
                matches!(
                    &**s,
                    "Lkotlinx/serialization/internal/GeneratedSerializer;"
                        | "Lkotlinx/serialization/KSerializer;"
                )
            }) {
                return true;
            }
            if info.interfaces.iter().any(|s| self.derives(s, base)) {
                return true;
            }
            class = &info.parent;
        }
        false
    }
    pub fn default_statics(&self, class: &str) -> Option<&[(Text, V)]> {
        let info = self.classes.get(class)?;
        let known = self.units[info.unit].default_statics.get(class)?;
        Some(known)
    }
    /// The nearest class outside the package: it answers what the package's own classes inherit.
    pub fn outside<'a>(&'a self, mut class: &'a str) -> &'a str {
        for _ in 0..32 {
            match self.classes.get(class) {
                Some(info) => class = &info.parent,
                None => break,
            }
        }
        class
    }
    /// A package of empty classes, each with the parent it is given.
    #[cfg(test)]
    pub(crate) fn inheriting(pairs: &[(&str, &str)]) -> Self {
        let empty = Dex {
            data: vec![],
            strings: vec![],
            types: vec![],
            fields: vec![],
            default_statics: Default::default(),
            public_fields: Default::default(),
            methods: vec![],
            bridges: Default::default(),
            javascript: Default::default(),
            bodies: Default::default(),
        };
        let mut program = Self::default();
        program.units.push(empty);
        for (class, parent) in pairs {
            let info = Class {
                unit: 0,
                parent: (*parent).into(),
                interfaces: vec![],
            };
            program.classes.insert((*class).into(), info);
        }
        program
    }
    pub fn contains(&self, class: &str) -> bool {
        self.classes.contains_key(class)
    }
    pub fn fields(&self, class: &str) -> Result<Vec<Text>> {
        let mut fields = vec![];
        let mut ty = class;
        for _ in 0..32 {
            let Some(info) = self.classes.get(ty) else {
                ensure!(ty != class, "cannot reflect on host class");
                return Ok(fields);
            };
            if let Some(names) = self.units[info.unit].public_fields.get(ty) {
                ensure!(fields.len() + names.len() <= 256, "reflected field limit");
                fields.extend_from_slice(names);
            }
            ty = &info.parent;
        }
        bail!("class hierarchy limit")
    }
    pub fn find<'a>(&'a self, class: &str, name: &str) -> Result<Option<(&'a Dex, &'a Member)>> {
        self.lookup(class, name, None)
    }
    pub fn lookup<'a>(
        &'a self,
        class: &str,
        name: &str,
        signature: Option<(&Dex, usize)>,
    ) -> Result<Option<(&'a Dex, &'a Member)>> {
        let mut class = class;
        for _ in 0..32 {
            let Some(info) = self.classes.get(class) else {
                return Ok(None);
            };
            let dex = &self.units[info.unit];
            if let Some(m) = dex.find(class, name, signature)? {
                return Ok(Some((dex, m)));
            }
            if name.starts_with('<') {
                return Ok(None);
            }
            class = &info.parent;
        }
        bail!("class hierarchy limit")
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn javascript_annotations_require_runtime_visibility_and_a_bounded_set() -> Result<()> {
        let mut bytes = vec![0; 96];
        bytes[24..28].copy_from_slice(&1u32.to_le_bytes());
        bytes[32..36].copy_from_slice(&7u32.to_le_bytes());
        bytes[36..40].copy_from_slice(&64u32.to_le_bytes());
        bytes[64..68].copy_from_slice(&1u32.to_le_bytes());
        bytes[68..72].copy_from_slice(&80u32.to_le_bytes());
        bytes[80] = 1;
        let types = vec!["Landroid/webkit/JavascriptInterface;".into()];
        assert_eq!(javascript_methods(&bytes, 16, &types, &mut 2)?, [7].into());
        assert!(javascript_methods(&bytes, 16, &types, &mut 1).is_err());
        bytes[80] = 0;
        assert!(javascript_methods(&bytes, 16, &types, &mut 2)?.is_empty());
        bytes[80] = 1;
        bytes[82] = 1;
        assert!(javascript_methods(&bytes, 16, &types, &mut 2).is_err());
        assert!(javascript_methods(&bytes[..70], 16, &types, &mut 2).is_err());
        Ok(())
    }
    #[test]
    fn static_values_keep_their_sign_and_order() -> Result<()> {
        // int -2, long 300, true, null, string 0, then an array nothing here reads.
        let bytes = [
            6, 0x04, 0xfe, 0x26, 0x2c, 0x01, 0x3f, 0x1e, 0x17, 0, 0x1c, 0,
        ];
        let given = static_values(&bytes, 0, &["x".into()])?;
        let text = Some(V::S("x".into()));
        let expected = [Some(V::N(-2)), Some(V::N(300)), Some(V::N(1)), None, text];
        assert_eq!(given, expected);
        assert!(static_values(&bytes[..4], 0, &[]).is_err());
        Ok(())
    }

    #[test]
    fn rejects_truncated_tables_and_uleb_overflow() {
        assert!(table(&[1, 0, 0, 0, 7, 0, 0, 0], 0, 4).is_err());
        assert!(uleb(&[0xff; 5], &mut 0).is_err());
        assert_eq!(uleb(&[0x81, 0x01], &mut 0).unwrap(), 129);
        for n in 0..150 {
            assert!(Dex::parse(vec![0; n]).is_err())
        }
    }
}

fn throwable_parent(class: &str) -> Option<&'static str> {
    const RUNTIME: &str = "Ljava/lang/RuntimeException;";
    const ARGUMENT: &str = "Ljava/lang/IllegalArgumentException;";
    const STATE: &str = "Ljava/lang/IllegalStateException;";
    const IO: &str = "Ljava/io/IOException;";
    const SERIAL: &str = "Lkotlinx/serialization/SerializationException;";
    Some(match class {
        "Ljava/lang/Exception;" => "Ljava/lang/Throwable;",
        "Ljava/lang/IllegalStateException;"
        | "Ljava/lang/IllegalArgumentException;"
        | "Ljava/lang/NullPointerException;"
        | "Ljava/lang/UnsupportedOperationException;"
        | "Ljava/lang/IndexOutOfBoundsException;"
        | "Ljava/lang/ClassCastException;"
        | "Ljava/lang/ArithmeticException;"
        | "Ljava/nio/charset/UnsupportedCharsetException;"
        | "Ljava/util/NoSuchElementException;"
        | "Ljava/time/DateTimeException;"
        | "Lkotlin/NoWhenBranchMatchedException;" => RUNTIME,
        "Ljava/lang/NumberFormatException;" | "Lkotlinx/serialization/SerializationException;" => {
            ARGUMENT
        }
        "Ljava/util/concurrent/CancellationException;"
        | "Leu/kanade/tachiyomi/network/HttpException;" => STATE,
        "Lkotlinx/serialization/MissingFieldException;"
        | "Lkotlinx/serialization/json/internal/JsonDecodingException;"
        | "Lkotlinx/serialization/UnknownFieldException;" => SERIAL,
        "Ljava/time/format/DateTimeParseException;"
        | "Ljava/time/temporal/UnsupportedTemporalTypeException;" => "Ljava/time/DateTimeException;",
        "Ljava/io/IOException;" => "Ljava/lang/Exception;",
        c if c.ends_with("Exception;")
            && (c.starts_with("Ljava/io/") || c.starts_with("Ljava/net/")) =>
        {
            IO
        }
        c if c.ends_with("Exception;") => "Ljava/lang/Exception;",
        c if c.ends_with("Error;") => "Ljava/lang/Throwable;",
        _ => return None,
    })
}
