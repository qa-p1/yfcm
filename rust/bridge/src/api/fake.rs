use std::{
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU32, Ordering},
    },
    time::{Duration, Instant},
};

use yfcm_core::Exif;
use yfcm_engine::{Fake, FakeSettings, Hand, Play, jpeg, long::LongWay, read_hdr, save};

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
    /// It says how far away things are.
    pub depth: Option<bool>,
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
/// Pictures in a second, and where the lens is pulled to, from 0 to 1000. More is up to the lens.
static PACE: AtomicU32 = AtomicU32::new(30);
static PULLED: AtomicU32 = AtomicU32::new(u32::MAX);

/// Starts a camera that is not there and plays the scenes (`.hdr`) into a live picture, 30 times a second.
pub fn fake_start(live: u32, scenes: Vec<Vec<u8>>, shape: FakeShape) -> Result<(), String> {
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let scenes = scenes.iter().map(|s| read_hdr(s)).collect::<Result<Vec<_>, _>>().map_err(|e| e.to_string())?;
    let fake = Fake::new(gpu, &scenes).map_err(|e| e.to_string())?;
    let running = Arc::new(Mutex::new(Running {
        fake,
        depth: shape.depth == Some(true),
        settings: shape.into(),
        began: Instant::now(),
    }));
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
                let focus = PULLED.load(Ordering::Relaxed);
                if focus <= 1000 {
                    settings.focus = focus as f32 / 1000.0;
                }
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
            // A long time for each frame leaves few of them.
            let each = {
                let r = hold(&running);
                let fastest = 1.0 / PACE.load(Ordering::Relaxed).max(1) as f32;
                Duration::from_secs_f32(r.fake.meter(&r.settings).shutter.clamp(fastest, fastest.max(0.5)))
            };
            std::thread::sleep(each.saturating_sub(began.elapsed()).max(Duration::from_millis(1)));
        }
    });
    Ok(())
}

/// The camera of the other side, which shows another scene in a live picture of its own. Nothing ends it.
pub fn fake_other(live: Option<u32>, scenes: Vec<Vec<u8>>, shape: FakeShape) -> Result<(), String> {
    static OTHER: AtomicU32 = AtomicU32::new(0);
    let turn = OTHER.fetch_add(1, Ordering::SeqCst) + 1;
    let Some(live) = live else { return Ok(()) };
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let scenes = scenes.iter().map(|s| read_hdr(s)).collect::<Result<Vec<_>, _>>().map_err(|e| e.to_string())?;
    let mut fake = Fake::new(gpu, &scenes).map_err(|e| e.to_string())?;
    let settings = FakeSettings::from(shape);
    std::thread::spawn(move || {
        let began = Instant::now();
        while OTHER.load(Ordering::SeqCst) == turn {
            let start = Instant::now();
            let Some(room) = rooms::room(live) else { break };
            let frame = fake.frame(&settings, began.elapsed().as_secs_f32());
            if frame.map(|f| room.ready(f)).and_then(|f| room.show(&f)).is_err() {
                break;
            }
            let each = Duration::from_secs(1) / PACE.load(Ordering::Relaxed).max(1);
            std::thread::sleep(each.saturating_sub(start.elapsed()).max(Duration::from_millis(1)));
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
        r.depth = shape.depth == Some(true);
        r.settings = shape.into();
    }
}

/// How the camera for tests would take a photo now.
#[flutter_rust_bridge::frb(sync)]
pub fn fake_light(shape: FakeShape) -> Option<FakeLight> {
    let fake = hold(&FAKE).clone()?;
    let m = hold(&fake).fake.meter(&shape.into());
    Some(FakeLight { iso: m.iso, shutter: m.shutter, off: m.off })
}

/// How many pictures come in a second from now on.
#[flutter_rust_bridge::frb(sync)]
pub fn fake_pace(fps: f64) {
    PACE.store(fps.clamp(1.0, 240.0) as u32, Ordering::Relaxed);
}

/// Pulls the lens to a place between near (0) and far (1). Without one it is as a tap on the picture left it.
#[flutter_rust_bridge::frb(sync)]
pub fn fake_focus(at: Option<f32>) {
    PULLED.store(at.map_or(u32::MAX, |a| (a.clamp(0.0, 1.0) * 1000.0) as u32), Ordering::Relaxed);
}

/// Takes a photo and writes it as a JPEG, as a phone would.
pub fn fake_photo(path: String, taken: String) -> Result<(), String> {
    let running = hold(&FAKE).clone().ok_or("the camera is closed")?;
    let (picture, s, m) = {
        let mut r = hold(&running);
        let (mut settings, at) = (r.settings, r.began.elapsed().as_secs_f32());
        if r.depth {
            settings.person = settings.person.or(Some(0.46));
            let png = Fake::depth(&settings, at).png().map_err(|e| e.to_string())?;
            save(&Path::new(&path).with_file_name("depth-raw.png"), &png).map_err(|e| e.to_string())?;
        }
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

/// A microphone that is not there: a small tune, and a knock at each full second, so that one can hear and measure whether
/// sound and picture go together.
pub fn fake_sound(on: bool) {
    static EARS: AtomicU32 = AtomicU32::new(0);
    let turn = EARS.fetch_add(1, Ordering::SeqCst) + 1;
    if !on {
        return;
    }
    std::thread::spawn(move || {
        const RATE: u32 = 48_000;
        const PIECE: u32 = 960;
        const TUNE: [f32; 8] = [392.0, 440.0, 523.25, 440.0, 392.0, 329.63, 293.66, 329.63];
        let began = Instant::now();
        let mut at = 0u64;
        while EARS.load(Ordering::SeqCst) == turn {
            let piece: Vec<f32> = (0..u64::from(PIECE))
                .flat_map(|i| {
                    let t = (at + i) as f32 / RATE as f32;
                    let (note, inside) = ((t * 2.5) as usize % 8, (t * 2.5).fract() / 2.5);
                    let hz = TUNE[note] * std::f32::consts::TAU;
                    let tone = ((t * hz).sin() + (t * hz * 2.0).sin() * 0.3) * (-inside * 6.0).exp() * 0.22;
                    let knock = if t.fract() < 0.004 { 0.5 * (t * 9000.0).sin() } else { 0.0 };
                    // The tune goes slowly from one side to the other.
                    let side = (t * 0.8).sin() * 0.3;
                    [tone * (1.0 - side) + knock, tone * (1.0 + side) + knock]
                })
                .collect();
            at += u64::from(PIECE);
            let due = Duration::from_secs_f64(at as f64 / f64::from(RATE));
            std::thread::sleep(due.saturating_sub(began.elapsed()));
            crate::reel::mic::hear(&piece, 2, RATE);
        }
    });
}

pub fn fake_stop() {
    TURN.fetch_add(1, Ordering::SeqCst);
    *hold(&FAKE) = None;
}
