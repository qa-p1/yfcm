//! Plays a cut film into a live picture, while it is changed. One thread draws, one mixes the sound ahead, and the
//! speaker says what time it is.
use std::{
    collections::VecDeque,
    path::Path,
    sync::{Arc, Condvar, Mutex, PoisonError, Weak},
    time::{Duration, Instant},
};

use yfcm_core::{Recipe, cut::Cutting};
use yfcm_engine::{Source, cutting::RATE};

use super::{
    speaker::{Pull, Speaker},
    stage::{Stage, mixer, remix},
};
use crate::rooms::{Room, hold};

/// Sound that is mixed ahead, in seconds.
const AHEAD: f64 = 0.25;

struct Wish {
    cut: Arc<Cutting>,
    /// Goes up with each change of the cut.
    edition: u32,
    playing: bool,
    /// Begins again at the start when it is over.
    round: bool,
    at: f64,
    /// Goes up with each jump and each change of what is seen, so that old sound is thrown away.
    turn: u32,
    /// Something has to be drawn although it stands still.
    stale: bool,
    over: bool,
}

/// What the screen wants to know.
#[derive(Clone, Default)]
pub struct Now {
    pub at: f64,
    pub long: f64,
    pub playing: bool,
    /// Why nothing is seen.
    pub trouble: Option<String>,
    /// Pictures that came too late while it played.
    pub late: u32,
    pub sound: bool,
}

struct Heard {
    pairs: VecDeque<f32>,
    turn: u32,
    /// Pairs that went into the speaker since the last jump.
    gone: u64,
    playing: bool,
}

struct Inner {
    wish: Mutex<Wish>,
    wake: Condvar,
    now: Mutex<Now>,
    heard: Arc<Mutex<Heard>>,
}

pub struct Player {
    inner: Arc<Inner>,
    /// It plays as long as this is held.
    _speaker: Option<Playing>,
}
type Playing = Box<dyn std::any::Any + Send + Sync>;

impl Drop for Player {
    fn drop(&mut self) {
        hold(&self.inner.wish).over = true;
        self.inner.wake.notify_all();
    }
}

impl Player {
    /// `room` shows it. Its look must do nothing.
    pub fn open(room: &Arc<Room>, folder: &Path, cut: Cutting, base: Recipe) -> Result<Self, String> {
        Self::with(room, folder, cut, base, |pull| {
            let s = Speaker::open(pull)?;
            let rate = s.rate;
            Some((Box::new(Mutex::new(s)), rate))
        })
    }

    /// `speak` opens a speaker and says how many pairs it takes in a second.
    fn with(
        room: &Arc<Room>,
        folder: &Path,
        cut: Cutting,
        base: Recipe,
        speak: impl FnOnce(Pull) -> Option<(Playing, u32)>,
    ) -> Result<Self, String> {
        let stage = Stage::new(folder, cut.clone(), base.clone())?;
        let heard = Arc::new(Mutex::new(Heard { pairs: VecDeque::new(), turn: 0, gone: 0, playing: false }));
        let inner = Arc::new(Inner {
            wish: Mutex::new(Wish {
                cut: Arc::new(cut),
                edition: 0,
                playing: false,
                round: false,
                at: 0.0,
                turn: 0,
                stale: true,
                over: false,
            }),
            wake: Condvar::new(),
            now: Mutex::default(),
            heard: heard.clone(),
        });
        let (speaker, rate) = speak(pull(heard)).unzip();
        hold(&inner.now).sound = rate.is_some();
        let (one, weak) = (inner.clone(), Arc::downgrade(room));
        std::thread::Builder::new()
            .name("film".into())
            .spawn(move || pictures(&one, &weak, stage, rate))
            .map_err(|e| e.to_string())?;
        if let Some(rate) = rate {
            let (two, folder) = (inner.clone(), folder.to_owned());
            std::thread::Builder::new()
                .name("film sound".into())
                .spawn(move || sound(&two, &folder, &base, rate))
                .map_err(|e| e.to_string())?;
        }
        Ok(Self { inner, _speaker: speaker })
    }

    fn wish(&self, what: impl FnOnce(&mut Wish)) {
        what(&mut hold(&self.inner.wish));
        self.inner.wake.notify_all();
    }

    pub fn change(&self, cut: Cutting) {
        self.wish(|w| {
            w.cut = Arc::new(cut);
            w.edition += 1;
            w.stale = true;
            w.turn += 1;
        });
    }

    /// Changes only what is seen, so the sound goes on.
    pub fn repaint(&self, cut: Cutting) {
        self.wish(|w| {
            w.cut = Arc::new(cut);
            w.edition += 1;
            w.stale = true;
        });
    }

    pub fn play(&self, on: bool, round: bool) {
        hold(&self.inner.now).playing = on;
        self.wish(|w| {
            if on != w.playing {
                w.turn += 1;
            }
            (w.playing, w.round) = (on, round);
        });
    }

    pub fn seek(&self, to: f64) {
        hold(&self.inner.now).at = to;
        self.wish(|w| {
            w.at = to.max(0.0);
            w.turn += 1;
            w.stale = true;
        });
    }

    pub fn again(&self) {
        self.wish(|w| w.stale = true);
    }

    pub fn now(&self) -> Now {
        hold(&self.inner.now).clone()
    }
}

/// What the speaker calls. It only takes what is there.
fn pull(heard: Arc<Mutex<Heard>>) -> Pull {
    let mut last = [0.0f32; 2];
    Box::new(move |out| {
        // The sound card does not wait: when somebody holds the lock, this moment stays silent.
        let Ok(mut h) = heard.try_lock() else {
            out.fill(0.0);
            return;
        };
        let n = if h.playing { h.pairs.len().min(out.len()) } else { 0 };
        for (o, v) in out.iter_mut().zip(h.pairs.drain(..n)) {
            *o = v;
        }
        h.gone += n as u64 / 2;
        if let [.., l, r] = out[..n] {
            last = [l, r];
        }
        // Where the sound ends in the middle, it goes down in place of breaking off.
        for (i, p) in out[n..].as_chunks_mut::<2>().0.iter_mut().enumerate() {
            let k = (1.0 - i as f32 / 200.0).max(0.0);
            *p = last.map(|v| v * k);
        }
        if n < out.len() {
            last = [0.0; 2];
        }
    })
}

fn pictures(me: &Inner, room: &Weak<Room>, mut stage: Stage, rate: Option<u32>) {
    let (mut turn, mut edition) = (u32::MAX, 0);
    // Where it began to play, and when.
    let (mut from, mut began) = (0.0, Instant::now());
    let mut last = -1.0;
    loop {
        let (jumped, round, playing) = {
            let mut w = hold(&me.wish);
            while !w.over && !w.playing && !w.stale && w.turn == turn {
                w = me.wake.wait(w).unwrap_or_else(PoisonError::into_inner);
            }
            if w.over {
                return;
            }
            if w.edition != edition {
                edition = w.edition;
                stage.change((*w.cut).clone());
            }
            let jumped = w.turn != turn;
            if jumped {
                turn = w.turn;
                from = w.at.min(stage.long());
                if w.playing && from >= stage.long() - 0.02 {
                    from = 0.0;
                }
                w.at = from;
                began = Instant::now();
            }
            w.stale = false;
            (jumped, w.round, w.playing)
        };
        let Some(room) = room.upgrade() else { return };
        if jumped {
            let mut h = hold(&me.heard);
            h.pairs.clear();
            (h.turn, h.gone, h.playing) = (turn, 0, false);
        }
        let at = if playing {
            let ran = match rate {
                // The ear hears a break sooner than the eye, so the sound leads.
                Some(rate) => {
                    let h = hold(&me.heard);
                    if h.turn == turn { h.gone as f64 / f64::from(rate) } else { 0.0 }
                }
                None => began.elapsed().as_secs_f64(),
            };
            from + ran
        } else {
            from
        };
        let long = stage.long();
        let at = at.min(long);
        let size = hold(&room.live).settings.size;
        let began_drawing = Instant::now();
        let drawn =
            stage.draw(at, size).and_then(|t| room.show(&Source::from_screen_texture(&t)).map_err(|e| e.to_string()));
        let pace = stage.pace().unwrap_or(30.0);
        {
            // Somebody jumped or stopped while this was drawn, and has said so already.
            let fresh = hold(&me.wish).turn == turn;
            let mut n = hold(&me.now);
            n.long = long;
            if fresh {
                (n.at, n.playing) = (at, playing);
            }
            n.trouble = drawn.err();
            if playing && last >= 0.0 && at - last > 2.5 / pace && !jumped {
                n.late += 1;
            }
        }
        last = if playing { at } else { -1.0 };
        if playing {
            hold(&me.wish).at = at;
            if at >= long - 1e-3 {
                let mut w = hold(&me.wish);
                if w.turn == turn {
                    w.turn += 1;
                    (w.at, w.playing) = if round { (0.0, true) } else { (long, false) };
                    w.stale = !round;
                }
                continue;
            }
            stage.prepare(at);
            // Until the next picture, or until somebody wants something else.
            let left = Duration::from_secs_f64(1.0 / pace.min(60.0)).saturating_sub(began_drawing.elapsed());
            if !left.is_zero() {
                let w = hold(&me.wish);
                drop(me.wake.wait_timeout_while(w, left, |w| !w.over && w.turn == turn && w.edition == edition));
            }
        }
    }
}

fn sound(me: &Inner, folder: &Path, base: &Recipe, rate: u32) {
    let mut known = hold(&me.wish).cut.clone();
    let mut mix = mixer(folder, &known, base);
    let mut long = known.line().long;
    let mut turn = u32::MAX;
    let mut at = 0.0;
    // Numbers at the rate of the speaker. It is the one of the mixer nearly everywhere.
    let step = f64::from(RATE) / f64::from(rate);
    let part = 1024usize;
    let mut some = Vec::new();
    loop {
        {
            let mut w = hold(&me.wish);
            loop {
                if w.over {
                    return;
                }
                // The pictures take the new cut out, so it is looked at before.
                if w.turn != turn || w.playing {
                    break;
                }
                w = me.wake.wait(w).unwrap_or_else(PoisonError::into_inner);
            }
        }
        // The pictures decide where it begins, and say so by the turn of what is heard.
        let (now, held, playing) = {
            let w = hold(&me.wish);
            let h = hold(&me.heard);
            if h.turn != w.turn {
                drop((w, h));
                std::thread::sleep(Duration::from_millis(3));
                continue;
            }
            (w.turn, h.pairs.len() / 2, w.playing)
        };
        if now != turn {
            turn = now;
            let cut = {
                let w = hold(&me.wish);
                at = w.at;
                w.cut.clone()
            };
            if !Arc::ptr_eq(&cut, &known) {
                known = cut;
                remix(&mut mix, folder, &known, base);
                long = known.line().long;
            }
        }
        if !playing {
            let w = hold(&me.wish);
            if w.turn == turn && !w.over {
                drop(me.wake.wait_timeout(w, Duration::from_millis(200)));
            }
            continue;
        }
        if held as f64 > AHEAD * f64::from(rate) || at >= long + 0.5 {
            std::thread::sleep(Duration::from_millis(20));
            continue;
        }
        let first = (at * f64::from(RATE)).round() as i64;
        let out: Vec<f32> = if rate == RATE {
            some.resize(part * 2, 0.0);
            mix.mix(first, &mut some);
            some.clone()
        } else {
            some.resize(((part as f64 * step).ceil() as usize + 2) * 2, 0.0);
            mix.mix(first, &mut some);
            (0..part)
                .flat_map(|i| {
                    let p = i as f64 * step;
                    let (k, t) = (p as usize, p.fract() as f32);
                    [0, 1].map(|c| some[k * 2 + c] * (1.0 - t) + some[k * 2 + 2 + c] * t)
                })
                .collect()
        };
        at += part as f64 / f64::from(rate);
        let mut h = hold(&me.heard);
        if h.turn == turn {
            h.pairs.extend(out);
            // It begins when there is enough to go on without a break.
            if h.pairs.len() / 2 > (AHEAD * 0.4 * f64::from(rate)) as usize {
                h.playing = true;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::{AtomicBool, Ordering};

    use yfcm_engine::LiveSettings;
    use yfcm_film::{FilmWriter as _, Jpegs, Nv12, Sound, Spec};

    use super::*;
    use crate::{cutting::PLAIN, rooms};

    /// A speaker that writes down what it plays, as slowly as a real one.
    fn heard_by(all: Arc<Mutex<Vec<f32>>>, over: Arc<AtomicBool>) -> impl FnOnce(Pull) -> Option<(Playing, u32)> {
        move |mut pull| {
            std::thread::spawn(move || {
                let began = Instant::now();
                let mut n = 0u32;
                while !over.load(Ordering::Relaxed) {
                    let mut some = [0.0; 960];
                    pull(&mut some);
                    hold(&all).extend(some);
                    n += 1;
                    std::thread::sleep((Duration::from_millis(10) * n).saturating_sub(began.elapsed()));
                }
            });
            Some((Box::new(()), RATE))
        }
    }

    #[test]
    fn the_speaker_says_what_time_it_is() {
        let folder = std::env::temp_dir().join(format!("yfcm-player-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let spec =
            Spec { wide: 64, high: 36, fps: 25.0, sound: Some(Sound { rate: 48_000, channels: 1 }), ..Spec::default() };
        let mut w = Jpegs::new(&folder.join("a.mov"), &spec).unwrap();
        for i in 0..50 {
            w.frame(&Nv12::new(64, 36, w.mix()).planes(), f64::from(i) / 25.0).unwrap();
            // The numbers grow with the time, so each says where it stands.
            w.sound(&(0..1920).map(|n| (i * 1920 + n) as f32 / 96_000.0 * 0.8).collect::<Vec<_>>()).unwrap();
        }
        Box::new(w).end().unwrap();
        let gpu = rooms::gpu().unwrap();
        let plain = Recipe::read(PLAIN).unwrap();
        let look = yfcm_engine::Look::of(&gpu, &plain);
        let id = rooms::open(look, LiveSettings { size: (32, 18), ..LiveSettings::default() }).unwrap();
        let room = rooms::room(id).unwrap();
        let cut = Cutting::read(r#"{"pieces":[{"film":"a.mov","from":0,"to":2}]}"#).unwrap();
        let (all, over) = (Arc::new(Mutex::new(Vec::new())), Arc::new(AtomicBool::new(false)));
        let p = Player::with(&room, &folder, cut, plain, heard_by(all.clone(), over.clone())).unwrap();
        assert!(p.now().sound);
        let until = |what: &dyn Fn(&Now) -> bool| {
            let began = Instant::now();
            while !what(&p.now()) {
                assert!(began.elapsed() < Duration::from_secs(20), "{}", p.now().at);
                std::thread::sleep(Duration::from_millis(2));
            }
            p.now()
        };
        std::thread::sleep(Duration::from_millis(60));
        assert!(hold(&all).iter().all(|v| *v == 0.0));
        p.seek(0.5);
        p.play(true, false);
        until(&|n| n.playing && n.at > 1.0);
        p.play(false, false);
        until(&|n| !n.playing);
        std::thread::sleep(Duration::from_millis(60));
        let some = std::mem::take(&mut *hold(&all));
        let first = some.iter().position(|v| *v > 0.0).unwrap();
        // It begins where it was sent to, and goes on without a gap.
        assert!((some[first] / 0.4 - 0.5).abs() < 0.01, "{}", some[first]);
        let sounds: Vec<f32> = some[first..].chunks(2).map(|p| p[0]).take(20_000).collect();
        assert!(sounds.windows(2).all(|w| w[1] >= w[0] - 1e-3 && w[1] - w[0] < 2e-3));
        p.play(true, false);
        until(&|n| !n.playing && n.at > 1.99);
        drop(p);
        over.store(true, Ordering::Relaxed);
        rooms::close(id);
        std::fs::remove_dir_all(folder).unwrap();
    }
}
