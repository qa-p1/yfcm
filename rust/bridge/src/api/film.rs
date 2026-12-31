//! Films out of finished pictures and sound, and what this system can write. The camera has its own way in `api/reel`.
use std::{
    collections::HashMap,
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU32, Ordering},
    },
};

use yfcm_engine::open_photo;
use yfcm_film::{FilmWriter, Kind, LiveMark, Sound, Spec, Written};

use crate::{
    film::{ending, kinds, open_writer, put_picture},
    rooms::hold,
};

/// What a film is before its first picture. See `Spec` in `rust/film`.
pub struct FilmPlan {
    pub wide: u32,
    pub high: u32,
    pub fps: f64,
    /// `usual`, `jpeg`, `avc`, `hevc`, `hevc10` or `prores`. One that is not here becomes the usual one.
    pub kind: String,
    /// Millions of bits in a second, 0 for what suits the size.
    pub mbit: f32,
    /// Numbers of sound in a second, 0 for a film without sound.
    pub rate: u32,
    pub channels: u16,
    pub quarters: u8,
    /// `2026-12-30T20:15:00+05:30`
    pub taken: String,
    /// Latitude and longitude, or nothing.
    pub place: Option<Vec<f64>>,
    pub camera: String,
    /// For the film of a live photo: what ties it to its photo, and the second that the photo shows.
    pub live_id: Option<String>,
    pub live_still: f64,
    pub timecode: Option<u32>,
}
impl From<FilmPlan> for Spec {
    fn from(p: FilmPlan) -> Self {
        Self {
            wide: p.wide / 2 * 2,
            high: p.high / 2 * 2,
            fps: p.fps,
            kind: Kind::of(&p.kind),
            mbit: p.mbit,
            sound: (p.rate > 0).then_some(Sound { rate: p.rate, channels: p.channels.max(1) }),
            quarters: p.quarters,
            taken: p.taken,
            place: p.place.filter(|p| p.len() == 2).map(|p| (p[0], p[1])),
            camera: p.camera,
            live: p.live_id.map(|id| LiveMark { id, still: p.live_still }),
            timecode: p.timecode,
        }
    }
}

/// What came out.
pub struct FilmMade {
    pub frames: u32,
    pub seconds: f64,
    pub bytes: u64,
}
impl From<Written> for FilmMade {
    fn from(w: Written) -> Self {
        Self { frames: w.frames, seconds: w.seconds, bytes: w.bytes }
    }
}

/// The ways to pack a film that this system has, the best one first.
#[flutter_rust_bridge::frb(sync)]
pub fn film_kinds() -> Vec<String> {
    kinds().into_iter().map(|k| k.name().to_owned()).collect()
}

/// How the name of a film of this kind ends, without the dot.
#[flutter_rust_bridge::frb(sync)]
pub fn film_ending(kind: String) -> String {
    ending(Kind::of(&kind)).to_owned()
}

/// Millions of bits in a second that suit a film, for showing how much room a minute takes.
#[flutter_rust_bridge::frb(sync)]
pub fn film_mbit(plan: FilmPlan) -> f32 {
    let mut spec = Spec::from(plan);
    if spec.kind == Kind::Usual {
        spec.kind = kinds()[0];
    }
    spec.mbit()
}

struct Open {
    film: Box<dyn FilmWriter>,
    spec: Spec,
}
type Films = HashMap<u32, Arc<Mutex<Option<Open>>>>;
static FILMS: Mutex<Option<Films>> = Mutex::new(None);
static NEXT: AtomicU32 = AtomicU32::new(1);

/// Begins a film. It has another name until [`film_end`].
pub fn film_begin(path: String, plan: FilmPlan) -> Result<u32, String> {
    let spec = Spec::from(plan);
    let film = open_writer(Path::new(&path), &spec).map_err(|e| e.to_string())?;
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    hold(&FILMS).get_or_insert_default().insert(id, Arc::new(Mutex::new(Some(Open { film, spec }))));
    Ok(id)
}

fn with<T>(id: u32, what: impl FnOnce(&mut Open) -> Result<T, String>) -> Result<T, String> {
    let film = hold(&FILMS).get_or_insert_default().get(&id).cloned().ok_or("the film is over")?;
    let mut film = hold(&film);
    what(film.as_mut().ok_or("the film is over")?)
}

/// Adds a finished picture (JPEG or PNG) at a second. Larger ones are cut to the film from their middle.
pub fn film_picture(id: u32, file: String, time: f64) -> Result<(), String> {
    let data = std::fs::read(&file).map_err(|e| format!("the picture cannot be read: {e}"))?;
    let o = open_photo(&data).map_err(|e| e.to_string())?.ok_or("this is no picture")?;
    let p = yfcm_engine::Picture { wide: o.wide, high: o.high, pixels: yfcm_engine::Pixels::Eight(o.rgba) };
    with(id, |f| put_picture(f.film.as_mut(), &f.spec, &p, time).map_err(|e| e.to_string()))
}

/// Adds the next sound, from -1 to 1, channels beside each other.
pub fn film_sound(id: u32, samples: Vec<f32>) -> Result<(), String> {
    with(id, |f| f.film.sound(&samples).map_err(|e| e.to_string()))
}

/// The end. After this the file is whole and has its name.
pub fn film_end(id: u32) -> Result<FilmMade, String> {
    let film = hold(&FILMS).get_or_insert_default().remove(&id).ok_or("the film is over")?;
    let open = hold(&film).take().ok_or("the film is over")?;
    open.film.end().map(FilmMade::from).map_err(|e| e.to_string())
}

/// Ends a film that nobody wants. Its file is still there under the other name (`.part`).
pub fn film_drop(id: u32) {
    let film = hold(&FILMS).get_or_insert_default().remove(&id);
    drop(film);
}

/// Makes a whole film of one that was interrupted: `path` is its right name, and only `path.part` is there.
pub fn film_settle(path: String) -> Result<FilmMade, String> {
    yfcm_film::settle(Path::new(&path)).map(FilmMade::from).map_err(|e| e.to_string())
}
