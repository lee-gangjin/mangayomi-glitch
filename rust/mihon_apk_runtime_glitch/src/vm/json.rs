use super::*;

impl Vm<'_> {
    pub(super) fn json(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            ("Lkotlinx/serialization/json/JsonElementKt;", "JsonPrimitive", [S(text)]) => {
                return self.json_element(serde_json::Value::String(text.to_string()))
            }
            ("Lkotlinx/serialization/json/JsonElementKt;", "JsonPrimitive", [N(0)]) => {
                return self.json_element(serde_json::Value::Null)
            }
            ("Lkotlinx/serialization/json/JsonPrimitive;", "isString", [r]) => {
                return Ok(N(self
                    .serial
                    .get(&r.index()?)
                    .context("missing JSON primitive")?
                    .is_string() as i64))
            }
            (
                "Lkotlinx/serialization/json/JsonElementKt;",
                "getJsonPrimitive" | "getJsonObject" | "getJsonArray",
                [r],
            ) => {
                let kind = m.name.strip_prefix("get").context("JSON type")?;
                ensure!(
                    self.dex.derives(
                        &self.get(r)?.class,
                        &format!("Lkotlinx/serialization/json/{kind};")
                    ),
                    "JSON type mismatch"
                );
                return Ok(r.clone());
            }
            (
                "Lkotlinx/serialization/json/JsonElementKt;",
                "getBoolean" | "getDouble" | "getFloat",
                [r],
            ) => {
                let item = self.serial.get(&r.index()?).context("missing JSON value")?;
                let text = item.as_str().map_or(item.to_string(), str::to_owned);
                let bad = GuestException::Raised(
                    "Ljava/lang/IllegalStateException;",
                    "unexpected JSON primitive",
                );
                return Ok(N(match &*m.name {
                    "getBoolean" => text.parse::<bool>().context(bad)? as i64,
                    "getDouble" => text.parse::<f64>().context(bad)?.to_bits() as i64,
                    _ => text.parse::<f32>().context(bad)?.to_bits() as i64,
                }));
            }
            (
                "Lkotlinx/serialization/json/JsonElementKt;",
                numeric @ ("getInt" | "getLong"),
                [r],
            ) => {
                let item = self
                    .serial
                    .get(&r.index()?)
                    .context("missing JSON number")?;
                let n = item
                    .as_i64()
                    .or_else(|| item.as_str()?.parse().ok())
                    .context("invalid JSON integer")?;
                if numeric == "getInt" {
                    i32::try_from(n).context("JSON integer out of range")?;
                }
                return Ok(N(n));
            }
            ("Lkotlinx/serialization/json/JsonElementKt;", "getLongOrNull", [r]) => {
                let item = self
                    .serial
                    .get(&r.index()?)
                    .context("missing JSON number")?;
                let number = item.as_i64().or_else(|| item.as_str()?.parse().ok());
                let Some(number) = number else {
                    return Ok(N(0));
                };
                return self.object("Ljava/lang/Long;", "value", N(number));
            }
            ("Lkotlinx/serialization/json/JsonElementKt;", "getDoubleOrNull", [r]) => {
                let item = self
                    .serial
                    .get(&r.index()?)
                    .context("missing JSON number")?;
                let number = item.as_f64().or_else(|| item.as_str()?.trim().parse().ok());
                let Some(number) = number else {
                    return Ok(N(0));
                };
                return self.object("Ljava/lang/Double;", "value", N(number.to_bits() as i64));
            }
            ("Lkotlinx/serialization/json/JsonElementKt;", "getContentOrNull", [r])
            | ("Lkotlinx/serialization/json/JsonPrimitive;", "getContent", [r]) => {
                let item = self
                    .serial
                    .get(&r.index()?)
                    .context("missing JSON primitive")?;
                if item.is_null() && &*m.name == "getContentOrNull" {
                    return Ok(N(0));
                }
                let text = item
                    .as_str()
                    .map(str::to_string)
                    .unwrap_or_else(|| item.to_string());
                self.spend(text.len(), "JSON budget")?;
                return Ok(S(text.into()));
            }
            (
                "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
                "<init>",
                [r, S(name), serializer, N(size)],
            ) => {
                ensure!((0..=128).contains(size), "descriptor size");
                self.set(r, "serialName", S(name.clone()))?;
                self.set(r, "serializer", serializer.clone())?;
            }
            (
                "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
                "addElement",
                [r, S(key), N(optional)],
            ) => {
                let index = self.get(r)?.items.len();
                ensure!(index < 128, "descriptor size");
                if *optional != 0 {
                    let group = if index < 64 { "optional0" } else { "optional1" };
                    let mask = self.get(r)?.fields.get(group).unwrap_or(&N(0)).num()?;
                    self.set(r, group, N(mask | (1i64 << (index % 64))))?;
                }
                self.edit(r)?.items.push(S(key.clone()));
            }
            ("Lkotlinx/serialization/json/JsonObject$Companion;", "serializer", [_]) => {
                return self.alloc("Lkotlinx/serialization/json/JsonObjectSerializer;")
            }
            ("Lkotlinx/serialization/json/JsonArray$Companion;", "serializer", [_]) => {
                return self.alloc("Lkotlinx/serialization/json/JsonArraySerializer;")
            }
            ("Lkotlinx/serialization/json/JsonElement$Companion;", "serializer", [_]) => {
                return self.alloc("Lkotlinx/serialization/json/JsonElementSerializer;")
            }
            (
                "Lkotlinx/serialization/json/JsonElementKt;",
                "getIntOrNull" | "getBooleanOrNull",
                [r],
            ) => {
                let item = self.serial.get(&r.index()?).context("missing JSON value")?;
                let text = item.as_str().map(str::to_owned).unwrap_or(item.to_string());
                let (class, n) = if &*m.name == "getIntOrNull" {
                    (
                        "Ljava/lang/Integer;",
                        text.parse::<i32>().ok().map(i64::from),
                    )
                } else {
                    (
                        "Ljava/lang/Boolean;",
                        text.parse::<bool>().ok().map(i64::from),
                    )
                };
                let Some(n) = n else { return Ok(N(0)) };
                return self.object(class, "value", N(n));
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }
}
