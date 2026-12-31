//! What the microphone gives, on its way into films, meters and headphones.
use std::{
    collections::VecDeque,
    sync::{
        Mutex, OnceLock,
        atomic::{AtomicBool, Ordering},
        mpsc,
    },
    time::Instant,
};

use yfcm_film::{Ears, Hearing, Levels};

use crate::rooms::{self, hold};

/// All films have this speed of sound.
pub const RATE: u32 = 48_000;
pub const CHANNELS: u16 = 2;

struct Heard {
    samples: Vec<f32>,
    channels: u16,
    rate: u32,
    came: Instant,
}

static SET: Mutex<Hearing> = Mutex::new(Hearing { gain: 0.0, wind: false });
static LEVELS: Mutex<Option<(Levels, Instant)>> = Mutex::new(None);
/// Somebody listens with a headset. What waits to be played.
static LISTENS: AtomicBool = AtomicBool::new(false);
static PLAY: Mutex<VecDeque<f32>> = Mutex::new(VecDeque::new());

pub fn set(h: Hearing) {
    *hold(&SET) = h;
}
pub fn listen(on: bool) {
    LISTENS.store(on, Ordering::Relaxed);
    hold(&PLAY).clear();
}
/// Loudness now, or nothing when no microphone runs.
pub fn levels() -> Option<Levels> {
    hold(&LEVELS).filter(|l| l.1.elapsed().as_millis() < 600).map(|l| l.0)
}

fn work() -> &'static mpsc::Sender<Heard> {
    static WORK: OnceLock<mpsc::Sender<Heard>> = OnceLock::new();
    WORK.get_or_init(|| {
        let (send, take) = mpsc::channel::<Heard>();
        std::thread::spawn(move || {
            let mut ears = Ears::new(RATE, CHANNELS);
            for h in take {
                let long = h.samples.len() as f64 / f64::from(h.channels.max(1)) / f64::from(h.rate.max(1));
                let set = *hold(&SET);
                let x = ears.hear(&h.samples, h.channels, h.rate, set);
                *hold(&LEVELS) = Some((ears.levels, h.came));
                if LISTENS.load(Ordering::Relaxed) {
                    let mut play = hold(&PLAY);
                    play.extend(&x);
                    // Late sound is worse than a gap.
                    let most = RATE as usize / 4 * usize::from(CHANNELS);
                    if play.len() > most {
                        let n = play.len() - most / 3;
                        play.drain(..n / 2 * 2);
                    }
                }
                for room in rooms::all() {
                    room.hears(&x, h.came, long);
                }
            }
        });
        send
    })
}

/// A piece of sound from the microphone, any speed, channels beside each other. It ended now.
pub fn hear(samples: &[f32], channels: u16, rate: u32) {
    if samples.is_empty() || channels == 0 || rate == 0 {
        return;
    }
    let _ = work().send(Heard { samples: samples.to_vec(), channels, rate, came: Instant::now() });
}

/// Sound for headphones, silence where there is none.
pub fn play(into: &mut [f32]) {
    let mut play = hold(&PLAY);
    for v in into {
        *v = play.pop_front().unwrap_or(0.0);
    }
}

/// Sound of a film for the same place.
pub fn push(x: &[f32]) {
    hold(&PLAY).extend(x);
}
/// What waits to be played is not wanted any more.
pub fn quiet() {
    hold(&PLAY).clear();
}

// ---- the C side ----

/// # Safety
/// `samples` must hold `moments` times `channels` numbers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_sound(samples: *const f32, moments: u32, channels: u16, rate: u32) {
    if samples.is_null() || moments == 0 || moments > 1 << 22 || channels > 64 {
        return;
    }
    // SAFETY: the caller gives that many, and they are only read during this call.
    hear(unsafe { std::slice::from_raw_parts(samples, moments as usize * usize::from(channels)) }, channels, rate);
}

/// # Safety
/// `into` must have room for two numbers for each moment.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_listen(into: *mut f32, moments: u32) {
    if into.is_null() || moments > 1 << 20 {
        return;
    }
    // SAFETY: the caller gives that much room, and nobody else writes there during this call.
    play(unsafe { std::slice::from_raw_parts_mut(into, moments as usize * usize::from(CHANNELS)) });
}

#[unsafe(no_mangle)]
pub extern "C" fn yfcm_listens(on: bool) {
    listen(on);
}
