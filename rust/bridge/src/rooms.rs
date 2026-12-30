use std::{
    collections::HashMap,
    sync::{
        Arc, Mutex, MutexGuard, OnceLock, PoisonError,
        atomic::{AtomicBool, AtomicU32, Ordering},
    },
    time::{Duration, Instant},
};

use yfcm_engine::{Curve, EngineError, Frame, Gpu, Live, LiveSettings, Look, Planes, Source};

/// A lock that goes on after a panic in another thread. What it holds is only pictures.
pub fn hold<T: ?Sized>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(PoisonError::into_inner)
}

/// The graphics card, opened once.
pub fn gpu() -> Result<Arc<Gpu>, EngineError> {
    static GPU: OnceLock<Result<Arc<Gpu>, EngineError>> = OnceLock::new();
    GPU.get_or_init(Gpu::new).clone()
}

/// Where the shots and frames of the person are. Recipes name files inside of it, because on a phone the whole path is
/// another one after each update.
static HOME: Mutex<Option<std::path::PathBuf>> = Mutex::new(None);
pub fn set_home(path: String) {
    *hold(&HOME) = Some(path.into());
}
pub fn home() -> std::path::PathBuf {
    hold(&HOME).clone().unwrap_or_default()
}

/// Tells the code of the system that a new picture is there.
#[derive(Clone, Copy)]
pub struct Tell {
    pub call: extern "C" fn(*mut std::ffi::c_void),
    pub user: *mut std::ffi::c_void,
}
// SAFETY: the caller of `yfcm_live_tell` promises that both can be used from any thread until it takes them back.
unsafe impl Send for Tell {}

#[derive(Clone, Copy, Debug, Default)]
pub struct Numbers {
    pub frames: u32,
    pub left_out: u32,
    pub failed: u32,
    /// Milliseconds for one picture, slowly following, and the worst since the last look.
    pub mean: f32,
    pub worst: f32,
}

/// One live picture.
pub struct Room {
    pub live: Mutex<Live>,
    pub front: Mutex<Frame>,
    back: Mutex<Frame>,
    pub tell: Mutex<Option<Tell>>,
    pub numbers: Mutex<Numbers>,
    /// The measured way from the feed back to light, one for each lens.
    pub curve: Mutex<Option<Curve>>,
    pub planes: Mutex<Planes>,
    /// Set when somebody wants to know what the camera sees right now, and what it was.
    pub look_now: AtomicBool,
    pub seen: Mutex<Option<Vec<f32>>>,
    start: Instant,
}

impl Room {
    pub fn since(&self) -> Duration {
        self.start.elapsed()
    }

    /// What a frame of the camera is before it is drawn: with its curve, and looked at when somebody asked.
    pub fn ready(&self, source: Source) -> Source {
        if self.look_now.swap(false, Ordering::Relaxed) {
            *hold(&self.seen) = hold(&self.live).glance(&source).ok();
        }
        source.with_curve(hold(&self.curve).as_ref())
    }

    /// Draws `source` and tells the system about it.
    pub fn show(&self, source: &Source) -> Result<bool, EngineError> {
        let began = Instant::now();
        let mut back = hold(&self.back);
        let drawn = hold(&self.live).draw(source, self.since(), &mut back);
        if matches!(drawn, Ok(true)) {
            std::mem::swap(&mut *hold(&self.front), &mut *back);
        }
        drop(back);
        self.count(&drawn, began);
        self.told(&drawn);
        drawn
    }

    pub fn count(&self, drawn: &Result<bool, EngineError>, began: Instant) {
        let took = began.elapsed().as_secs_f32() * 1000.0;
        let mut n = hold(&self.numbers);
        match drawn {
            Ok(true) => {
                n.mean = if n.frames == 0 { took } else { n.mean * 0.95 + took * 0.05 };
                n.worst = n.worst.max(took);
                n.frames += 1;
            }
            Ok(false) => n.left_out += 1,
            Err(_) => n.failed += 1,
        }
    }

    pub fn told(&self, drawn: &Result<bool, EngineError>) {
        if let (Ok(true), Some(t)) = (drawn, *hold(&self.tell)) {
            (t.call)(t.user);
        }
    }
}

static ROOMS: Mutex<Option<HashMap<u32, Arc<Room>>>> = Mutex::new(None);
static NEXT: AtomicU32 = AtomicU32::new(1);

pub fn open(look: Look, settings: LiveSettings) -> Result<u32, EngineError> {
    let room = Room {
        live: Mutex::new(Live::new(gpu()?, look, settings)),
        front: Mutex::default(),
        back: Mutex::default(),
        tell: Mutex::new(None),
        numbers: Mutex::default(),
        curve: Mutex::default(),
        planes: Mutex::default(),
        look_now: AtomicBool::new(false),
        seen: Mutex::default(),
        start: Instant::now(),
    };
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    hold(&ROOMS).get_or_insert_default().insert(id, Arc::new(room));
    Ok(id)
}

pub fn room(id: u32) -> Option<Arc<Room>> {
    hold(&ROOMS).as_ref()?.get(&id).cloned()
}

pub fn close(id: u32) {
    if let Some(rooms) = hold(&ROOMS).as_mut() {
        rooms.remove(&id);
    }
}
