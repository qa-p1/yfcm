use std::{path::Path, time::Instant};

use yfcm_engine::{Pixels, jpeg, save};

use crate::{
    develop::make,
    native::{Seen, open_by_system},
};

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
