//! Long light: what Dart asks of it.
use std::path::Path;

use yfcm_core::Exif;
use yfcm_engine::long::{LongPlan, LongWay};

use crate::{
    long::{FILE, Keeper, Lies, Wrong},
    rooms::{self, hold},
};

/// How frames become one, how long, and what is known of the camera.
pub struct LongAsk {
    /// `smooth`, `lights`, `empty`, `stars`, `trails`, `night`, `storm`, or `frames` for a film.
    pub way: String,
    /// All of the time, or of `frames` the time of each.
    pub seconds: f32,
    /// Length of the lens in parts of the long side of a frame. 0 is not known.
    pub focal: f32,
    pub quarters: u8,
    pub front: bool,
    /// The folder of the shot, or empty when nothing is written.
    pub folder: String,
    /// The data of the photo as JSON, with the names of `Exif`.
    pub exif: String,
}

/// How it goes. See `LongNow` in the engine.
pub struct LongTold {
    pub frames: u32,
    pub time: f32,
    pub done: f32,
    pub over: bool,
    pub lost: bool,
    pub quick: bool,
    pub caught: u32,
    pub stars: u32,
    pub turned: f32,
    /// Where the pole of the sky is, 0 to 1 in the upright frame, or nothing.
    pub pole: Option<Vec<f32>>,
    pub more: f32,
    /// Pictures of `frames` that are done.
    pub turn: u32,
    /// Nothing more can be written: the disk is full.
    pub full: bool,
}

pub struct LongMade {
    pub file: String,
    pub wide: u32,
    pub high: u32,
    pub frames: u32,
    pub time: f32,
    pub caught: u32,
}

fn way(name: &str) -> Option<LongWay> {
    Some(match name {
        "smooth" => LongWay::Smooth,
        "lights" => LongWay::Lights,
        "empty" => LongWay::Empty,
        "stars" => LongWay::Stars,
        "trails" => LongWay::Trails,
        "night" => LongWay::Night,
        "storm" => LongWay::Storm,
        "frames" => LongWay::Frames,
        _ => return None,
    })
}

/// From here on the live picture shows the frames joined. The first of them is on the disk a moment later.
pub fn long_start(live: u32, ask: LongAsk) -> Result<(), String> {
    let room = rooms::room(live).ok_or("no live picture")?;
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let way = way(&ask.way).ok_or_else(|| format!("nobody knows how to join {}", ask.way))?;
    let folder = (!ask.folder.is_empty()).then(|| Path::new(&ask.folder));
    if let Some(f) = folder {
        std::fs::create_dir_all(f).map_err(|e| e.to_string())?;
    }
    let exif: Exif = serde_json::from_str(&ask.exif).unwrap_or_default();
    let focal = if ask.focal > 0.0 { ask.focal } else { 0.75 };
    let plan = LongPlan { way, seconds: ask.seconds, focal };
    let lies = Lies { quarters: ask.quarters, front: ask.front };
    let keeper = Keeper::new(gpu, plan, lies, folder, exif).map_err(|e| e.to_string())?;
    *hold(&room.long) = Some(keeper);
    Ok(())
}

#[flutter_rust_bridge::frb(sync)]
pub fn long_now(live: u32) -> Option<LongTold> {
    let room = rooms::room(live)?;
    let k = hold(&room.long);
    let k = k.as_ref()?;
    let n = k.now();
    Some(LongTold {
        frames: n.used,
        time: n.time,
        done: k.done(),
        over: n.over,
        lost: n.lost,
        quick: n.quick,
        caught: n.caught,
        stars: n.stars,
        turned: n.turned,
        pole: n.pole.map(|p| k.upright(p).to_vec()),
        more: n.more,
        turn: n.turn,
        full: k.wrong() == Some(Wrong::Full),
    })
}

/// Ends it, by time or before. The light is whole on the disk when this is done, and the live picture is live again.
pub fn long_end(live: u32) -> Result<LongMade, String> {
    let room = rooms::room(live).ok_or("no live picture")?;
    let keeper = hold(&room.long).take().ok_or("nothing was joined")?;
    let ((wide, high), now) = keeper.finish()?;
    Ok(LongMade { file: FILE.into(), wide, high, frames: now.used, time: now.time, caught: now.caught })
}

/// Ends it, and nothing is needed.
#[flutter_rust_bridge::frb(sync)]
pub fn long_drop(live: u32) {
    if let Some(r) = rooms::room(live) {
        hold(&r.long).take();
    }
}
