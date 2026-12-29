use crate::{
    dex::Member,
    vm::{GuestException, Vm, V, V::*},
};
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, value::RawValue, Value};

const NULLABLE: &str = "Lkotlinx/serialization/internal/NullableSerializer;";
const DESCRIPTOR: &str = "Lkotlinx/serialization/descriptors/SerialDescriptor;";
const ENUM: &str = "Lkotlinx/serialization/internal/EnumSerializer;";
const ARRAY: &str = "Lkotlinx/serialization/internal/ArrayListSerializer;";
const OBJECT_ARRAY: &str = "Lkotlinx/serialization/internal/ReferenceArraySerializer;";
const MAP: &str = "Lkotlinx/serialization/internal/LinkedHashMapSerializer;";
const PAIR: &str = "Lkotlinx/serialization/internal/PairSerializer;";
const TRIPLE: &str = "Lkotlinx/serialization/internal/TripleSerializer;";
const STRING: &str = "Lkotlinx/serialization/internal/StringSerializer;";
const LONG: &str = "Lkotlinx/serialization/internal/LongSerializer;";
const DOUBLE: &str = "Lkotlinx/serialization/internal/DoubleSerializer;";
const FLOAT: &str = "Lkotlinx/serialization/internal/FloatSerializer;";
const INT: &str = "Lkotlinx/serialization/internal/IntSerializer;";
const BOOL: &str = "Lkotlinx/serialization/internal/BooleanSerializer;";
const TRANSFORM: &str = "Lkotlinx/serialization/json/JsonTransformingSerializer;";
const JSON: &str = "Lkotlinx/serialization/json/Json;";
const ENCODER: &str = "Lkotlinx/serialization/encoding/CompositeEncoder;";
const PARTS: [(&str, &str); 3] = [
    ("first", "getFirst"),
    ("second", "getSecond"),
    ("third", "getThird"),
];
const DECODER: &str = "Lkotlinx/serialization/encoding/CompositeDecoder;";

struct Count(usize);
impl std::io::Write for Count {
    fn write(&mut self, part: &[u8]) -> std::io::Result<usize> {
        self.0 += part.len();
        Ok(part.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}
fn json_len(value: &Value) -> usize {
    let mut count = Count(0);
    serde_json::to_writer(&mut count, value).expect("JSON value");
    count.0
}

/// The decoder also reads a quoted true or false.
fn flag(data: &Value) -> Option<bool> {
    data.as_bool().or_else(|| data.as_str()?.parse().ok())
}

/// The decoder also reads a quoted number.
fn whole(data: &Value) -> Result<i64> {
    data.as_i64()
        .or_else(|| data.as_str()?.parse().ok())
        .context(GuestException::bad_json("expected integer"))
}
fn real(data: &Value) -> Result<f64> {
    data.as_f64()
        .or_else(|| data.as_str()?.parse().ok())
        .context(GuestException::bad_json("expected number"))
}

impl Vm<'_> {
    fn json_input<'a>(&mut self, text: &'a str, config: &V) -> Result<std::borrow::Cow<'a, str>> {
        use std::borrow::Cow;
        if !matches!(config, R(_)) {
            return Ok(Cow::Borrowed(text));
        }
        let fields = &self.get(config)?.fields;
        let trailing = fields.get("setAllowTrailingComma") == Some(&N(1));
        let comments = fields.get("setAllowComments") == Some(&N(1));
        if !trailing && !comments {
            return Ok(Cow::Borrowed(text));
        }
        let mut changed: Option<Vec<u8>> = None;
        let mut skip = 0;
        let (mut quoted, mut escaped, mut previous, mut comma) = (false, false, 0, None);
        for (i, byte) in text.bytes().enumerate() {
            if i < skip {
                continue;
            }
            if quoted {
                if escaped {
                    escaped = false;
                } else if byte == b'\\' {
                    escaped = true;
                } else if byte == b'"' {
                    quoted = false;
                    previous = byte;
                }
                continue;
            }
            if comments && byte == b'/' {
                let end = match text.as_bytes().get(i + 1) {
                    Some(b'/') => Some(text[i..].find('\n').map_or(text.len(), |at| i + at)),
                    Some(b'*') => Some(
                        i + 4
                            + text[i + 2..]
                                .find("*/")
                                .context(GuestException::bad_json("unfinished JSON comment"))?,
                    ),
                    _ => None,
                };
                if let Some(end) = end {
                    if changed.is_none() {
                        self.spend(text.len(), "JSON size")?;
                        changed = Some(text.as_bytes().to_vec());
                    }
                    for byte in &mut changed.as_mut().unwrap()[i..end] {
                        if !matches!(*byte, b'\r' | b'\n') {
                            *byte = b' ';
                        }
                    }
                    skip = end;
                    continue;
                }
            }
            if byte.is_ascii_whitespace() {
                continue;
            }
            if trailing && matches!(byte, b']' | b'}') {
                if let Some(at) = comma {
                    if changed.is_none() {
                        self.spend(text.len(), "JSON size")?;
                        changed = Some(text.as_bytes().to_vec());
                    }
                    changed.as_mut().unwrap()[at] = b' ';
                }
            }
            comma =
                (byte == b',' && !matches!(previous, 0 | b'[' | b'{' | b',' | b':')).then_some(i);
            quoted = byte == b'"';
            previous = byte;
        }
        Ok(match changed {
            Some(bytes) => Cow::Owned(String::from_utf8(bytes)?),
            None => Cow::Borrowed(text),
        })
    }
    /// Only a lenient decoder reads a number or a truth value as text.
    fn json_text(&self, data: Value, config: &V) -> Result<V> {
        let lenient = matches!(data, Value::Number(_) | Value::Bool(_))
            && self.get(config)?.fields.get("setLenient") == Some(&N(1));
        match data {
            Value::String(text) => Ok(S(text.into())),
            data if lenient => Ok(S(data.to_string().into())),
            _ => bail!(GuestException::bad_json("expected string")),
        }
    }
    pub(crate) fn copy_json(&mut self, value: &V) -> Result<Value> {
        let data = self.serial.get(&value.index()?).context("JSON element")?;
        self.bytes = self
            .bytes
            .checked_sub(json_len(data))
            .context("JSON size")?;
        Ok(data.clone())
    }
    pub(crate) fn json_element(&mut self, item: Value) -> Result<V> {
        self.json_node(item, 0)
    }
    fn json_node(&mut self, item: Value, depth: usize) -> Result<V> {
        ensure!(depth < 32, "JSON array depth");
        self.spend(json_len(&item), "JSON budget")?;
        if item.is_null() {
            if let Some(null) = self.cache.get("json:null") {
                return Ok(null.clone());
            }
            let null = self.alloc("Lkotlinx/serialization/json/JsonNull;")?;
            self.serial.insert(null.index()?, item);
            self.pin();
            self.cache.insert("json:null".to_owned(), null.clone());
            return Ok(null);
        }
        let child = self.alloc(if item.is_object() {
            "Lkotlinx/serialization/json/JsonObject;"
        } else if item.is_array() {
            "Lkotlinx/serialization/json/JsonArray;"
        } else {
            "Lkotlinx/serialization/json/JsonPrimitive;"
        })?;
        if let Some(values) = item.as_array() {
            ensure!(values.len() <= self.room(4096), "array size");
            for value in values {
                let el = self.json_node(value.clone(), depth + 1)?;
                self.edit(&child)?.items.push(el);
            }
        }
        self.serial.insert(child.index()?, item);
        Ok(child)
    }
    fn serial_key(&self, descriptor: &V, i: i64) -> Result<String> {
        Ok(self
            .get(descriptor)?
            .items
            .get(i as usize)
            .context("descriptor index")?
            .text()?
            .into())
    }
    /// One element at a time: only the text and the finished rows are in memory, never a tree of the whole answer.
    fn decode_text(&mut self, codec: &V, text: &str, depth: usize, config: &V) -> Result<V> {
        let input = self.json_input(text, config)?;
        let text: &str = input.as_ref();
        let ty = self.get(codec)?.class.clone();
        let rows = text.trim_ascii_start().strip_prefix('[');
        let (Some(mut rest), ARRAY | OBJECT_ARRAY) = (rows, &*ty) else {
            return self.decode_json(codec, Self::parse_json(text)?, depth, config);
        };
        let list = self.decode_json(codec, json!([]), depth, config)?;
        let codecs = &self.get(codec)?.items;
        let inner = codecs.last().context("missing serializer")?.clone();
        rest = rest.trim_ascii_start();
        if let Some(end) = rest.strip_prefix(']') {
            ensure!(
                end.trim_ascii().is_empty(),
                GuestException::bad_json("trailing characters")
            );
            return Ok(list);
        }
        loop {
            let mut one = serde_json::Deserializer::from_str(rest).into_iter::<&RawValue>();
            let item = one
                .next()
                .context(GuestException::bad_json("unfinished JSON array"))?
                .map_err(GuestException::bad_json)?;
            rest = rest[one.byte_offset()..].trim_ascii_start();
            ensure!(self.get(&list)?.items.len() < self.room(4096), "array size");
            let row = self.decode_json(&inner, Self::parse_json(item.get())?, depth + 1, config)?;
            self.edit(&list)?.items.push(row);
            if let Some(more) = rest.strip_prefix(',') {
                rest = more;
            } else {
                let end = rest
                    .strip_prefix(']')
                    .context(GuestException::bad_json("unfinished JSON array"))?;
                ensure!(
                    end.trim_ascii().is_empty(),
                    GuestException::bad_json("trailing characters")
                );
                return Ok(list);
            }
        }
    }
    fn decode_json(&mut self, codec: &V, data: Value, depth: usize, config: &V) -> Result<V> {
        ensure!(depth < crate::vm::DEPTH, "serializer depth");
        self.tick(1, "instruction limit")?;
        let ty = self.get(codec)?.class.clone();
        if self.dex.derives(&ty, TRANSFORM) {
            let inner = self
                .field(codec, "serializer", "transform serializer")?
                .clone();
            let element = self.json_element(data)?;
            let transformed =
                if let Some((unit, method)) = self.dex.find(&ty, "transformDeserialize")? {
                    self.execute(unit, method, &[codec.clone(), element], depth + 1)?
                } else {
                    element
                };
            let data = self.copy_json(&transformed)?;
            return self.decode_json(&inner, data, depth + 1, config);
        }
        match &*ty {
            ENUM => {
                let name = data.as_str().context("enum string")?;
                self.get(codec)?
                    .items
                    .as_chunks::<2>()
                    .0
                    .iter()
                    .find(|pair| pair[0].text().ok() == Some(name))
                    .map(|pair| pair[1].clone())
                    .context("unknown enum entry")
            }
            "Lkotlinx/serialization/json/JsonPrimitiveSerializer;" => {
                ensure!(
                    !data.is_array() && !data.is_object(),
                    "expected JSON primitive"
                );
                self.json_element(data)
            }
            "Lkotlinx/serialization/SealedClassSerializer;" => {
                let name = data["type"]
                    .as_str()
                    .context("missing class discriminator")?;
                for codec in self.copy_items(codec)? {
                    let (unit, f) =
                        self.method(&codec, "getDescriptor", "missing serializer descriptor")?;
                    let descriptor =
                        self.execute(unit, f, std::slice::from_ref(&codec), depth + 1)?;
                    if self.get(&descriptor)?.fields.get("serialName") == Some(&S(name.into())) {
                        return self.decode_json(&codec, data, depth + 1, config);
                    }
                }
                if let Some(module) = self.get(config)?.fields.get("module").cloned() {
                    let base = self.field(codec, "base", "sealed type")?.clone();
                    for registration in self.copy_items(&module)? {
                        if self.get(&registration)?.fields.get("base") != Some(&base) {
                            continue;
                        }
                        let Some(block) = self.get(&registration)?.fields.get("default").cloned()
                        else {
                            continue;
                        };
                        let (unit, method) =
                            self.method(&block, "invoke", "default deserializer")?;
                        let fallback =
                            self.execute(unit, method, &[block, S(name.into())], depth + 1)?;
                        if fallback != N(0) {
                            return self.decode_json(&fallback, data, depth + 1, config);
                        }
                    }
                }
                bail!("unregistered serializer")
            }
            "Lkotlinx/serialization/json/JsonObjectSerializer;" => {
                ensure!(data.is_object(), "expected JSON object");
                self.json_element(data)
            }
            "Lkotlinx/serialization/json/JsonArraySerializer;" => {
                ensure!(data.is_array(), "expected JSON array");
                self.json_element(data)
            }
            "Lkotlinx/serialization/json/JsonElementSerializer;" => self.json_element(data),
            NULLABLE if data.is_null() => Ok(N(0)),
            NULLABLE => self.decode_json(
                &self
                    .get(codec)?
                    .items
                    .first()
                    .context("nullable serializer")?
                    .clone(),
                data,
                depth + 1,
                config,
            ),
            PAIR | TRIPLE => {
                let codecs = self.copy_items(codec)?;
                let out = self.alloc(if &*ty == PAIR {
                    "Lkotlin/Pair;"
                } else {
                    "Lkotlin/Triple;"
                })?;
                for (codec, (key, field)) in codecs.iter().zip(PARTS) {
                    let part = data.get(key).context("missing tuple part")?.clone();
                    let value = self.decode_json(codec, part, depth + 1, config)?;
                    self.set(&out, field, value)?;
                }
                Ok(out)
            }
            STRING => self.json_text(data, config),
            "Lkotlinx/serialization/internal/UnitSerializer;" => self.alloc("Lkotlin/Unit;"),
            "Lkotlinx/serialization/internal/InstantSerializer;" => {
                let text = self.json_text(data, config)?;
                let args = [N(0), text];
                self.java_time("Lkotlin/time/Instant$Companion;", "parse", &args)
            }
            FLOAT => {
                let boxed = self.alloc("Ljava/lang/Float;")?;
                let value = real(&data)? as f32;
                self.set(&boxed, "value", N(value.to_bits() as i64))?;
                Ok(boxed)
            }
            DOUBLE => {
                let boxed = self.alloc("Ljava/lang/Double;")?;
                self.set(&boxed, "value", N(real(&data)?.to_bits() as i64))?;
                Ok(boxed)
            }
            INT | LONG | BOOL => {
                let n = if &*ty != BOOL {
                    whole(&data)?
                } else {
                    flag(&data).context("expected bool")? as i64
                };
                let boxed = self.alloc(if &*ty == LONG {
                    "Ljava/lang/Long;"
                } else if &*ty == INT {
                    "Ljava/lang/Integer;"
                } else {
                    "Ljava/lang/Boolean;"
                })?;
                self.set(&boxed, "value", N(n))?;
                Ok(boxed)
            }
            MAP | ARRAY | OBJECT_ARRAY => {
                let inner = self
                    .get(codec)?
                    .items
                    .last()
                    .context("missing serializer")?
                    .clone();
                let list = self.alloc(if &*ty == OBJECT_ARRAY {
                    "[Ljava/lang/Object;"
                } else if &*ty == ARRAY {
                    "Ljava/util/ArrayList;"
                } else {
                    "Ljava/util/LinkedHashMap;"
                })?;
                match data {
                    Value::Array(items) if &*ty != MAP => {
                        ensure!(items.len() <= self.room(4096), "array size");
                        for item in items {
                            let v = self.decode_json(&inner, item, depth + 1, config)?;
                            self.edit(&list)?.items.push(v)
                        }
                    }
                    Value::Object(map) if &*ty == MAP => {
                        ensure!(map.len() <= self.room(4096), "map size");
                        let key_codec = self
                            .get(codec)?
                            .items
                            .first()
                            .context("map key serializer")?
                            .clone();
                        for (key, item) in map {
                            let key = match &*self.get(&key_codec)?.class {
                                STRING => S(key.into()),
                                INT | LONG | BOOL | DOUBLE => self.decode_json(
                                    &key_codec,
                                    serde_json::from_str(&key)?,
                                    depth + 1,
                                    config,
                                )?,
                                _ => bail!("unsupported map key serializer"),
                            };
                            let v = self.decode_json(&inner, item, depth + 1, config)?;
                            self.edit(&list)?.items.extend_from_slice(&[key, v])
                        }
                    }
                    _ => bail!("unexpected collection"),
                }
                Ok(list)
            }
            _ => {
                let (unit, m) = self
                    .dex
                    .find(&ty, "deserialize")?
                    .with_context(|| format!("missing deserializer {ty}"))?;
                self.scoped(|vm| {
                    let decoder = vm.alloc("Lkotlinx/serialization/json/JsonDecoder;")?;
                    vm.set(&decoder, "config", config.clone())?;
                    vm.serial.insert(decoder.index()?, data);
                    let result = vm.execute(unit, m, &[codec.clone(), decoder.clone()], depth + 1);
                    vm.serial.remove(&decoder.index()?);
                    result
                })
            }
        }
    }

    fn encode_json(&mut self, codec: &V, value: &V, depth: usize, config: &V) -> Result<Value> {
        ensure!(depth < crate::vm::DEPTH, "serializer depth");
        self.tick(1, "instruction limit")?;
        let ty = self.get(codec)?.class.clone();
        if self.dex.derives(&ty, TRANSFORM) {
            let inner = self
                .field(codec, "serializer", "transform serializer")?
                .clone();
            let data = self.encode_json(&inner, value, depth + 1, config)?;
            let element = self.json_element(data)?;
            let transformed =
                if let Some((unit, method)) = self.dex.find(&ty, "transformSerialize")? {
                    self.execute(unit, method, &[codec.clone(), element], depth + 1)?
                } else {
                    element
                };
            return self.copy_json(&transformed);
        }
        match &*ty {
            NULLABLE if *value == N(0) => Ok(Value::Null),
            NULLABLE => self.encode_json(
                &self
                    .get(codec)?
                    .items
                    .first()
                    .context("nullable serializer")?
                    .clone(),
                value,
                depth + 1,
                config,
            ),
            ENUM => {
                let entry = self
                    .get(codec)?
                    .items
                    .as_chunks::<2>()
                    .0
                    .iter()
                    .find(|pair| pair[1] == *value)
                    .context("unknown enum value")?;
                Ok(json!(entry[0].text()?))
            }
            PAIR | TRIPLE => {
                let codecs = self.copy_items(codec)?;
                let mut out = serde_json::Map::new();
                for (codec, (key, field)) in codecs.iter().zip(PARTS) {
                    let part = self.field(value, field, "tuple part")?.clone();
                    out.insert(
                        key.into(),
                        self.encode_json(codec, &part, depth + 1, config)?,
                    );
                }
                Ok(Value::Object(out))
            }
            STRING => Ok(json!(value.text()?)),
            INT | LONG | BOOL => {
                let n = self.field(value, "value", "expected boxed value")?.num()?;
                Ok(if &*ty != BOOL {
                    json!(n)
                } else {
                    json!(n != 0)
                })
            }
            ARRAY => {
                let inner = self
                    .get(codec)?
                    .items
                    .first()
                    .context("missing serializer")?
                    .clone();
                let items = self.get(value)?.items.clone();
                let mut out = Vec::new();
                for item in items {
                    out.push(self.encode_json(&inner, &item, depth + 1, config)?)
                }
                Ok(Value::Array(out))
            }
            MAP => {
                let [key, inner] = &self.copy_items(codec)?[..] else {
                    bail!("map serializers");
                };
                let mut out = serde_json::Map::new();
                for pair in self.map_pairs(value)?.chunks_exact(2) {
                    let name = match self.encode_json(key, &pair[0], depth + 1, config)? {
                        Value::String(text) => text,
                        name => name.to_string(),
                    };
                    out.insert(name, self.encode_json(inner, &pair[1], depth + 1, config)?);
                }
                Ok(Value::Object(out))
            }
            "Lkotlinx/serialization/json/JsonElementSerializer;"
            | "Lkotlinx/serialization/json/JsonObjectSerializer;"
            | "Lkotlinx/serialization/json/JsonArraySerializer;" => self
                .serial
                .get(&value.index()?)
                .cloned()
                .context("missing element"),
            _ => {
                let (unit, m) = self
                    .dex
                    .find(&ty, "serialize")?
                    .with_context(|| format!("missing serializer {ty}"))?;
                let encoder = self.object(ENCODER, "config", config.clone())?;
                self.serial.insert(encoder.index()?, json!({}));
                self.execute(
                    unit,
                    m,
                    &[codec.clone(), encoder.clone(), value.clone()],
                    depth + 1,
                )?;
                self.serial
                    .remove(&encoder.index()?)
                    .context("missing encoded object")
            }
        }
    }

    fn builder_value(&self, v: &V) -> Result<Value> {
        Ok(match v {
            N(0) => Value::Null,
            S(text) => json!(**text),
            R(_) if &*self.get(v)?.class == "Ljava/lang/Boolean;" => {
                json!(self.get(v)?.fields.get("value") == Some(&N(1)))
            }
            R(_) if matches!(
                &*self.get(v)?.class,
                "Ljava/lang/Integer;"
                    | "Ljava/lang/Long;"
                    | "Ljava/lang/Short;"
                    | "Ljava/lang/Byte;"
            ) =>
            {
                json!(self.field(v, "value", "boxed number")?.num()?)
            }
            _ => self
                .serial
                .get(&v.index()?)
                .cloned()
                .context("unsupported JSON value")?,
        })
    }
    /// With `explicitNulls = false`, elements that may be null and have no default read as null when left out.
    // shortcut: looks at the first 64 elements; widen if a larger class
    // leaves a later one out.
    fn absent_as_null(&mut self, descriptor: &V, depth: usize) -> Result<u64> {
        let fields = &self.get(descriptor)?.fields;
        if let Some(bits) = fields.get("absentAsNull") {
            return Ok(bits.num()? as u64);
        }
        let optional = fields.get("optional0").unwrap_or(&N(0)).num()?;
        let mut bits = 0;
        if let Some(owner) = fields.get("serializer").cloned() {
            let class = self.get(&owner)?.class.clone();
            if let Some((unit, method)) = self.dex.find(&class, "childSerializers")? {
                let children = self.execute(unit, method, &[owner], depth + 1)?;
                for (i, codec) in self.get(&children)?.items.iter().take(64).enumerate() {
                    bits |= ((&*self.get(codec)?.class == NULLABLE) as u64) << i;
                }
            }
        }
        bits &= !(optional as u64);
        self.set(descriptor, "absentAsNull", N(bits as i64))?;
        Ok(bits)
    }
    fn accept_other_names(&mut self, decoder: &V, descriptor: &V, depth: usize) -> Result<()> {
        for i in 0..self.get(descriptor)?.items.len() {
            let known = self
                .get(descriptor)?
                .fields
                .get(format!("annotations{i}").as_str());
            let Some(list) = known.cloned() else { continue };
            for note in self.copy_items(&list)? {
                let class = self.get(&note)?.class.clone();
                if !self
                    .dex
                    .derives(&class, "Lkotlinx/serialization/json/JsonNames;")
                {
                    continue;
                }
                let (unit, method) = self.method(&note, "names", "missing JSON names")?;
                let names = self.execute(unit, method, &[note], depth + 1)?;
                let names = self.copy_items(&names)?;
                let key = self.serial_key(descriptor, i as i64)?;
                let Some(Value::Object(data)) = self.serial.get_mut(&decoder.index()?) else {
                    continue;
                };
                for name in &names {
                    if !data.contains_key(&key) {
                        if let Some(value) = data.remove(name.text()?) {
                            data.insert(key.clone(), value);
                        }
                    }
                }
            }
        }
        Ok(())
    }
    /// A serializer's descriptor; a platform serializer keeps the one it was first asked for, as a format may know a descriptor by which object it is.
    pub(crate) fn descriptor_of(&mut self, codec: &V, depth: usize) -> Result<V> {
        let class = self.get(codec)?.class.clone();
        if let Some((unit, method)) = self.dex.find(&class, "getDescriptor")? {
            return self.execute(unit, method, std::slice::from_ref(codec), depth + 1);
        }
        if let Some(kept) = self.get(codec)?.fields.get("descriptor") {
            return Ok(kept.clone());
        }
        let out = if &*class != NULLABLE {
            let mut items = self.copy_items(codec)?;
            if &*class == ENUM {
                items = items.into_iter().step_by(2).collect();
            }
            let out = self.collection(DESCRIPTOR, items)?;
            self.set(&out, "serializer", codec.clone())?;
            if let Some(name) = self.serial_name(codec)? {
                self.set(&out, "serialName", name)?;
            }
            out
        } else {
            let inner = self.get(codec)?.items.first().context("nullable codec")?;
            let inner = self.descriptor_of(&inner.clone(), depth + 1)?;
            let out = self.with_fields(DESCRIPTOR, &inner)?;
            self.edit(&out)?.items = self.copy_items(&inner)?;
            self.set(&out, "nullable", N(1))?;
            out
        };
        self.set(codec, "descriptor", out.clone())?;
        Ok(out)
    }

    pub fn serialization(&mut self, m: &Member, args: &[V], depth: usize) -> Result<Option<V>> {
        if let Some(value) = self.own_format(m, args, depth)? {
            return Ok(Some(value));
        }
        let value = match (&*m.class, &*m.name, args) {
            (
                "Lkotlinx/serialization/descriptors/SerialDescriptorsKt;",
                "PrimitiveSerialDescriptor",
                [S(name), kind],
            ) => {
                ensure!(
                    !name.is_empty() && name.len() <= 512,
                    "invalid descriptor name"
                );
                let d = self.object(DESCRIPTOR, "serialName", S(name.clone()))?;
                self.set(&d, "kind", kind.clone())?;
                d
            }
            (
                "Lkotlinx/serialization/descriptors/SerialDescriptorsKt;",
                "buildClassSerialDescriptor$default",
                [S(name), parameters, _, N(mask), N(0)],
            ) if mask & 4 != 0 => {
                ensure!(
                    !name.trim().is_empty() && name.len() <= 512,
                    "invalid descriptor name"
                );
                ensure!(
                    self.get(parameters)?.items.is_empty(),
                    "descriptor type parameters"
                );
                let d = self.object(DESCRIPTOR, "serialName", S(name.clone()))?;
                let kind = self.constant(
                    "Lkotlinx/serialization/descriptors/StructureKind$CLASS;",
                    "INSTANCE",
                )?;
                self.set(&d, "kind", kind)?;
                d
            }
            (
                "Lkotlinx/serialization/KSerializer;"
                | "Lkotlinx/serialization/DeserializationStrategy;",
                "getDescriptor",
                [of],
            ) => self.descriptor_of(of, depth)?,
            (
                "Lkotlinx/serialization/descriptors/SerialDescriptorsKt;",
                "SerialDescriptor",
                [S(name), original],
            ) => {
                let d = self.with_fields(DESCRIPTOR, original)?;
                self.set(&d, "serialName", S(name.clone()))?;
                d
            }
            ("Lkotlinx/serialization/json/JsonDecoder;", "decodeJsonElement", [r]) => {
                let value = self.copy_json(r)?;
                self.json_element(value)?
            }
            ("Lkotlinx/serialization/encoding/Decoder;", "decodeString", [r]) => {
                let text = self
                    .serial
                    .get(&r.index()?)
                    .and_then(Value::as_str)
                    .context("expected string")?;
                self.bytes = self.bytes.checked_sub(text.len()).context("JSON limit")?;
                S(text.into())
            }
            ("Lkotlinx/serialization/encoding/Encoder;", "encodeString", [r, S(text)]) => {
                self.spend(text.len(), "JSON limit")?;
                self.serial.insert(r.index()?, json!(&**text));
                N(0)
            }
            (
                "Lkotlinx/serialization/internal/EnumsKt;",
                "createAnnotatedEnumSerializer" | "createSimpleEnumSerializer",
                [name, values, rest @ ..],
            ) => {
                let codec = self.object(ENUM, "serialName", name.clone())?;
                let labels = if let Some(v @ R(_)) = rest.first() {
                    self.copy_items(v)?
                } else {
                    vec![]
                };
                for (i, v) in self.copy_items(values)?.into_iter().enumerate() {
                    let label = labels
                        .get(i)
                        .filter(|v| matches!(v, S(_)))
                        .or_else(|| self.get(&v).ok()?.fields.get("name"))
                        .context("enum name")?
                        .clone();
                    self.edit(&codec)?.items.extend([label, v]);
                }
                codec
            }
            (
                "Lkotlinx/serialization/SealedClassSerializer;",
                "<init>",
                [r, name, base, types, codecs, ..],
            ) => {
                let items = self.copy_items(codecs)?;
                ensure!(
                    items.len() == self.get(types)?.items.len() && items.len() <= 256,
                    "invalid serializers"
                );
                self.set(r, "serialName", name.clone())?;
                self.set(r, "base", base.clone())?;
                self.edit(r)?.items = items;
                N(0)
            }
            (
                "Lkotlinx/serialization/json/JsonObject;"
                | "Lkotlinx/serialization/json/JsonElement;"
                | "Lkotlinx/serialization/json/JsonArray;"
                | "Lkotlinx/serialization/json/JsonPrimitive;",
                "toString",
                [r],
            ) => {
                let text = self
                    .serial
                    .get(&r.index()?)
                    .context("JSON value")?
                    .to_string();
                self.spend(text.len(), "JSON output budget")?;
                S(text.into())
            }
            ("Lkotlinx/serialization/json/JsonElementKt;", "JsonPrimitive", [v]) => {
                let item = self.builder_value(v)?;
                self.json_element(item)?
            }
            ("Lkotlinx/serialization/json/JsonObjectBuilder;", "<init>", [r]) => {
                self.serial.insert(r.index()?, json!({}));
                N(0)
            }
            ("Lkotlinx/serialization/json/JsonArrayBuilder;", "<init>", [r]) => {
                self.serial.insert(r.index()?, json!([]));
                N(0)
            }
            (
                "Lkotlinx/serialization/json/JsonElementBuildersKt;"
                | "Lkotlinx/serialization/json/JsonArrayBuilder;",
                "add",
                [r, v],
            ) => {
                let item = self.builder_value(v)?;
                let room = self.room(4096);
                self.spend(json_len(&item), "JSON budget")?;
                let values = self
                    .serial
                    .get_mut(&r.index()?)
                    .and_then(Value::as_array_mut)
                    .context("JSON array builder")?;
                ensure!(values.len() < room, "JSON array size");
                values.push(item);
                N(1)
            }
            ("Lkotlinx/serialization/json/JsonObjectBuilder;", method @ "put", [r, S(key), v])
            | (
                "Lkotlinx/serialization/json/JsonElementBuildersKt;",
                method @ ("put" | "putJsonArray" | "putJsonObject"),
                [r, S(key), v],
            ) => {
                let val = if method == "put" {
                    self.builder_value(v)?
                } else {
                    let (kind, initial) = if method == "putJsonArray" {
                        ("Lkotlinx/serialization/json/JsonArrayBuilder;", json!([]))
                    } else {
                        ("Lkotlinx/serialization/json/JsonObjectBuilder;", json!({}))
                    };
                    let nested = self.alloc(kind)?;
                    self.serial.insert(nested.index()?, initial);
                    let (unit, f) = self.method(v, "invoke", "JSON builder lambda")?;
                    self.execute(unit, f, &[v.clone(), nested.clone()], depth + 1)?;
                    self.serial
                        .remove(&nested.index()?)
                        .context("nested builder")?
                };
                self.spend(key.len() + json_len(&val), "JSON budget")?;
                let map = self
                    .serial
                    .get_mut(&r.index()?)
                    .and_then(Value::as_object_mut)
                    .context("JSON builder")?;
                match map.insert(key.to_string(), val) {
                    Some(old) => self.json_element(old)?,
                    None => N(0),
                }
            }
            (
                "Lkotlinx/serialization/json/JsonObjectBuilder;"
                | "Lkotlinx/serialization/json/JsonArrayBuilder;",
                "build",
                [r],
            ) => self.json_element(
                self.serial
                    .get(&r.index()?)
                    .context("JSON builder")?
                    .clone(),
            )?,
            (
                "Lkotlinx/serialization/json/JsonBuilder;"
                | "Lkotlinx/serialization/StringFormat;"
                | JSON
                | "Lkotlinx/serialization/json/Json$Default;",
                "getSerializersModule",
                [r],
            ) => {
                if let Some(module) = self.get(r)?.fields.get("module") {
                    module.clone()
                } else {
                    self.alloc("Lkotlinx/serialization/modules/SerializersModule;")?
                }
            }
            ("Lkotlinx/serialization/json/JsonBuilder;", "setSerializersModule", [r, module]) => {
                self.set(r, "module", module.clone())?;
                N(0)
            }
            ("Lkotlinx/serialization/modules/SerializersModuleBuilder;", "<init>", [r]) => {
                self.edit(r)?.items.clear();
                N(0)
            }
            (
                "Lkotlinx/serialization/modules/PolymorphicModuleBuilder;",
                "<init>",
                [r, ty, codec],
            ) => {
                self.set(r, "base", ty.clone())?;
                self.set(r, "codec", codec.clone())?;
                N(0)
            }
            (
                "Lkotlinx/serialization/modules/PolymorphicModuleBuilder;",
                "defaultDeserializer",
                [r, block],
            ) => {
                self.set(r, "default", block.clone())?;
                N(0)
            }
            (
                "Lkotlinx/serialization/modules/PolymorphicModuleBuilder;",
                "buildTo",
                [r, target],
            ) => {
                ensure!(self.get(target)?.items.len() < 128, "module limit");
                self.edit(target)?.items.push(r.clone());
                N(0)
            }
            ("Lkotlinx/serialization/modules/SerializersModuleBuilder;", "build", [r])
            | ("Lkotlinx/serialization/modules/SerializersModuleKt;", "plus", [r, _]) => {
                let out = self.alloc("Lkotlinx/serialization/modules/SerializersModule;")?;
                let mut items = self.copy_items(r)?;
                if let [_, other] = args {
                    items.extend(self.copy_items(other)?);
                }
                ensure!(items.len() <= 128, "module limit");
                self.edit(&out)?.items = items;
                out
            }
            ("Lkotlinx/serialization/json/JsonKt;", "Json" | "Json$default", [base, block, ..]) => {
                let json = self.alloc("Lkotlinx/serialization/json/JsonBuilder;")?;
                if let R(_) = base {
                    self.edit(&json)?.fields = self.get(base)?.fields.clone();
                }
                let (unit, method) = self.method(block, "invoke", "missing Json configuration")?;
                self.execute(unit, method, &[block.clone(), json.clone()], depth + 1)?;
                self.edit(&json)?.class = JSON.into();
                json
            }
            ("Lkotlinx/serialization/json/JsonBuilder;", "setNamingStrategy", [r, strategy]) => {
                self.set(r, "naming", strategy.clone())?;
                N(0)
            }
            (
                "Lkotlinx/serialization/json/JsonBuilder;",
                "setLenient"
                | "setAllowTrailingComma"
                | "setAllowComments"
                | "setIgnoreUnknownKeys"
                | "setAllowSpecialFloatingPointValues"
                | "setCoerceInputValues"
                | "setEncodeDefaults"
                | "setExplicitNulls",
                [r, value],
            ) => {
                self.set(r, &m.name, value.clone())?;
                N(0)
            }
            (TRANSFORM, "<init>", [r, codec]) => {
                self.set(r, "serializer", codec.clone())?;
                N(0)
            }
            (ARRAY | MAP | OBJECT_ARRAY | PAIR | TRIPLE, "<init>", [r, codecs @ ..]) => {
                ensure!((1..=3).contains(&codecs.len()), "bad serializer count");
                self.edit(r)?.items = codecs.to_vec();
                N(0)
            }
            (
                "Lkotlinx/serialization/builtins/BuiltinSerializersKt;",
                "ListSerializer",
                [value],
            ) => self.collection(ARRAY, vec![value.clone()])?,
            (
                "Lkotlinx/serialization/builtins/BuiltinSerializersKt;",
                "MapSerializer",
                [key, value],
            ) => self.collection(MAP, vec![key.clone(), value.clone()])?,
            (
                "Lkotlinx/serialization/builtins/BuiltinSerializersKt;",
                "serializer",
                [companion],
            ) => {
                let codec = match &*self.get(companion)?.class {
                    "Lkotlin/jvm/internal/StringCompanionObject;" => STRING,
                    "Lkotlin/jvm/internal/IntCompanionObject;" => INT,
                    "Lkotlin/jvm/internal/LongCompanionObject;" => LONG,
                    "Lkotlin/jvm/internal/DoubleCompanionObject;" => DOUBLE,
                    "Lkotlin/jvm/internal/FloatCompanionObject;" => FLOAT,
                    "Lkotlin/jvm/internal/BooleanCompanionObject;" => BOOL,
                    _ => bail!("unsupported primitive serializer"),
                };
                self.alloc(codec)?
            }
            ("Lkotlinx/serialization/builtins/BuiltinSerializersKt;", "getNullable", [codec]) => {
                let n = self.alloc(NULLABLE)?;
                self.edit(&n)?.items.push(codec.clone());
                n
            }
            (
                "Lkotlinx/serialization/internal/PluginExceptionsKt;",
                "throwMissingFieldException",
                _,
            ) => return Err(GuestException::MissingField.into()),
            (DESCRIPTOR, "getElementAnnotations", [r, N(index)]) => {
                let count = self.get(r)?.items.len();
                ensure!(usize::try_from(*index)? < count, "descriptor index");
                if let Some(v) = self
                    .get(r)?
                    .fields
                    .get(format!("annotations{index}").as_str())
                {
                    v.clone()
                } else {
                    self.alloc("Ljava/util/List;")?
                }
            }
            (
                "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
                "pushAnnotation",
                [r, annotation],
            ) => {
                let i = self
                    .get(r)?
                    .items
                    .len()
                    .checked_sub(1)
                    .context("missing annotated element")?;
                let key = format!("annotations{i}");
                let list = if let Some(v) = self.get(r)?.fields.get(key.as_str()) {
                    v.clone()
                } else {
                    let list = self.alloc("Ljava/util/List;")?;
                    self.set(r, &key, list.clone())?;
                    list
                };
                ensure!(self.get(&list)?.items.len() < 64, "annotation limit");
                self.edit(&list)?.items.push(annotation.clone());
                N(0)
            }
            (DESCRIPTOR, "getElementsCount", [r]) => N(self.get(r)?.items.len() as i64),
            (DESCRIPTOR, "getElementName", [r, N(index)]) => S(self.serial_key(r, *index)?.into()),
            (DESCRIPTOR, "isElementOptional", [r, N(index)]) => {
                let i = usize::try_from(*index)?;
                ensure!(i < self.get(r)?.items.len(), "descriptor index");
                let group = if i < 64 { "optional0" } else { "optional1" };
                let bits = self.get(r)?.fields.get(group).unwrap_or(&N(0)).num()?;
                N((bits >> (i % 64)) & 1)
            }
            (DESCRIPTOR, "getElementDescriptor", [r, N(index)]) => {
                let owner = self
                    .field(r, "serializer", "descriptor serializer")?
                    .clone();
                let (unit, method) =
                    self.method(&owner, "childSerializers", "missing child serializers")?;
                let children = self.execute(unit, method, &[owner], depth + 1)?;
                let codec = self
                    .get(&children)?
                    .items
                    .get(usize::try_from(*index)?)
                    .context("descriptor index")?
                    .clone();
                self.descriptor_of(&codec, depth)?
            }
            (DESCRIPTOR, "isNullable", [r]) => {
                N(self.get(r)?.fields.contains_key("nullable") as i64)
            }
            (DESCRIPTOR, "getSerialName", [r]) => {
                self.field(r, "serialName", "descriptor name")?.clone()
            }
            (
                "Lkotlinx/serialization/json/okio/OkioStreamsKt;",
                "decodeFromBufferedSource",
                [json, codec, source @ R(_)],
            ) => {
                let bytes = self.read_all(source, depth)?;
                let text = String::from_utf8_lossy(&bytes);
                self.spend(text.len(), "JSON size")?;
                self.decode_text(codec, &text, depth + 1, json)?
            }
            (
                "Lkotlinx/serialization/json/okio/OkioStreamsKt;",
                "decodeFromBufferedSource",
                [json, codec, S(text)],
            )
            | (JSON, "decodeFromString", [json, codec, S(text)]) => {
                self.spend(text.len(), "JSON size")?;
                self.decode_text(codec, text, depth + 1, json)?
            }
            (
                JSON | "Lkotlinx/serialization/json/Json$Default;",
                "parseToJsonElement",
                [config, S(text)],
            ) => {
                ensure!(text.len() <= self.bytes, "JSON input budget");
                let text = self.json_input(text, config)?;
                self.json_element(Self::parse_json(&text)?)?
            }
            (JSON, "decodeFromJsonElement", [json, codec, element]) => {
                let data = self
                    .serial
                    .get(&element.index()?)
                    .context("missing element")?
                    .clone();
                self.decode_json(codec, data, depth + 1, json)?
            }
            (
                "Lkotlinx/serialization/json/okio/OkioStreamsKt;",
                "encodeToBufferedSink",
                [config, codec, obj, sink],
            ) => {
                let text = self.encode_json(codec, obj, depth + 1, config)?.to_string();
                let path = self
                    .field(sink, "file", "sink of a file")?
                    .text()?
                    .to_owned();
                self.write_file(&path, text)?;
                N(0)
            }
            (
                JSON | "Lkotlinx/serialization/StringFormat;",
                "encodeToJsonElement" | "encodeToString",
                [config, codec, obj],
            ) => {
                let data = self.encode_json(codec, obj, depth + 1, config)?;
                let text = data.to_string();
                self.spend(text.len(), "JSON size")?;
                if &*m.name == "encodeToString" {
                    S(text.into())
                } else {
                    let obj = self.alloc("Lkotlinx/serialization/json/JsonObject;")?;
                    self.serial.insert(obj.index()?, data);
                    obj
                }
            }
            (
                "Lkotlinx/serialization/encoding/Decoder;"
                | "Lkotlinx/serialization/encoding/Encoder;",
                "beginStructure",
                [r, descriptor],
            ) => {
                self.accept_other_names(r, descriptor, depth)?;
                let config = self.field(r, "config", "json config")?;
                if let Some(strategy) = self
                    .get(config)?
                    .fields
                    .get("naming")
                    .cloned()
                    .filter(|s| *s != N(0))
                {
                    let (unit, method) =
                        self.method(&strategy, "serialNameForJson", "missing naming strategy")?;
                    let names = self.copy_items(descriptor)?;
                    let mut seen = std::collections::HashSet::new();
                    let mut keys = Vec::with_capacity(names.len());
                    for (i, name) in names.into_iter().enumerate() {
                        let key = self.execute(
                            unit,
                            method,
                            &[strategy.clone(), descriptor.clone(), N(i as i64), name],
                            depth + 1,
                        )?;
                        let text = key.text()?;
                        ensure!(
                            text.len() <= 1024 && seen.insert(text.to_owned()),
                            "invalid or duplicate JSON field"
                        );
                        keys.push(key);
                    }
                    self.edit(r)?.items = keys;
                }
                r.clone()
            }
            (ENCODER | DECODER, "endStructure", [_, _]) => N(0),
            (DECODER, "decodeSequentially", [_])
            | (ENCODER, "shouldEncodeElementDefault", [_, _, _]) => N(0),
            (DECODER, "decodeElementIndex", [r, descriptor]) => {
                let config = self.get(r)?.fields.get("config").cloned();
                let config = self.get(&config.context("json config")?)?;
                let absent = if config.fields.get("setExplicitNulls") == Some(&N(0)) {
                    self.absent_as_null(descriptor, depth)?
                } else {
                    0
                };
                let data = self.serial.get(&r.index()?).context("decoder")?;
                let offset = self.get(r)?.fields.get("offset").map_or(Ok(0), V::num)?;
                let mut next = -1;
                let keys = if self.get(r)?.items.is_empty() {
                    descriptor
                } else {
                    r
                };
                for (i, key) in self
                    .get(keys)?
                    .items
                    .iter()
                    .enumerate()
                    .skip(offset as usize)
                {
                    if data.get(key.text()?).is_some() || i < 64 && absent >> i & 1 == 1 {
                        next = i as i64;
                        break;
                    }
                }
                self.set(r, "offset", N(next + 1))?;
                N(next)
            }
            (DECODER, name, [r, desc, N(i), rest @ ..])
                if name.starts_with("decode") && name.ends_with("Element") =>
            {
                let key = self.serial_key(
                    if self.get(r)?.items.is_empty() {
                        desc
                    } else {
                        r
                    },
                    *i,
                )?;
                let decoder = self.serial.get_mut(&r.index()?).context("decoder")?;
                let data = match decoder.get_mut(key.as_str()) {
                    Some(data) => data.take(),
                    None if name == "decodeNullableSerializableElement" => Value::Null,
                    None => bail!("missing data"),
                };
                match name {
                    "decodeDoubleElement" => N(real(&data)?.to_bits() as i64),
                    "decodeFloatElement" => N((real(&data)? as f32).to_bits() as i64),
                    "decodeLongElement" | "decodeIntElement" => N(whole(&data)?),
                    "decodeBooleanElement" => {
                        N(flag(&data).with_context(|| format!("expected boolean {data}"))? as i64)
                    }
                    "decodeStringElement" => {
                        self.json_text(data, self.field(r, "config", "json config")?)?
                    }
                    "decodeNullableSerializableElement" if data.is_null() => N(0),
                    "decodeNullableSerializableElement" | "decodeSerializableElement" => self
                        .decode_json(
                            rest.first().context("missing serializer")?,
                            data,
                            depth + 1,
                            &self.field(r, "config", "json config")?.clone(),
                        )?,
                    _ => bail!("unsupported decoder {name}"),
                }
            }
            (ENCODER, name, [r, desc, N(i), rest @ ..])
                if name.starts_with("encode") && name.ends_with("Element") =>
            {
                let key = self.serial_key(
                    if self.get(r)?.items.is_empty() {
                        desc
                    } else {
                        r
                    },
                    *i,
                )?;
                let value = match (name, rest) {
                    ("encodeBooleanElement", [N(n)]) => json!(*n != 0),
                    ("encodeIntElement", [N(n)]) | ("encodeLongElement", [N(n), _]) => json!(n),
                    ("encodeDoubleElement", [N(n), _]) => json!(f64::from_bits(*n as u64)),
                    ("encodeFloatElement", [N(n)]) => json!(f32::from_bits(*n as u32)),
                    ("encodeStringElement", [S(s)]) => {
                        self.spend(s.len(), "JSON limit")?;
                        json!(&**s)
                    }
                    ("encodeNullableSerializableElement", [_, N(0)]) => Value::Null,
                    (
                        "encodeSerializableElement" | "encodeNullableSerializableElement",
                        [codec, v],
                    ) => self.encode_json(
                        codec,
                        v,
                        depth + 1,
                        &self.field(r, "config", "json config")?.clone(),
                    )?,
                    _ => bail!("unsupported encoder {name}"),
                };
                self.serial.get_mut(&r.index()?).context("encoder")?[key] = value;
                N(0)
            }
            _ => return Ok(None),
        };
        Ok(Some(value))
    }
}

#[cfg(test)]
#[test]
fn the_json_budget_is_the_length_of_the_compact_text() {
    let value = json!({"한글":"\"\\\n\u{1}😀","n":[1,-2.5,1e300,null,true,{"a":{}}],"":[]});
    assert_eq!(json_len(&value), value.to_string().len());
    assert_eq!(json_len(&Value::Null), 4);
}
