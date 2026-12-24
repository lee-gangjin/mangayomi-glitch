use super::*;

impl Vm<'_> {
    pub(super) fn lang(&mut self, m: &Member, args: &[V], depth: usize) -> Result<V> {
        let class = &*m.class;
        match (class, &*m.name, args) {
            (ty, "<init>", [r, bound @ .., owner, S(name), S(signature), N(flags)])
                if property_type(ty).is_some() && bound.len() <= 1 =>
            {
                let (arity, mutable) = property_type(ty).context("property type")?;
                ensure!(
                    name.len() <= 256 && signature.len() <= 1024,
                    "property name limit"
                );
                self.set(r, "owner", owner.clone())?;
                self.set(r, "name", S(name.clone()))?;
                self.set(r, "signature", S(signature.clone()))?;
                self.set(r, "static", N(flags & 1))?;
                self.set(r, "arity", N(arity))?;
                self.set(r, "mutable", N(mutable as i64))?;
                if let [receiver] = bound {
                    self.set(r, "bound", receiver.clone())?;
                }
            }
            (
                "Lkotlin/jvm/internal/Reflection;",
                "mutableProperty0" | "mutableProperty1" | "mutableProperty2" | "property0"
                | "property1" | "property2",
                [r],
            ) if self.get(r)?.fields.contains_key("arity") => return Ok(r.clone()),
            (ty, method, [r, rest @ ..])
                if (property_type(ty).is_some()
                    || ty.starts_with("Lkotlin/reflect/K")
                    || ty == "Lkotlin/jvm/internal/CallableReference;")
                    && matches!(
                        method,
                        "getName" | "getSignature" | "get" | "set" | "call" | "invoke"
                    )
                    && self.get(r)?.fields.contains_key("arity") =>
            {
                let fields = &self.get(r)?.fields;
                let field = |key: &str| fields.get(key).context("incomplete property");
                if method == "getName" {
                    return Ok(field("name")?.clone());
                }
                if method == "getSignature" {
                    return Ok(field("signature")?.clone());
                }
                let setter = method == "set";
                ensure!(!setter || field("mutable")? == &N(1), "read-only property");
                let mut args = fields.get("bound").cloned().into_iter().collect::<Vec<_>>();
                let inputs = if let ("call", [array]) = (method, rest) {
                    self.get(array)?.items.as_slice()
                } else {
                    rest
                };
                ensure!(
                    inputs.len() == field("arity")?.num()? as usize + setter as usize,
                    "property arity"
                );
                args.extend_from_slice(inputs);
                let owner = self
                    .field(field("owner")?, "name", "property owner")?
                    .text()?;
                if field("static")? == &N(0) {
                    let receiver = args.first().context("missing property receiver")?;
                    ensure!(
                        self.dex.derives(&self.get(receiver)?.class, owner),
                        "property receiver mismatch"
                    );
                }
                let (getter, _) = field("signature")?
                    .text()?
                    .split_once('(')
                    .context("property signature")?;
                let suffix = getter
                    .strip_prefix("get")
                    .or_else(|| getter.strip_prefix("is"))
                    .context("property getter")?;
                ensure!(!suffix.is_empty(), "empty property");
                let name = if setter {
                    format!("set{suffix}")
                } else {
                    getter.to_owned()
                };
                let (unit, method) = self
                    .dex
                    .find(owner, &name)?
                    .context("missing APK property accessor")?;
                return self.execute(unit, method, &args, depth + 1);
            }
            ("Ljava/lang/reflect/Array;", "getLength", [array])
                if self.get(array)?.class.starts_with('[') =>
            {
                return Ok(N(self.get(array)?.items.len() as i64))
            }
            ("Ljava/lang/System;", "getProperty", [S(k)]) if &**k == "http.agent" => {
                return Ok(S(
                    concat!("Mihon-APK-Runtime/", env!("CARGO_PKG_VERSION")).into()
                ))
            }
            ("Ljava/lang/System;", "arraycopy", [from, N(start), to, N(offset), N(count)]) => {
                let (start, offset, count) = (
                    usize::try_from(*start)?,
                    usize::try_from(*offset)?,
                    usize::try_from(*count)?,
                );
                let src = self.get(from)?;
                ensure!(
                    src.class.starts_with('[') && src.class == self.get(to)?.class,
                    "array type mismatch"
                );
                let range = src
                    .items
                    .get(start..)
                    .and_then(|s| s.get(..count))
                    .context("source range")?;
                ensure!(
                    range.len() <= self.bytes / std::mem::size_of::<V>(),
                    "array budget"
                );
                let data = range.to_vec();
                self.bytes -= data.len() * std::mem::size_of::<V>();
                self.edit(to)?
                    .items
                    .get_mut(offset..)
                    .and_then(|s| s.get_mut(..count))
                    .context("destination range")?
                    .clone_from_slice(&data);
            }

            ("Leu/kanade/tachiyomi/network/HttpException;", "<init>", [r, N(code)]) => {
                ensure!((100..=599).contains(code), "invalid HTTP status");
                self.set(r, "code", N(*code))?;
                *self.edit(r)?.buffer = format!("HTTP {code}");
            }
            ("Leu/kanade/tachiyomi/network/HttpException;", "getCode", [r]) => {
                return self.field(r, "code", "missing HTTP code").cloned();
            }
            ("Ljava/lang/Throwable;", "setStackTrace", [r, trace]) => {
                ensure!(
                    self.get(trace)?.class.starts_with('['),
                    "stack trace array required"
                );
                self.set(r, "stackTrace", trace.clone())?;
            }
            ("Ljava/lang/Throwable;", "getStackTrace", [r]) => {
                if let Some(trace) = self.get(r)?.fields.get("stackTrace") {
                    return Ok(trace.clone());
                }
                return self.alloc("[Ljava/lang/StackTraceElement;");
            }
            ("Ljava/lang/UnsupportedOperationException;", "<init>", [r]) => {
                *self.edit(r)?.buffer = "unsupported operation".into()
            }
            ("Ljava/util/logging/Logger;", "getLogger", [_]) => return self.alloc(class),
            ("Ljava/util/logging/Logger;", "log", _) => (),
            ("Ljava/lang/Class;", "getName", [r]) => {
                let name = self.field(r, "name", "bad class")?.text()?;
                let name = match name.strip_prefix('L') {
                    Some(name) => name.trim_end_matches(';').replace('/', "."),
                    None if name.starts_with('[') => name.replace('/', "."),
                    None => bail!("primitive class name"),
                };
                return self.string(name);
            }
            ("Ljava/lang/Class;", "getSimpleName", [r]) => {
                let name = self.field(r, "name", "bad class")?.text()?;
                return Ok(S(name
                    .trim_end_matches(';')
                    .rsplit(['/', '$'])
                    .next()
                    .context("class name")?
                    .into()));
            }
            ("Ljava/lang/System;", "getProperty", [S(key)]) => {
                return Ok(match &**key {
                    "line.separator" => S("\n".into()),
                    _ => N(0),
                })
            }
            ("Ljava/lang/System;", "currentTimeMillis", []) => {
                return Ok(N(self.wall()));
            }

            ("Lkotlin/jvm/internal/Reflection;", "typeOf" | "nullableTypeOf", [token])
                if &*self.get(token)?.class == "Ljava/lang/Class;" =>
            {
                return self.object("Lkotlin/reflect/KType;", "classifier", token.clone());
            }
            ("Lkotlin/reflect/KType;", "getClassifier", [ty]) => {
                return self.field(ty, "classifier", "type classifier").cloned()
            }
            ("Lkotlin/jvm/internal/Reflection;", "getOrCreateKotlinClass", [r])
                if &*self.get(r)?.class == "Ljava/lang/Class;" =>
            {
                return Ok(r.clone())
            }
            ("Ljava/lang/Class;", "getMethod" | "getConstructor", _) => {
                return Err(GuestException::MissingMethod.into())
            }
            ("Ljava/lang/Enum;", "<init>", [r, name, n]) => {
                self.set(r, "name", name.clone())?;
                self.set(r, "ordinal", n.clone())?
            }
            ("Ljava/lang/Enum;", "name" | "ordinal", [r]) => {
                return self
                    .get(r)?
                    .fields
                    .get(&m.name)
                    .cloned()
                    .context("bad enum")
            }
            ("Ljava/lang/Enum;", "compareTo", [a, b]) => return Ok(N(self.compare_values(a, b)?)),
            ("Ljava/lang/Enum;", "valueOf", [token, S(name)]) => {
                let owner = self.field(token, "name", "class token")?.text()?.to_owned();
                self.initialize(&owner, depth)?;
                let slot = self.statics.get(owner.as_str()).context("enum class")?;
                let known = self.get(slot)?.fields.iter().map(|(_, entry)| entry);
                let entry = known.into_iter().find(|entry| {
                    self.get(entry).is_ok_and(|entry| {
                        *entry.class == *owner && entry.fields.get("name") == Some(&S(name.clone()))
                    })
                });
                return entry.cloned().context(GuestException::Raised(
                    "Ljava/lang/IllegalArgumentException;",
                    "no such enum constant",
                ));
            }
            ("Lkotlin/enums/EnumEntriesKt;", "enumEntries", [r]) => return Ok(r.clone()),
            ("Ljava/io/File;", "<init>", [file, dir, part @ S(_)]) => {
                let resolved = self.host(
                    &Member::host("Lkotlin/io/FilesKt;", "resolve"),
                    &[dir.clone(), part.clone()],
                    depth,
                )?;
                self.edit(file)?.fields = self.get(&resolved)?.fields.clone();
                return Ok(N(0));
            }
            ("Lkotlin/io/FilesKt;", "resolve", [dir, S(part)]) => {
                ensure!(
                    !part.is_empty()
                        && part.len() <= 256
                        && !part.contains(['/', '\\', ':', '\0'])
                        && part.as_ref() != ".."
                        && part.as_ref() != ".",
                    "invalid cache path"
                );
                let root = self.field(dir, "path", "missing cache path")?.text()?;
                ensure!(root.len() < 512, "cache depth");
                let key = format!("{root}/{part}");
                if let Some(file) = self.cache.get(&key) {
                    return Ok(file.clone());
                }
                ensure!(self.cache.len() < 128, "cache entries");
                let file = self.object("Ljava/io/File;", "path", S(key.clone().into()))?;
                self.pin();
                self.cache.insert(key, file.clone());
                return Ok(file);
            }
            ("Ljava/io/File;", "exists" | "isDirectory" | "isFile", [file]) => {
                let file = self.get(file)?;
                let held = match file.fields.get("path") {
                    Some(S(path)) => self.files.contains_key(&**path),
                    _ => false,
                };
                let directory = file.fields.contains_key("directory");
                return Ok(N(match &*m.name {
                    "exists" => held || directory,
                    "isFile" => held,
                    _ => directory,
                } as i64));
            }
            ("Ljava/io/File;", "lastModified" | "length", [file]) => {
                let path = self.field(file, "path", "file path")?.text()?;
                let held = self.files.get(path);
                return Ok(N(held.map_or(0, |held| match &*m.name {
                    "length" => held.0.len() as i64,
                    _ => held.1,
                })));
            }
            ("Ljava/io/File;", "delete", [file]) => {
                let path = self.field(file, "path", "file path")?.text()?.to_owned();
                return Ok(N(self.files.remove(&path).is_some() as i64));
            }
            ("Ljava/io/File;", "renameTo", [file, to]) => {
                let path = self.field(file, "path", "file path")?.text()?.to_owned();
                let to = self.field(to, "path", "file path")?.text()?.to_owned();
                let Some(held) = self.files.remove(&path) else {
                    return Ok(N(0));
                };
                self.files.insert(to, held);
                return Ok(N(1));
            }
            ("Ljava/io/File;", "createTempFile", [S(prefix), suffix, dir]) => {
                let suffix = match suffix {
                    S(suffix) => suffix,
                    _ => ".tmp",
                };
                for n in 0..64 {
                    let name = self.string(format!("{prefix}{n}{suffix}"))?;
                    let file = self.host(
                        &Member::host("Lkotlin/io/FilesKt;", "resolve"),
                        &[dir.clone(), name],
                        depth,
                    )?;
                    let path = self.field(&file, "path", "file path")?.text()?.to_owned();
                    if !self.files.contains_key(&path) {
                        self.write_file(&path, String::new())?;
                        return Ok(file);
                    }
                }
                bail!(GuestException::Raised(
                    "Ljava/io/IOException;",
                    "Unable to create temporary file"
                ))
            }
            ("Lkotlin/io/FilesKt;", "writeText$default", [file, S(text), _, _, _]) => {
                let path = self.field(file, "path", "file path")?.text()?.to_owned();
                self.write_file(&path, text.to_string())?;
            }
            ("Lkotlin/io/FilesKt;", "readText$default", [file, _, _, _])
            | ("Lokio/Okio;", "source", [file]) => return self.read_file(file),
            // A file here holds text and only this runtime reads it, so a buffer or a
            // compressor around its source or sink has nothing to change.
            ("Lokio/Okio;", "sink$default", [file, _, _, _]) => {
                let path = self.field(file, "path", "file path")?.clone();
                return self.object("Lokio/Sink;", "file", path);
            }
            ("Lokio/Okio;", "buffer", [of])
            | ("Lcom/squareup/zstd/okio/OkioZstd;", "zstdCompress" | "zstdDecompress", [of]) => {
                return Ok(of.clone())
            }
            // What Java answers for a directory it cannot list.
            ("Ljava/io/File;", "listFiles", [_]) => (),
            ("Ljava/io/File;", "mkdirs", [file]) => {
                let created = self
                    .edit(file)?
                    .fields
                    .insert("directory".into(), N(1))
                    .is_none();
                return Ok(N(created as i64));
            }
            ("Ljava/lang/Class;", "getClassLoader", [token]) => {
                let name = self.field(token, "name", "class token")?.text()?;
                self.dex.fields(name)?;
                return self.alloc("Ljava/lang/ClassLoader;");
            }
            ("Ljava/lang/ClassLoader;", "getResourceAsStream", [_, S(path)]) => {
                let Some(text) = self.dex.resources.get(&**path) else {
                    return Ok(N(0));
                };
                return self.object("Ljava/io/InputStream;", "text", S(text.clone()));
            }
            ("Ljava/io/InputStreamReader;", "<init>", [r, stream, S(encoding)])
                if encoding.eq_ignore_ascii_case("UTF-8") =>
            {
                let text = match self.get(stream)?.fields.get("text") {
                    Some(text) => text.clone(),
                    None => {
                        let bytes = self.read_all(stream, depth)?;
                        self.give("readUtf8", bytes)?
                    }
                };
                self.set(r, "text", text)?
            }
            ("Ljava/util/PropertyResourceBundle;", "<init>", [r, reader]) => {
                let text = self
                    .field(reader, "text", "bundle text")?
                    .text()?
                    .to_string();
                self.spend(text.len(), "resource limit")?;
                for line in text
                    .lines()
                    .map(str::trim_start)
                    .filter(|s| !s.starts_with(['#', '!']))
                {
                    if let Some((k, v)) = line.split_once(['=', ':']) {
                        ensure!(self.get(r)?.items.len() < 2048, "bundle key limit");
                        self.edit(r)?.items.extend([
                            S(k.trim_end().into()),
                            S(v.trim_start().replace("\\n", "\n").into()),
                        ]);
                    }
                }
            }
            ("Ljava/util/ResourceBundle;", "getString" | "containsKey", [r, key]) => {
                let entry = self
                    .get(r)?
                    .items
                    .as_chunks::<2>()
                    .0
                    .iter()
                    .rev()
                    .find(|p| p[0] == *key);
                if &*m.name == "containsKey" {
                    return Ok(N(entry.is_some() as i64));
                }
                return Ok(entry.context("missing bundle key")?[1].clone());
            }
            ("Ljava/lang/Class;", "getFields", [token]) => {
                let class = self.field(token, "name", "class token")?.text()?;
                let names = self.dex.fields(class)?;
                let out = self.alloc("[Ljava/lang/reflect/Field;")?;
                for name in names {
                    let r = self.object("Ljava/lang/reflect/Field;", "publicName", S(name))?;
                    self.edit(&out)?.items.push(r);
                }
                return Ok(out);
            }
            // A platform class lists no fields here, as getMethod lists no methods, so packages take their older path.
            ("Ljava/lang/Class;", "getField", [token, S(name)]) => {
                let class = self.field(token, "name", "class token")?.text()?;
                ensure!(
                    self.dex.contains(class) && self.dex.fields(class)?.contains(name),
                    GuestException::MissingClassField
                );
                return self.object("Ljava/lang/reflect/Field;", "publicName", S(name.clone()));
            }
            ("Ljava/lang/reflect/Field;", "getName", [r]) => {
                let fields = &self.get(r)?.fields;
                return fields
                    .get("publicName")
                    .or_else(|| fields.get("name"))
                    .cloned()
                    .context("field name");
            }
            ("Ljava/lang/Class;", "getDeclaredField", [ty, S(field)]) => {
                ensure!(
                    self.get(ty)?.fields.get("name") == Some(&S(HTTP.into()))
                        && &**field == "headers$delegate",
                    "forbidden guest field"
                );
                return self.object("Ljava/lang/reflect/Field;", "name", S(field.clone()));
            }
            ("Ljava/lang/reflect/AccessibleObject;", "setAccessible", [field, N(1)]) => ensure!(
                self.get(field)?.fields.contains_key("name"),
                "bad guest field"
            ),
            ("Ljava/lang/reflect/Field;", "set", [field, r, value]) => {
                ensure!(
                    self.get(field)?.fields.get("name") == Some(&S("headers$delegate".into()))
                        && self.dex.derives(&self.get(r)?.class, HTTP),
                    "forbidden guest field"
                );
                self.set(r, "headers$delegate", value.clone())?
            }
            (
                "Lkotlin/jvm/internal/Ref$BooleanRef;"
                | "Lkotlin/jvm/internal/Ref$ObjectRef;"
                | "Lkotlin/jvm/internal/Ref$FloatRef;"
                | "Lkotlin/jvm/internal/Ref$IntRef;",
                "<init>",
                [_],
            ) => (),
            ("Lkotlin/jvm/internal/SpreadBuilder;", "<init>", [_, N(_)]) => (),
            ("Lkotlin/jvm/internal/SpreadBuilder;", "add", [r, v]) => {
                ensure!(self.get(r)?.items.len() < 256, "spread limit");
                self.edit(r)?.items.push(v.clone())
            }
            ("Lkotlin/jvm/internal/SpreadBuilder;", "addSpread", [r, array]) => {
                let more = self.copy_items(array)?;
                ensure!(self.get(r)?.items.len() + more.len() <= 256, "spread limit");
                self.edit(r)?.items.extend(more)
            }
            ("Lkotlin/jvm/internal/SpreadBuilder;", "size", [r]) => {
                return Ok(N(self.get(r)?.items.len() as i64))
            }
            ("Lkotlin/jvm/internal/SpreadBuilder;", "toArray", [r, array]) => {
                let out = self.alloc(&self.get(array)?.class.clone())?;
                self.edit(&out)?.items = self.copy_items(r)?;
                return Ok(out);
            }
            ("Lkotlin/io/CloseableKt;", "closeFinally", [r, _]) => {
                if matches!(r, R(_)) {
                    let class = self.get(r)?.class.clone();
                    if let Some((unit, method)) = self.dex.find(&class, "close")? {
                        self.execute(unit, method, std::slice::from_ref(r), depth + 1)?;
                    }
                }
            }
            // Nothing is collected while a call runs, so a reference holds what it was given.
            (
                "Ljava/lang/ref/WeakReference;"
                | "Ljava/lang/ref/SoftReference;"
                | "Ljava/lang/ThreadLocal;",
                "<init>" | "set",
                [r, rest @ ..],
            ) => self.set(r, "value", rest.first().cloned().unwrap_or(N(0)))?,
            (
                "Ljava/lang/ref/WeakReference;"
                | "Ljava/lang/ref/SoftReference;"
                | "Ljava/lang/ref/Reference;"
                | "Ljava/lang/ThreadLocal;",
                "get",
                [r],
            ) => return self.nullable(r, "value"),
            (
                "Lkotlin/jvm/internal/TypeIntrinsics;",
                "asMutableCollection"
                | "asMutableList"
                | "asMutableMap"
                | "asMutableSet"
                | "asMutableIterable",
                [v],
            ) => return Ok(v.clone()),
            ("Ljava/lang/Runtime;", "getRuntime", []) => return self.alloc(class),
            ("Ljava/lang/Runtime;", "availableProcessors", [_]) => return Ok(N(4)),
            ("Ljava/lang/System;", "nanoTime", []) => {
                return Ok(N(self.clock()));
            }
            ("Ljava/lang/UnsupportedOperationException;", "<init>", [r, S(msg)]) => {
                *self.edit(r)?.buffer = msg.to_string()
            }
            (
                "Lkotlin/jvm/internal/FunctionReferenceImpl;"
                | "Lkotlin/jvm/internal/AdaptedFunctionReference;",
                "<init>",
                [r, N(arity), receiver @ .., owner, S(name), S(signature), N(flags)],
            ) if receiver.len() <= 1 => {
                self.set(r, "arity", N(*arity))?;
                if let [receiver] = receiver {
                    self.set(r, &format!("{class}:receiver"), receiver.clone())?;
                    // A package built without shrinking reads the field under its own class's name.
                    let own = self.get(r)?.class.clone();
                    self.set(r, &format!("{own}:receiver"), receiver.clone())?;
                }
                self.set(r, "owner", owner.clone())?;
                self.set(r, "name", S(name.clone()))?;
                self.set(r, "signature", S(signature.clone()))?;
                self.set(r, "flags", N(*flags))?;
            }
            ("Lkotlin/jvm/internal/Lambda;", "<init>", [r, N(arity)]) => {
                self.set(r, "arity", N(*arity))?
            }
            (c, "<init>", [r, rest @ ..]) if self.dex.derives(c, "Ljava/lang/Throwable;") => {
                let (text, cause) = match rest {
                    [] => (None, None),
                    [S(text)] => (Some(text.clone()), None),
                    [cause @ R(_)] => (None, Some(cause)),
                    [text, cause @ (R(_) | N(0))] => {
                        (text.text().ok().map(Into::into), Some(cause))
                    }
                    [N(0)] => (None, None),
                    _ => bail!("unsupported host call {class}.<init>"),
                };
                let text = match (text, cause) {
                    (Some(text), _) => text.to_string(),
                    (None, Some(cause @ R(_))) => self.get(cause)?.buffer.to_string(),
                    _ => String::new(),
                };
                self.spend(text.len(), "text limit")?;
                *self.edit(r)?.buffer = text;
                if let Some(cause) = cause {
                    self.set(r, "cause", cause.clone())?;
                }
            }
            (c, "getMessage" | "getLocalizedMessage", [r])
                if self.dex.derives(c, "Ljava/lang/Throwable;") =>
            {
                let text = self.get(r)?.buffer.to_string();
                return if text.is_empty() {
                    Ok(N(0))
                } else {
                    self.string(text)
                };
            }
            (c, "getCause", [r]) if self.dex.derives(c, "Ljava/lang/Throwable;") => {
                return self.nullable(r, "cause")
            }
            (c, "printStackTrace" | "addSuppressed", [_, ..])
                if self.dex.derives(c, "Ljava/lang/Throwable;") => {}
            (
                "Lkotlin/jvm/internal/Intrinsics;",
                "checkNotNullParameter" | "checkNotNullExpressionValue" | "checkNotNull",
                [v, _] | [v],
            ) => {
                ensure!(*v != N(0), GuestException::Null("null parameter"))
            }
            ("Lkotlin/jvm/internal/Intrinsics;", "areEqual", [a, b]) => {
                return Ok(N(self.same(a, b, depth)? as i64))
            }
            ("Lkotlin/NoWhenBranchMatchedException;", "<init>", [r]) => {
                *self.edit(r)?.buffer = "no matching when branch".into()
            }
            _ => return self.common(m, args, depth),
        }
        Ok(N(0))
    }
}
