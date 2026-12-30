use std::{path::Path, sync::Mutex, time::Instant};

use yfcm_core::Recipe;
use yfcm_engine::{Engine, Look, Pixels, Raw, Sheet, Shot, Source, View, jpeg, open_photo, open_raw, save};

use crate::{
    native::{Seen, open_by_system},
    rooms::{self, hold},
};

/// One engine for photos. They are made one after the other, so that memory stays small and the live picture smooth.
static ENGINE: Mutex<Option<Engine>> = Mutex::new(None);

pub struct Made {
    pub wide: u32,
    pub high: u32,
    pub ms: u32,
}

/// Pixels for a widget, four bytes each.
pub struct Small {
    pub wide: u32,
    pub high: u32,
    pub rgba: Vec<u8>,
}

/// How a picture is made from its original.
pub struct Develop {
    /// The original: a JPEG, a PNG, or what the system can open.
    pub from: String,
    pub recipe: String,
    /// Width to height of the picture. 0 keeps the shape of the original.
    pub shape: f32,
    pub mirror: bool,
    pub zoom: f32,
    /// Longest side in pixels. 0 keeps the size.
    pub longest: u32,
}

fn upright(orientation: u16) -> (u8, bool) {
    // Quarters clockwise, then mirrored from left to right.
    match orientation {
        2 => (0, true),
        3 => (2, false),
        4 => (2, true),
        5 => (1, true),
        6 => (1, false),
        7 => (3, true),
        8 => (3, false),
        _ => (0, false),
    }
}

/// Opens a photo onto the graphics card, by ourselves or with the system. When `longest` pixels are enough, the system may
/// give fewer than there are.
fn open(path: &str, longest: u32, zoom: f32) -> Result<(Source, yfcm_core::Exif), String> {
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let data = std::fs::read(path).map_err(|e| format!("the original cannot be read: {e}"))?;
    let finished = |o: yfcm_engine::Opened| {
        Source::screen(&gpu, o.wide, o.high, &o.rgba).map(|s| (s, o.exif)).map_err(|e| e.to_string())
    };
    if let Some(o) = open_photo(&data).map_err(|e| e.to_string())? {
        return finished(o);
    }
    drop(data);
    let enough = (longest as f32 * zoom.max(1.0) * 1.5) as u32;
    match open_by_system(path, enough) {
        Some(Seen::Finished(o)) => finished(o),
        Some(Seen::Light((w, h, light), exif)) => {
            Source::linear(&gpu, w, h, &light).map(|s| (s, exif)).map_err(|e| e.to_string())
        }
        // Not every system knows RAW files.
        None => match open_raw(&std::fs::read(path).map_err(|e| e.to_string())?, enough).map_err(|e| e.to_string())? {
            Some(Raw::Light { wide, high, light, exif }) => {
                Source::linear(&gpu, wide, high, &light).map(|s| (s, exif)).map_err(|e| e.to_string())
            }
            Some(Raw::Finished(o)) => finished(o),
            None => Err("this kind of file is not known here".into()),
        },
    }
}

fn make<T>(
    d: &Develop,
    then: impl FnOnce(yfcm_engine::Picture, yfcm_core::Exif, &Recipe) -> Result<T, String>,
) -> Result<T, String> {
    let mut recipe = Recipe::read(&d.recipe).map_err(|e| e.to_string())?;
    let (source, original) = open(&d.from, d.longest, d.zoom)?;
    recipe.told(&original);
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let look = Look::of(&gpu, &recipe);
    let (quarters, mirrored) = upright(original.orientation.unwrap_or(1));
    let (w, h) = (source.size.0 as f32, source.size.1 as f32);
    // What a front lens pressed together along the long side gets its shape back.
    let k = look.stretch();
    let (w, h) = if w >= h { (w * k, h) } else { (w, h * k) };
    let (w, h) = if quarters % 2 == 1 { (h, w) } else { (w, h) };
    let shape = if d.shape > 0.0 { d.shape } else { w / h };
    let zoom = d.zoom.max(1.0);
    let off = 0.5 - 0.5 / zoom;
    let view = View::turned(quarters, mirrored != d.mirror).of(View::middle((w, h), shape)).of(View::part(
        off,
        off,
        1.0 / zoom,
        1.0 / zoom,
    ));
    // As many pixels as the part of the original has.
    let wide = if w / h > shape { h * shape } else { w } / zoom;
    let high = wide / shape;
    let k = if d.longest > 0 { (d.longest as f32 / wide.max(high)).min(1.0) } else { 1.0 };
    let size = (((wide * k).round() as u32).max(1), ((high * k).round() as u32).max(1));
    let shot = Shot { size, view, ..Shot::new(1, 1, recipe.seed) };
    let picture = {
        let mut engine = hold(&ENGINE);
        let engine = engine.get_or_insert_with(|| Engine::with(gpu.clone()));
        match Sheet::of(&recipe) {
            Some(sheet) => engine.develop_framed(&source, &look, &shot, &sheet.load(&rooms::home()), d.longest),
            None => engine.develop(&source, &look, &shot),
        }
        .map_err(|e| e.to_string())?
    };
    let exif = yfcm_core::Exif { orientation: Some(1), ..original };
    then(picture, exif, &recipe)
}

/// Makes the finished photo and writes it as a JPEG.
pub fn develop(d: Develop, to: String, quality: u8) -> Result<Made, String> {
    let began = Instant::now();
    make(&d, |p, mut exif, recipe| {
        exif.software = Some("yfcm".into());
        exif.note = exif.note.or_else(|| Some(recipe.camera.clone()));
        let data = jpeg(&p, quality, &exif).map_err(|e| e.to_string())?;
        save(Path::new(&to), &data).map_err(|e| format!("the photo cannot be saved: {e}"))?;
        Ok(Made { wide: p.wide, high: p.high, ms: began.elapsed().as_millis() as u32 })
    })
}

/// What a JPEG of ours says about how it was taken, as JSON with the names of `Exif`.
pub fn facts(path: String) -> Option<String> {
    let data = std::fs::read(path).ok()?;
    serde_json::to_string(&yfcm_engine::jpeg_exif(&data)?).ok()
}

/// The same for the screen.
pub fn develop_small(d: Develop) -> Result<Small, String> {
    make(&d, |p, _, _| match p.pixels {
        Pixels::Eight(rgba) => Ok(Small { wide: p.wide, high: p.high, rgba }),
        Pixels::Deep(_) => Err("8 bits were asked for".into()),
    })
}

/// Brightness of a RAW photo in linear light, at a few thousand places.
pub(crate) fn brightness_of(path: &str) -> Option<Vec<f32>> {
    let Some(Seen::Light((w, h, light), _)) = open_by_system(path, 640) else { return None };
    let every = ((w * h) as usize / 12_000).max(1);
    Some(
        light
            .as_chunks::<4>()
            .0
            .iter()
            .step_by(every)
            .map(|p| p[0].to_f32() * 0.2126 + p[1].to_f32() * 0.7152 + p[2].to_f32() * 0.0722)
            .collect(),
    )
}
