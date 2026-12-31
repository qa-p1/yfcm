//! Pages with several photos, and paper for a printer.
use std::{collections::HashMap, path::Path, sync::Arc, time::Instant};

use yfcm_core::{
    Exif,
    page::{Cell, Page},
};
use yfcm_engine::{
    Cutout, Paper, Part, Picture, Printed, Shown, jpeg, page_layer, page_picture, pdf, save, shown, wanted,
};

use crate::{
    api::photo::{Develop, Made, Small},
    develop::{develop_picture, file_of, photo_of, write_gif},
    rooms::hold,
};

/// A photo of a cell in the size it is needed. With a recipe it is an original and is developed.
fn cell_photo(c: &Cell, folder: &str, which: usize, ratio: f32, wide: u32) -> Option<Shown> {
    let name = c.files.get(which.checked_rem(c.files.len())?)?;
    let path = file_of(&format!("{folder}/page.json"), name)?;
    let (w, h) = wanted(c, ratio, wide);
    let picture = match &c.recipe {
        Some(r) => {
            let number = |k: &str| r.get(k).and_then(serde_json::Value::as_f64).unwrap_or(0.0) as f32;
            let shape = number("shape");
            let shape = if shape > 0.0 { shape } else { 0.0 };
            // The short side has to be large enough, whichever it is.
            let own = if shape > 0.0 { shape } else { w as f32 / h as f32 };
            let longest = (w as f32).max(h as f32 * own).max(h as f32).max(w as f32 / own).ceil() as u32;
            develop_picture(&Develop {
                from: path.to_string_lossy().into_owned(),
                recipe: r.to_string(),
                shape,
                mirror: r.get("mirror").and_then(serde_json::Value::as_bool).unwrap_or(false),
                zoom: number("cut").max(1.0),
                longest,
            })
            .ok()?
        }
        None => {
            let (p, _) = photo_of(&path, 0).ok()?;
            let k = (w as f32 / p.wide as f32).max(h as f32 / p.high as f32);
            let p = if k < 0.6 { p.small((p.wide as f32 * k * 1.3) as u32) } else { p };
            return Some(Arc::new(Cutout { wide: p.wide, high: p.high, rgba: p.as_screen() }));
        }
    };
    shown(picture)
}

/// The photos of a page, and only those files that were not opened yet.
fn photos(p: &Page, folder: &str, which: usize, wide: u32) -> Vec<Option<Shown>> {
    p.cells.iter().map(|c| cell_photo(c, folder, which, p.ratio, wide)).collect()
}

/// What lies under the photos of a page, or with `over` what lies on them, for a preview. The photo that a soft ground is
/// made of is read from `folder`.
pub fn page_part(page: String, folder: String, over: bool, wide: u32) -> Result<Small, String> {
    let p = Page::read(&page)?;
    let mut all: Vec<Option<Shown>> = vec![None; p.cells.len()];
    if let (false, Some(i)) = (over, p.ground.blur.map(|i| i as usize))
        && let Some(c) = p.cells.get(i)
    {
        // Every pull at the page asks again, so the last one is kept.
        static LAST: std::sync::Mutex<Option<(String, Shown)>> = std::sync::Mutex::new(None);
        let key = format!("{folder}/{:?}", c.files.first());
        let known = hold(&LAST).as_ref().filter(|l| l.0 == key).map(|l| l.1.clone());
        all[i] = known.or_else(|| cell_photo(c, &folder, 0, p.ratio, 160));
        if let Some(s) = &all[i] {
            *hold(&LAST) = Some((key, s.clone()));
        }
    }
    let l = page_layer(&p, if over { Part::Over } else { Part::Ground }, wide.clamp(16, 2048), &all);
    Ok(Small { wide: l.wide, high: l.high, rgba: l.rgba })
}

/// The whole page for the screen.
pub fn page_small(page: String, folder: String, wide: u32) -> Result<Small, String> {
    let p = Page::read(&page)?;
    let wide = wide.clamp(16, 2048);
    let out = page_picture(&p, &photos(&p, &folder, 0, wide), wide).map_err(|e| e.to_string())?;
    let s = shown(out).ok_or("8 bits were asked for")?;
    Ok(Small { wide: s.wide, high: s.high, rgba: s.rgba.clone() })
}

/// Makes a page in full size and writes it as a JPEG.
pub fn page_make(
    page: String,
    folder: String,
    wide: u32,
    to: String,
    quality: u8,
    taken: String,
) -> Result<Made, String> {
    let began = Instant::now();
    let p = Page::read(&page)?;
    let out = page_picture(&p, &photos(&p, &folder, 0, wide), wide).map_err(|e| e.to_string())?;
    let exif = Exif { taken: Some(taken), software: Some("yfcm".into()), orientation: Some(1), ..Exif::default() };
    let data = jpeg(&out, quality, &exif).map_err(|e| e.to_string())?;
    save(Path::new(&to), &data).map_err(|e| format!("the page cannot be saved: {e}"))?;
    Ok(Made { wide: out.wide, high: out.high, ms: began.elapsed().as_millis() as u32 })
}

/// A page whose photos move, one picture after the other.
fn moments(page: &str, folder: &str, wide: u32) -> Result<Vec<Picture>, String> {
    let p = Page::read(page)?;
    let n = p.frames();
    let mut frames = Vec::with_capacity(n);
    // Each file is opened once, also when it is shown on the way there and back, or stands still.
    let mut known: Vec<HashMap<&str, Option<Shown>>> = vec![HashMap::new(); p.cells.len()];
    for i in 0..n {
        let all: Vec<Option<Shown>> = (p.cells.iter().zip(&mut known))
            .map(|(c, known)| {
                let which = i.checked_rem(c.files.len())?;
                (known.entry(c.files.get(which)?))
                    .or_insert_with(|| cell_photo(c, folder, which, p.ratio, wide))
                    .clone()
            })
            .collect();
        frames.push(page_picture(&p, &all, wide).map_err(|e| e.to_string())?);
    }
    Ok(frames)
}

/// Writes the same as JPEG files into `to`, for a film. Returns them in their order.
pub fn page_frames(page: String, folder: String, wide: u32, to: String) -> Result<Vec<String>, String> {
    std::fs::create_dir_all(&to).map_err(|e| e.to_string())?;
    let mut names = Vec::new();
    for (i, f) in moments(&page, &folder, wide)?.iter().enumerate() {
        let one = Path::new(&to).join(format!("page-{i:02}.jpg"));
        let data = jpeg(f, 95, &Exif::default()).map_err(|e| e.to_string())?;
        save(&one, &data).map_err(|e| e.to_string())?;
        names.push(one.to_string_lossy().into_owned());
    }
    Ok(names)
}

/// Writes a page whose photos move as a GIF, `pace` pictures in a second, there and back unless `round`. Each photo
/// begins again when its own pictures are over.
pub fn page_moving(
    page: String,
    folder: String,
    wide: u32,
    to: String,
    pace: f32,
    round: bool,
) -> Result<Made, String> {
    let frames = moments(&page, &folder, wide)?;
    let time = (100.0 / pace.clamp(1.0, 50.0)).round() as u16;
    let show: Vec<(usize, u16)> =
        yfcm_engine::join::order(frames.len(), round).into_iter().map(|i| (i, time)).collect();
    write_gif(&frames, &show, &to)
}

/// A photo on a sheet of paper, in millimetres from the upper left corner.
pub struct PrintPhoto {
    pub file: String,
    pub left: f64,
    pub top: f64,
    pub wide: f64,
    pub high: f64,
    pub fill: bool,
    pub turned: bool,
}
/// A line to cut along.
pub struct PrintCut {
    pub x0: f64,
    pub y0: f64,
    pub x1: f64,
    pub y1: f64,
}
pub struct PrintSheet {
    pub wide: f64,
    pub high: f64,
    pub photos: Vec<PrintPhoto>,
    pub cuts: Vec<PrintCut>,
}

/// Writes sheets of paper with photos (JPEG files) as a PDF of exact size.
pub fn print_pdf(sheets: Vec<PrintSheet>, title: String, to: String) -> Result<(), String> {
    let mut files: Vec<(&str, Vec<u8>, (u32, u32))> = Vec::new();
    for f in sheets.iter().flat_map(|s| &s.photos) {
        if files.iter().all(|k| k.0 != f.file) {
            let data = std::fs::read(&f.file).map_err(|e| format!("a photo cannot be read: {e}"))?;
            let size = yfcm_engine::jpeg_size(&data).ok_or("only a JPEG can be printed")?;
            files.push((&f.file, data, size));
        }
    }
    let papers: Vec<Paper<'_>> = sheets
        .iter()
        .map(|s| Paper {
            wide: s.wide as f32,
            high: s.high as f32,
            photos: (s.photos.iter())
                .filter_map(|f| {
                    let (_, data, size) = files.iter().find(|k| k.0 == f.file)?;
                    Some(Printed {
                        jpeg: data,
                        size: *size,
                        at: [f.left, f.top, f.wide, f.high].map(|v| v as f32),
                        fill: f.fill,
                        turned: f.turned,
                    })
                })
                .collect(),
            cuts: s.cuts.iter().map(|c| [c.x0, c.y0, c.x1, c.y1].map(|v| v as f32)).collect(),
        })
        .collect();
    let data = pdf(&papers, &title).map_err(|e| e.to_string())?;
    save(Path::new(&to), &data).map_err(|e| format!("the paper cannot be saved: {e}"))
}

/// The size of a photo in pixels, standing upright. For the shape of its window.
pub fn photo_size(path: String) -> Option<(u32, u32)> {
    let data = std::fs::read(&path).ok()?;
    let (w, h) = yfcm_engine::jpeg_size(&data)?;
    let turned = yfcm_engine::jpeg_exif(&data).and_then(|e| e.orientation).is_some_and(|o| o >= 5);
    Some(if turned { (h, w) } else { (w, h) })
}
