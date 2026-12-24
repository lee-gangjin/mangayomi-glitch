use anyhow::{bail, ensure, Context, Result};
use std::io::{Cursor, Read};

pub const APK_LIMIT: usize = 16 << 20;

pub(crate) struct Apk {
    pub class: String,
    pub resources: std::collections::HashMap<String, std::sync::Arc<str>>,
    pub dex: Vec<Vec<u8>>,
    pub thumbnail: Option<Vec<u8>>,
}

pub(crate) fn unpack(bytes: &[u8]) -> Result<Apk> {
    ensure!(bytes.len() <= APK_LIMIT, "APK too large");
    let mut zip = zip::ZipArchive::new(Cursor::new(bytes))?;
    ensure!(zip.len() <= 1024, "too many entries");
    let count = zip.file_names().filter(|n| n.ends_with(".dex")).count();
    ensure!((1..=8).contains(&count), "DEX count limit");
    let bundles: Vec<String> = zip
        .file_names()
        .filter(|p| {
            p.starts_with("assets/")
                && p.ends_with(".properties")
                && p.len() <= 256
                && !p.contains("..")
        })
        .map(str::to_owned)
        .collect();
    let mut read = |name: &str, max: usize| -> Result<Vec<u8>> {
        let file = zip.by_name(name)?;
        ensure!(file.size() <= max as u64, "entry too large");
        let mut data = Vec::new();
        file.take(max as u64 + 1).read_to_end(&mut data)?;
        ensure!(data.len() <= max, "entry too large");
        Ok(data)
    };
    let class = manifest(&read("AndroidManifest.xml", 1 << 20)?)?;
    let mut remaining = APK_LIMIT;
    let mut files = Vec::new();
    for n in 1..=count {
        let name = if n == 1 {
            "classes.dex".to_owned()
        } else {
            format!("classes{n}.dex")
        };
        let data = read(&name, remaining)?;
        remaining -= data.len();
        files.push(data)
    }
    let thumbnail = read("assets/thumbnail.png", 256 << 10).ok().filter(|png| {
        png.starts_with(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR")
            && png.get(16..24).is_some_and(|dims| {
                dims.as_chunks::<4>()
                    .0
                    .iter()
                    .all(|n| (1..=2048).contains(&u32::from_be_bytes(*n)))
            })
    });
    let mut resources = std::collections::HashMap::new();
    let mut budget = 512 << 10;
    for path in bundles {
        if let Ok(bytes) = read(&path, budget.min(65536)) {
            budget -= bytes.len();
            if let Ok(text) = String::from_utf8(bytes) {
                resources.insert(path, text.into());
            }
        }
    }
    Ok(Apk {
        resources,
        class,
        dex: files,
        thumbnail,
    })
}

pub(crate) fn u16at(b: &[u8], i: usize) -> Result<usize> {
    let data = b
        .get(i..)
        .and_then(|s| s.first_chunk::<2>())
        .context("short u16")?;
    Ok(u16::from_le_bytes(*data) as usize)
}
pub(crate) fn u32at(b: &[u8], i: usize) -> Result<usize> {
    let data = b
        .get(i..)
        .and_then(|s| s.first_chunk::<4>())
        .context("short u32")?;
    Ok(u32::from_le_bytes(*data) as usize)
}

fn pool_string(pool: &[u8], id: usize) -> Result<String> {
    ensure!(id < u32at(pool, 8)?.min(65536), "bad manifest string index");
    let start = u32at(pool, 20)?;
    let offset = u32at(pool, u16at(pool, 2)? + id * 4)?;
    let data = pool
        .get(start.checked_add(offset).context("offset overflow")?..)
        .context("bad string offset")?;
    if u32at(pool, 16)? & 256 != 0 {
        let mut p = 0;
        let mut next = || -> Result<usize> {
            let n = *data.get(p).context("missing string length")? as usize;
            p += 1;
            if n < 128 {
                return Ok(n);
            }
            p += 1;
            Ok((n & 127) * 256 + *data.get(p - 1).context("short length")? as usize)
        };
        next()?;
        let len = next()?;
        ensure!(len <= 4096, "manifest string too long");
        Ok(std::str::from_utf8(data.get(p..p + len).context("short string")?)?.into())
    } else {
        let len = u16at(data, 0)?;
        ensure!(len <= 4096, "manifest string too long");
        let units: Vec<_> = data
            .get(2..2 + len * 2)
            .context("short string")?
            .as_chunks::<2>()
            .0
            .iter()
            .map(|x| u16::from_le_bytes([x[0], x[1]]))
            .collect();
        Ok(String::from_utf16(&units)?)
    }
}
fn manifest(mut xml: &[u8]) -> Result<String> {
    ensure!(
        u16at(xml, 0)? == 3 && u32at(xml, 4)? == xml.len(),
        "invalid binary XML"
    );
    xml = &xml[8..];
    let mut pool = &[][..];
    let mut package = None;
    let mut class = None;
    let mut remaining = 8192usize;
    while !xml.is_empty() {
        let len = u32at(xml, 4)?;
        ensure!(len >= 8 && len <= xml.len(), "invalid XML chunk");
        let chunk = &xml[..len];
        xml = &xml[len..];
        match u16at(chunk, 0)? {
            1 => pool = chunk,
            0x102 => {
                let tag = pool_string(pool, u32at(chunk, 20)?)?;
                let size = u16at(chunk, 26)?;
                let count = u16at(chunk, 28)?;
                ensure!(size >= 20 && count < remaining, "invalid XML attributes");
                remaining -= count + 1;
                let mut name = None;
                let mut value = None;
                let mut attrs = chunk
                    .get(16 + u16at(chunk, 24)?..)
                    .context("bad attribute offset")?;
                for _ in 0..count {
                    let attr = attrs.get(..size).context("short XML attributes")?;
                    attrs = &attrs[size..];
                    if attr[15] != 3 {
                        continue;
                    }
                    let v = pool_string(pool, u32at(attr, 16)?)?;
                    match (tag.as_str(), pool_string(pool, u32at(attr, 4)?)?.as_str()) {
                        ("manifest", "package") => package = Some(v),
                        ("meta-data", "name") => name = Some(v),
                        ("meta-data", "value") => value = Some(v),
                        _ => (),
                    }
                }
                if matches!(
                    name.as_deref(),
                    Some("tachiyomi.extension.class" | "tachiyomi.animeextension.class")
                ) {
                    ensure!(class.is_none(), "multiple entries");
                    class = Some(value.context("missing class value")?);
                }
            }
            _ => (),
        }
    }
    let mut class = class.context("missing extension metadata")?;
    if class.starts_with('.') {
        class.insert_str(0, &package.context("missing package")?)
    }
    if class.is_empty() || class.contains(';') {
        bail!("unsupported extension class")
    }
    Ok(format!("L{};", class.replace('.', "/")))
}
