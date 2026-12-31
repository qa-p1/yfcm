use std::{
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU32, Ordering},
    },
    time::{Duration, Instant},
};

use yfcm_core::Exif;
use yfcm_engine::{Fake, FakeSettings, Hand, jpeg, read_hdr, save};

use crate::{
    rooms::{self, hold},
    watch::Watch,
};

/// How the camera for tests is set. See `FakeSettings` in the engine.
#[derive(Clone)]
pub struct FakeShape {
    pub scene: u32,
    pub lens: f32,
    pub focus: f32,
    pub ev: f32,
    pub flash: bool,
    /// Somebody stands in the scene, this far from its left side.
    pub person: Option<f32>,
    /// What was set by hand. What is not stays automatic.
    pub iso: Option<f32>,
    pub shutter: Option<f32>,
    /// 0 is far, 1 is near.
    pub near: Option<f32>,
    pub kelvin: Option<f32>,
    pub tint: Option<f32>,
    /// Where the light is measured: the middle and half the size. Nothing is everywhere.
    pub spot: Option<Vec<f32>>,
    pub large: Option<bool>,
}

/// What the camera for tests uses after it measured.
pub struct FakeLight {
    pub iso: f32,
    pub shutter: f32,
    /// Steps away from what it would have chosen by itself.
    pub off: f32,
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
            hand: Hand {
                iso: s.iso,
                shutter: s.shutter,
                near: s.near,
                kelvin: s.kelvin,
                tint: s.tint.unwrap_or(0.0),
                spot: s.spot.and_then(|p| <[f32; 3]>::try_from(p).ok()),
                large: s.large.unwrap_or(false),
            },
        }
    }
}

struct Running {
    fake: Fake,
    settings: FakeSettings,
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
    let running = Arc::new(Mutex::new(Running { fake, settings: shape.into(), began: Instant::now() }));
    *hold(&FAKE) = Some(running.clone());
    let turn = TURN.fetch_add(1, Ordering::SeqCst) + 1;
    std::thread::spawn(move || {
        while TURN.load(Ordering::SeqCst) == turn {
            let began = Instant::now();
            let Some(room) = rooms::room(live) else { break };
            let frame = {
                let mut r = hold(&running);
                let (mut settings, at) = (r.settings, r.began.elapsed().as_secs_f32());
                pulled(&room, &mut settings);
                r.fake.frame(&settings, at)
            };
            if frame.map(|f| room.ready(f)).and_then(|f| room.show(&f)).is_err() {
                break;
            }
            // A long time for each frame leaves few of them.
            let each = {
                let r = hold(&running);
                Duration::from_secs_f32(r.fake.meter(&r.settings).shutter.clamp(0.033, 0.5))
            };
            std::thread::sleep(each.saturating_sub(began.elapsed()).max(Duration::from_millis(1)));
        }
    });
    Ok(())
}

/// While frames are taken out of the feed, a hand pulls this camera to the side, and somebody walks by.
fn pulled(room: &rooms::Room, s: &mut FakeSettings) {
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
        hold(f).settings = shape.into();
    }
}

/// How the camera for tests would take a photo now.
#[flutter_rust_bridge::frb(sync)]
pub fn fake_light(shape: FakeShape) -> Option<FakeLight> {
    let fake = hold(&FAKE).clone()?;
    let m = hold(&fake).fake.meter(&shape.into());
    Some(FakeLight { iso: m.iso, shutter: m.shutter, off: m.off })
}

/// Takes a photo and writes it as a JPEG, as a phone would.
pub fn fake_photo(path: String, taken: String) -> Result<(), String> {
    let running = hold(&FAKE).clone().ok_or("the camera is closed")?;
    let (picture, s, m) = {
        let mut r = hold(&running);
        let (settings, at) = (r.settings, r.began.elapsed().as_secs_f32());
        (r.fake.photo(&settings, at).map_err(|e| e.to_string())?, settings, r.fake.meter(&settings))
    };
    let exif = Exif {
        taken: Some(taken),
        make: Some("yfcm".into()),
        model: Some("camera for tests".into()),
        iso: Some(m.iso.round() as u32),
        shutter: Some(f64::from(m.shutter)),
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
