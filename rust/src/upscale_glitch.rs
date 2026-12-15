#[cfg(glitch_gpu)]
#[path = "upscale_gpu_glitch.rs"]
mod gpu;
use image::{ImageReader, Pixel, RgbImage};
use std::{
    ffi::{c_char, CStr},
    io::Cursor,
    path::Path,
    sync::{
        atomic::{AtomicU64, Ordering},
        Condvar, Mutex, OnceLock,
    },
    time::Duration,
};
use tract_onnx::prelude::*;

type Model = TypedRunnableModel<TypedModel>;
static MODEL: OnceLock<Mutex<Option<(i32, String, Model)>>> = OnceLock::new();
static GENERATION: AtomicU64 = AtomicU64::new(0);
static MAX_PIXELS: AtomicU64 = AtomicU64::new(2_000_000);
static PAUSED: Mutex<bool> = Mutex::new(false);
static RESUME: Condvar = Condvar::new();
const TILE: usize = 64;
const BORDER: usize = 7;
const INPUT: usize = TILE + BORDER * 2;

pub(crate) fn interrupted(generation: u64) -> bool {
    if GENERATION.load(Ordering::Relaxed) != generation {
        return true;
    }
    let mut paused = PAUSED.lock().unwrap_or_else(|e| e.into_inner());
    while *paused && GENERATION.load(Ordering::Relaxed) == generation {
        paused = RESUME
            .wait_timeout(paused, Duration::from_millis(50))
            .unwrap_or_else(|e| e.into_inner())
            .0;
    }
    GENERATION.load(Ordering::Relaxed) != generation
}

pub(crate) fn extract_tile(
    image: &RgbImage,
    x: isize,
    y: isize,
    width: usize,
    height: usize,
    input: &mut [f32],
    map: impl Fn(isize, usize) -> usize,
) {
    let (w, h) = (image.width() as usize, image.height() as usize);
    let raw = image.as_raw();
    let columns: Vec<usize> = (0..width).map(|ix| map(x + ix as isize, w) * 3).collect();
    let (red, rest) = input.split_at_mut(width * height);
    let (green, blue) = rest.split_at_mut(width * height);
    for iy in 0..height {
        let row = map(y + iy as isize, h) * w * 3;
        let line = iy * width;
        for (ix, &sx) in columns.iter().enumerate() {
            let p = &raw[row + sx..row + sx + 3];
            red[line + ix] = p[0] as f32 / 255.;
            green[line + ix] = p[1] as f32 / 255.;
            blue[line + ix] = p[2] as f32 / 255.;
        }
    }
}

pub(crate) fn store_tile(
    output: &mut RgbImage,
    x: usize,
    y: usize,
    cols: usize,
    rows: usize,
    tile: &[f32],
    stride: usize,
    plane: usize,
) {
    let width = output.width() as usize;
    let raw: &mut [u8] = output.as_mut();
    for oy in 0..rows {
        let line = oy * stride;
        let dst = ((y + oy) * width + x) * 3;
        for ox in 0..cols {
            for c in 0..3 {
                raw[dst + ox * 3 + c] =
                    (tile[c * plane + line + ox].clamp(0., 1.) * 255.).round() as u8;
            }
        }
    }
}

fn upscale(
    source: &Path,
    destination: &Path,
    generation: u64,
    mode: i32,
    models: &Path,
) -> anyhow::Result<bool> {
    let reader = ImageReader::open(source)?.with_guessed_format()?;
    let (w, h) = ImageReader::open(source)?
        .with_guessed_format()?
        .into_dimensions()?;
    anyhow::ensure!(
        w > 0
            && h > 0
            && u64::from(w) * u64::from(h) <= MAX_PIXELS.load(Ordering::Relaxed)
            && w <= 8192
            && h <= 8192,
        "image size limit"
    );
    anyhow::ensure!(
        matches!(
            reader.format(),
            Some(image::ImageFormat::Png | image::ImageFormat::Jpeg | image::ImageFormat::WebP)
        ),
        "unsupported image"
    );
    let buffered =
        || -> std::io::Result<_> { Ok(std::io::BufReader::new(std::fs::File::open(source)?)) };
    match reader.format() {
        Some(image::ImageFormat::Png) => anyhow::ensure!(
            !image::codecs::png::PngDecoder::new(buffered()?)?.is_apng()?,
            "animated image"
        ),
        Some(image::ImageFormat::WebP) => anyhow::ensure!(
            !image::codecs::webp::WebPDecoder::new(buffered()?)?.has_animation(),
            "animated image"
        ),
        _ => {}
    }
    let image = reader.decode()?;
    let opaque = match &image {
        image::DynamicImage::ImageRgba8(rgba) => rgba.pixels().all(|p| p[3] == 255),
        image::DynamicImage::ImageLumaA8(la) => la.pixels().all(|p| p[1] == 255),
        other if other.color().has_alpha() => other.to_rgba8().pixels().all(|p| p[3] == 255),
        _ => true,
    };
    anyhow::ensure!(opaque, "transparent image");
    let image = image.into_rgb8();
    let grayscale =
        (mode == 3 || mode == 4) && image.pixels().all(|p| p[0] == p[1] && p[1] == p[2]);
    if interrupted(generation) {
        return Ok(false);
    }
    #[cfg(glitch_gpu)]
    let accelerated = if matches!(mode, 1 | 3 | 4 | 8) {
        gpu::upscale(&image, mode, models, || interrupted(generation))
    } else {
        None
    };
    #[cfg(not(glitch_gpu))]
    let accelerated: Option<RgbImage> = None;
    if interrupted(generation) {
        return Ok(false);
    }
    let output = match accelerated {
        Some(output) => output,
        None if matches!(mode, 3 | 4 | 8) => anyhow::bail!("GPU model unavailable"),
        None => match upscale_cpu(&image, generation, mode, models)? {
            Some(output) => output,
            None => return Ok(false),
        },
    };
    drop(image);
    let temporary = destination.with_extension("part");
    save_output(output, &temporary, grayscale)?;
    if interrupted(generation) {
        let _ = std::fs::remove_file(temporary);
        return Ok(false);
    }
    std::fs::rename(temporary, destination)?;
    Ok(true)
}

fn save_output(output: RgbImage, destination: &Path, grayscale: bool) -> image::ImageResult<()> {
    let file = std::fs::File::create(destination)?;
    let mut encoder = image::codecs::jpeg::JpegEncoder::new_with_quality(std::io::BufWriter::new(file), 95);
    if !grayscale {
        return encoder.encode_image(&output);
    }
    let (width, height) = output.dimensions();
    let mut pixels = output.into_raw();
    let count = width as usize * height as usize;
    for i in 0..count {
        let rgb = image::Rgb([pixels[i * 3], pixels[i * 3 + 1], pixels[i * 3 + 2]]);
        pixels[i] = rgb.to_luma()[0];
    }
    pixels.truncate(count);
    encoder.encode_image(
        &image::GrayImage::from_raw(width, height, pixels).expect("compacted grayscale output"),
    )
}

fn upscale_cpu(
    image: &RgbImage,
    generation: u64,
    mode: i32,
    models: &Path,
) -> anyhow::Result<Option<RgbImage>> {
    let (w, h) = image.dimensions();
    let mut guard = MODEL
        .get_or_init(|| Mutex::new(None))
        .lock()
        .map_err(|_| anyhow::anyhow!("model lock"))?;
    if !models.is_dir() {
        anyhow::bail!("model missing");
    }
    let key = models.to_string_lossy().into_owned();
    if guard
        .as_ref()
        .map(|(loaded, path, _)| (*loaded, path.as_str()))
        != Some((mode, key.as_str()))
    {
        let filename = match mode {
            1 => "waifu2x-upconv7-art.onnx",
            2 => "anime4k-x2-s.onnx",
            _ => anyhow::bail!("unknown upscale mode"),
        };
        let bytes = std::fs::read(models.join(filename))?;
        let options = PlanOptions {
            executor: if mode == 1 {
                Some(multithread::Executor::multithread_with_name(
                    std::thread::available_parallelism().map_or(1, |n| n.get().min(2)),
                    "glitch-upscale",
                ))
            } else {
                None
            },
            ..Default::default()
        };
        *guard = Some((
            mode,
            key,
            tract_onnx::onnx()
                .model_for_read(&mut Cursor::new(bytes))?
                .into_optimized()?
                .into_runnable_with_options(&options)?,
        ));
    }
    let model = &guard.as_ref().unwrap().2;
    let mut state = SimpleState::new(model)?;
    let mut output = RgbImage::new(w * 2, h * 2);
    let clamp = |index: isize, length: usize| index.clamp(0, length as isize - 1) as usize;
    for y in (0..h as usize).step_by(TILE) {
        for x in (0..w as usize).step_by(TILE) {
            if interrupted(generation) {
                return Ok(None);
            }
            let mut input = Tensor::zero::<f32>(&[1, 3, INPUT, INPUT])?;
            extract_tile(
                image,
                x as isize - BORDER as isize,
                y as isize - BORDER as isize,
                INPUT,
                INPUT,
                input.as_slice_mut::<f32>()?,
                clamp,
            );
            let results = state.run(tvec!(input.into()))?;
            let tile = results[0].to_array_view::<f32>()?;
            let tile = tile.as_standard_layout();
            store_tile(
                &mut output,
                x * 2,
                y * 2,
                TILE.min(w as usize - x) * 2,
                TILE.min(h as usize - y) * 2,
                tile.as_slice().expect("contiguous output tensor"),
                TILE * 2,
                TILE * TILE * 4,
            );
        }
    }
    if interrupted(generation) {
        return Ok(None);
    }
    Ok(Some(output))
}

#[unsafe(no_mangle)]
pub extern "C" fn glitch_upscale_cancel() -> u64 {
    let generation = GENERATION.fetch_add(1, Ordering::Relaxed) + 1;
    drop(PAUSED.lock().unwrap_or_else(|e| e.into_inner()));
    RESUME.notify_all();
    generation
}

#[unsafe(no_mangle)]
pub extern "C" fn glitch_upscale_set_max_pixels(max_pixels: u64) {
    MAX_PIXELS.store(
        if max_pixels == 0 {
            2_000_000
        } else {
            max_pixels
        },
        Ordering::Relaxed,
    );
}

#[unsafe(no_mangle)]
pub extern "C" fn glitch_upscale_pause(paused: i32) {
    *PAUSED.lock().unwrap_or_else(|e| e.into_inner()) = paused != 0;
    RESUME.notify_all();
}

#[unsafe(no_mangle)]
pub extern "C" fn glitch_upscale_shutdown() {
    glitch_upscale_cancel();
    #[cfg(glitch_gpu)]
    gpu::shutdown();
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn glitch_upscale(
    source: *const c_char,
    destination: *const c_char,
    generation: u64,
    mode: i32,
    models: *const c_char,
) -> i32 {
    if source.is_null() || destination.is_null() || models.is_null() {
        return -1;
    }
    std::panic::catch_unwind(|| {
        let source = unsafe { CStr::from_ptr(source) }.to_str()?;
        let destination = unsafe { CStr::from_ptr(destination) }.to_str()?;
        upscale(
            Path::new(source),
            Path::new(destination),
            generation,
            mode,
            Path::new(unsafe { CStr::from_ptr(models) }.to_str()?),
        )
    })
    .map(|result| match result {
        Ok(true) => 1,
        Ok(false) => 0,
        Err(error) => match error.to_string().as_str() {
            "image size limit" => -2,
            "animated image" | "unsupported image" | "transparent image" => -3,
            _ => -1,
        },
    })
    .unwrap_or(-1)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn model_directory() -> &'static Path {
        static DIRECTORY: OnceLock<std::path::PathBuf> = OnceLock::new();
        DIRECTORY.get_or_init(|| std::env::var_os("GLITCH_TEST_MODELS").map(std::path::PathBuf::from)
            .unwrap_or_else(|| Path::new(concat!(env!("CARGO_MANIFEST_DIR"), "/models_glitch")).to_owned()))
    }
    fn upscale(
        source: &Path,
        destination: &Path,
        generation: u64,
        mode: i32,
    ) -> anyhow::Result<bool> {
        super::upscale(source, destination, generation, mode, model_directory())
    }

    #[test]
    fn grayscale_jpeg_preserves_existing_luminance() {
        let dir = std::env::temp_dir().join(format!("glitch-jpeg-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let output = dir.join("output.jpg");
        let source = RgbImage::from_fn(257, 129, |x, y| {
            image::Rgb([(x / 2) as u8, (y + 60) as u8, 96 + (x / 8) as u8])
        });
        let close = |a: &RgbImage, b: &RgbImage| {
            a.pixels().zip(b.pixels()).all(|(p, q)| {
                (0..3).all(|c| (p[c] as i32 - q[c] as i32).abs() <= 8)
            })
        };
        let expected = RgbImage::from_fn(257, 129, |x, y| {
            image::Rgb([source.get_pixel(x, y).to_luma()[0]; 3])
        });
        save_output(source.clone(), &output, true).unwrap();
        let decoded = image::open(&output).unwrap();
        assert_eq!(decoded.color(), image::ColorType::L8);
        assert!(close(&decoded.to_rgb8(), &expected));
        save_output(source.clone(), &output, false).unwrap();
        assert!(close(&image::open(&output).unwrap().to_rgb8(), &source));
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn actual_model_tiles_and_cancellation() {
        let dir = std::env::temp_dir().join(format!("glitch-upscale-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let input = dir.join("input.png");
        let output = dir.join("output.jpg");
        let drift = |expected: &RgbImage| {
            let saved = image::open(&output).unwrap().to_rgb8();
            assert_eq!(saved.dimensions(), expected.dimensions());
            let total: u64 = saved
                .as_raw()
                .iter()
                .zip(expected.as_raw())
                .map(|(a, b)| a.abs_diff(*b) as u64)
                .sum();
            total as f64 / saved.as_raw().len() as f64
        };
        let source = RgbImage::from_fn(97, 83, |x, y| {
            image::Rgb(if x % 19 < 3 || y % 23 < 2 {
                [20; 3]
            } else {
                [240; 3]
            })
        });
        source.save(&input).unwrap();
        let generation = glitch_upscale_cancel();
        for (mode, bytes, name) in [
            (
                2,
                &include_bytes!(
                    "../../test/glitch/modules/manga/reader/fixtures/anime4k_reference_glitch.png"
                )[..],
                "Anime4K",
            ),
            (
                1,
                &include_bytes!(
                    "../../test/glitch/modules/manga/reader/fixtures/waifu2x_reference_glitch.png"
                )[..],
                "waifu2x",
            ),
        ] {
            let start = std::time::Instant::now();
            assert!(upscale(&input, &output, generation, mode).unwrap());
            let reference = image::load_from_memory(bytes).unwrap().to_rgb8();
            let saved = drift(&reference);
            assert!(saved <= 4.0, "{name} saved output drift: {saved}");
            let cpu = upscale_cpu(&source, generation, mode, model_directory()).unwrap().unwrap();
            assert!(cpu
                .as_raw()
                .iter()
                .zip(reference.as_raw())
                .all(|(a, b)| a.abs_diff(*b) <= 1));
            println!("{name} 97x83: {:?}", start.elapsed());
        }
        #[cfg(glitch_gpu)]
        {
            let large = RgbImage::from_fn(259, 145, |x, y| {
                image::Rgb([
                    ((x * 13 + y) % 256) as u8,
                    ((y * 7 + x) % 256) as u8,
                    if x % 19 < 3 || y % 23 < 2 { 20 } else { 240 },
                ])
            });
            let span = gpu::upscale(&large, 8, model_directory(), || false).expect("JaNai SPAN NCNN output");
            let reference = image::load_from_memory(include_bytes!(
                "../../test/glitch/modules/manga/reader/fixtures/janai_span_reference_glitch.png"
            )).unwrap().to_rgb8();
            assert_eq!(span.dimensions(), reference.dimensions());
            let error = span.as_raw().iter().zip(reference.as_raw())
                .map(|(a, b)| a.abs_diff(*b)).max().unwrap();
            assert!(error <= 3, "JaNai SPAN reference/seam mismatch: {error}");
            assert_eq!(gpu::upscale(&large, 8, model_directory(), || false).unwrap(), span);
            large.save(&input).unwrap();
            assert!(upscale(&input, &output, generation, 8).unwrap());
            let saved = drift(&span);
            assert!(saved <= 4.0, "saved output drift: {saved}");
            let calls = std::cell::Cell::new(0);
            assert!(gpu::upscale(&large, 8, model_directory(), || {
                calls.set(calls.get() + 1);
                calls.get() > 1
            }).is_none());
            let tiny = RgbImage::from_pixel(1, 1, image::Rgb([128; 3]));
            assert_eq!(gpu::upscale(&tiny, 8, model_directory(), || false).unwrap().dimensions(), (2, 2));
            println!("JaNai SPAN reference, seams, determinism, tiny input and cancellation passed");
            let cugan = gpu::upscale(&large, 3, model_directory(), || false).expect("Real-CUGAN NCNN output");
            let reference = image::load_from_memory(include_bytes!(
                "../../test/glitch/modules/manga/reader/fixtures/realcugan_rough_reference_glitch.png"
            ))
            .unwrap()
            .to_rgb8();
            assert_eq!(cugan.dimensions(), reference.dimensions());
            let error = cugan
                .as_raw()
                .iter()
                .zip(reference.as_raw())
                .map(|(a, b)| a.abs_diff(*b))
                .max()
                .unwrap();
            assert!(error <= 3, "Real-CUGAN reference/seam mismatch: {error}");
            large.save(&input).unwrap();
            assert!(upscale(&input, &output, generation, 3).unwrap());
            let saved = drift(&cugan);
            assert!(saved <= 4.0, "saved output drift: {saved}");
            source.save(&input).unwrap();
            assert!(upscale(&input, &output, generation, 3).unwrap());
            let neutral = image::open(&output).unwrap().to_rgb8();
            assert_eq!(
                neutral.dimensions(),
                (source.width() * 2, source.height() * 2)
            );
            assert!(neutral.pixels().all(|p| p[0] == p[1] && p[1] == p[2]));
            let calls = std::cell::Cell::new(0);
            assert!(gpu::upscale(&large, 3, model_directory(), || {
                calls.set(calls.get() + 1);
                calls.get() > 2
            })
            .is_none());
            let tiny = RgbImage::from_pixel(1, 1, image::Rgb([128; 3]));
            assert_eq!(
                gpu::upscale(&tiny, 3, model_directory(), || false)
                    .unwrap()
                    .dimensions(),
                (2, 2)
            );
            for (w, h) in [(1, 385), (385, 1), (127, 129), (255, 257)] {
                let flat = RgbImage::from_pixel(w, h, image::Rgb([128; 3]));
                let result = gpu::upscale(&flat, 3, model_directory(), || false).unwrap();
                assert_eq!(result.dimensions(), (w * 2, h * 2));
                assert!(result.as_raw().iter().all(|p| p.abs_diff(128) <= 3));
            }
            println!("Real-CUGAN reference, odd dimensions, tiny input and cancellation passed");
            let esrgan = gpu::upscale(&large, 4, model_directory(), || false)
                .expect("Real-ESRGAN NCNN output");
            assert_eq!(esrgan.dimensions(), (518, 290));
            assert_eq!(
                gpu::upscale(&large, 4, model_directory(), || false).unwrap(),
                esrgan
            );
            for (w, h) in [(1, 1), (131, 129), (257, 130)] {
                let flat = RgbImage::from_pixel(w, h, image::Rgb([128; 3]));
                let result = gpu::upscale(&flat, 4, model_directory(), || false).unwrap();
                assert_eq!(result.dimensions(), (w * 2, h * 2));
                let worst = result
                    .as_raw()
                    .iter()
                    .map(|p| p.abs_diff(128))
                    .max()
                    .unwrap();
                assert!(worst <= 4, "Real-ESRGAN flat {w}x{h} drifted by {worst}");
            }
            let calls = std::cell::Cell::new(0);
            assert!(gpu::upscale(&large, 4, model_directory(), || {
                calls.set(calls.get() + 1);
                calls.get() > 1
            })
            .is_none());
            large.save(&input).unwrap();
            assert!(upscale(&input, &output, generation, 4).unwrap());
            let saved = drift(&esrgan);
            assert!(saved <= 4.0, "saved output drift: {saved}");
            println!("Real-ESRGAN determinism, flat tiles, odd dimensions and cancellation passed");
            let accelerated = gpu::upscale(&large, 1, model_directory(), || false);
            if std::env::var_os("GLITCH_REQUIRE_GPU").is_some() {
                assert!(accelerated.is_some());
            }
            if let Some(accelerated) = accelerated {
                let cpu = upscale_cpu(&large, generation, 1, model_directory()).unwrap().unwrap();
                let max_error = accelerated
                    .as_raw()
                    .iter()
                    .zip(cpu.as_raw())
                    .map(|(a, b)| a.abs_diff(*b))
                    .max()
                    .unwrap();
                assert!(
                    max_error <= 3,
                    "GPU tile seams/reference mismatch: {max_error}"
                );
                let calls = std::cell::Cell::new(0);
                assert!(gpu::upscale(&large, 1, model_directory(), || {
                    calls.set(calls.get() + 1);
                    calls.get() > 1
                })
                .is_none());
                assert!(gpu::upscale(&source, 1, model_directory(), || false).is_some());
            }
        }
        let spawn = || {
            let (input, output) = (input.clone(), output.clone());
            std::thread::spawn(move || upscale(&input, &output, generation, 2))
        };
        glitch_upscale_pause(1);
        let worker = spawn();
        std::thread::sleep(std::time::Duration::from_millis(150));
        assert!(!worker.is_finished(), "paused loop must not finish");
        glitch_upscale_pause(0);
        assert!(worker.join().unwrap().unwrap());
        glitch_upscale_pause(1);
        let worker = spawn();
        std::thread::sleep(std::time::Duration::from_millis(150));
        assert!(!worker.is_finished(), "paused loop must not finish");
        let start = std::time::Instant::now();
        glitch_upscale_cancel();
        assert!(!worker.join().unwrap().unwrap());
        assert!(start.elapsed() < std::time::Duration::from_secs(1));
        glitch_upscale_pause(0);
        std::fs::remove_file(&output).unwrap();
        glitch_upscale_cancel();
        assert!(!upscale(&input, &output, generation, 2).unwrap());
        assert!(!output.exists());
        std::fs::remove_dir_all(dir).unwrap();
    }
}
