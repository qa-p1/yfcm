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
#[derive(Default)]
pub struct Small {
    pub wide: u32,
    pub high: u32,
    pub rgba: Vec<u8>,
}

/// How a picture is made from its original.
#[derive(Clone, Default)]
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
    make(&d, false, |p, mut exif, recipe| {
        exif.software = Some("yfcm".into());
        exif.note = exif.note.or_else(|| Some(recipe.camera.clone()));
        let data = jpeg(&p, quality, &exif).map_err(|e| e.to_string())?;
        save(Path::new(&to), &data).map_err(|e| format!("the photo cannot be saved: {e}"))?;
        Ok(Made { wide: p.wide, high: p.high, ms: began.elapsed().as_millis() as u32 })
    })
}

/// What a photo says about how it was taken, as JSON with the names of `Exif`.
pub fn facts(path: String) -> Option<String> {
    let data = std::fs::read(&path).ok()?;
    let own = yfcm_engine::jpeg_exif(&data);
    // A RAW file is a TIFF, and that is how the data of a photo is written too.
    let own = own.or_else(|| data.starts_with(b"II").then(|| yfcm_core::read_exif(&data)).flatten());
    let own = own.or_else(|| data.starts_with(b"MM").then(|| yfcm_core::read_exif(&data)).flatten());
    let found = own.or_else(|| match open_by_system(&path, 64)? {
        Seen::Finished(o) => Some(o.exif),
        Seen::Light(_, exif) => Some(exif),
    });
    serde_json::to_string(&found?).ok()
}

/// The same for the screen.
pub fn develop_small(d: Develop) -> Result<Small, String> {
    make(&d, false, |p, _, _| match p.pixels {
        Pixels::Eight(rgba) => Ok(Small { wide: p.wide, high: p.high, rgba }),
        Pixels::Deep(_) => Err("8 bits were asked for".into()),
    })
}

/// The edges of a photo as white lines on nothing, to lay over the live picture.
pub fn photo_lines(d: Develop) -> Result<Small, String> {
    make(&d, false, |p, _, _| Ok(Small { wide: p.wide, high: p.high, rgba: yfcm_engine::lines(&p) }))
}
