//! From an original and a recipe to a picture: opening, cutting, developing.
use yfcm_core::Recipe;
use yfcm_engine::{Look, Negative, Picture, Raw, Sheet, Shot, Source, View, open_photo, open_raw};

use crate::{
    api::photo::Develop,
    develop::engine,
    native::{Seen, open_by_system},
    rooms,
};

pub fn upright(orientation: u16) -> (u8, bool) {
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
    if let Some(o) = open_photo(&data).map_err(|e| e.to_string())? {
        return finished(o);
    }
    match open_other(path, data, longest, zoom)? {
        Seen::Finished(o) => finished(o),
        Seen::Light((w, h, l), exif) => Source::linear(&gpu, w, h, &l).map(|s| (s, exif)).map_err(|e| e.to_string()),
    }
}

/// Opens what is neither a JPEG nor a PNG. Apple gives the light of a RAW file. Other systems give a finished picture or
/// nothing, so there our own reader comes first, and what a camera put into its file as a finished picture comes last.
pub fn open_other(path: &str, data: Vec<u8>, longest: u32, zoom: f32) -> Result<Seen, String> {
    let enough = (longest as f32 * zoom.max(1.0) * 1.5) as u32;
    let ours = |data: &[u8]| {
        open_raw(data, enough).map_err(|e| e.to_string()).map(|r| {
            r.map(|r| match r {
                Raw::Light { wide, high, light, exif } => Seen::Light((wide, high, light), exif),
                Raw::Finished(o) => Seen::Finished(o),
            })
        })
    };
    // Light that yfcm joined by itself is read by yfcm, or each system would make another photo of it.
    let own = !cfg!(target_vendor = "apple") || yfcm_engine::is_light_file(&data);
    let first = if own { ours(&data)? } else { None };
    if let Some(Seen::Light(..)) = first {
        return first.ok_or_else(String::new);
    }
    let system = open_by_system(path, enough);
    let last = if system.is_none() && first.is_none() { ours(&data)? } else { first };
    system.or(last).ok_or_else(|| "this kind of file is not known here".into())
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

/// Makes a picture of light that is open already. `others` are for the other places of a frame.
pub fn picture(
    d: &Develop,
    recipe: &Recipe,
    source: &Source,
    orientation: Option<u16>,
    deep: bool,
    others: Option<Vec<Picture>>,
) -> Result<Picture, String> {
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let look = Look::at_home(&gpu, recipe, &rooms::home());
    let shot = cut(d, recipe, orientation, source.size, look.stretch()).shot;
    engine(|e| match Sheet::of(recipe) {
        Some(sheet) => {
            let mut sheet = sheet.load(&rooms::home());
            if let Some(o) = others {
                sheet.others = o;
            }
            e.develop_framed(source, &look, &shot, &sheet, d.longest)
        }
        // Paper is drawn in 8 bits. A picture alone can have more.
        None if deep => e.develop_deep(source, &look, &shot),
        None => e.develop(source, &look, &shot),
    })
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
