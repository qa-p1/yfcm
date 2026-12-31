//! Plays our own films into the place of a live picture, for systems that have no player of their own. The pictures and the
//! sound come from the same clock.
use std::{
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU64, Ordering},
    },
    time::{Duration, Instant},
};

use yfcm_film::{Film, FilmError, Ramp, Times, jpeg_frame, stretched, to_rgba};

use super::mic;
use crate::rooms::{self, hold};

#[derive(Default)]
struct Wish {
    on: bool,
    seek: Option<f64>,
    loud: bool,
    end: bool,
    ramp: Option<Option<Ramp>>,
}

pub struct Player {
    wish: Mutex<Wish>,
    at: AtomicU64,
    long: AtomicU64,
}

/// What the player does now.
#[derive(Clone, Copy, Debug)]
pub struct Plays {
    pub on: bool,
    pub at: f64,
    pub seconds: f64,
}

impl Player {
    /// Opens a film and shows its first picture in the room `live`.
    pub fn open(live: u32, path: &Path, ramp: Option<Ramp>) -> Result<Arc<Self>, FilmError> {
        let film = Film::open(path)?;
        if film.pictures.codec != "jpeg" {
            return Err(FilmError::Unknown("this film is packed in a way that only the system knows".into()));
        }
        let me = Arc::new(Self {
            wish: Mutex::new(Wish { loud: true, seek: Some(0.0), ..Wish::default() }),
            at: AtomicU64::new(0),
            long: AtomicU64::new(Times::new(film.pictures.seconds(), ramp).seconds().to_bits()),
        });
        let mine = me.clone();
        std::thread::spawn(move || mine.go(live, film, ramp));
        Ok(me)
    }

    pub fn play(&self, on: bool) {
        hold(&self.wish).on = on;
    }
    pub fn seek(&self, to: f64) {
        hold(&self.wish).seek = Some(to.max(0.0));
    }
    pub fn loud(&self, on: bool) {
        hold(&self.wish).loud = on;
    }
    /// Another part of it is slow from now on.
    pub fn ramp(&self, ramp: Option<Ramp>) {
        hold(&self.wish).ramp = Some(ramp);
    }
    pub fn end(&self) {
        hold(&self.wish).end = true;
    }
    pub fn now(&self) -> Plays {
        let on = hold(&self.wish).on;
        let number = |n: &AtomicU64| f64::from_bits(n.load(Ordering::Relaxed));
        Plays { on, at: number(&self.at), seconds: number(&self.long) }
    }

    fn go(&self, live: u32, mut film: Film, ramp: Option<Ramp>) {
        let mut times = Times::new(film.pictures.seconds(), ramp);
        // The place when the clock was started, and the clock.
        let (mut from, mut clock) = (0.0, None::<Instant>);
        let (mut drawn, mut heard) = (usize::MAX, 0u64);
        loop {
            let (on, seek, loud, other) = {
                let mut w = hold(&self.wish);
                if w.end {
                    break;
                }
                (w.on, w.seek.take(), w.loud, w.ramp.take())
            };
            let mut now = from + clock.map_or(0.0, |c| c.elapsed().as_secs_f64());
            let jump = seek.is_some() || other.is_some();
            if let Some(r) = other {
                let film_at = times.film(now);
                times = Times::new(film.pictures.seconds(), r);
                self.long.store(times.seconds().to_bits(), Ordering::Relaxed);
                now = times.shown(film_at);
            }
            if let Some(s) = seek {
                now = s.min(times.seconds());
            }
            // Pressed at the end, it begins again.
            if on && clock.is_none() && seek.is_none() && now >= times.seconds() - 0.01 {
                now = 0.0;
            }
            if jump || on != clock.is_some() {
                from = now;
                clock = on.then(Instant::now);
                heard = (now * f64::from(mic::RATE)) as u64;
                mic::quiet();
            }
            if on && now >= times.seconds() {
                now = times.seconds();
                (from, clock) = (now, None);
                hold(&self.wish).on = false;
            }
            self.at.store(now.to_bits(), Ordering::Relaxed);
            if on && loud {
                // A little ahead, so that a slow picture makes no hole in the sound.
                let want = ((now + 0.25) * f64::from(mic::RATE)) as u64;
                if want > heard + u64::from(mic::RATE) / 50 {
                    if let Ok(x) = stretched(&mut film, &times, heard, (want - heard) as u32) {
                        mic::push(&x);
                    }
                    heard = want;
                }
            } else {
                heard = (now * f64::from(mic::RATE)) as u64;
            }
            let i = film.pictures.at(times.film(now));
            if i != drawn {
                drawn = i;
                let Some(room) = rooms::room(live) else { break };
                if let Ok(p) = film.picture(i).and_then(|d| jpeg_frame(&d)) {
                    let p = p.planes();
                    {
                        let mut front = hold(&room.front);
                        (front.wide, front.high, front.rgba) = (p.wide, p.high, to_rgba(&p));
                    }
                    room.told(&Ok(true));
                }
            }
            std::thread::sleep(Duration::from_millis(if on { 4 } else { 12 }));
        }
        mic::quiet();
    }
}
