//! What moves in a film camera: the film shakes in its gate, the lamp flickers, a tape drops out, a tube remembers. All of it
//! is worked out from the time and the seed, so the live picture, the film and a film that is made again are the same.
use std::f32::consts::TAU;

use serde::{Deserialize, Serialize};

/// How a film begins and ends.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Rim {
    #[default]
    None,
    /// The start of a reel that saw the light: white, orange, then the picture.
    Leader,
    /// A tape that finds its place: blue, snow, a picture that rolls.
    Tape,
    /// A tube that gets warm, and falls together to a line at the end.
    Tube,
    /// Blocks.
    Digital,
    /// A slide drops in and is lifted out.
    Drop,
}
impl Rim {
    /// Seconds that it takes.
    pub fn long(self) -> f32 {
        match self {
            Self::None => 0.0,
            Self::Leader => 0.7,
            Self::Tape => 0.8,
            Self::Tube => 0.9,
            Self::Digital => 0.4,
            Self::Drop => 0.35,
        }
    }
}

/// The part `reel` of a recipe and of a camera. Numbers go from 0 to 1 where nothing else is said.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Reel {
    /// Pictures in a second. 0 is up to the person.
    #[serde(skip_serializing_if = "is_nothing")]
    pub fps: f32,
    /// The film does not lie still in its gate.
    #[serde(skip_serializing_if = "is_nothing")]
    pub shake: f32,
    /// The hand that holds the camera, on purpose.
    #[serde(skip_serializing_if = "is_nothing")]
    pub hand: f32,
    #[serde(skip_serializing_if = "is_nothing")]
    pub flicker: f32,
    /// How long light stays on the tube.
    #[serde(skip_serializing_if = "is_nothing")]
    pub trail: f32,
    /// How often and how badly the tape is torn.
    #[serde(skip_serializing_if = "is_nothing")]
    pub faults: f32,
    /// Blocks that stay behind on a digital tape.
    #[serde(skip_serializing_if = "is_nothing")]
    pub blocks: f32,
    #[serde(skip_serializing_if = "is_nothing")]
    pub snow: f32,
    /// Seconds that each picture stands, for slides.
    #[serde(skip_serializing_if = "is_nothing")]
    pub hold: f32,
    pub start: Rim,
    pub end: Rim,
    /// The sound of the time, by a name of `rust/film/src/voice.rs`.
    pub voice: String,
}
fn is_nothing(v: &f32) -> bool {
    *v == 0.0
}
impl Default for Reel {
    fn default() -> Self {
        Self {
            fps: 0.0,
            shake: 0.0,
            hand: 0.0,
            flicker: 0.0,
            trail: 0.0,
            faults: 0.0,
            blocks: 0.0,
            snow: 0.0,
            hold: 0.0,
            start: Rim::None,
            end: Rim::None,
            voice: "clean".into(),
        }
    }
}

/// When a picture is, for a reel.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Moment {
    /// Seconds since the film began, or since the live picture did.
    pub time: f32,
    /// Counts up with each picture.
    pub frame: u32,
    /// The film has begun, so its start is shown. The live picture before has none.
    pub begun: bool,
    /// Seconds since the end was asked for.
    pub ends: Option<f32>,
}

/// What is done to one finished picture. Places are parts of its width and height.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Moved {
    pub shift: [f32; 2],
    /// Radians.
    pub turn: f32,
    /// A little larger, so that no edge is seen while it shakes.
    pub grow: f32,
    pub gain: f32,
    /// A colour over everything, and how much of it.
    pub wash: [f32; 4],
    pub trail: f32,
    /// Where a torn band stands from top to bottom, how high it is, and how far it goes to the side.
    pub tear: [f32; 3],
    pub snow: f32,
    pub blocks: f32,
    /// The picture runs through from top to bottom.
    pub roll: f32,
    /// 1 is the whole height, near 0 a line.
    pub squeeze: f32,
    /// Another one for each picture.
    pub dice: f32,
}
impl Moved {
    pub const STILL: Self = Self {
        shift: [0.0; 2],
        turn: 0.0,
        grow: 1.0,
        gain: 1.0,
        wash: [0.0; 4],
        trail: 0.0,
        tear: [0.0; 3],
        snow: 0.0,
        blocks: 0.0,
        roll: 0.0,
        squeeze: 1.0,
        dice: 0.0,
    };
    /// Nothing is to be done.
    pub fn is_still(&self) -> bool {
        Self { dice: 0.0, ..*self } == Self::STILL
    }
}

/// A number from 0 to 1 that only depends on what goes in.
fn dice(seed: u32, n: u32, salt: u32) -> f32 {
    let mut v = seed ^ n.wrapping_mul(0x9E37_79B9) ^ salt.wrapping_mul(0x85EB_CA6B);
    v = (v ^ v >> 16).wrapping_mul(0x7FEB_352D);
    v = (v ^ v >> 15).wrapping_mul(0x846C_A68B);
    ((v ^ v >> 16) >> 8) as f32 / (1u32 << 24) as f32
}
/// The same from -1 to 1, more often near 0.
fn soft(seed: u32, n: u32, salt: u32) -> f32 {
    dice(seed, n, salt) + dice(seed, n, salt + 100) - 1.0
}

impl Reel {
    pub fn is_nothing(&self) -> bool {
        let Self { shake, hand, flicker, trail, faults, blocks, snow, hold, start, end, .. } = self;
        [shake, hand, flicker, trail, faults, blocks, snow, hold].iter().all(|v| **v <= 0.0)
            && *start == Rim::None
            && *end == Rim::None
    }

    /// Which slide stands in the gate, when pictures stand still for a while.
    pub fn slide(&self, time: f32) -> Option<u32> {
        (self.hold > 0.0).then(|| (time / self.hold.max(0.5)).max(0.0) as u32)
    }

    pub fn at(&self, m: Moment, seed: u32) -> Moved {
        let mut out = Moved { dice: dice(seed, m.frame, 9), ..Moved::STILL };
        let t = m.time;
        // Up and down more than to the sides, because that is how film is pulled. Now and then a hole is missed.
        if self.shake > 0.0 {
            let slips = dice(seed, m.frame, 1) > 0.992;
            out.shift[0] += soft(seed, m.frame, 2) * 0.0035 * self.shake;
            out.shift[1] += (soft(seed, m.frame, 3) * 0.009 + if slips { 0.03 } else { 0.0 }) * self.shake;
            out.turn += soft(seed, m.frame, 4) * 0.0015 * self.shake;
            out.grow += 0.022 * self.shake;
        }
        if self.hand > 0.0 {
            let way = |a: f32, b: f32, c: f32| {
                (t * a * TAU).sin() * 0.55 + (t * b * TAU + 1.7).sin() * 0.3 + (t * c * TAU + 4.1).sin() * 0.15
            };
            out.shift[0] += way(0.37, 1.13, 3.9) * 0.016 * self.hand;
            out.shift[1] += way(0.51, 1.61, 4.3) * 0.019 * self.hand;
            out.turn += way(0.29, 0.83, 2.7) * 0.011 * self.hand;
            out.grow += 0.055 * self.hand;
        }
        if self.flicker > 0.0 {
            let beat = (t * 3.1 * TAU).sin() * 0.035;
            out.gain *= 1.0 + self.flicker * (soft(seed, m.frame, 5) * 0.16 + beat);
        }
        out.trail = self.trail.clamp(0.0, 0.95);
        out.snow = self.snow.clamp(0.0, 1.0);
        if self.faults > 0.0 {
            // Each few seconds the tape is asked whether it is damaged here.
            let slot = (t / 1.6) as u32;
            let (inside, long) = (t - slot as f32 * 1.6, 0.18 + 0.5 * dice(seed, slot, 7));
            if dice(seed, slot, 6) < self.faults * 0.42 && inside < long {
                let way = inside / long;
                out.tear =
                    [1.05 - way * 1.1, 0.05 + 0.10 * dice(seed, slot, 8), self.faults * (0.03 + 0.05 * out.dice)];
                out.snow += self.faults * 0.10;
            }
        }
        if self.blocks > 0.0 {
            let slot = (t / 0.9) as u32;
            if dice(seed, slot, 11) < self.blocks * 0.3 && t - slot as f32 * 0.9 < 0.16 {
                out.blocks = 0.35;
            }
        }
        if let Some(slide) = self.slide(t) {
            // The next one falls in, and the lamp shows its dust when it lands.
            let since = t - slide as f32 * self.hold.max(0.5);
            let left = self.hold.max(0.5) - since;
            if slide > 0 && since < 0.22 {
                out.shift[1] -= (1.0 - since / 0.22).powi(2);
            } else if left < 0.12 {
                out.shift[1] -= 1.0 - (left / 0.12).max(0.0);
            }
        }
        if m.begun && t < self.start.long() {
            self.start.shows(1.0 - t / self.start.long(), t, &mut out, true);
        }
        if let Some(e) = m.ends.filter(|_| self.end.long() > 0.0) {
            self.end.shows((e / self.end.long()).clamp(0.0, 1.0), t, &mut out, false);
        }
        out
    }
}

impl Rim {
    /// `away` is 1 at the rim of the film and 0 where the picture stands alone.
    fn shows(self, away: f32, t: f32, out: &mut Moved, first: bool) {
        match self {
            Self::None => {}
            Self::Leader => {
                // White at first, then the orange of light through the base.
                let white = ((away - 0.55) / 0.45).clamp(0.0, 1.0);
                out.wash = [1.0, 0.42 + 0.55 * white, 0.08 + 0.80 * white, away.powf(1.2).min(1.0)];
                out.gain *= 1.0 + away * 1.6;
                if away > 0.75 {
                    out.roll += (away - 0.75) * 1.7;
                }
            }
            Self::Tape => {
                let blue = if first { away > 0.62 } else { away > 0.55 };
                if blue {
                    out.wash = [0.03, 0.07, 0.72, 1.0];
                } else {
                    let k = away / 0.62;
                    out.snow = out.snow.max(k * 0.85);
                    out.roll += k * k * 1.4;
                    out.tear = [(t * 2.7).fract(), 0.22, 0.10 * k];
                }
            }
            Self::Tube => {
                if first {
                    out.gain *= (1.0 - away).powf(1.6);
                    out.roll += (away * 2.0 - 1.0).max(0.0) * 1.3;
                    out.trail = out.trail.max(0.8 * away);
                } else {
                    out.squeeze = (1.0 - away * 1.6).max(0.004);
                    out.gain *= if away < 0.8 { 1.0 + 2.5 * away } else { (1.0 - away) * 15.0 };
                }
            }
            Self::Digital => out.blocks = out.blocks.max(away.sqrt()),
            Self::Drop => out.shift[1] -= away * away,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(r: &Reel, time: f32, ends: Option<f32>) -> Moved {
        r.at(Moment { time, frame: (time * 18.0) as u32, begun: true, ends }, 7)
    }

    #[test]
    fn a_reel_without_anything_does_nothing() {
        let r = Reel::default();
        assert!(r.is_nothing() && at(&r, 0.0, None).is_still() && at(&r, 3.0, Some(0.1)).is_still());
    }

    #[test]
    fn it_is_the_same_each_time_and_another_with_other_dice() {
        let r = Reel { shake: 0.6, flicker: 0.4, faults: 0.5, ..Reel::default() };
        let m = Moment { time: 4.2, frame: 75, begun: false, ends: None };
        assert_eq!(r.at(m, 3), r.at(m, 3));
        assert_ne!(r.at(m, 3), r.at(m, 4));
        assert_ne!(r.at(m, 3), r.at(Moment { frame: 76, ..m }, 3));
    }

    #[test]
    fn shaking_never_shows_an_edge() {
        for (shake, hand) in [(1.0, 0.0), (0.0, 1.0)] {
            let r = Reel { shake, hand, ..Reel::default() };
            for i in 0..4000 {
                let m = r.at(Moment { time: i as f32 / 24.0, frame: i, begun: false, ends: None }, 5);
                // A missed hole is allowed to show the line between two pictures.
                if shake > 0.0 && m.shift[1] > 0.02 {
                    continue;
                }
                let room = (m.grow - 1.0) / 2.0 / m.grow;
                let lean = m.turn.abs() * 0.7;
                assert!(m.shift[0].abs() + lean <= room + 1e-4 && m.shift[1].abs() + lean <= room + 1e-4, "{i}: {m:?}");
            }
        }
    }

    #[test]
    fn a_reel_begins_and_ends_as_it_was() {
        for rim in [Rim::Leader, Rim::Tape, Rim::Tube, Rim::Digital, Rim::Drop] {
            let r = Reel { start: rim, end: rim, ..Reel::default() };
            assert!(!at(&r, 0.0, None).is_still(), "{rim:?} starts with something");
            assert!(at(&r, rim.long() + 0.01, None).is_still(), "{rim:?} is over");
            assert!(!at(&r, 9.0, Some(rim.long())).is_still(), "{rim:?} ends with something");
            let live = Moment { time: 0.0, ..Moment::default() };
            assert!(r.at(live, 1).is_still(), "nothing of it before the film begins");
        }
    }

    #[test]
    fn slides_stand_still_and_then_fall() {
        let r = Reel { hold: 4.0, ..Reel::default() };
        assert_eq!((r.slide(3.9), r.slide(4.1)), (Some(0), Some(1)));
        assert!(at(&r, 2.0, None).is_still());
        assert!(at(&r, 4.02, None).shift[1] < -0.5 && at(&r, 3.99, None).shift[1] < -0.5);
    }

    #[test]
    fn a_tape_is_torn_now_and_then() {
        let r = Reel { faults: 0.6, ..Reel::default() };
        let torn = (0..3000).filter(|i| at(&r, *i as f32 / 30.0, None).tear[2] > 0.0).count();
        assert!((60..900).contains(&torn), "{torn} of 3000");
    }
}
