//! From a microphone to a film: any speed and number of channels becomes those of the film, too much wind and too little
//! loudness are put right, and the sound is laid so that it fits the pictures.
use crate::voice::{Filter, loud};

/// What a microphone is set to.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Hearing {
    /// Decibels on top, from -40 to 40.
    pub gain: f32,
    /// Takes the low rumble of wind away.
    pub wind: bool,
}

/// How loud it is now, for the meters: the highest peak that falls slowly, and the mean, from 0 to 1 for each side.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Levels {
    pub peak: [f32; 2],
    pub mean: [f32; 2],
    /// It was too loud within the last second.
    pub clipped: bool,
}

/// The sound of a microphone at the speed and with the channels of the film.
pub struct Ears {
    rate: u32,
    channels: usize,
    from: (u32, usize),
    /// Where between two moments of the microphone the next one is, and the last three of them.
    step: f64,
    past: Vec<[f32; 4]>,
    wind: Vec<[Filter; 2]>,
    pub levels: Levels,
    clip: u32,
}

impl Ears {
    pub fn new(rate: u32, channels: u16) -> Self {
        let n = usize::from(channels.max(1));
        let filter = Filter::high(rate as f32, 170.0, 0.72);
        Self {
            rate,
            channels: n,
            from: (0, 0),
            step: 0.0,
            past: vec![[0.0; 4]; n],
            wind: vec![[filter; 2]; n],
            levels: Levels::default(),
            clip: 0,
        }
    }

    /// Takes a piece of any speed and shape. What comes back has the speed and the channels of the film.
    pub fn hear(&mut self, samples: &[f32], channels: u16, rate: u32, set: Hearing) -> Vec<f32> {
        let from = usize::from(channels.max(1));
        if rate == 0 {
            return Vec::new();
        }
        if self.from != (rate, from) {
            // Another microphone.
            self.from = (rate, from);
            self.step = 0.0;
            self.past.fill([0.0; 4]);
        }
        let by = f64::from(rate) / f64::from(self.rate);
        let mut out = Vec::with_capacity((samples.len() / from) * self.channels * 2);
        let gain = loud(set.gain.clamp(-40.0, 40.0));
        for moment in samples.chunks_exact(from) {
            for (i, p) in self.past.iter_mut().enumerate() {
                let x = match (from, self.channels) {
                    (1, _) => moment[0],
                    (_, 1) => moment.iter().sum::<f32>() / from as f32,
                    _ => moment[i.min(from - 1)],
                };
                *p = [p[1], p[2], p[3], if x.is_finite() { x } else { 0.0 }];
            }
            // A curve through four moments, read as often as the film needs it.
            while self.step < 1.0 {
                let t = self.step as f32;
                for (p, w) in self.past.iter().zip(&mut self.wind) {
                    let [a, b, c, d] = *p;
                    let mut x = if by == 1.0 {
                        b
                    } else {
                        b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a)))
                    };
                    if set.wind {
                        x = w.iter_mut().fold(x, |x, f| f.go(x));
                    }
                    out.push(x * gain);
                }
                self.step += by;
            }
            self.step -= 1.0;
        }
        self.measure(&mut out);
        out
    }

    fn measure(&mut self, x: &mut [f32]) {
        let moments = x.len() / self.channels;
        if moments == 0 {
            return;
        }
        // Peaks fall by 20 decibels in a second, so that an eye can follow.
        let falls = loud(-20.0 * moments as f32 / self.rate as f32);
        self.clip = self.clip.saturating_sub(moments as u32);
        for side in 0..2 {
            let own = x[side.min(self.channels - 1)..].iter().step_by(self.channels);
            let (mut top, mut sum) = (0.0f32, 0.0);
            for v in own {
                top = top.max(v.abs());
                sum += v * v;
            }
            self.levels.peak[side] = top.max(self.levels.peak[side] * falls).min(1.0);
            let mean = (sum / moments as f32).sqrt();
            self.levels.mean[side] +=
                (mean - self.levels.mean[side]) * (moments as f32 / self.rate as f32 * 9.0).min(1.0);
            if top >= 0.99 {
                self.clip = self.rate;
            }
        }
        self.levels.clipped = self.clip > 0;
        // Bends the last bit instead of cutting it, or a shout would crack.
        for v in x {
            if v.abs() > 0.8 {
                *v = v.signum() * (0.8 + 0.2 * ((v.abs() - 0.8) / 0.2).tanh());
            }
        }
    }
}

/// Lays sound beside pictures: it begins with the first picture, has no gaps, and ends with the last one.
#[derive(Clone, Debug)]
pub struct Fit {
    rate: f64,
    channels: usize,
    /// Moments that were laid.
    laid: u64,
}
/// Seconds by which sound may be off before it is put right. Nobody hears that lips move sooner than this.
const OFF: f64 = 0.09;

impl Fit {
    pub fn new(rate: u32, channels: u16) -> Self {
        Self { rate: f64::from(rate), channels: usize::from(channels.max(1)), laid: 0 }
    }

    pub fn seconds(&self) -> f64 {
        self.laid as f64 / self.rate
    }

    /// A piece that began `at` seconds after the first picture, also before it. What belongs into the film comes back.
    pub fn lay(&mut self, samples: &[f32], at: f64) -> Vec<f32> {
        let moments = samples.len() / self.channels;
        let first = self.laid == 0;
        let off = (at - self.seconds()) * self.rate;
        let mut out = Vec::new();
        let mut skip = 0;
        if first || off.abs() > OFF * self.rate {
            if off > 0.0 {
                out.resize(off.round() as usize * self.channels, 0.0);
            } else {
                skip = ((-off).round() as usize).min(moments);
            }
        }
        out.extend_from_slice(&samples[skip * self.channels..moments * self.channels]);
        self.laid += (out.len() / self.channels) as u64;
        out
    }

    /// Silence up to `seconds`, for the end or when no microphone is there.
    pub fn fill(&mut self, seconds: f64) -> Vec<f32> {
        let missing = (seconds * self.rate).round() as u64;
        let n = missing.saturating_sub(self.laid);
        self.laid += n;
        vec![0.0; n as usize * self.channels]
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f32::consts::TAU;

    fn tone(hz: f32, rate: u32, n: usize) -> Vec<f32> {
        (0..n).map(|i| (i as f32 / rate as f32 * hz * TAU).sin() * 0.5).collect()
    }
    fn power(x: &[f32]) -> f32 {
        (x.iter().map(|v| v * v).sum::<f32>() / x.len() as f32).sqrt()
    }
    /// How often it goes through nothing in a second.
    fn pitch(x: &[f32], rate: f32) -> f32 {
        x.windows(2).filter(|w| w[0] <= 0.0 && w[1] > 0.0).count() as f32 / (x.len() as f32 / rate)
    }

    #[test]
    fn another_speed_keeps_the_tone_and_the_length() {
        for rate in [8_000, 16_000, 44_100, 48_000, 96_000] {
            let mut e = Ears::new(48_000, 1);
            let x = tone(440.0, rate, rate as usize);
            let out: Vec<f32> = x.chunks(480).flat_map(|c| e.hear(c, 1, rate, Hearing::default())).collect();
            assert!((out.len() as i64 - 48_000).abs() < 40, "{rate}: {}", out.len());
            assert!((pitch(&out, 48_000.0) - 440.0).abs() < 3.0, "{rate}");
            assert!((power(&out) - 0.3535).abs() < 0.02, "{rate}");
        }
    }

    #[test]
    fn one_channel_becomes_two_and_two_become_one() {
        let mut e = Ears::new(48_000, 2);
        let out = e.hear(&[0.1, 0.2, 0.3, 0.3, 0.3], 1, 48_000, Hearing::default());
        assert!(out.chunks(2).all(|c| c[0] == c[1]) && out.len() == 10);
        let mut e = Ears::new(48_000, 1);
        let out = e.hear(&[0.4, 0.0].repeat(50), 2, 48_000, Hearing::default());
        assert!((out[40] - 0.2).abs() < 1e-6 && out.len() == 50);
        // Six microphones give the first two.
        let mut e = Ears::new(48_000, 2);
        let out = e.hear(&[0.1, 0.2, 0.9, 0.9, 0.9, 0.9].repeat(50), 6, 48_000, Hearing::default());
        assert_eq!(&out[60..62], [0.1, 0.2]);
    }

    #[test]
    fn wind_goes_and_a_voice_stays() {
        let set = Hearing { wind: true, gain: 0.0 };
        let k = |hz| power(&Ears::new(48_000, 1).hear(&tone(hz, 48_000, 48_000), 1, 48_000, set)[9600..]);
        assert!(k(40.0) < 0.02 && k(600.0) > 0.32, "{} {}", k(40.0), k(600.0));
    }

    #[test]
    fn meters_show_peaks_and_say_when_it_is_too_loud() {
        let mut e = Ears::new(48_000, 2);
        e.hear(&[0.5, 0.0].repeat(4800), 2, 48_000, Hearing::default());
        assert!((e.levels.peak[0] - 0.5).abs() < 0.01 && e.levels.peak[1] < 0.01 && !e.levels.clipped);
        e.hear(&[0.0; 8], 2, 48_000, Hearing::default());
        e.hear(&[0.0; 48_000], 2, 48_000, Hearing::default());
        assert!((0.1..0.4).contains(&e.levels.peak[0]), "a peak falls slowly");
        let loud = e.hear(&[0.5, 0.5].repeat(4800), 2, 48_000, Hearing { gain: 12.0, wind: false });
        assert!(e.levels.clipped && loud.iter().all(|v| v.abs() <= 1.0));
    }

    #[test]
    fn sound_begins_with_the_first_picture_and_has_no_gaps() {
        let mut f = Fit::new(1000, 1);
        // It began before the film did.
        assert_eq!(f.lay(&[1.0; 100], -0.06).len(), 40);
        // A little early or late is left alone.
        assert_eq!(f.lay(&[1.0; 100], 0.06).len(), 100);
        assert_eq!(f.lay(&[1.0; 100], 0.13).len(), 100);
        // The microphone was gone for a second.
        let back = f.lay(&[1.0; 100], 1.24);
        assert_eq!((back.len(), back[0], back[999]), (1100, 0.0, 0.0));
        // What is doubled is left out.
        assert_eq!(f.lay(&[1.0; 100], 1.14).len(), 0);
        assert_eq!(f.fill(2.0).len(), 660);
        assert!((f.seconds() - 2.0).abs() < 1e-9);
        assert_eq!(Fit::new(1000, 1).lay(&[1.0; 10], 0.5).len(), 510);
    }
}
