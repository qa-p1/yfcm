use serde::{Deserialize, Serialize};

use super::{Hex, Tilt};
use crate::{
    Params,
    colour::{Rgb, to_lab, to_rgb},
};

/// What the film, the sensor or the tape does to a picture, and what time did to it. 0 is nothing, 1 is a lot.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Texture {
    /// In place of the grain of the camera.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub grain: Option<Grain>,
    #[serde(skip_serializing_if = "none")]
    pub halation: f32,
    #[serde(skip_serializing_if = "none")]
    pub bloom: f32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub mist: Option<Mist>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub leaks: Option<Leaks>,
    #[serde(skip_serializing_if = "none")]
    pub dust: f32,
    #[serde(skip_serializing_if = "none")]
    pub hair: f32,
    #[serde(skip_serializing_if = "none")]
    pub scratches: f32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub edges: Option<Edges>,
    /// Blacks that are only grey.
    #[serde(skip_serializing_if = "none")]
    pub fade: f32,
    /// Whites like old paper.
    #[serde(skip_serializing_if = "none")]
    pub yellow: f32,
    #[serde(skip_serializing_if = "none")]
    pub paper: f32,
    #[serde(skip_serializing_if = "none")]
    pub folds: f32,
    /// Years in the drawer after its date, up to 40.
    #[serde(skip_serializing_if = "none")]
    pub years: f32,
    /// Steps in the developer, from -2 to 3.
    #[serde(skip_serializing_if = "none")]
    pub push: f32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub digital: Option<Digital>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tape: Option<Tape>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub pixels: Option<Pixels>,
}

fn none(v: &f32) -> bool {
    *v == 0.0
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Grain {
    pub much: f32,
    pub size: f32,
    /// 0 is grey, 1 has spots of red, green and blue.
    pub colour: f32,
}
impl Default for Grain {
    fn default() -> Self {
        Self { much: 0.4, size: 0.3, colour: 0.25 }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum MistKind {
    /// Lights glow, blacks stay.
    #[default]
    Black,
    /// Everything gets softer and lighter.
    White,
    /// Only the glow.
    Glow,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Mist {
    pub kind: MistKind,
    /// 0.125, 0.25, 0.5 or 1, as these glasses are sold.
    pub step: f32,
}
impl Default for Mist {
    fn default() -> Self {
        Self { kind: MistKind::Black, step: 0.25 }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum LeakPlace {
    #[default]
    Any,
    Left,
    Right,
    Top,
    Bottom,
    Corner,
    /// Right through the picture.
    Across,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum LeakColour {
    #[default]
    Warm,
    Red,
    Pink,
    Gold,
    Blue,
    Rainbow,
}
impl LeakColour {
    /// The rim and the hot middle.
    pub fn light(self) -> [[f32; 3]; 2] {
        match self {
            Self::Warm => [[1.0, 0.20, 0.03], [1.0, 0.62, 0.22]],
            Self::Red => [[0.95, 0.05, 0.03], [1.0, 0.24, 0.10]],
            Self::Pink => [[0.95, 0.10, 0.38], [1.0, 0.52, 0.62]],
            Self::Gold => [[0.95, 0.46, 0.05], [1.0, 0.84, 0.42]],
            Self::Blue => [[0.10, 0.22, 0.95], [0.48, 0.74, 1.0]],
            Self::Rainbow => [[1.0, 0.16, 0.16], [1.0, 0.70, 0.30]],
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Leaks {
    pub much: f32,
    pub place: LeakPlace,
    pub colour: LeakColour,
}
impl Default for Leaks {
    fn default() -> Self {
        Self { much: 0.6, place: LeakPlace::Any, colour: LeakColour::Warm }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Edges {
    /// Below 0 lighter, above 0 darker.
    pub much: f32,
    /// 1 is a circle, 0 follows the shape of the picture.
    pub round: f32,
}
impl Default for Edges {
    fn default() -> Self {
        Self { much: 0.4, round: 0.0 }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Digital {
    #[serde(skip_serializing_if = "none")]
    pub noise: f32,
    /// Edges drawn too hard.
    #[serde(skip_serializing_if = "none")]
    pub hard: f32,
    #[serde(skip_serializing_if = "none")]
    pub blocks: f32,
    #[serde(skip_serializing_if = "none")]
    pub lines: f32,
    /// Pixels that are always on.
    #[serde(skip_serializing_if = "none")]
    pub dead: f32,
    /// Bright lines through lamps, from top to bottom.
    #[serde(skip_serializing_if = "none")]
    pub smear: f32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Tape {
    #[serde(skip_serializing_if = "none")]
    pub tracking: f32,
    #[serde(skip_serializing_if = "none")]
    pub dropouts: f32,
    /// Colour that runs to the side.
    #[serde(skip_serializing_if = "none")]
    pub run: f32,
    /// Torn lines at the bottom, where the heads change.
    #[serde(skip_serializing_if = "none")]
    pub head: f32,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Pixels {
    /// Pixels along the long side.
    pub across: f32,
    /// Nothing for all colours, or from 2 to 16 of them.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub palette: Vec<Hex>,
    /// Mixes two colours with a pattern of dots.
    pub dots: bool,
}
impl Default for Pixels {
    fn default() -> Self {
        Self { across: 200.0, palette: Vec::new(), dots: true }
    }
}

fn soft(a: f32, b: f32, v: f32) -> f32 {
    let t = ((v - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

impl Texture {
    /// What of it is a number that cameras have too.
    pub fn on(&self, p: &Params) -> Params {
        let mut p = p.clone();
        if self.grain.is_some() {
            p.grain = 0.0;
        }
        if self.push != 0.0 {
            p.ev += self.push.clamp(-2.0, 3.0) * 0.7;
        }
        if let Some(d) = self.digital {
            p.cn = p.cn.max(d.noise * 95.0);
            p.sharp = p.sharp.max(d.hard * 190.0);
        }
        if let Some(t) = self.tape {
            p.bleed = p.bleed.max(t.run * 100.0);
        }
        if let Some(x) = &self.pixels {
            p.px = x.across.clamp(16.0, 2000.0);
            p.hard = 1.0;
        }
        p
    }

    /// Grain that is drawn on the finished picture: how much, how large, how coloured.
    pub fn grain(&self) -> Option<Grain> {
        let more = self.push.clamp(0.0, 3.0) * 0.16 + self.years.clamp(0.0, 40.0) / 40.0 * 0.30;
        let g = self.grain.unwrap_or(Grain { much: 0.0, size: 0.32, colour: 0.3 });
        let much = g.much + more;
        (much > 0.0).then_some(Grain { much, size: g.size + self.push.clamp(0.0, 3.0) * 0.06, ..g })
    }

    /// What it does to a finished colour, or nothing. `dice` (0 to 1) says which way old film went.
    pub fn tone(&self, tilt: Option<Tilt>, dice: [f32; 2]) -> Option<impl Fn(Rgb) -> Rgb + use<>> {
        let push = self.push.clamp(-2.0, 3.0);
        let years = self.years.clamp(0.0, 40.0) / 40.0;
        let (fade, yellow) = (self.fade.clamp(0.0, 1.0), self.yellow.clamp(0.0, 1.0));
        let toy = tilt.is_some_and(|t| t.small);
        if push == 0.0 && years == 0.0 && fade == 0.0 && yellow == 0.0 && !toy {
            return None;
        }
        // Film loses its layers one after the other: most rolls go magenta or green, some brown.
        let turn = dice[0] * 1.9 - 0.75;
        let old = years.powf(0.8);
        let cast = [turn.cos() * 0.055 * old, (turn.sin() * 0.035 + 0.022) * old];
        Some(move |c: Rgb| {
            let [mut l, mut a, mut b] = to_lab(c);
            if push != 0.0 {
                // Pushed film gets steep, pulled film flat.
                let steep = push * 0.055;
                l += steep * ((l - 0.5) * std::f32::consts::TAU).sin();
                let s = 1.0 + push * 0.05;
                (a, b) = (a * s, b * s);
                b += push.max(0.0) * 0.006 * (1.0 - l);
            }
            if toy {
                l += 0.035 * ((l - 0.5) * std::f32::consts::TAU).sin();
                (a, b) = (a * 1.32, b * 1.32);
            }
            if old > 0.0 {
                let fog = (0.12 + 0.05 * dice[1]) * old;
                l = fog + l * (0.96 - fog * 0.75 - 0.05 * old);
                let keep = 1.0 - 0.42 * old;
                // The cast is strongest in the dark, where the fog is.
                let w = 1.0 - 0.55 * l;
                (a, b) = (a * keep + cast[0] * w, b * keep + cast[1] * w);
            }
            if fade > 0.0 {
                l = fade * 0.20 + l * (1.0 - fade * 0.24);
                let s = 1.0 - fade * 0.22 * (1.0 - soft(0.2, 0.7, l));
                (a, b) = (a * s, b * s);
            }
            if yellow > 0.0 {
                let w = yellow * soft(0.25, 1.0, l);
                l *= 1.0 - 0.055 * w;
                a += 0.004 * w;
                b += 0.062 * w + 0.012 * yellow * l;
            }
            to_rgb([l, a, b])
        })
    }
}
