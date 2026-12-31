use std::{
    collections::HashMap,
    sync::{
        Arc, Mutex, MutexGuard, OnceLock, PoisonError,
        atomic::{AtomicBool, AtomicU32, Ordering},
        mpsc::Sender,
    },
    time::{Duration, Instant},
};

use yfcm_engine::{
    Curve, EngineError, Frame, Gpu, Grab, Grey, Live, LiveSettings, Look, Picture, Planes, Screen, Source, deep::Map,
};

use crate::{
    api::reel::SNAP_MIX,
    feeds::Planes2,
    reel::{Recorder, Ring},
};

/// Where a finished still goes.
pub type StillTo = Sender<Result<Picture, EngineError>>;

/// The picture on the stage with its look, and without.
pub type SnapTo = Sender<Result<(Grab, Option<Grab>), EngineError>>;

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
    /// Colour of a frame in the order of the engine, when the system has another one.
    #[cfg(target_os = "android")]
    pub pairs: Mutex<Vec<u8>>,
    /// A frame of a webcam in the order of the engine.
    pub frame: Mutex<Planes2>,
    /// Set when somebody wants to know what the camera sees right now, and what it was.
    pub look_now: AtomicBool,
    pub seen: Mutex<Option<Vec<f32>>>,
    /// Somebody waits for the next frame as a photo without a look, with this longer side.
    pub still: Mutex<Option<(u32, StillTo)>>,
    /// The same with the look, for the screen of another device.
    pub glimpse: Mutex<Option<(u32, StillTo)>>,
    /// Set when somebody holds a code before the camera, and what the code said.
    pub seek_code: AtomicBool,
    pub code: Arc<Mutex<Option<String>>>,
    /// Somebody who takes frames out of the feed.
    pub watch: Mutex<Option<crate::watch::Watcher>>,
    /// Histogram and waveform, while somebody looks at them.
    pub scope: crate::scope::Scoped,
    /// The film that is being made, and the last seconds for one that is not begun yet.
    pub film: Mutex<Option<Recorder>>,
    pub ring: Mutex<Option<Ring>>,
    /// Somebody waits for the picture on the stage: the longer side of the plain one, and whether that is wanted.
    pub snap: Mutex<Option<(u32, bool, SnapTo)>>,
    /// Words of a recorder on the film. Its counter runs with the film.
    pub words: Mutex<Option<Screen>>,
    /// Frames that become one, and how the device stands (a quaternion), for laying them on each other.
    pub long: Mutex<Option<crate::long::Keeper>>,
    pub motion: Mutex<Option<[f32; 4]>>,
    /// The nearest and the farthest thing of the last pictures of depth, so that the range does not jump.
    pub range: Mutex<Option<[f32; 2]>>,
    #[cfg(target_os = "android")]
    pub screen: Mutex<Option<crate::screen::Screen>>,
    /// 0 without a surface, 1 when the card draws into it, 2 when pixels are copied.
    #[cfg(target_os = "android")]
    pub way: AtomicU32,
    /// The last frame, for a surface that is new and would be black.
    #[cfg(target_os = "android")]
    last: Mutex<Option<Source>>,
    start: Instant,
}

impl Room {
    pub fn since(&self) -> Duration {
        self.start.elapsed()
    }

    /// How far away things are in the frames that come now, in cells that lie as the frames do. None forgets it.
    pub fn deep(&self, grey: Option<Grey>, as_sensor: bool) {
        if grey.is_none() {
            *hold(&self.range) = None;
        }
        let mut live = hold(&self.live);
        let map = grey.map(|g| Map::new(live.gpu(), g, as_sensor));
        live.set_depth(map);
    }

    /// Depth in one over metres, as sensors give it. What a sensor does not know is no number.
    pub fn deep_of(&self, wide: u32, high: u32, values: &[f32]) {
        let mut sorted: Vec<f32> = values.iter().copied().step_by(7).filter(|v| v.is_finite()).collect();
        if sorted.len() < 16 {
            return;
        }
        sorted.sort_by(f32::total_cmp);
        let now = [sorted[sorted.len() / 50], sorted[sorted.len() - 1 - sorted.len() / 100]];
        let range = {
            let mut old = hold(&self.range);
            let r = old.map_or(now, |o| [0, 1].map(|i| o[i] * 0.85 + now[i] * 0.15));
            *old = Some(r);
            r
        };
        self.deep(Some(depth_cells(wide, high, values, range)), true);
    }

    /// What a frame of the camera is before it is drawn: with its curve, and looked at when somebody asked.
    pub fn ready(&self, source: Source) -> Source {
        if self.look_now.swap(false, Ordering::Relaxed) {
            *hold(&self.seen) = hold(&self.live).glance(&source).ok();
        }
        if self.seek_code.swap(false, Ordering::Relaxed)
            && let Ok((wide, grey)) = hold(&self.live).grey(&source, 720)
        {
            // Reading it takes longer than a frame may.
            let code = self.code.clone();
            std::thread::spawn(move || {
                if let Some(text) = yfcm_core::own::read_codes(wide as usize, &grey).into_iter().next() {
                    *hold(&code) = Some(text);
                }
            });
        }
        let source = source.with_curve(hold(&self.curve).as_ref());
        if let Some((longest, tell)) = hold(&self.still).take() {
            let _ = tell.send(hold(&self.live).still(&source, longest));
        }
        if let Some((longest, tell)) = hold(&self.glimpse).take() {
            let _ = tell.send(hold(&self.live).glimpse(&source, longest));
        }
        // Here and not in `show`, because an iPhone draws by itself and never comes there.
        if let Some(w) = hold(&self.watch).as_mut() {
            let settings = hold(&self.live).settings;
            // A frame that is missed here is followed by another. The live picture goes on in any case.
            let _ = w.see(&source, self.since(), &settings);
        }
        self.scope.see(&source, &self.live);
        let motion = *hold(&self.motion);
        let joined = hold(&self.long).as_mut().and_then(|l| l.see(&source, self.since(), motion));
        joined.unwrap_or(source)
    }

    /// Draws `source` onto the surface of Flutter, when there is one.
    #[cfg(target_os = "android")]
    fn show_on_screen(&self, source: &Source) -> Option<Result<bool, EngineError>> {
        let began = Instant::now();
        *hold(&self.last) = Some(source.clone());
        let mut screen = hold(&self.screen);
        let at = self.since();
        self.counts(at);
        let drawn = screen.as_mut()?.draw(&mut hold(&self.live), source, at);
        self.count(&drawn, began);
        drop(screen);
        self.filmed(&drawn, source, at);
        Some(drawn)
    }

    /// Gives the live picture another surface, or none, and draws the last frame onto it.
    #[cfg(target_os = "android")]
    pub fn put_on(&self, screen: Option<crate::screen::Screen>) {
        let there = screen.is_some();
        *hold(&self.screen) = screen;
        let last = hold(&self.last).clone();
        if let (true, Some(last)) = (there, last) {
            // A frame of the camera follows in a moment, so an error here means nothing.
            let _ = self.show_on_screen(&last);
        }
    }

    /// Draws `source` and tells the system about it.
    pub fn show(&self, source: &Source) -> Result<bool, EngineError> {
        #[cfg(target_os = "android")]
        if let Some(drawn) = self.show_on_screen(source) {
            return drawn;
        }
        let began = Instant::now();
        let mut back = hold(&self.back);
        let at = self.since();
        self.counts(at);
        let drawn = hold(&self.live).draw(source, at, &mut back);
        if matches!(drawn, Ok(true)) {
            std::mem::swap(&mut *hold(&self.front), &mut *back);
        }
        drop(back);
        self.count(&drawn, began);
        self.told(&drawn);
        self.filmed(&drawn, source, at);
        drawn
    }

    /// Puts the words of a recorder on the stage before a picture is drawn.
    pub fn counts(&self, at: Duration) {
        let words = hold(&self.words).clone();
        let words = words.map(|mut w| {
            let film = hold(&self.film);
            let s = film.as_ref().map_or(0.0, Recorder::seconds) as u32;
            w.counter = format!("{}:{:02}:{:02}", s / 3600, s / 60 % 60, s % 60);
            // The dot goes on and off once a second, and without a film it does not shine.
            w.records = film.is_some() && at.subsec_millis() < 700;
            w
        });
        hold(&self.live).set_screen(words);
    }

    /// Takes a picture along that was just drawn, when a film or a ring wants it.
    pub fn filmed(&self, drawn: &Result<bool, EngineError>, source: &Source, at: Duration) {
        if !matches!(drawn, Ok(true)) {
            return;
        }
        if let Some(f) = hold(&self.film).as_mut() {
            f.picture(&mut hold(&self.live), source, at);
        }
        let snap = hold(&self.snap).take();
        if let Some((longest, plain, tell)) = snap {
            let mut live = hold(&self.live);
            let (mut a, mut b) = (Grab::default(), Grab::default());
            let done = live.grab(SNAP_MIX, &mut a).and_then(|()| {
                if plain {
                    live.grab_plain(source, longest, SNAP_MIX, &mut b)?
                }
                Ok((a, plain.then_some(b)))
            });
            let _ = tell.send(done);
        }
        if let Some(r) = hold(&self.ring).as_mut() {
            r.picture(&mut hold(&self.live), source, at);
        }
    }

    /// Sound that `long` seconds ago began and ended when it came.
    pub fn hears(&self, x: &[f32], came: Instant, long: f64) {
        let end = came.saturating_duration_since(self.start).as_secs_f64();
        if let Some(f) = hold(&self.film).as_mut() {
            f.sound(x, end - long);
        }
        if let Some(r) = hold(&self.ring).as_mut() {
            r.sound(x, end);
        }
    }

    /// Said behind the name of the card: whether pictures are copied where they need not be.
    pub fn how(&self) -> &'static str {
        #[cfg(target_os = "android")]
        if self.way.load(Ordering::Relaxed) == 2 {
            return ", pixels copied";
        }
        ""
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
        #[cfg(target_os = "android")]
        pairs: Mutex::default(),
        frame: Mutex::default(),
        look_now: AtomicBool::new(false),
        seen: Mutex::default(),
        still: Mutex::default(),
        glimpse: Mutex::default(),
        seek_code: AtomicBool::new(false),
        code: Arc::default(),
        watch: Mutex::default(),
        scope: Default::default(),
        film: Mutex::default(),
        ring: Mutex::default(),
        words: Mutex::default(),
        snap: Mutex::default(),
        long: Mutex::default(),
        motion: Mutex::default(),
        range: Mutex::default(),
        #[cfg(target_os = "android")]
        screen: Mutex::default(),
        #[cfg(target_os = "android")]
        way: AtomicU32::new(0),
        #[cfg(target_os = "android")]
        last: Mutex::default(),
        start: Instant::now(),
    };
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    hold(&ROOMS).get_or_insert_default().insert(id, Arc::new(room));
    Ok(id)
}

pub fn room(id: u32) -> Option<Arc<Room>> {
    hold(&ROOMS).as_ref()?.get(&id).cloned()
}

/// All that are open.
pub fn all() -> Vec<Arc<Room>> {
    hold(&ROOMS).as_ref().map(|r| r.values().cloned().collect()).unwrap_or_default()
}

pub fn close(id: u32) {
    let room = hold(&ROOMS).as_mut().and_then(|r| r.remove(&id));
    if let Some(r) = room {
        // A film that nobody ended is still a film.
        let film = hold(&r.film).take();
        if let Some(f) = film {
            f.end(None);
        }
        hold(&r.ring).take();
    }
}

/// Depth as cells from 0 (far) to 255 (near). Cells without a number take the one before them.
pub fn depth_cells(wide: u32, high: u32, values: &[f32], [low, top]: [f32; 2]) -> Grey {
    // A flat wall stays flat: without this its noise would be blown up to a mountain.
    let most = (top - low).max(0.12);
    let mut last = low;
    let cells = values
        .iter()
        .map(|v| {
            if v.is_finite() {
                last = *v;
            }
            ((last - low) / most * 235.0 + 10.0).clamp(0.0, 255.0) as u8
        })
        .collect();
    Grey { wide, high, cells }
}
