//! From an original and a recipe to a picture: opening, cutting, developing.
use std::sync::Mutex;

use yfcm_core::Recipe;
use yfcm_engine::{Engine, Look, Negative, Sheet, Shot, Source, View, open_photo};

use crate::{
    api::photo::Develop,
    native::{Seen, open_by_system},
    rooms::{self, hold},
};

/// One engine for photos. They are made one after the other, so that memory stays small and the live picture smooth.
static ENGINE: Mutex<Option<Engine>> = Mutex::new(None);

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
pub fn open(path: &str, longest: u32, zoom: f32) -> Result<(Source, yfcm_core::Exif), String> {
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let data = std::fs::read(path).map_err(|e| format!("the original cannot be read: {e}"))?;
    let finished = |o: yfcm_engine::Opened| {
        Source::screen(&gpu, o.wide, o.high, &o.rgba).map(|s| (s, o.exif)).map_err(|e| e.to_string())
    };
    let light = |w, h, light: &[yfcm_engine::f16], exif| {
        Source::linear(&gpu, w, h, light).map(|s| (s, exif)).map_err(|e| e.to_string())
    };
    // Apple gives the light of a RAW file. Other systems give a finished picture or nothing, so there it is opened by us
    // first, and by the system when it is of a kind that we do not know.
    if !cfg!(target_vendor = "apple")
        && let Some(r) = yfcm_engine::open_dng(&data).map_err(|e| e.to_string())?
    {
        return light(r.wide, r.high, &r.light, r.exif);
    }
    if let Some(o) = open_photo(&data).map_err(|e| e.to_string())? {
        return finished(o);
    }
    drop(data);
    let enough = (longest as f32 * zoom.max(1.0) * 1.5) as u32;
    match open_by_system(path, enough) {
        Some(Seen::Finished(o)) => finished(o),
        Some(Seen::Light((w, h, l), exif)) => light(w, h, &l, exif),
        None => Err("this kind of file is not known here".into()),
    }
}

/// How a picture is cut out of its original: all that a shot needs but the dice.
pub struct Cut {
    pub shot: Shot,
    /// The whole original, upright, in its own pixels.
    pub negative: Negative,
}

/// Where the picture of a recipe is in an original of `size`.
pub fn cut(d: &Develop, recipe: &Recipe, orientation: Option<u16>, size: (u32, u32), stretch: f32) -> Cut {
    let (quarters, mirrored) = upright(orientation.unwrap_or(1));
    let (w, h) = (size.0 as f32, size.1 as f32);
    // What a front lens pressed together along the long side gets its shape back.
    let (w, h) = if w >= h { (w * stretch, h) } else { (w, h * stretch) };
    let (w, h) = if quarters % 2 == 1 { (h, w) } else { (w, h) };
    let turned = View::turned(quarters, mirrored != d.mirror);
    let negative = Negative::new(turned, (w, h));
    let (view, held, (wide, high)) = match recipe.edit.as_ref().and_then(|e| e.crop) {
        Some(crop) => {
            let (n, view, size) = negative.with_crop(&crop);
            (view, n, size)
        }
        None => {
            let shape = if d.shape > 0.0 { d.shape } else { w / h };
            let zoom = d.zoom.max(1.0);
            let off = 0.5 - 0.5 / zoom;
            let part = View::part(off, off, 1.0 / zoom, 1.0 / zoom);
            // As many pixels as the part of the original has.
            let wide = if w / h > shape { h * shape } else { w } / zoom;
            (turned.of(View::middle((w, h), shape)).of(part), negative, (wide, wide / shape))
        }
    };
    let k = if d.longest > 0 { (d.longest as f32 / wide.max(high)).min(1.0) } else { 1.0 };
    let size = (((wide * k).round() as u32).max(1), ((high * k).round() as u32).max(1));
    Cut { shot: Shot { size, view, negative: held, ..Shot::new(1, 1, recipe.seed) }, negative }
}

/// Makes a picture of light that is open already.
pub fn picture(
    d: &Develop,
    recipe: &Recipe,
    source: &Source,
    orientation: Option<u16>,
    deep: bool,
) -> Result<yfcm_engine::Picture, String> {
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let look = Look::at_home(&gpu, recipe, &rooms::home());
    let shot = cut(d, recipe, orientation, source.size, look.stretch()).shot;
    let mut engine = hold(&ENGINE);
    let engine = engine.get_or_insert_with(|| Engine::with(gpu.clone()));
    match Sheet::of(recipe) {
        Some(sheet) => engine.develop_framed(source, &look, &shot, &sheet.load(&rooms::home()), d.longest),
        // Paper is drawn in 8 bits. A picture alone can have more.
        None if deep => engine.develop_deep(source, &look, &shot),
        None => engine.develop(source, &look, &shot),
    }
    .map_err(|e| e.to_string())
}

pub fn make<T>(
    d: &Develop,
    deep: bool,
    then: impl FnOnce(yfcm_engine::Picture, yfcm_core::Exif, &Recipe) -> Result<T, String>,
) -> Result<T, String> {
    let mut recipe = Recipe::read(&d.recipe).map_err(|e| e.to_string())?;
    let (source, original) = open(&d.from, d.longest, d.zoom)?;
    recipe.told(&original);
    let picture = picture(d, &recipe, &source, original.orientation, deep)?;
    drop(source);
    let exif = yfcm_core::Exif { orientation: Some(1), ..original };
    then(picture, exif, &recipe)
}

/// Brightness of a RAW photo in linear light, at a few thousand places.
pub fn brightness_of(path: &str) -> Option<Vec<f32>> {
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
