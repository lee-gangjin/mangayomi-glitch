//! What kotlinx.serialization gives a format a package brings itself: the defaults of
//! `AbstractDecoder` and `AbstractEncoder`, the platform's serializers reading and writing
//! through the package's decoder or encoder, and the kinds descriptors answer with. The
//! wire format stays in the package.

use crate::{
    dex::Member,
    vm::{Vm, DEPTH, V, V::*},
};
use anyhow::{bail, ensure, Context, Result};

const INTERNAL: &str = "Lkotlinx/serialization/internal/";
const KINDS: &str = "Lkotlinx/serialization/descriptors/";
const BYTES: &str = "Lkotlinx/serialization/internal/ByteArraySerializer;";
const INTEGERS: &str = "Lkotlinx/serialization/protobuf/ProtoIntegerType;";
/// A platform serializer, the decoder call that reads its value, its kind and its name.
const PLAIN: [(&str, &str, &str, &str); 9] = [
    (
        "String",
        "decodeString",
        "PrimitiveKind$STRING",
        "kotlin.String",
    ),
    ("Int", "decodeInt", "PrimitiveKind$INT", "kotlin.Int"),
    ("Long", "decodeLong", "PrimitiveKind$LONG", "kotlin.Long"),
    (
        "Boolean",
        "decodeBoolean",
        "PrimitiveKind$BOOLEAN",
        "kotlin.Boolean",
    ),
    (
        "Float",
        "decodeFloat",
        "PrimitiveKind$FLOAT",
        "kotlin.Float",
    ),
    (
        "Double",
        "decodeDouble",
        "PrimitiveKind$DOUBLE",
        "kotlin.Double",
    ),
    ("Enum", "decodeEnum", "SerialKind$ENUM", ""),
    (
        "ArrayList",
        "",
        "StructureKind$LIST",
        "kotlin.collections.ArrayList",
    ),
    ("ByteArray", "", "StructureKind$LIST", "kotlin.ByteArray"),
];

fn plain(class: &str) -> Option<&'static (&'static str, &'static str, &'static str, &'static str)> {
    let name = class.strip_prefix(INTERNAL)?.strip_suffix("Serializer;")?;
    PLAIN.iter().find(|known| known.0 == name)
}

impl Vm<'_> {
    fn own(&self, held: &V) -> bool {
        matches!(held, R(_))
            && self
                .get(held)
                .is_ok_and(|held| self.dex.contains(&held.class))
    }
    /// The decoder's own method, or nothing when it leaves the call to `AbstractDecoder`.
    fn ask(&mut self, decoder: &V, name: &str, rest: &[V], depth: usize) -> Result<Option<V>> {
        let class = self.get(decoder)?.class.clone();
        let Some((unit, method)) = self.dex.find(&class, name)? else {
            return Ok(None);
        };
        let args = [std::slice::from_ref(decoder), rest].concat();
        Ok(Some(self.execute(unit, method, &args, depth + 1)?))
    }
    fn must(&mut self, decoder: &V, name: &str, rest: &[V], depth: usize) -> Result<V> {
        let found = self.ask(decoder, name, rest, depth)?;
        found.with_context(|| format!("decoder without {name}"))
    }
    /// `deserializer.deserialize(decoder)`.
    fn read_through(&mut self, codec: &V, decoder: &V, kept: &V, depth: usize) -> Result<V> {
        ensure!(depth < DEPTH, "serializer depth");
        let class = self.get(codec)?.class.clone();
        if let Some((unit, method)) = self.dex.find(&class, "deserialize")? {
            return self.execute(unit, method, &[codec.clone(), decoder.clone()], depth + 1);
        }
        if class.ends_with("/NullableSerializer;") {
            let inner = self.get(codec)?.items.first().cloned();
            let inner = inner.context("nullable serializer")?;
            return match self.ask(decoder, "decodeNotNullMark", &[], depth)? {
                Some(N(0)) => Ok(N(0)),
                _ => self.read_through(&inner, decoder, &N(0), depth + 1),
            };
        }
        match plain(&class) {
            Some(("Enum", read, ..)) => {
                let descriptor = self.descriptor_of(codec, depth)?;
                let place = self.must(decoder, read, &[descriptor], depth)?.num()?;
                let entries = &self.get(codec)?.items;
                let entry = usize::try_from(place)
                    .ok()
                    .and_then(|i| entries.get(2 * i + 1));
                entry.cloned().context("unknown enum entry")
            }
            Some(("ArrayList", ..)) => self.merge(codec, decoder, kept, depth),
            // A serializer hands over an object, so a number is boxed as generated code expects.
            Some((name, read, ..)) if !read.is_empty() => {
                match (*name, self.must(decoder, read, &[], depth)?) {
                    ("String", text) => Ok(text),
                    ("Boolean", N(truth)) => {
                        let name = if truth != 0 { "TRUE" } else { "FALSE" };
                        self.constant("Ljava/lang/Boolean;", name)
                    }
                    ("Int", number) => self.object("Ljava/lang/Integer;", "value", number),
                    (name, number) => self.object(&format!("Ljava/lang/{name};"), "value", number),
                }
            }
            _ => bail!("unsupported serializer {class}"),
        }
    }
    /// `decodeSerializableValue(deserializer, previousValue)`, which a decoder may take over.
    fn read_value(&mut self, decoder: &V, codec: &V, kept: &V, depth: usize) -> Result<V> {
        let args = [codec.clone(), kept.clone()];
        match self.ask(decoder, "decodeSerializableValue", &args, depth)? {
            Some(value) => Ok(value),
            None => self.read_through(codec, decoder, kept, depth + 1),
        }
    }
    /// `AbstractCollectionSerializer.merge`: elements arrive one index at a time and join what was read before.
    fn merge(&mut self, codec: &V, decoder: &V, kept: &V, depth: usize) -> Result<V> {
        ensure!(
            self.get(codec)?.class.ends_with("/ArrayListSerializer;"),
            "unsupported collection serializer"
        );
        let element = self.get(codec)?.items.first().cloned();
        let element = element.context("list serializer")?;
        let list = match kept {
            N(0) => self.alloc("Ljava/util/ArrayList;")?,
            kept => kept.clone(),
        };
        let start = self.get(&list)?.items.len();
        let descriptor = self.descriptor_of(codec, depth)?;
        let among = self.must(
            decoder,
            "beginStructure",
            std::slice::from_ref(&descriptor),
            depth,
        )?;
        let size = match self.ask(&among, "decodeSequentially", &[], depth)? {
            Some(N(0)) | None => None,
            Some(_) => {
                let size = self.must(
                    &among,
                    "decodeCollectionSize",
                    std::slice::from_ref(&descriptor),
                    depth,
                )?;
                Some(size.num()?)
            }
        };
        for read in 0.. {
            let place = match size {
                Some(size) if read >= size => break,
                Some(_) => read,
                None => self
                    .must(
                        &among,
                        "decodeElementIndex",
                        std::slice::from_ref(&descriptor),
                        depth,
                    )?
                    .num()?,
            };
            if place < 0 {
                break;
            }
            self.tick(1, "instruction limit")?;
            self.spend(std::mem::size_of::<V>(), "list budget")?;
            let value = self.read_value(&among, &element, &N(0), depth + 1)?;
            let items = &mut self.edit(&list)?.items;
            let at = start
                .saturating_add(usize::try_from(place)?)
                .min(items.len());
            items.insert(at, value);
        }
        self.ask(&among, "endStructure", &[descriptor], depth)?;
        Ok(list)
    }
    fn kind_of(&mut self, descriptor: &V) -> Result<V> {
        if let Some(kind) = self.get(descriptor)?.fields.get("kind") {
            return Ok(kind.clone());
        }
        let owner = self.field(descriptor, "serializer", "descriptor kind")?;
        let kind = match plain(&self.get(owner)?.class) {
            Some(known) => known.2,
            None => "StructureKind$CLASS",
        };
        self.constant(&format!("{KINDS}{kind};"), "INSTANCE")
    }
    /// The name a platform serializer's descriptor carries.
    pub(crate) fn serial_name(&self, codec: &V) -> Result<Option<V>> {
        let held = self.get(codec)?;
        Ok(match (held.fields.get("serialName"), plain(&held.class)) {
            (Some(name), _) => Some(name.clone()),
            (None, Some(known)) => Some(S(known.3.into())),
            _ => None,
        })
    }
    pub(crate) fn own_format(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        let class = &*m.class;
        if !class.starts_with("Lkotlinx/serialization/") {
            return Ok(None);
        }
        let part = class.rsplit('/').next().unwrap_or_default();
        Ok(Some(match (part, &*m.name, args) {
            ("BuiltinSerializersKt;", "ByteArraySerializer", []) => {
                self.constant(BYTES, "INSTANCE")?
            }
            ("SerializersModuleBuildersKt;", "EmptySerializersModule", []) => {
                self.constant("Lkotlinx/serialization/modules/SerializersModule;", "EMPTY")?
            }
            ("ProtoIntegerType;", "values", []) => {
                let all = ["DEFAULT", "SIGNED", "FIXED"].map(|name| self.constant(INTEGERS, name));
                let all = all.into_iter().collect::<Result<_>>()?;
                self.collection(&format!("[{INTEGERS}"), all)?
            }
            ("AbstractCollectionSerializer;", "merge", [codec, decoder, kept]) => {
                self.merge(codec, decoder, kept, depth)?
            }
            ("SerialDescriptor;", "getKind", [r]) => self.kind_of(r)?,
            ("SerialDescriptor;", "isInline", [_]) => N(0),
            ("SerialDescriptor;", "getElementDescriptor", [r, N(place)]) => {
                let owner = self.field(r, "serializer", "descriptor serializer")?;
                if self.own(owner) {
                    return Ok(None);
                }
                let inner = self.get(owner)?.items.get(usize::try_from(*place)?);
                let inner = inner.filter(|inner| matches!(inner, R(_))).cloned();
                self.descriptor_of(&inner.context("descriptor index")?, depth)?
            }
            (_, name, [r, rest @ ..])
                if self.own(r) && self.dex.derives(&self.get(r)?.class, DECODER) =>
            {
                return self.decoder_default(name, r, rest, depth)
            }
            (_, name, [r, rest @ ..])
                if self.own(r) && self.dex.derives(&self.get(r)?.class, ENCODER) =>
            {
                return self.encoder_default(name, r, rest, depth)
            }
            _ => return Ok(None),
        }))
    }
    /// What `AbstractDecoder` does where the package's decoder does not say otherwise.
    fn decoder_default(
        &mut self,
        name: &str,
        r: &V,
        rest: &[V],
        depth: usize,
    ) -> Result<Option<V>> {
        Ok(Some(match (name, rest) {
            ("<init>" | "endStructure" | "decodeSequentially" | "decodeNull", _) => N(0),
            ("decodeNotNullMark", []) => N(1),
            ("decodeCollectionSize", [_]) => N(-1),
            ("beginStructure" | "decodeInline", [_]) | ("decodeInlineElement", [_, _]) => r.clone(),
            ("decodeSerializableValue", [codec]) => self.read_through(codec, r, &N(0), depth)?,
            ("decodeSerializableValue", [codec, kept]) => {
                self.read_through(codec, r, kept, depth)?
            }
            ("decodeSerializableElement", [_, _, codec, kept]) => {
                self.read_value(r, codec, kept, depth)?
            }
            ("decodeNullableSerializableElement", [_, _, codec, kept]) => {
                let described = self.descriptor_of(codec, depth)?;
                let nullable = self.get(&described)?.fields.contains_key("nullable");
                if !nullable && self.ask(r, "decodeNotNullMark", &[], depth)? == Some(N(0)) {
                    return Ok(Some(N(0)));
                }
                self.read_value(r, codec, kept, depth)?
            }
            (name, [_, N(_)]) if name.starts_with("decode") && name.ends_with("Element") => {
                self.must(r, name.trim_end_matches("Element"), &[], depth)?
            }
            _ => return Ok(None),
        }))
    }
    /// `serializer.serialize(encoder, value)`.
    fn write_through(&mut self, codec: &V, encoder: &V, value: &V, depth: usize) -> Result<()> {
        ensure!(depth < DEPTH, "serializer depth");
        let class = self.get(codec)?.class.clone();
        if let Some((unit, method)) = self.dex.find(&class, "serialize")? {
            let args = [codec.clone(), encoder.clone(), value.clone()];
            self.execute(unit, method, &args, depth + 1)?;
            return Ok(());
        }
        if class.ends_with("/NullableSerializer;") {
            let inner = self.get(codec)?.items.first().cloned();
            let inner = inner.context("nullable serializer")?;
            if value == &N(0) {
                self.must(encoder, "encodeNull", &[], depth)?;
                return Ok(());
            }
            self.ask(encoder, "encodeNotNullMark", &[], depth)?;
            return self.write_value(encoder, &inner, value, depth + 1);
        }
        let Some((name, read, ..)) = plain(&class) else {
            bail!("unsupported serializer {class}")
        };
        let write = read.replacen("de", "en", 1);
        match *name {
            "Enum" => {
                let descriptor = self.descriptor_of(codec, depth)?;
                let entries = self.get(codec)?.items.chunks(2);
                let place = entries
                    .clone()
                    .position(|entry| entry.get(1) == Some(value));
                let place = N(place.context("unknown enum entry")? as i64);
                self.must(encoder, &write, &[descriptor, place], depth)?;
            }
            "ArrayList" => {
                let element = self.get(codec)?.items.first().cloned();
                let element = element.context("list serializer")?;
                let items = self.copy_items(value)?;
                let descriptor = self.descriptor_of(codec, depth)?;
                let begin = [descriptor.clone(), N(items.len() as i64)];
                let among = match self.ask(encoder, "beginCollection", &begin, depth)? {
                    Some(among) => among,
                    None => self.must(encoder, "beginStructure", &begin[..1], depth)?,
                };
                for (place, item) in items.into_iter().enumerate() {
                    self.tick(1, "instruction limit")?;
                    let rest = [descriptor.clone(), N(place as i64), element.clone(), item];
                    if self
                        .ask(&among, "encodeSerializableElement", &rest, depth)?
                        .is_none()
                    {
                        self.encoder_default("encodeSerializableElement", &among, &rest, depth)?;
                    }
                }
                self.ask(&among, "endStructure", &[descriptor], depth)?;
            }
            "String" => {
                self.must(encoder, &write, std::slice::from_ref(value), depth)?;
            }
            _ if !read.is_empty() => {
                let number = self.field(value, "value", "boxed number")?.clone();
                let wide = matches!(*name, "Long" | "Double") as usize;
                self.must(encoder, &write, &[number, N(0)][..1 + wide], depth)?;
            }
            _ => bail!("unsupported serializer {class}"),
        }
        Ok(())
    }
    /// `encodeSerializableValue(serializer, value)`, which an encoder may take over.
    fn write_value(&mut self, encoder: &V, codec: &V, value: &V, depth: usize) -> Result<()> {
        let args = [codec.clone(), value.clone()];
        match self.ask(encoder, "encodeSerializableValue", &args, depth)? {
            Some(_) => Ok(()),
            None => self.write_through(codec, encoder, value, depth + 1),
        }
    }
    /// What `AbstractEncoder` does where the package's encoder does not say otherwise.
    fn encoder_default(
        &mut self,
        name: &str,
        r: &V,
        rest: &[V],
        depth: usize,
    ) -> Result<Option<V>> {
        if let (true, [descriptor, place @ N(_), value @ ..]) = (name.ends_with("Element"), rest) {
            let chosen = [descriptor.clone(), place.clone()];
            if self.ask(r, "encodeElement", &chosen, depth)? == Some(N(0)) {
                return Ok(Some(N(0)));
            }
            match (name, value) {
                ("encodeSerializableElement", [codec, value]) => {
                    self.write_value(r, codec, value, depth)?
                }
                ("encodeNullableSerializableElement", [codec, value]) => {
                    let described = self.descriptor_of(codec, depth)?;
                    let nullable = self.get(&described)?.fields.contains_key("nullable");
                    match (nullable, value) {
                        (false, N(0)) => drop(self.must(r, "encodeNull", &[], depth)?),
                        (false, _) => {
                            self.ask(r, "encodeNotNullMark", &[], depth)?;
                            self.write_value(r, codec, value, depth)?
                        }
                        _ => self.write_value(r, codec, value, depth)?,
                    }
                }
                ("encodeInlineElement", _) => return Ok(Some(r.clone())),
                _ => drop(self.must(r, name.trim_end_matches("Element"), value, depth)?),
            }
            return Ok(Some(N(0)));
        }
        Ok(Some(match (name, rest) {
            ("<init>" | "endStructure" | "encodeNotNullMark", _) => N(0),
            ("encodeElement", [_, _]) | ("shouldEncodeElementDefault", [_, _]) => N(1),
            ("beginStructure" | "encodeInline", [_]) => r.clone(),
            ("beginCollection", [descriptor, _]) => {
                self.must(r, "beginStructure", std::slice::from_ref(descriptor), depth)?
            }
            ("encodeSerializableValue", [codec, value]) => {
                self.write_through(codec, r, value, depth)?;
                N(0)
            }
            _ => return Ok(None),
        }))
    }
}
const DECODER: &str = "Lkotlinx/serialization/encoding/Decoder;";
const ENCODER: &str = "Lkotlinx/serialization/encoding/Encoder;";
