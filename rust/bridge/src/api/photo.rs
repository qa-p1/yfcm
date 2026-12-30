use std::{path::Path, sync::Mutex, time::Instant};

use yfcm_engine::{Engine, Pixels, Shot, Source, View, jpeg, open_photo, save};

use crate::{
    api::live::look,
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
    /// The original. A JPEG or PNG.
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

fn make<T>(
    d: &Develop,
    then: impl FnOnce(yfcm_engine::Picture, yfcm_core::Exif, &yfcm_core::Recipe) -> Result<T, String>,
) -> Result<T, String> {
    let data = std::fs::read(&d.from).map_err(|e| format!("the original cannot be read: {e}"))?;
    let opened = open_photo(&data)
        .map_err(|e| e.to_string())?
        .ok_or_else(|| "this kind of file is not known here".to_owned())?;
    drop(data);
    let (recipe, look) = look(&d.recipe)?;
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let source = Source::screen(&gpu, opened.wide, opened.high, &opened.rgba).map_err(|e| e.to_string())?;
    let (quarters, mirrored) = upright(opened.exif.orientation.unwrap_or(1));
    let (w, h) = (opened.wide as f32, opened.high as f32);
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
        let engine = engine.get_or_insert_with(|| Engine::with(gpu));
        engine.develop(&source, &look, &shot).map_err(|e| e.to_string())?
    };
    let exif = yfcm_core::Exif { orientation: Some(1), ..opened.exif };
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

/// The same for the screen.
pub fn develop_small(d: Develop) -> Result<Small, String> {
    make(&d, |p, _, _| match p.pixels {
        Pixels::Eight(rgba) => Ok(Small { wide: p.wide, high: p.high, rgba }),
        Pixels::Deep(_) => Err("8 bits were asked for".into()),
    })
}
