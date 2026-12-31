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
    Engine, EngineError, Picture, Sheet, Source, gif,
    join::{Mixed, Photo, bracket, clone, focus, stitch},
    open_photo, save,
};

use crate::{
    api::photo::{Develop, Made},
    cut::{cut, open, open_other, picture, upright},
    native::Seen,
    rooms::{self, hold},
};

/// One engine for photos. They are made one after the other, so that memory stays small and the live picture smooth.
static ENGINE: Mutex<Option<Engine>> = Mutex::new(None);

/// Opens a photo into memory, standing upright, by ourselves or with the system. When `longest` pixels are enough, the
/// system may give fewer than there are.
pub(crate) fn photo_of(path: &Path, longest: u32) -> Result<(Photo, Exif), String> {
    let data = std::fs::read(path).map_err(|e| format!("the original cannot be read: {e}"))?;
    let seen = match open_photo(&data).map_err(|e| e.to_string())? {
        Some(o) => Seen::Finished(o),
        None => open_other(&path.to_string_lossy(), data, longest, 1.0)?,
    };
    let (photo, exif) = match seen {
        Seen::Finished(o) => (Photo::screen(o.wide, o.high, o.rgba), o.exif),
        Seen::Light((w, h, light), exif) => (Photo::light(w, h, light), exif),
    };
    let (quarters, mirrored) = upright(exif.orientation.unwrap_or(1));
    Ok((photo.turned(quarters, mirrored), exif))
}

/// An original on the card, with how it is turned, cut and shaped.
pub(crate) struct Ready {
    pub source: Source,
    pub exif: Exif,
    /// How it lies in its file, or nothing when it stands upright already.
    pub lies: Option<u16>,
    /// Its shape, mirror and zoom. The recipe in it says nothing.
    pub from: Develop,
}

impl Ready {
    pub fn of(from: &str, d: &Develop) -> Result<Self, String> {
        let (source, exif) = open(from, d.longest, d.zoom)?;
        Ok(Self { source, lies: exif.orientation, exif, from: d.clone() })
    }

    /// Light that was put together already: nothing is left to cut or turn.
    pub fn light(photo: &Photo, exif: Exif) -> Result<Self, String> {
        let gpu = rooms::gpu().map_err(|e| e.to_string())?;
        let source = Source::linear(&gpu, photo.wide, photo.high, &photo.as_light()).map_err(|e| e.to_string())?;
        let from =
            Develop { from: String::new(), recipe: String::new(), shape: 0.0, mirror: false, zoom: 1.0, longest: 0 };
        Ok(Self { source, exif, lies: None, from })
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
    deep: bool,
) -> Result<Picture, String> {
    let d = Develop { longest, ..ready.from.clone() };
    picture(&d, recipe, &ready.source, ready.lies, deep, others)
}

/// The pictures for the other places of a frame, each developed as if it stood alone.
fn others(d: &Develop, recipe: &Recipe, first: &Ready) -> Result<Option<Vec<Picture>>, String> {
    let (Some(l), Some(sheet)) = (recipe.layers.as_ref().filter(|l| l.kind == Join::Places), Sheet::of(recipe)) else {
        return Ok(None);
    };
    let stretch = recipe.glass.as_ref().map_or(1.0, |g| g.stretch());
    let whole = Develop { longest: d.longest, ..first.from.clone() };
    let size = cut(&whole, recipe, first.lies, first.source.size, stretch).shot.size;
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
        out.push(picture_of(&ready, &plain, one.longest, None, false)?);
    }
    Ok(Some(out))
}

/// The light of a shot. Several originals are joined first.
pub(crate) fn light_of(d: &Develop, recipe: &Recipe) -> Result<Ready, String> {
    match recipe.layers.as_ref().filter(|l| l.joins()) {
        Some(l) => join(d, l),
        None => Ready::of(&d.from, d),
    }
}

/// An original with its recipe, ready for the engine.
pub(crate) fn ready(d: &Develop) -> Result<(Ready, Recipe), String> {
    let mut recipe = Recipe::read(&d.recipe).map_err(|e| e.to_string())?;
    let mut ready = light_of(d, &recipe)?;
    if let Some(n) = &recipe.data {
        ready.exif = n.on(ready.exif);
    }
    recipe.told(&ready.exif);
    Ok((ready, recipe))
}

pub(crate) fn make<T>(
    d: &Develop,
    deep: bool,
    then: impl FnOnce(Picture, Exif, &Recipe) -> Result<T, String>,
) -> Result<T, String> {
    let (ready, recipe) = ready(d)?;
    let others = others(d, &recipe, &ready)?;
    let picture = picture_of(&ready, &recipe, d.longest, others, deep)?;
    let exif = Exif { orientation: Some(1), ..ready.exif };
    then(picture, exif, &recipe)
}

pub(crate) fn develop_picture(d: &Develop) -> Result<Picture, String> {
    make(d, false, |p, _, _| Ok(p))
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
            Ok(Ready { from: d.clone(), ..r })
        }
        Join::Bracket => {
            // How much light each one got, compared with the first.
            let got: Vec<f32> = std::iter::once(1.0).chain(l.held().iter().map(|h| 2f32.powf(h.ev))).collect();
            let p = bracket(files.len() + 1, &mut load, &got).ok_or_else(gone)?;
            let r = Ready::light(&p, exif(&said))?;
            Ok(Ready { from: d.clone(), ..r })
        }
        Join::Focus => {
            let p = focus(files.len() + 1, &mut load).ok_or_else(gone)?;
            let r = Ready::light(&p, exif(&said))?;
            Ok(Ready { from: d.clone(), ..r })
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
