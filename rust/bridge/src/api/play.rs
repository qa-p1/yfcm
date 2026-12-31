//! Films that yfcm wrote by itself, played, slowed and looked into. Films of a codec are played by the system.
use std::{collections::HashMap, path::Path, sync::Mutex};

use yfcm_film::{Film, Ramp, Spec, frame_jpeg, jpeg_frame, slowed};

use crate::{
    api::film::{FilmMade, FilmPlan},
    reel::Player,
    rooms::hold,
};

/// The seconds of a film between which it is shown `times` slower.
pub struct FilmRamp {
    pub from: f64,
    pub to: f64,
    pub times: f64,
}
impl From<FilmRamp> for Ramp {
    fn from(r: FilmRamp) -> Self {
        Self { from: r.from, to: r.to, times: r.times }
    }
}

pub struct PlaysNow {
    pub on: bool,
    pub at: f64,
    pub seconds: f64,
}

static PLAYERS: Mutex<Option<HashMap<u32, std::sync::Arc<Player>>>> = Mutex::new(None);

fn player(live: u32) -> Option<std::sync::Arc<Player>> {
    hold(&PLAYERS).as_ref()?.get(&live).cloned()
}

/// Opens a film in the place of a live picture, and shows its first picture.
pub fn play_open(live: u32, path: String, ramp: Option<FilmRamp>) -> Result<(), String> {
    let p = Player::open(live, Path::new(&path), ramp.map(Ramp::from)).map_err(|e| e.to_string())?;
    if let Some(old) = hold(&PLAYERS).get_or_insert_default().insert(live, p) {
        old.end();
    }
    Ok(())
}
#[flutter_rust_bridge::frb(sync)]
pub fn play_go(live: u32, on: bool) {
    if let Some(p) = player(live) {
        p.play(on);
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn play_seek(live: u32, to: f64) {
    if let Some(p) = player(live) {
        p.seek(to);
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn play_loud(live: u32, on: bool) {
    if let Some(p) = player(live) {
        p.loud(on);
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn play_ramp(live: u32, ramp: Option<FilmRamp>) {
    if let Some(p) = player(live) {
        p.ramp(ramp.map(Ramp::from));
    }
}
#[flutter_rust_bridge::frb(sync)]
pub fn play_now(live: u32) -> Option<PlaysNow> {
    let n = player(live)?.now();
    Some(PlaysNow { on: n.on, at: n.at, seconds: n.seconds })
}
#[flutter_rust_bridge::frb(sync)]
pub fn play_close(live: u32) {
    if let Some(p) = hold(&PLAYERS).as_mut().and_then(|p| p.remove(&live)) {
        p.end();
    }
}

/// What a film is, out of its file.
pub struct FilmFacts {
    pub wide: u32,
    pub high: u32,
    pub seconds: f64,
    pub frames: u32,
    /// Four letters, `jpeg` for our own.
    pub codec: String,
    pub sound: bool,
}

pub fn film_facts(path: String) -> Result<FilmFacts, String> {
    let f = Film::open(Path::new(&path)).map_err(|e| e.to_string())?;
    let p = &f.pictures;
    Ok(FilmFacts {
        wide: p.wide,
        high: p.high,
        seconds: p.seconds(),
        frames: p.len() as u32,
        codec: p.codec.clone(),
        sound: f.sound.is_some(),
    })
}

/// Writes the picture of one of our own films at a second as a JPEG.
pub fn film_still(path: String, seconds: f64, to: String) -> Result<(), String> {
    let mut f = Film::open(Path::new(&path)).map_err(|e| e.to_string())?;
    if f.pictures.codec != "jpeg" {
        return Err("only the system can open this film".into());
    }
    let data = f.picture(f.pictures.at(seconds)).map_err(|e| e.to_string())?;
    // Packed anew with a head that every program knows.
    let picture = jpeg_frame(&data).map_err(|e| e.to_string())?;
    let data = frame_jpeg(&picture.planes(), 95).map_err(|e| e.to_string())?;
    yfcm_engine::save(Path::new(&to), &data).map_err(|e| e.to_string())
}

/// Writes a film anew with a part of it slow. Nothing is packed again, so it takes a moment.
pub fn film_slowed(from: String, to: String, plan: FilmPlan, ramp: FilmRamp) -> Result<FilmMade, String> {
    slowed(Path::new(&from), Path::new(&to), &Spec::from(plan), ramp.into())
        .map(FilmMade::from)
        .map_err(|e| e.to_string())
}

/// Puts the film of its moment (an MP4) behind a finished JPEG, so that phones with Android show both in one file.
pub fn motion_photo(photo: String, film: String, to: String, moment: f64) -> Result<(), String> {
    let read = |p: &str| std::fs::read(p).map_err(|e| e.to_string());
    let both = yfcm_film::motion_photo(&read(&photo)?, &read(&film)?, moment).map_err(|e| e.to_string())?;
    yfcm_engine::save(Path::new(&to), &both).map_err(|e| e.to_string())
}
