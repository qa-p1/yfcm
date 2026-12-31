use std::{
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU32, Ordering},
    },
    time::{Duration, Instant},
};

use yfcm_core::Exif;
use yfcm_engine::{Fake, FakeSettings, Play, jpeg, long::LongWay, read_hdr, save};

use crate::{
    rooms::{self, hold},
    watch::Watch,
};

/// How the camera for tests is set. See `FakeSettings` in the engine.
#[derive(Clone, Copy)]
pub struct FakeShape {
    pub scene: u32,
    pub lens: f32,
    pub focus: f32,
    pub ev: f32,
    pub flash: bool,
    /// Somebody stands in the scene, this far from its left side.
    pub person: Option<f32>,
    /// It says how far away things are.
    pub depth: bool,
}
impl From<FakeShape> for FakeSettings {
    fn from(s: FakeShape) -> Self {
        Self {
            scene: s.scene as usize,
            lens: s.lens,
            focus: s.focus,
            ev: s.ev,
            flash: s.flash,
            pan: [0.0; 2],
            person: s.person,
            play: Play::Nothing,
        }
    }
}

struct Running {
    fake: Fake,
    settings: FakeSettings,
    depth: bool,
    began: Instant,
}
static FAKE: Mutex<Option<Arc<Mutex<Running>>>> = Mutex::new(None);
/// Counts up with each start, so that an older thread knows it is over.
static TURN: AtomicU32 = AtomicU32::new(0);

/// Starts a camera that is not there and plays the scenes (`.hdr`) into a live picture, 30 times a second.
pub fn fake_start(live: u32, scenes: Vec<Vec<u8>>, shape: FakeShape) -> Result<(), String> {
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let scenes = scenes.iter().map(|s| read_hdr(s)).collect::<Result<Vec<_>, _>>().map_err(|e| e.to_string())?;
    let fake = Fake::new(gpu, &scenes).map_err(|e| e.to_string())?;
    let running =
        Arc::new(Mutex::new(Running { fake, depth: shape.depth, settings: shape.into(), began: Instant::now() }));
    *hold(&FAKE) = Some(running.clone());
    let turn = TURN.fetch_add(1, Ordering::SeqCst) + 1;
    std::thread::spawn(move || {
        let mut knew = false;
        while TURN.load(Ordering::SeqCst) == turn {
            let began = Instant::now();
            let Some(room) = rooms::room(live) else { break };
            let mut deep = None;
            let frame = {
                let mut r = hold(&running);
                let (mut settings, at) = (r.settings, r.began.elapsed().as_secs_f32());
                pulled(&room, &mut settings);
                if r.depth {
                    settings.person = settings.person.or(Some(0.46));
                    deep = Some(Fake::depth(&settings, at));
                }
                r.fake.frame(&settings, at)
            };
            if let Some(d) = deep.take() {
                room.deep(Some(d), true);
                knew = true;
            } else if std::mem::take(&mut knew) {
                room.deep(None, true);
            }
            if frame.map(|f| room.ready(f)).and_then(|f| room.show(&f)).is_err() {
                break;
            }
            std::thread::sleep(Duration::from_millis(33).saturating_sub(began.elapsed()).max(Duration::from_millis(1)));
        }
    });
    Ok(())
}

/// While frames are taken out of the feed, a hand pulls this camera to the side, and somebody walks by.
fn pulled(room: &rooms::Room, s: &mut FakeSettings) {
    // Long light gets something to look at.
    s.play = match hold(&room.long).as_ref().map(crate::long::Keeper::way) {
        None | Some(LongWay::Frames) => Play::Nothing,
        Some(LongWay::Smooth) => Play::Waves,
        Some(LongWay::Lights) => Play::Cars,
        Some(LongWay::Empty | LongWay::Night) => Play::Walkers,
        Some(LongWay::Stars | LongWay::Trails) => Play::Sky,
        Some(LongWay::Storm) => Play::Storm,
    };
    let watch = hold(&room.watch);
    let Some(w) = watch.as_ref() else { return };
    let time = w.time(room.since());
    match w.what() {
        // Two seconds for the width of a picture, from the left end of the scene to the right one.
        Watch::Wide { upright: false } => s.pan = [-0.25 + 0.115 * time, 0.012 * (time * 0.9).sin()],
        Watch::Wide { upright: true } => s.pan = [0.0, 0.25 - 0.115 * time],
        Watch::Views { .. } => {
            s.pan = [0.0125 * time, 0.001 * (time * 3.0).sin()];
            s.person = s.person.or(Some(0.5));
        }
        Watch::Slit { seconds, .. } => s.person = Some(0.28 + 0.44 * time / seconds.max(0.5)),
        Watch::Row { .. } => {}
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn fake_shape(shape: FakeShape) {
    if let Some(f) = hold(&FAKE).as_ref() {
        let mut r = hold(f);
        r.settings = shape.into();
        r.depth = shape.depth;
    }
}

/// Takes a photo and writes it as a JPEG, as a phone would.
pub fn fake_photo(path: String, taken: String) -> Result<(), String> {
    let running = hold(&FAKE).clone().ok_or("the camera is closed")?;
    let (picture, s) = {
        let mut r = hold(&running);
        let (mut settings, at) = (r.settings, r.began.elapsed().as_secs_f32());
        if r.depth {
            settings.person = settings.person.or(Some(0.46));
            let png = Fake::depth(&settings, at).png().map_err(|e| e.to_string())?;
            save(&Path::new(&path).with_file_name("depth-raw.png"), &png).map_err(|e| e.to_string())?;
        }
        (r.fake.photo(&settings, at).map_err(|e| e.to_string())?, settings)
    };
    let exif = Exif {
        taken: Some(taken),
        make: Some("yfcm".into()),
        model: Some("camera for tests".into()),
        iso: Some(if s.scene == 0 { 100 } else { 800 }),
        shutter: Some(if s.scene == 0 { 0.002 } else { 1.0 / 30.0 }),
        aperture: Some(1.8),
        focal35: Some((24.0 * s.lens) as u16),
        ..Exif::default()
    };
    let data = jpeg(&picture, 95, &exif).map_err(|e| e.to_string())?;
    save(Path::new(&path), &data).map_err(|e| e.to_string())
}

pub fn fake_stop() {
    TURN.fetch_add(1, Ordering::SeqCst);
    *hold(&FAKE) = None;
}
