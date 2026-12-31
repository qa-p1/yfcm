//! The last seconds, kept in memory: for a film that was not begun in time, and for the moment around a live photo. Pictures
//! are packed as JPEG, so half a minute fits, and become a real film only when somebody wants them.
use std::{
    collections::VecDeque,
    sync::{Arc, Mutex, mpsc},
    time::Duration,
};

use yfcm_engine::{FileMix, Grab, Live, Source};
use yfcm_film::{
    FilmError, LiveMark, Mix, Nv12, Planes, Spec, Voice, Voicing, Written, frame_jpeg, from_rgba, jpeg_frame, to_rgba,
};

use super::{Order, mic};
use crate::{film::open_writer, rooms::hold};

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RingPlan {
    pub seconds: f32,
    /// Pictures in a second at most.
    pub fps: f64,
    /// Longer side of the pictures without a look, 0 for none.
    pub plain: u32,
}

/// A film out of the ring: from `before` seconds before a moment to `after` seconds after it.
pub struct Save {
    pub at: Duration,
    pub before: f64,
    pub after: f64,
    pub looked: Option<Order>,
    pub plain: Option<Order>,
    pub voice: Voice,
    pub claw: (f32, f32),
    pub done: mpsc::Sender<Result<Saved, FilmError>>,
}
pub struct Saved {
    pub looked: Option<Written>,
    pub plain: Option<Written>,
    /// Second in the film that belongs to the moment.
    pub moment: f64,
}

#[derive(Clone)]
struct Kept {
    time: f64,
    looked: Arc<Vec<u8>>,
    plain: Option<Arc<Vec<u8>>>,
}

#[derive(Default)]
struct Memory {
    pictures: VecDeque<Kept>,
    /// Sound, and the second of its end.
    sound: VecDeque<f32>,
    heard: f64,
    waits: u32,
}

pub struct Ring {
    pub plan: RingPlan,
    work: mpsc::Sender<(Grab, Option<Grab>, f64)>,
    memory: Arc<Mutex<Memory>>,
    last: f64,
    saves: Vec<Save>,
    pub lost: u32,
}

/// Good enough to become a film, small enough for half a minute.
const QUALITY: u8 = 86;

impl Ring {
    pub fn new(plan: RingPlan) -> Self {
        let memory: Arc<Mutex<Memory>> = Arc::default();
        let (work, take) = mpsc::channel::<(Grab, Option<Grab>, f64)>();
        let own = memory.clone();
        std::thread::spawn(move || {
            let pack = |g: &Grab| {
                let p = Planes {
                    wide: g.wide,
                    high: g.high,
                    y: &g.y,
                    y_line: g.wide as usize,
                    c: &g.c,
                    c_line: g.wide.div_ceil(2) as usize * 2,
                    mix: Mix::Photo,
                };
                frame_jpeg(&p, QUALITY).ok().map(Arc::new)
            };
            for (looked, plain, time) in take {
                let (looked, plain) = (pack(&looked), plain.as_ref().and_then(pack));
                let mut m = hold(&own);
                m.waits = m.waits.saturating_sub(1);
                let Some(looked) = looked else { continue };
                m.pictures.push_back(Kept { time, looked, plain });
                // Two seconds more than asked for, because a save may wait for what comes after its moment.
                let old = time - f64::from(plan.seconds) - 2.0;
                while m.pictures.front().is_some_and(|k| k.time < old) {
                    m.pictures.pop_front();
                }
            }
        });
        Self { plan, work, memory, last: -1.0, saves: Vec::new(), lost: 0 }
    }

    pub fn picture(&mut self, live: &mut Live, source: &Source, at: Duration) {
        let time = at.as_secs_f64();
        if time - self.last < 0.6 / self.plan.fps {
            return;
        }
        if hold(&self.memory).waits > 3 {
            self.lost += 1;
            return;
        }
        let mut looked = Grab::default();
        if live.grab(FileMix::Photo, &mut looked).is_err() {
            return;
        }
        let plain = (self.plan.plain > 0).then(|| {
            let mut g = Grab::default();
            live.grab_plain(source, self.plan.plain, FileMix::Photo, &mut g).ok().map(|()| g)
        });
        self.last = time;
        hold(&self.memory).waits += 1;
        let _ = self.work.send((looked, plain.flatten(), time));
        self.look_after(time);
    }

    /// Sound with the speed and channels of all films, whose end was at a second of the live picture.
    pub fn sound(&mut self, x: &[f32], end: f64) {
        let mut m = hold(&self.memory);
        m.sound.extend(x);
        m.heard = end;
        let most = ((f64::from(self.plan.seconds) + 2.0) * f64::from(mic::RATE)) as usize * usize::from(mic::CHANNELS);
        if m.sound.len() > most {
            let n = m.sound.len() - most;
            m.sound.drain(..n);
        }
    }

    pub fn seconds(&self) -> f64 {
        let m = hold(&self.memory);
        let long = m.pictures.front().zip(m.pictures.back()).map_or(0.0, |(a, b)| b.time - a.time);
        long.min(f64::from(self.plan.seconds))
    }

    pub fn save(&mut self, s: Save) {
        self.saves.push(s);
        self.look_after(self.last);
    }

    fn look_after(&mut self, now: f64) {
        let (ready, wait) =
            std::mem::take(&mut self.saves).into_iter().partition(|s| now >= s.at.as_secs_f64() + s.after);
        self.saves = wait;
        self.write(ready);
    }

    fn write(&self, saves: Vec<Save>) {
        for s in saves {
            let memory = self.memory.clone();
            let fps = self.plan.fps;
            std::thread::spawn(move || {
                // The last picture may still be on its way through the packer.
                for _ in 0..100 {
                    if hold(&memory).waits == 0 {
                        break;
                    }
                    std::thread::sleep(Duration::from_millis(10));
                }
                let said = write(&memory, &s, fps);
                let _ = s.done.send(said);
            });
        }
    }
}

impl Drop for Ring {
    /// The camera goes away. What somebody pressed for is saved with what there is.
    fn drop(&mut self) {
        let saves = std::mem::take(&mut self.saves);
        self.write(saves);
    }
}

fn write(memory: &Mutex<Memory>, s: &Save, fps: f64) -> Result<Saved, FilmError> {
    let (from, to) = (s.at.as_secs_f64() - s.before, s.at.as_secs_f64() + s.after);
    let (pictures, sound, heard) = {
        let m = hold(memory);
        let some: Vec<Kept> =
            m.pictures.iter().filter(|k| k.time >= from - 1e-6 && k.time <= to + 1e-6).cloned().collect();
        (some, m.sound.iter().copied().collect::<Vec<_>>(), m.heard)
    };
    let (Some(first), Some(last)) = (pictures.first(), pictures.last()) else {
        return Err(FilmError::Failed("nothing was kept".into()));
    };
    let (first, last) = (first.time, last.time);
    let step = |t: f64| ((t - first) * fps).round() / fps;
    // The sound of these seconds, silence where nothing was heard.
    let n = usize::from(mic::CHANNELS);
    let rate = f64::from(mic::RATE);
    let moments = ((step(last) + 1.0 / fps) * rate) as usize;
    let begins = heard - (sound.len() / n) as f64 / rate;
    let skip = ((first - begins) * rate).round() as i64;
    let mut heard: Vec<f32> = Vec::with_capacity(moments * n);
    for i in 0..moments as i64 {
        let at = (i + skip) * n as i64;
        for c in 0..n as i64 {
            heard.push(usize::try_from(at + c).ok().and_then(|i| sound.get(i)).copied().unwrap_or(0.0));
        }
    }
    let moment = step(s.at.as_secs_f64()).clamp(0.0, step(last));
    let film = |order: &Order, looked: bool| -> Result<Written, FilmError> {
        let mut film = None;
        let mut last = -1.0;
        for k in &pictures {
            let Some(data) = (if looked { Some(&k.looked) } else { k.plain.as_ref() }) else { continue };
            let time = step(k.time);
            if time <= last {
                continue;
            }
            last = time;
            let p = jpeg_frame(data)?;
            if film.is_none() {
                // A live photo says which second of its film the photo is.
                let live = order.spec.live.clone().map(|l| LiveMark { still: moment, ..l });
                let spec = Spec { wide: p.wide, high: p.high, fps, live, ..order.spec.clone() };
                let mut f = open_writer(&order.path, &spec)?;
                if let Some(s_) = spec.sound {
                    let mut x = heard.clone();
                    if looked {
                        Voicing::new(s.voice, s_.rate, s_.channels, s.claw.0, s.claw.1, 7).go(&mut x);
                    }
                    f.sound(&x)?;
                }
                film = Some(f);
            }
            if let Some(f) = &mut film {
                f.frame(&mixed(p, f.mix()).planes(), time)?;
            }
        }
        film.ok_or_else(|| FilmError::Failed("nothing was kept".into()))?.end()
    };
    let looked = s.looked.as_ref().map(|o| film(o, true)).transpose()?;
    let plain = s.plain.as_ref().map(|o| film(o, false)).transpose()?;
    Ok(Saved { looked, plain, moment })
}

/// From the colours of a photo to those of a film, when the codec wants them.
pub fn mixed(p: Nv12, mix: Mix) -> Nv12 {
    if p.mix == mix { p } else { from_rgba(&to_rgba(&p.planes()), p.wide, p.high, mix) }
}
