use std::{
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU32, Ordering},
    },
    time::{Duration, Instant},
};

use yfcm_core::Exif;
use yfcm_engine::{Fake, FakeSettings, jpeg, read_hdr, save};

use crate::rooms::{self, hold};

/// How the camera for tests is set. See `FakeSettings` in the engine.
#[derive(Clone, Copy)]
pub struct FakeShape {
    pub scene: u32,
    pub lens: f32,
    pub focus: f32,
    pub ev: f32,
    pub flash: bool,
}
impl From<FakeShape> for FakeSettings {
    fn from(s: FakeShape) -> Self {
        Self { scene: s.scene as usize, lens: s.lens, focus: s.focus, ev: s.ev, flash: s.flash }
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
                let (settings, at) = (r.settings, r.began.elapsed().as_secs_f32());
                r.fake.frame(&settings, at)
            };
            if frame.map(|f| room.ready(f)).and_then(|f| room.show(&f)).is_err() {
                break;
            }
            std::thread::sleep(Duration::from_millis(33).saturating_sub(began.elapsed()).max(Duration::from_millis(1)));
        }
    });
    Ok(())
}

#[flutter_rust_bridge::frb(sync)]
pub fn fake_shape(shape: FakeShape) {
    if let Some(f) = hold(&FAKE).as_ref() {
        hold(f).settings = shape.into();
    }
}

/// Takes a photo and writes it as a JPEG, as a phone would.
pub fn fake_photo(path: String, taken: String) -> Result<(), String> {
    let running = hold(&FAKE).clone().ok_or("the camera is closed")?;
    let (picture, s) = {
        let mut r = hold(&running);
        let (settings, at) = (r.settings, r.began.elapsed().as_secs_f32());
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
