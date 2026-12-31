//! The sound of the time: what a tape, a projector or a phone made of a voice. Everything is worked out here, no recording of
//! a real machine is in it.
use std::f32::consts::TAU;

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Voice {
    /// As the microphone heard it.
    #[default]
    Clean,
    /// Little low and little high, as from a small loudspeaker.
    Thin,
    /// A tape: it hisses and does not run quite evenly.
    Hiss,
    /// One channel, a little dull.
    One,
    /// A projector runs in the room, and the voice is far away.
    Projector,
    /// Eight thousand numbers in a second, as in the first phones that filmed.
    Phone,
    /// The fan of a slide projector, and a click with each slide.
    Slides,
    /// Nothing at all.
    Silent,
}
impl Voice {
    pub const ALL: [(Self, &'static str); 8] = [
        (Self::Clean, "clean"),
        (Self::Thin, "thin"),
        (Self::Hiss, "hiss"),
        (Self::One, "one"),
        (Self::Projector, "projector"),
        (Self::Phone, "phone"),
        (Self::Slides, "slides"),
        (Self::Silent, "silent"),
    ];
    pub fn of(name: &str) -> Self {
        Self::ALL.iter().find(|(_, n)| *n == name).map_or(Self::Clean, |(v, _)| *v)
    }
}

/// A filter that takes away what is above, below or around a tone.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Filter {
    b: [f32; 3],
    a: [f32; 2],
    was: [f32; 2],
}
impl Filter {
    fn made(b: [f32; 3], a: [f32; 3]) -> Self {
        Self { b: b.map(|v| v / a[0]), a: [a[1] / a[0], a[2] / a[0]], was: [0.0; 2] }
    }
    fn wave(rate: f32, tone: f32, q: f32) -> (f32, f32) {
        let w = TAU * (tone / rate).min(0.49);
        (w.cos(), w.sin() / (2.0 * q))
    }
    pub(crate) fn low(rate: f32, tone: f32, q: f32) -> Self {
        let (c, a) = Self::wave(rate, tone, q);
        Self::made([(1.0 - c) / 2.0, 1.0 - c, (1.0 - c) / 2.0], [1.0 + a, -2.0 * c, 1.0 - a])
    }
    pub(crate) fn high(rate: f32, tone: f32, q: f32) -> Self {
        let (c, a) = Self::wave(rate, tone, q);
        Self::made([(1.0 + c) / 2.0, -1.0 - c, (1.0 + c) / 2.0], [1.0 + a, -2.0 * c, 1.0 - a])
    }
    fn band(rate: f32, tone: f32, q: f32) -> Self {
        let (c, a) = Self::wave(rate, tone, q);
        Self::made([a, 0.0, -a], [1.0 + a, -2.0 * c, 1.0 - a])
    }
    pub(crate) fn go(&mut self, x: f32) -> f32 {
        let y = self.b[0] * x + self.was[0];
        self.was = [self.b[1] * x - self.a[0] * y + self.was[1], self.b[2] * x - self.a[1] * y];
        y
    }
}

/// How loud something is that is called `db` decibels.
pub(crate) fn loud(db: f32) -> f32 {
    10.0f32.powf(db / 20.0)
}

/// Bends what is too loud instead of cutting it.
fn bent(x: f32) -> f32 {
    x / (1.0 + x.abs().powi(3)).cbrt()
}

struct Dice(u32);
impl Dice {
    /// -1 to 1
    fn throw(&mut self) -> f32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        (self.0 >> 8) as f32 / (1 << 23) as f32 - 1.0
    }
}

/// A small thing that rings for a moment when it is hit.
#[derive(Clone, Copy)]
struct Hit {
    /// Moments since it was hit.
    since: u32,
    loud: f32,
}

/// Turns sound into the sound of a time, piece by piece.
pub struct Voicing {
    voice: Voice,
    rate: f32,
    channels: usize,
    /// One row of filters for each channel.
    filters: Vec<Vec<Filter>>,
    noise: Vec<Filter>,
    dice: Dice,
    /// Moments since the start.
    at: u64,
    /// Sound a moment ago, for a tape that does not run evenly.
    past: Vec<f32>,
    held: f32,
    beat: f64,
    hit: Hit,
}

impl Voicing {
    /// `fps` is how often the claw of a projector pulls, `hold` how many seconds a slide stands.
    pub fn new(voice: Voice, rate: u32, channels: u16, fps: f32, hold: f32, seed: u32) -> Self {
        let r = rate as f32;
        let row = match voice {
            Voice::Clean | Voice::Silent => vec![],
            Voice::Thin => vec![Filter::high(r, 320.0, 0.8), Filter::high(r, 260.0, 0.7), Filter::low(r, 4200.0, 0.9)],
            Voice::Hiss => vec![Filter::high(r, 70.0, 0.7), Filter::low(r, 8200.0, 0.8)],
            Voice::One => vec![Filter::high(r, 90.0, 0.7), Filter::low(r, 11_000.0, 0.7)],
            Voice::Projector => vec![Filter::high(r, 280.0, 0.7), Filter::low(r, 3000.0, 0.7)],
            Voice::Phone => vec![Filter::high(r, 250.0, 0.7), Filter::low(r, 3200.0, 0.8), Filter::low(r, 3400.0, 0.6)],
            Voice::Slides => vec![Filter::high(r, 220.0, 0.7), Filter::low(r, 4000.0, 0.7)],
        };
        let noise = match voice {
            Voice::Hiss => vec![Filter::high(r, 1800.0, 0.6), Filter::low(r, 9000.0, 0.7)],
            Voice::Projector => {
                vec![Filter::band(r, 2300.0, 0.9), Filter::band(r, 640.0, 1.6), Filter::low(r, 180.0, 0.7)]
            }
            Voice::Slides => {
                vec![Filter::low(r, 420.0, 0.7), Filter::band(r, 1700.0, 1.4), Filter::band(r, 240.0, 2.0)]
            }
            _ => vec![],
        };
        let every = match voice {
            Voice::Projector => 1.0 / f64::from(if fps > 0.0 { fps } else { 18.0 }),
            Voice::Slides => f64::from(if hold > 0.0 { hold } else { 4.0 }),
            _ => 0.0,
        };
        Self {
            voice,
            rate: r,
            channels: usize::from(channels.max(1)),
            filters: vec![row; usize::from(channels.max(1))],
            noise,
            dice: Dice(seed | 1),
            at: 0,
            past: vec![0.0; (r * 0.01) as usize + 2],
            held: 0.0,
            beat: every,
            hit: Hit { since: u32::MAX, loud: 0.0 },
        }
    }

    /// Changes the samples in their place, channels beside each other.
    pub fn go(&mut self, samples: &mut [f32]) {
        if self.voice == Voice::Clean {
            return;
        }
        if self.voice == Voice::Silent {
            return samples.fill(0.0);
        }
        let n = self.channels;
        for moment in samples.chunks_exact_mut(n) {
            // Machines of the time had one channel.
            let mono = moment.iter().sum::<f32>() / n as f32;
            let mut x = self.filters[0].iter_mut().fold(mono, |x, f| f.go(x));
            x = match self.voice {
                Voice::Thin => bent(x * 1.9) * 0.82,
                Voice::Hiss => {
                    let x = self.uneven(bent(x * 1.35) * 0.9);
                    let white = self.dice.throw();
                    x + self.noise.iter_mut().fold(white, |v, f| f.go(v)) * loud(-41.0)
                }
                Voice::One => bent(x * 1.2) * 0.92,
                Voice::Projector => bent(x * 1.4) * loud(-9.0) + self.claw(),
                Voice::Phone => {
                    // Each number stands for six, in steps of eight bits.
                    if self.at.is_multiple_of((self.rate / 8000.0).round().max(1.0) as u64) {
                        self.held = (bent(x * 1.8) * 110.0).round() / 127.0;
                    }
                    self.held
                }
                Voice::Slides => bent(x) * loud(-5.0) + self.fan(),
                Voice::Clean | Voice::Silent => x,
            };
            moment.fill(x.clamp(-1.0, 1.0));
            self.at += 1;
        }
    }

    /// Reads the past a little sooner and later: slowly by a wheel that is not round, quickly by one that slips.
    fn uneven(&mut self, x: f32) -> f32 {
        let len = self.past.len();
        let at = (self.at % len as u64) as usize;
        self.past[at] = x;
        let t = self.at as f32 / self.rate;
        let by = (len as f32 / 2.0) * (1.0 + 0.55 * (t * 0.62 * TAU).sin() + 0.05 * (t * 7.3 * TAU).sin());
        let (whole, part) = (by as usize, by.fract());
        let get = |b: usize| self.past[(at + len - b.min(len - 1)) % len];
        get(whole) * (1.0 - part) + get(whole + 1) * part
    }

    fn beats(&mut self) -> bool {
        let every = (self.beat * f64::from(self.rate)).max(1.0);
        let now = (self.at as f64 / every) as u64;
        self.at > 0 && now != ((self.at - 1) as f64 / every) as u64
    }

    fn claw(&mut self) -> f32 {
        if self.beats() {
            self.hit = Hit { since: 0, loud: 0.8 + 0.2 * self.dice.throw() };
        }
        let ms = self.hit.since as f32 / self.rate * 1000.0;
        // The claw goes in, pulls, and goes out: three small knocks for each picture.
        let knock = |from: f32, long: f32, k: f32| if ms >= from { (-(ms - from) / long).exp() * k } else { 0.0 };
        let force = (knock(0.0, 2.2, 1.0) + knock(9.0, 1.6, 0.55) + knock(21.0, 3.0, 0.35)) * self.hit.loud;
        self.hit.since = self.hit.since.saturating_add(1);
        let white = self.dice.throw();
        let t = self.at as f32 / self.rate;
        let motor =
            ((t * 100.0 * TAU).sin() * 0.5 + (t * 200.0 * TAU).sin() * 0.3 + (t * 300.0 * TAU).sin() * 0.12) * 0.012;
        self.noise[0].go(white * force) * 0.34
            + self.noise[1].go(white * force) * 0.30
            + self.noise[2].go(white) * 0.05
            + motor
    }

    fn fan(&mut self) -> f32 {
        if self.beats() {
            self.hit = Hit { since: 0, loud: 1.0 };
        }
        // The slide is lifted out, and the next one falls in.
        let ms = self.hit.since as f32 / self.rate * 1000.0 + 120.0;
        let knock = |from: f32, long: f32| if ms >= from { (-(ms - from) / long).exp() } else { 0.0 };
        let (up, down) = (knock(120.0, 9.0) * 0.6, knock(330.0, 14.0));
        self.hit.since = self.hit.since.saturating_add(1);
        let white = self.dice.throw();
        let force = (up + down) * self.hit.loud;
        self.noise[0].go(white) * 0.055 + self.noise[1].go(white * force) * 0.8 + self.noise[2].go(white * force) * 1.3
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const RATE: u32 = 48_000;
    fn tone(hz: f32, seconds: f32) -> Vec<f32> {
        (0..(seconds * RATE as f32) as u32).map(|i| (i as f32 / RATE as f32 * hz * TAU).sin() * 0.3).collect()
    }
    fn through(voice: Voice, mut x: Vec<f32>) -> Vec<f32> {
        // In pieces of any size, as a microphone gives it.
        let mut v = Voicing::new(voice, RATE, 1, 18.0, 1.0, 5);
        x.chunks_mut(733).for_each(|c| v.go(c));
        x
    }
    fn power(x: &[f32]) -> f32 {
        (x.iter().map(|v| v * v).sum::<f32>() / x.len() as f32).sqrt()
    }
    /// How much of one tone is in it.
    fn has(x: &[f32], hz: f32) -> f32 {
        let (mut s, mut c) = (0.0, 0.0);
        for (i, v) in x.iter().enumerate() {
            let w = i as f32 / RATE as f32 * hz * TAU;
            s += v * w.sin();
            c += v * w.cos();
        }
        (s * s + c * c).sqrt() * 2.0 / x.len() as f32
    }

    #[test]
    fn clean_changes_nothing_and_silent_leaves_nothing() {
        let x = tone(440.0, 0.1);
        assert_eq!(through(Voice::Clean, x.clone()), x);
        assert_eq!(power(&through(Voice::Silent, x)), 0.0);
    }

    #[test]
    fn a_small_loudspeaker_has_no_low_and_no_high_tones() {
        let k = |hz| power(&through(Voice::Thin, tone(hz, 0.5))[4800..]);
        assert!(
            k(80.0) < k(1000.0) * 0.12 && k(12_000.0) < k(1000.0) * 0.2,
            "{} {} {}",
            k(80.0),
            k(1000.0),
            k(12_000.0)
        );
    }

    #[test]
    fn a_tape_hisses_a_little_and_runs_unevenly() {
        let quiet = power(&through(Voice::Hiss, vec![0.0; 48_000]));
        assert!((loud(-62.0)..loud(-40.0)).contains(&quiet), "{}", 20.0 * quiet.log10());
        let x = through(Voice::Hiss, tone(3000.0, 2.0));
        // Some of the tone went to its neighbours.
        assert!(has(&x[9600..], 3000.0) < power(&x[9600..]) * 1.35 && power(&x[9600..]) > 0.1);
    }

    #[test]
    fn a_projector_knocks_as_often_as_it_pulls() {
        let x = through(Voice::Projector, vec![0.0; 96_000]);
        let blocks: Vec<f32> = x.chunks(240).map(power).collect();
        // Quiet and loud follow each other eighteen times in a second.
        let mean = blocks.iter().sum::<f32>() / blocks.len() as f32;
        let mut rises = 0;
        let mut last = 0;
        for (i, w) in blocks.windows(2).enumerate() {
            if w[1] > mean * 1.6 && w[0] <= mean * 1.6 && i - last > 6 {
                rises += 1;
                last = i;
            }
        }
        assert!((30..=38).contains(&rises), "{rises}");
        assert!((0.004..0.2).contains(&power(&x)), "{}", power(&x));
    }

    #[test]
    fn a_phone_has_few_steps_and_slides_click() {
        let x = through(Voice::Phone, tone(700.0, 0.2));
        assert!(x[600..].as_chunks::<6>().0.iter().all(|c| c.iter().all(|v| *v == c[0])));
        let x = through(Voice::Slides, vec![0.0; 144_000]);
        let click = power(&x[58_000..60_000]);
        assert!(click > power(&x[20_000..40_000]) * 3.0, "{click}");
    }

    #[test]
    fn two_channels_stay_beside_each_other_and_nothing_gets_too_loud() {
        for (voice, _) in Voice::ALL {
            let mut v = Voicing::new(voice, RATE, 2, 24.0, 2.0, 9);
            let mut x: Vec<f32> = (0..96_000).map(|i| if i / 100 % 2 == 0 { 1.0 } else { -1.0 }).collect();
            v.go(&mut x);
            assert!(x.iter().all(|v| v.abs() <= 1.0 && v.is_finite()), "{voice:?}");
        }
    }
}
