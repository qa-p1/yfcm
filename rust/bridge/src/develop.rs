//! From an original and its recipe to a picture. What Dart may call stands in `api`.
use std::{
    path::{Component, Path, PathBuf},
    sync::Mutex,
    time::Instant,
};

use yfcm_core::{
    Exif, Recipe,
    parts::{Join, Layers},
};
use yfcm_engine::{
    Engine, EngineError, Look, Picture, Sheet, Shot, Source, View, gif,
    join::{Mixed, Photo, clone, stitch},
    open_photo, save,
};

use crate::{
    api::photo::{Develop, Made},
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

/// Opens a photo into memory, standing upright, by ourselves or with the system. When `longest` pixels are enough, the
/// system may give fewer than there are.
pub(crate) fn photo_of(path: &Path, longest: u32) -> Result<(Photo, Exif), String> {
    let data = std::fs::read(path).map_err(|e| format!("the original cannot be read: {e}"))?;
    let (photo, exif) = match open_photo(&data).map_err(|e| e.to_string())? {
        Some(o) => (Photo::screen(o.wide, o.high, o.rgba), o.exif),
        None => {
            drop(data);
            match open_by_system(&path.to_string_lossy(), longest) {
                Some(Seen::Finished(o)) => (Photo::screen(o.wide, o.high, o.rgba), o.exif),
                Some(Seen::Light((w, h, light), exif)) => (Photo::light(w, h, light), exif),
                None => return Err("this kind of file is not known here".into()),
            }
        }
    };
    let (quarters, mirrored) = upright(exif.orientation.unwrap_or(1));
    Ok((photo.turned(quarters, mirrored), exif))
}

/// Opens a photo onto the graphics card, as it lies in its file.
fn open(path: &str, longest: u32, zoom: f32) -> Result<(Source, Exif), String> {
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
        None => Err("this kind of file is not known here".into()),
    }
}

/// An original on the card, with how it is turned, cut and shaped.
pub(crate) struct Ready {
    pub source: Source,
    pub exif: Exif,
    pub quarters: u8,
    pub mirror: bool,
    pub shape: f32,
    pub zoom: f32,
}

impl Ready {
    fn of(from: &str, d: &Develop) -> Result<Self, String> {
        let (source, exif) = open(from, d.longest, d.zoom)?;
        let (quarters, mirrored) = upright(exif.orientation.unwrap_or(1));
        Ok(Self { source, exif, quarters, mirror: mirrored != d.mirror, shape: d.shape, zoom: d.zoom })
    }

    /// Light that was put together already: nothing is left to cut or turn.
    pub fn light(photo: &Photo, exif: Exif) -> Result<Self, String> {
        let gpu = rooms::gpu().map_err(|e| e.to_string())?;
        let source = Source::linear(&gpu, photo.wide, photo.high, &photo.as_light()).map_err(|e| e.to_string())?;
        Ok(Self { source, exif, quarters: 0, mirror: false, shape: 0.0, zoom: 1.0 })
    }

    /// The picture that a look makes of it, `longest` pixels large at most (0 is all there are).
    fn shot(&self, look: &Look, longest: u32, seed: u32) -> Shot {
        let (w, h) = (self.source.size.0 as f32, self.source.size.1 as f32);
        // What a front lens pressed together along the long side gets its shape back.
        let k = look.stretch();
        let (w, h) = if w >= h { (w * k, h) } else { (w, h * k) };
        let (w, h) = if self.quarters % 2 == 1 { (h, w) } else { (w, h) };
        let shape = if self.shape > 0.0 { self.shape } else { w / h };
        let zoom = self.zoom.max(1.0);
        let off = 0.5 - 0.5 / zoom;
        let view = View::turned(self.quarters, self.mirror).of(View::middle((w, h), shape)).of(View::part(
            off,
            off,
            1.0 / zoom,
            1.0 / zoom,
        ));
        // As many pixels as the part of the original has.
        let wide = if w / h > shape { h * shape } else { w } / zoom;
        let high = wide / shape;
        let k = if longest > 0 { (longest as f32 / wide.max(high)).min(1.0) } else { 1.0 };
        let size = (((wide * k).round() as u32).max(1), ((high * k).round() as u32).max(1));
        Shot { size, view, ..Shot::new(1, 1, seed) }
    }
}

/// Runs something with the engine for photos.
pub(crate) fn engine<T>(work: impl FnOnce(&mut Engine) -> Result<T, EngineError>) -> Result<T, String> {
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let mut engine = hold(&ENGINE);
    work(engine.get_or_insert_with(|| Engine::with(gpu))).map_err(|e| e.to_string())
}

/// Develops light that is on the card already, with its paper.
pub(crate) fn picture_of(
    ready: &Ready,
    recipe: &Recipe,
    longest: u32,
    others: Option<Vec<Picture>>,
) -> Result<Picture, String> {
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let look = Look::of(&gpu, recipe);
    let shot = ready.shot(&look, longest, recipe.seed);
    engine(|e| match Sheet::of(recipe) {
        Some(sheet) => {
            let mut sheet = sheet.load(&rooms::home());
            if let Some(o) = others {
                sheet.others = o;
            }
            e.develop_framed(&ready.source, &look, &shot, &sheet, longest)
        }
        None => e.develop(&ready.source, &look, &shot),
    })
}

/// The pictures for the other places of a frame, each developed as if it stood alone.
fn others(d: &Develop, recipe: &Recipe, first: &Ready) -> Result<Option<Vec<Picture>>, String> {
    let (Some(l), Some(sheet)) = (recipe.layers.as_ref().filter(|l| l.kind == Join::Places), Sheet::of(recipe)) else {
        return Ok(None);
    };
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let look = Look::of(&gpu, recipe);
    let size = first.shot(&look, d.longest, 0).size;
    let place = sheet.room(size, d.longest, 65_000).places[0];
    let mut plain = recipe.clone();
    plain.frame = None;
    plain.layers = None;
    let mut out = Vec::new();
    for (i, h) in l.held().iter().enumerate() {
        let Some(path) = file_of(&d.from, &h.file) else { continue };
        plain.seed = recipe.seed.wrapping_add(i as u32 + 1);
        let one = Develop {
            zoom: h.cut.max(1.0),
            mirror: h.mirror,
            recipe: String::new(),
            longest: place[2].max(place[3]),
            from: String::new(),
            ..*d
        };
        // One that is gone leaves its place to the first.
        let Ok(ready) = Ready::of(&path.to_string_lossy(), &one) else { continue };
        out.push(picture_of(&ready, &plain, one.longest, None)?);
    }
    Ok(Some(out))
}

/// An original with its recipe, ready for the engine. Several originals are joined first.
pub(crate) fn ready(d: &Develop) -> Result<(Ready, Recipe), String> {
    let mut recipe = Recipe::read(&d.recipe).map_err(|e| e.to_string())?;
    let ready = match recipe.layers.as_ref().filter(|l| l.joins()) {
        Some(l) => join(d, l)?,
        None => Ready::of(&d.from, d)?,
    };
    recipe.told(&ready.exif);
    Ok((ready, recipe))
}

pub(crate) fn make<T>(
    d: &Develop,
    then: impl FnOnce(Picture, Exif, &Recipe) -> Result<T, String>,
) -> Result<T, String> {
    let (ready, recipe) = ready(d)?;
    let others = others(d, &recipe, &ready)?;
    let picture = picture_of(&ready, &recipe, d.longest, others)?;
    let exif = Exif { orientation: Some(1), ..ready.exif };
    then(picture, exif, &recipe)
}

pub(crate) fn develop_picture(d: &Develop) -> Result<Picture, String> {
    make(d, |p, _, _| Ok(p))
}

/// The file of a layer: beside the original, or with a `/` inside of the home of yfcm. A recipe may come from somebody
/// else, so no name leads out of these two.
pub(crate) fn file_of(original: &str, name: &str) -> Option<PathBuf> {
    let p = Path::new(name);
    if name.is_empty() || !p.components().all(|c| matches!(c, Component::Normal(_))) {
        return None;
    }
    Some(if name.contains('/') { rooms::home().join(p) } else { Path::new(original).parent()?.join(p) })
}

/// Pixels that a double exposure has at most.
const MOST: f32 = 16e6;

/// Makes one light of all originals of a shot.
fn join(d: &Develop, l: &Layers) -> Result<Ready, String> {
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let files: Vec<Option<PathBuf>> = l.held().iter().map(|h| file_of(&d.from, &h.file)).collect();
    let said = std::cell::OnceCell::<Exif>::new();
    let mut load = |i: usize| {
        let path = if i == 0 { PathBuf::from(&d.from) } else { files.get(i - 1)?.clone()? };
        let (p, exif) = photo_of(&path, d.longest).ok()?;
        if i == 0 {
            let _ = said.set(exif);
        }
        Some(p)
    };
    let gone = || "the original cannot be read".to_owned();
    let exif = |c: &std::cell::OnceCell<Exif>| c.get().cloned().unwrap_or_default();
    match l.kind {
        Join::Wide => {
            let mut places = vec![[0.0; 2]];
            places.extend(l.held().iter().map(|h| [h.place.x, h.place.y]));
            let most = gpu.device.limits().max_texture_dimension_2d.min(16_384);
            let s =
                stitch(files.len() + 1, &mut load, &places, l.upright, l.focal, d.longest, most).ok_or_else(gone)?;
            Ready::light(&s.photo, exif(&said))
        }
        Join::Clone => {
            let p = clone(files.len() + 1, &mut load).ok_or_else(gone)?;
            let r = Ready::light(&p, exif(&said))?;
            Ok(Ready { shape: d.shape, mirror: d.mirror, zoom: d.zoom, ..r })
        }
        _ => {
            let first = load(0).ok_or_else(gone)?;
            let first = first.turned(0, d.mirror);
            let mut m = mixed(&first, d, l);
            for (i, h) in l.held().iter().enumerate() {
                if let Some(p) = load(i + 1) {
                    m.add(&p.turned(0, h.mirror), &h.place, h.cut);
                }
            }
            Ready::light(&m.done(), exif(&said))
        }
    }
}

/// The first exposure in the shape of the picture.
pub(crate) fn mixed(first: &Photo, d: &Develop, l: &Layers) -> Mixed {
    let shape = if d.shape > 0.0 { d.shape } else { first.ratio() };
    let (w, h) = (first.wide as f32, first.high as f32);
    let wide = if w / h > shape { h * shape } else { w } / d.zoom.max(1.0);
    let high = wide / shape;
    let mut k = (MOST / (wide * high)).sqrt().min(1.0);
    if d.longest > 0 {
        k = k.min(d.longest as f32 / wide.max(high));
    }
    let mut m = Mixed::new(((wide * k).round() as u32).max(1), ((high * k).round() as u32).max(1), l.way);
    m.add(first, &l.own, d.zoom);
    m
}

pub(crate) fn write_gif(frames: &[Picture], show: &[(usize, u16)], to: &str) -> Result<Made, String> {
    let began = Instant::now();
    let data = gif(frames, show).map_err(|e| e.to_string())?;
    save(Path::new(to), &data).map_err(|e| format!("the picture cannot be saved: {e}"))?;
    let f = &frames[0];
    Ok(Made { wide: f.wide, high: f.high, ms: began.elapsed().as_millis() as u32 })
}
