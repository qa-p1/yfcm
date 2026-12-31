//! A photo that lies open while somebody works on it: its light stays on the graphics card, so a slider only draws.
use std::{
    collections::HashMap,
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU32, Ordering},
    },
};

use yfcm_core::{
    Exif, Recipe,
    parts::{
        Crop,
        edit::{HUES, bent},
    },
};
use yfcm_engine::{Picture, Pixels, Sheet, Source};

use crate::{
    api::photo::{Develop, Small},
    cut::{cut, picture},
    develop::{Ready, light_of},
    rooms::hold,
};

struct Easel {
    from: Develop,
    source: Source,
    exif: Exif,
    /// How the original lies in its file.
    lies: Option<u16>,
    /// The bare negative, small, for things that are found by looking at it. Made when it is asked for.
    bare: Mutex<Option<Arc<Picture>>>,
}
static EASELS: Mutex<Option<HashMap<u32, Arc<Easel>>>> = Mutex::new(None);
static NEXT: AtomicU32 = AtomicU32::new(1);

fn easel(id: u32) -> Result<Arc<Easel>, String> {
    hold(&EASELS).as_ref().and_then(|e| e.get(&id).cloned()).ok_or_else(|| "this photo is closed".into())
}

/// What is known of a photo that was opened.
pub struct EaselFacts {
    pub id: u32,
    /// Size of the whole original, upright.
    pub wide: f64,
    pub high: f64,
    /// Its data as JSON.
    pub exif: String,
}

/// Opens the original of `d`, or the originals when its recipe joins several. Nothing else of the recipe matters yet. `enough` is the longest side that will be looked at.
pub fn easel_open(d: Develop, enough: u32) -> Result<EaselFacts, String> {
    let recipe = Recipe::read(&d.recipe).map_err(|e| e.to_string())?;
    let d = Develop { longest: enough, ..d };
    let Ready { source, exif, lies, from } = light_of(&d, &recipe)?;
    let plain = Recipe::read(BARE).map_err(|e| e.to_string())?;
    let (wide, high) = cut(&Develop { longest: 0, ..from.clone() }, &plain, lies, source.size, 1.0).negative.size;
    let json = serde_json::to_string(&exif).unwrap_or_default();
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    let one = Easel { from, source, exif, lies, bare: Mutex::default() };
    hold(&EASELS).get_or_insert_default().insert(id, Arc::new(one));
    Ok(EaselFacts { id, wide: wide.into(), high: high.into(), exif: json })
}

pub fn easel_close(id: u32) {
    if let Some(e) = hold(&EASELS).as_mut() {
        e.remove(&id);
    }
}

const BARE: &str = r#"{"version":3,"camera":"none","strength":0,"seed":1}"#;

fn eight(p: Picture) -> Result<Small, String> {
    match p.pixels {
        Pixels::Eight(rgba) => Ok(Small { wide: p.wide, high: p.high, rgba }),
        Pixels::Deep(_) => Err("8 bits were asked for".into()),
    }
}

impl Easel {
    fn draw(&self, recipe: &Recipe, longest: u32) -> Result<Picture, String> {
        let d = Develop { longest, ..self.from.clone() };
        picture(&d, recipe, &self.source, self.lies, false, None)
    }

    /// The whole upright negative without a camera, 1024 pixels large.
    fn bare(&self) -> Result<Arc<Picture>, String> {
        if let Some(p) = hold(&self.bare).as_ref() {
            return Ok(p.clone());
        }
        let mut r = Recipe::read(BARE).map_err(|e| e.to_string())?;
        r.edit = Some(yfcm_core::parts::Edit { crop: Some(Crop::default()), ..Default::default() });
        let p = Arc::new(self.draw(&r, 1024)?);
        *hold(&self.bare) = Some(p.clone());
        Ok(p)
    }
}

pub(crate) fn bare_of(id: u32) -> Result<Arc<Picture>, String> {
    easel(id)?.bare()
}

/// The picture of a recipe with its paper, `longest` pixels large.
pub fn easel_draw(id: u32, recipe: String, longest: u32) -> Result<Small, String> {
    let e = easel(id)?;
    let mut r = Recipe::read(&recipe).map_err(|e| e.to_string())?;
    r.told(&e.exif);
    eight(e.draw(&r, longest)?)
}

/// Where the picture is: in its paper, and in the negative.
pub struct EaselShape {
    /// Width to height of the whole, and the place of the picture in it: left, top, wide, high, from 0 to 1.
    pub ratio: f64,
    pub hole: Vec<f64>,
    /// Three rows that bring a place of the picture (0 to 1) to the upright negative (0 to 1).
    pub to_negative: Vec<f64>,
    /// Pixels of the picture in full size.
    pub wide: f64,
    pub high: f64,
}

#[flutter_rust_bridge::frb(sync)]
pub fn easel_shape(id: u32, recipe: String) -> Option<EaselShape> {
    let e = easel(id).ok()?;
    let r = Recipe::read(&recipe).ok()?;
    let stretch = r.glass.as_ref().map_or(1.0, |g| g.stretch());
    let c = cut(&Develop { longest: 0, ..e.from.clone() }, &r, e.lies, e.source.size, stretch);
    let (wide, high) = (f64::from(c.shot.size.0), f64::from(c.shot.size.1));
    let map = c.shot.negative.cut(&c.shot.view);
    let (ratio, hole) = match Sheet::of(&r) {
        None => (wide / high, vec![0.0, 0.0, 1.0, 1.0]),
        Some(sheet) => {
            let l = sheet.load(&crate::rooms::home()).layout((wide / high) as f32);
            let tall = 1.0 / l.ratio;
            let g = l.gates[0];
            (l.ratio.into(), [g.x, g.y / tall, g.w, g.h / tall].map(f64::from).to_vec())
        }
    };
    Some(EaselShape { ratio, hole, to_negative: map.iter().flatten().map(|v| f64::from(*v)).collect(), wide, high })
}

/// By how many degrees the picture should be turned so that its lines are level, or nothing when it has none.
pub fn easel_level(id: u32) -> Result<Option<f64>, String> {
    Ok(yfcm_engine::level(&*easel(id)?.bare()?).map(f64::from))
}

/// Finds the sky and writes it as a grey picture. False when there is none.
pub fn easel_sky(id: u32, to: String) -> Result<bool, String> {
    let Some(sky) = yfcm_engine::sky(&*easel(id)?.bare()?) else { return Ok(false) };
    let data = sky.png().map_err(|e| e.to_string())?;
    yfcm_engine::save(Path::new(&to), &data).map_err(|e| e.to_string())?;
    Ok(true)
}

/// Where the cover for a spot comes from. `others` holds x, y and size of the spots that are there already.
pub fn easel_cover(id: u32, x: f64, y: f64, size: f64, others: Vec<f64>) -> Result<Vec<f64>, String> {
    let bare = easel(id)?.bare()?;
    let others: Vec<[f32; 3]> = others.as_chunks::<3>().0.iter().map(|o| o.map(|v| v as f32)).collect();
    Ok(yfcm_engine::cover(&bare, [x as f32, y as f32], size as f32, &others).map(f64::from).to_vec())
}

/// What is under a finger, in the light of the scene.
pub struct Touched {
    /// Red, green and blue on the screen.
    pub rgb: Vec<u8>,
    /// Which of the eight colours it is, or none when it is grey.
    pub colour: Option<u32>,
    /// Warmth and tint that would make it grey.
    pub warmth: f64,
    pub tint: f64,
}

/// `x` and `y` are parts of the upright negative.
pub fn easel_touch(id: u32, x: f64, y: f64) -> Result<Touched, String> {
    let p = easel(id)?.bare()?;
    let (cx, cy) = ((x * f64::from(p.wide)) as i64, (y * f64::from(p.high)) as i64);
    let mut c = [0.0f32; 3];
    for j in -2..=2 {
        for i in -2..=2 {
            let at = |v: i64, n: u32| v.clamp(0, i64::from(n) - 1) as u32;
            let one = p.at(at(cx + i, p.wide), at(cy + j, p.high));
            (0..3).for_each(|k| c[k] += one[k] / 25.0);
        }
    }
    let [l, a, b] = yfcm_core::colour::to_lab(c);
    let hue = b.atan2(a).to_degrees();
    let colour = (a.hypot(b) / l.max(0.05) > 0.03).then(|| {
        let off = |h: f32| ((hue - h + 540.0).rem_euclid(360.0) - 180.0).abs();
        (0..8).min_by(|i, j| off(HUES[*i]).total_cmp(&off(HUES[*j]))).unwrap_or(0) as u32
    });
    // The way back from the gains in the shader: 0.75 steps for warmth, 0.45 for tint.
    let light = c.map(|v| yfcm_core::colour::to_linear(v).max(1e-4).log2());
    let warmth = ((light[2] - light[0]) / 2.0 / 0.75).clamp(-1.0, 1.0);
    let tint = ((light[1] - (light[0] + light[2]) / 2.0) / 0.45).clamp(-1.0, 1.0);
    let rgb = c.map(|v| (v * 255.0 + 0.5) as u8).to_vec();
    Ok(Touched { rgb, colour, warmth: warmth.into(), tint: tint.into() })
}

/// The line that goes through points of a curve, as the engine draws it.
#[flutter_rust_bridge::frb(sync)]
pub fn curve_line(points: Vec<f64>, steps: u32) -> Vec<f64> {
    let points: Vec<[f32; 2]> = points.as_chunks::<2>().0.iter().map(|p| p.map(|v| v as f32)).collect();
    bent(&points, steps.clamp(2, 1024) as usize).into_iter().map(f64::from).collect()
}

/// A cut as JSON, moved and made smaller so that it lies inside of a negative of the shape `ratio`.
#[flutter_rust_bridge::frb(sync)]
pub fn crop_fit(crop: String, ratio: f64) -> String {
    let c: Crop = serde_json::from_str(&crop).unwrap_or_default();
    serde_json::to_string(&c.fitted((ratio as f32, 1.0))).unwrap_or_default()
}

/// Three rows from the picture of a cut to the negative, and the shape of the picture.
#[flutter_rust_bridge::frb(sync)]
pub fn crop_map(crop: String, ratio: f64) -> Vec<f64> {
    let c: Crop = serde_json::from_str(&crop).unwrap_or_default();
    let size = (ratio as f32, 1.0);
    let (w, h) = c.size(size);
    c.map(size).iter().flatten().copied().chain([w / h]).map(f64::from).collect()
}
