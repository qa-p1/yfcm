//! Finished pictures for others: every kind of file, shapes with a border, before and after.
use std::{path::Path, time::Instant};

use yfcm_core::Exif;
use yfcm_engine::{Around, Picture, Space, in_space, inside, jpeg_in, pair, png, save, tiff};

use crate::{
    api::photo::{Develop, Made},
    cut::make,
};

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum FileKind {
    Jpeg,
    Png,
    /// 16 bits for each colour.
    Png16,
    Tiff16,
}

pub struct ExportAs {
    pub kind: FileKind,
    /// 1 to 100, for a JPEG.
    pub quality: u8,
    /// Display P3 in place of sRGB.
    pub wide_colours: bool,
    /// Light, lens and time. The place only when it is asked for as well.
    pub data: bool,
    pub place: bool,
    /// Width to height of a shape around the whole picture. 0 is none.
    pub shape: f32,
    /// Free on the nearer sides, in parts of the longer side.
    pub rim: f32,
    /// `#rrggbb`, or `blur`.
    pub around: String,
    /// The recipe to show beside it, for before and after.
    pub before: Option<String>,
    pub across: bool,
    pub half: bool,
}

fn data_of(mut exif: Exif, a: &ExportAs, camera: &str) -> Option<Exif> {
    if !a.place {
        (exif.place, exif.height) = (None, None);
    }
    if !a.data {
        return exif.place.is_some().then(|| Exif { place: exif.place, height: exif.height, ..Exif::default() });
    }
    exif.software = Some("yfcm".into());
    exif.note = exif.note.or_else(|| Some(camera.to_owned()));
    Some(exif)
}

/// Makes a finished picture from the original and writes it as it is wanted.
pub fn export_photo(d: Develop, to: String, how: ExportAs) -> Result<Made, String> {
    let began = Instant::now();
    let said = |e: yfcm_engine::EngineError| e.to_string();
    let deep = matches!(how.kind, FileKind::Png16 | FileKind::Tiff16) && how.before.is_none() && how.shape <= 0.0;
    let before = match &how.before {
        Some(recipe) => Some(make(&Develop { recipe: recipe.clone(), ..d.clone() }, false, |p, _, _| Ok(p))?),
        None => None,
    };
    make(&d, deep, |p, exif, recipe| {
        let mut p: Picture = p;
        if let Some(b) = &before {
            p = pair(b, &p, how.across, how.half).ok_or("both pictures must have one size")?;
        }
        if how.shape > 0.0 {
            let around = yfcm_core::parts::Hex::read(&how.around).map_or(Around::Blur, |c| Around::Colour(c.0));
            p = inside(&p, how.shape, how.rim, around);
        }
        let space = if how.wide_colours { Space::DisplayP3 } else { Space::Srgb };
        let p = in_space(p, space);
        let exif = data_of(exif, &how, &recipe.camera);
        let data = match how.kind {
            FileKind::Jpeg => jpeg_in(&p, how.quality, exif.as_ref(), space).map_err(said)?,
            FileKind::Png | FileKind::Png16 => png(&p, space, exif.as_ref()).map_err(said)?,
            FileKind::Tiff16 => tiff(&p, space, exif.as_ref()),
        };
        save(Path::new(&to), &data).map_err(|e| format!("the picture cannot be saved: {e}"))?;
        Ok(Made { wide: p.wide, high: p.high, ms: began.elapsed().as_millis() as u32 })
    })
}
