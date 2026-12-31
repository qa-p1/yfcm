use std::time::Duration;

use yfcm_core::Recipe;
use yfcm_engine::{LiveSettings, Look, Way};

use crate::rooms::{self, hold};

/// How the live picture is cut, turned and drawn. See `LiveSettings` in the engine.
pub struct LiveShape {
    pub wide: u32,
    pub high: u32,
    pub quarters: u8,
    pub mirror: bool,
    pub zoom: f32,
    pub seed: u32,
    pub fps: f32,
    pub film: bool,
}
impl From<LiveShape> for LiveSettings {
    fn from(s: LiveShape) -> Self {
        Self {
            size: (s.wide.max(1), s.high.max(1)),
            quarters: s.quarters,
            mirror: s.mirror,
            zoom: s.zoom,
            seed: s.seed,
            fps: s.fps,
            film: s.film,
        }
    }
}

/// What the live picture costs.
pub struct LiveNumbers {
    pub card: String,
    pub frames: u32,
    pub left_out: u32,
    pub failed: u32,
    pub mean_ms: f32,
    pub worst_ms: f32,
}

fn look(recipe: &str) -> Result<Look, String> {
    let recipe = Recipe::read(recipe).map_err(|e| e.to_string())?;
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    Ok(Look::at_home(&gpu, &recipe, &rooms::home()))
}

/// Says where the shots are. Called once at the start.
pub fn set_home(path: String) {
    rooms::set_home(path);
}

/// Opens the graphics card, so that the first picture comes sooner.
pub fn warm_up() -> Result<String, String> {
    rooms::gpu().map(|g| g.info.name.clone()).map_err(|e| e.to_string())
}

pub fn live_open(shape: LiveShape, recipe: String) -> Result<u32, String> {
    let look = look(&recipe)?;
    rooms::open(look, shape.into()).map_err(|e| e.to_string())
}

pub fn live_shape(id: u32, shape: LiveShape) {
    if let Some(r) = rooms::room(id) {
        hold(&r.live).settings = shape.into();
    }
}

/// How a new look comes: at once, over the picture to one side, or everywhere slowly.
pub enum Comes {
    AtOnce,
    ToLeft,
    ToRight,
    Fade,
}

/// Puts another camera on the live picture. It is made ready first, so no frame waits for it. When it does not come at
/// once, it takes `ms` for its way over the picture.
pub fn live_look(id: u32, recipe: String, comes: Comes, ms: u32) -> Result<(), String> {
    let look = look(&recipe)?;
    let way = match comes {
        Comes::AtOnce => None,
        Comes::ToLeft => Some(Way::ToLeft),
        Comes::ToRight => Some(Way::ToRight),
        Comes::Fade => Some(Way::Fade),
    };
    if let Some(r) = rooms::room(id) {
        let mut live = hold(&r.live);
        match way {
            None => live.set_look(look),
            Some(way) => live.run_look(look, way, Duration::from_millis(ms.into())),
        }
    }
    Ok(())
}

/// Shows a second look on the right of a line, 0 to 1 across the picture. Without a recipe there is one look again.
pub fn live_beside(id: u32, recipe: Option<String>, at: f32) -> Result<(), String> {
    let other = recipe.map(|r| look(&r)).transpose()?;
    if let Some(r) = rooms::room(id) {
        hold(&r.live).compare(other.map(|l| (l, at)));
    }
    Ok(())
}

/// Moves the line between the two looks.
pub fn live_line(id: u32, at: f32) {
    if let Some(r) = rooms::room(id) {
        hold(&r.live).move_line(at);
    }
}

/// Writes what the camera sees now as a JPEG without a look. Fails when no frame comes within two seconds.
pub fn live_still(id: u32, to: String, longest: u32) -> Result<(), String> {
    let room = rooms::room(id).ok_or("the live picture is closed")?;
    let (tell, told) = std::sync::mpsc::channel();
    *hold(&room.still) = Some((longest.max(16), tell));
    let picture = told.recv_timeout(Duration::from_secs(2)).map_err(|_| "no frame came")?.map_err(|e| e.to_string())?;
    let data = yfcm_engine::jpeg(&picture, 92, &yfcm_core::Exif::default()).map_err(|e| e.to_string())?;
    yfcm_engine::save(std::path::Path::new(&to), &data).map_err(|e| e.to_string())
}

#[flutter_rust_bridge::frb(sync)]
pub fn live_numbers(id: u32) -> Option<LiveNumbers> {
    let r = rooms::room(id)?;
    let card = rooms::gpu().map(|g| format!("{} ({}{})", g.info.name, g.info.backend, r.how())).unwrap_or_default();
    let mut n = hold(&r.numbers);
    let out = LiveNumbers {
        card,
        frames: n.frames,
        left_out: n.left_out,
        failed: n.failed,
        mean_ms: n.mean,
        worst_ms: n.worst,
    };
    n.worst = 0.0;
    Some(out)
}

pub fn live_close(id: u32) {
    rooms::close(id);
}

/// Remembers what the camera sees now, for [`live_measure`]. Call it when a RAW photo is taken.
#[flutter_rust_bridge::frb(sync)]
pub fn live_glance(id: u32) {
    if let Some(r) = rooms::room(id) {
        r.look_now.store(true, std::sync::atomic::Ordering::Relaxed);
    }
}

/// Finds out how the feed of a lens turns light into numbers, from the RAW photo of the same moment. `None` when the
/// scene says too little.
pub fn live_measure(id: u32, raw: String) -> Option<Vec<f32>> {
    let seen = hold(&rooms::room(id)?.seen).take()?;
    let light = crate::cut::brightness_of(&raw)?;
    yfcm_engine::measure_curve(&seen, &light).map(|c| c.to_vec())
}

/// Uses a measured curve for the feed, or none.
pub fn live_curve(id: u32, curve: Option<Vec<f32>>) {
    let (Some(r), Ok(gpu)) = (rooms::room(id), rooms::gpu()) else { return };
    let steps = curve.and_then(|c| <[f32; 256]>::try_from(c).ok());
    *hold(&r.curve) = steps.map(|s| yfcm_engine::Curve::texture(&gpu, &s));
}

/// Looks for a code in the next frame of the camera. What it said is in [`live_code`] a moment later.
#[flutter_rust_bridge::frb(sync)]
pub fn live_seek_code(id: u32) {
    if let Some(r) = rooms::room(id) {
        r.seek_code.store(true, std::sync::atomic::Ordering::Relaxed);
    }
}

/// The text of the last code that was seen, once.
#[flutter_rust_bridge::frb(sync)]
pub fn live_code(id: u32) -> Option<String> {
    let r = rooms::room(id)?;
    let text = hold(&r.code).take();
    text
}
