use crate::vm::{Vm, V, V::*};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};

impl Vm<'_> {
    pub(crate) fn render_page(&mut self, source: &V, req: &Value) -> Result<Value> {
        let image = req["pageData"]["imageUrl"]
            .as_str()
            .context("missing image")?;
        ensure!(image.len() <= 65536, "image size");
        let class = &self.get(source)?.class;
        if self.dex.find(class, "imageRequest")?.is_none()
            || self.dex.find(class, "getClient")?.is_none()
        {
            return Ok(Value::Null);
        }
        self.host = None;
        let page = self.alloc("Leu/kanade/tachiyomi/source/model/Page;")?;
        let index = i32::try_from(req["pageData"]["index"].as_u64().context("page index")?)?;
        self.set(&page, "index", N(index as i64))?;
        self.set(
            &page,
            "url",
            S(req["pageData"]["url"].as_str().unwrap_or("").into()),
        )?;
        self.set(&page, "imageUrl", S(image.into()))?;
        let request = self.call(source, "imageRequest", &[page])?;
        let client = self.call(source, "getClient", &[])?;
        let call = self.http_builtin("Lokhttp3/OkHttpClient;", "newCall", &[client, request])?;
        if self.get(&call)?.items.is_empty() {
            return Ok(Value::Null);
        }
        let mut g = Drawing {
            url: image.into(),
            ..Default::default()
        };
        if let Some(size) = req["background"].as_array() {
            let width = size
                .first()
                .and_then(Value::as_i64)
                .context("bitmap width")?;
            let height = size
                .get(1)
                .and_then(Value::as_i64)
                .context("bitmap height")?;
            ensure!(
                (1..=4096).contains(&width)
                    && (1..=12288).contains(&height)
                    && width * height <= 16_000_000,
                "bitmap bounds"
            );
            g.bitmap = Some((width, height));
            let headers = self.alloc("Lokhttp3/Headers;")?;
            for key in [
                "content-type",
                "cache-control",
                "date",
                "etag",
                "last-modified",
                "expires",
            ] {
                if let Some(v) = req["imageHeaders"][key].as_str() {
                    ensure!(v.len() <= 4096, "drawing header");
                    self.set(&headers, key, S(v.into()))?;
                }
            }
            g.headers = Some(headers);
        }
        if let Some(sizes) = req["heights"].as_array() {
            ensure!(sizes.len() <= 128, "layout count");
            for size in sizes {
                let height = size.as_i64().context("invalid text height")?;
                ensure!((1..=8192).contains(&height), "invalid text height");
                g.heights.push(height);
            }
        }
        self.graphics = Some(g);
        let result = self.exchange(&call, true);
        let drawing = self.graphics.take().context("missing canvas")?;
        if let Err(e) = result {
            if !e.is::<DrawRequest>() {
                return Err(e);
            }
        }
        if drawing.need_image {
            return Ok(json!({"needImage":true}));
        }
        Ok(json!({"layouts":drawing.layouts,"canvas":drawing.canvas}))
    }

    // A draw cannot change the address, submit a form or see pixel bytes: the app fetches once and returns dimensions.
    pub(crate) fn drawing_input(&mut self, request: &V, url: &url::Url) -> Result<V> {
        ensure!(
            self.calls == 1 && !self.get(request)?.fields.contains_key("post"),
            "drawing request"
        );
        let g = self.graphics.as_mut().context("missing drawing")?;
        ensure!(url == &url::Url::parse(&g.url)?, "changed drawing URL");
        if g.bitmap.is_none() {
            g.need_image = true;
            return Err(DrawRequest.into());
        }
        let headers = g.headers.clone().context("missing image headers")?;
        let response = self.object("Lokhttp3/Response;", "headers", headers)?;
        let stream = self.alloc("Ljava/io/InputStream;")?;
        let body = self.object("Lokhttp3/ResponseBody;", "source", stream)?;
        self.set(&response, "body", body)?;
        self.set(&response, "code", N(200))?;
        self.set(&response, "request", request.clone())?;
        Ok(response)
    }

    pub(crate) fn draw(&mut self, class: &str, name: &str, args: &[V]) -> Result<Option<V>> {
        let field =
            |o: &V, k: &str| -> Result<V> { self.field(o, k, "missing drawing property").cloned() };
        let out = match (class, name, args) {
            ("Lokio/Buffer;", "outputStream", [r]) => r.clone(),
            ("Landroid/text/TextPaint;", "<init>", [r, flags]) => {
                self.set(r, "flags", flags.clone())?;
                N(0)
            }
            (
                "Landroid/graphics/Paint;",
                key @ ("setColor" | "setTextSize" | "setTypeface"),
                [r, v],
            ) => {
                self.set(r, key, v.clone())?;
                v.clone()
            }
            (
                "Landroid/text/StaticLayout$Builder;",
                "obtain",
                [S(text), N(start), N(end), paint, N(width)],
            ) => {
                ensure!(
                    (1..=4096).contains(width)
                        && text.len() <= 16384
                        && *start == 0
                        && *end == text.encode_utf16().count() as i64,
                    "invalid text bounds"
                );
                let builder = self.object(class, "text", S(text.clone()))?;
                self.set(&builder, "paint", paint.clone())?;
                self.set(&builder, "width", N(*width))?;
                builder
            }
            (
                "Landroid/text/StaticLayout$Builder;",
                key @ ("setAlignment" | "setIncludePad"),
                [r, v],
            ) => {
                self.set(r, key, v.clone())?;
                r.clone()
            }
            ("Landroid/text/StaticLayout$Builder;", "setLineSpacing", [r, add, mult]) => {
                self.set(r, "add", add.clone())?;
                self.set(r, "mult", mult.clone())?;
                r.clone()
            }
            ("Landroid/text/StaticLayout$Builder;", "build", [r]) => {
                let paint = field(r, "paint")?;
                let face = field(&paint, "setTypeface")?;
                let size = float(field(&paint, "setTextSize")?.num()?)?;
                let mult = float(field(r, "mult")?.num()?)?;
                ensure!(
                    (1.0..=512.0).contains(&size)
                        && (0.1..=8.0).contains(&mult)
                        && field(r, "add")? == N(0),
                    "unsupported text spacing"
                );
                let row = json!({"text":field(r,"text")?.text()?,"width":field(r,"width")?.num()?,"color":field(&paint,"setColor")?.num()? as u32,
                "size":size,"pad":field(r,"setIncludePad")?==N(1),"height":mult,"style":self.get(&face)?.fields.get("style").map(V::num).transpose()?.unwrap_or(0),
                "family":field(&face,"name")?.text()?,"align":field(&field(r,"setAlignment")?,"name")?.text()?});
                self.spend(row.to_string().len(), "drawing budget")?;
                let g = self.graphics.as_mut().context("no drawing")?;
                let index = g.layouts.len();
                ensure!(index < 128, "layout count");
                g.layouts.push(row);
                self.object("Landroid/text/StaticLayout;", "index", N(index as i64))?
            }
            ("Landroid/text/Layout;", "getHeight", [r]) => {
                let i = field(r, "index")?.num()? as usize;
                N(*self
                    .graphics
                    .as_ref()
                    .context("no drawing")?
                    .heights
                    .get(i)
                    .ok_or(DrawRequest)?)
            }
            ("Landroid/graphics/BitmapFactory;", "decodeStream", [stream]) => {
                ensure!(
                    &*self.get(stream)?.class == "Ljava/io/InputStream;",
                    "not a drawing stream"
                );
                let (w, h) = self
                    .graphics
                    .as_ref()
                    .and_then(|g| g.bitmap)
                    .context("missing bitmap")?;
                let bitmap = self.object("Landroid/graphics/Bitmap;", "width", N(w))?;
                self.set(&bitmap, "height", N(h))?;
                self.set(&bitmap, "input", N(1))?;
                bitmap
            }
            ("Landroid/graphics/Bitmap;", k @ ("getWidth" | "getHeight"), [r]) => {
                field(r, if k == "getWidth" { "width" } else { "height" })?
            }
            ("Landroid/graphics/Canvas;", "drawBitmap", [r, b, N(x), N(y), N(0)]) => {
                ensure!(field(b, "input")? == N(1), "unsupported drawing source");
                let bitmap = field(r, "bitmap")?;
                ensure!(self.get(&bitmap)?.items.is_empty(), "bitmap order");
                let x = float(*x)? + float(field(r, "x")?.num()?)?;
                let y = float(*y)? + float(field(r, "y")?.num()?)?;
                self.edit(&bitmap)?
                    .items
                    .push(S(json!([null, x, y]).to_string().into()));
                N(0)
            }
            ("Landroid/graphics/Bitmap;", "createBitmap", [N(w), N(h), format]) => {
                ensure!(
                    (1..=4096).contains(w)
                        && (1..=12288).contains(h)
                        && w * h <= 16_000_000
                        && field(format, "name")?.text()? == "ARGB_8888",
                    "invalid bitmap"
                );
                let bitmap = self.object(class, "width", N(*w))?;
                self.set(&bitmap, "height", N(*h))?;
                bitmap
            }
            ("Landroid/graphics/Canvas;", "<init>", [r, b]) => {
                self.set(r, "bitmap", b.clone())?;
                self.set(r, "x", N(0))?;
                self.set(r, "y", N(0))?;
                N(0)
            }
            ("Landroid/graphics/Canvas;", "drawColor", [r, N(c)]) => {
                let bitmap = field(r, "bitmap")?;
                self.edit(&bitmap)?.items.clear();
                self.set(&bitmap, "color", N(*c))?;
                N(0)
            }
            ("Landroid/graphics/Canvas;", "save", [r]) => {
                let state = [field(r, "x")?, field(r, "y")?];
                let s = &mut self.edit(r)?.items;
                ensure!(s.len() < 128, "canvas stack");
                s.extend(state);
                N((s.len() / 2) as i64)
            }
            ("Landroid/graphics/Canvas;", "restore", [r]) => {
                for key in ["y", "x"] {
                    let v = self.edit(r)?.items.pop().context("unbalanced canvas")?;
                    self.set(r, key, v)?;
                }
                N(0)
            }
            ("Landroid/graphics/Canvas;", "translate", [r, N(dx), N(dy)]) => {
                let x = float(field(r, "x")?.num()?)? + float(*dx)?;
                let y = float(field(r, "y")?.num()?)? + float(*dy)?;
                self.set(r, "x", N(x.to_bits() as i64))?;
                self.set(r, "y", N(y.to_bits() as i64))?;
                N(0)
            }
            ("Landroid/text/Layout;", "draw", [layout, canvas]) => {
                let bitmap = field(canvas, "bitmap")?;
                let row = json!([
                    field(layout, "index")?.num()?,
                    float(field(canvas, "x")?.num()?)?,
                    float(field(canvas, "y")?.num()?)?
                ]);
                ensure!(self.get(&bitmap)?.items.len() < 128, "draw count");
                self.edit(&bitmap)?.items.push(S(row.to_string().into()));
                N(0)
            }
            ("Landroid/graphics/Bitmap;", "compress", [b, fmt, N(quality), stream]) => {
                ensure!(
                    (0..=100).contains(quality) && &*self.get(stream)?.class == "Lokio/Buffer;",
                    "unsupported bitmap destination"
                );
                let commands = self
                    .get(b)?
                    .items
                    .iter()
                    .map(|s| Ok(serde_json::from_str::<Value>(s.text()?)?))
                    .collect::<Result<Vec<_>>>()?;
                let result = json!({"width":field(b,"width")?.num()?,"height":field(b,"height")?.num()?,"color":field(b,"color")?.num()? as u32,"format":field(fmt,"name")?.text()?,"commands":commands});
                self.graphics.as_mut().context("no drawing")?.canvas = result;
                return Err(DrawRequest.into());
            }
            _ => return Ok(None),
        };
        Ok(Some(out))
    }
}

fn float(n: i64) -> Result<f32> {
    let f = f32::from_bits(n as u32);
    ensure!(f.is_finite() && f.abs() <= 32768.0, "drawing coordinate");
    Ok(f)
}

#[derive(Default)]
pub(crate) struct Drawing {
    headers: Option<V>,
    pub(crate) url: String,
    bitmap: Option<(i64, i64)>,
    need_image: bool,
    layouts: Vec<Value>,
    heights: Vec<i64>,
    canvas: Value,
}

#[derive(Debug)]
struct DrawRequest;
impl std::fmt::Display for DrawRequest {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        f.write_str("host drawing required")
    }
}
impl std::error::Error for DrawRequest {}
