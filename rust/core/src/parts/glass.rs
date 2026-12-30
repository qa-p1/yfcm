use serde::{Deserialize, Serialize};

use super::Hex;

/// Glass in front of the lens. Everything here happens to light, before the film.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Glass {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub fish: Option<Bend>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub star: Option<Star>,
    /// Glitter on small lights.
    #[serde(skip_serializing_if = "none")]
    pub sparkle: f32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub prism: Option<Prism>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub mirrors: Option<Mirrors>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tilt: Option<Tilt>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub colour: Option<Tint>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub graded: Option<Graded>,
    #[serde(skip_serializing_if = "none")]
    pub polar: f32,
    #[serde(skip_serializing_if = "none")]
    pub swirl: f32,
    #[serde(skip_serializing_if = "none")]
    pub bubbles: f32,
    #[serde(skip_serializing_if = "none")]
    pub portrait: f32,
    #[serde(skip_serializing_if = "none")]
    pub dream: f32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub cine: Option<Cine>,
    /// A real front lens pressed the picture together by this much along its long side. 1 is none.
    #[serde(skip_serializing_if = "one")]
    pub unsqueeze: f32,
}

fn none(v: &f32) -> bool {
    *v == 0.0
}
fn one(v: &f32) -> bool {
    *v == 1.0 || *v == 0.0
}

/// A lens that bends straight lines.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Bend {
    /// 0 is slight, 1 extreme.
    pub much: f32,
    /// A round picture in the dark, not one that fills the frame.
    pub round: bool,
}
impl Default for Bend {
    fn default() -> Self {
        Self { much: 0.5, round: false }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Star {
    /// 4, 6 or 8.
    pub rays: u8,
    pub long: f32,
    /// Degrees.
    pub angle: f32,
    pub much: f32,
}
impl Default for Star {
    fn default() -> Self {
        Self { rays: 4, long: 0.5, angle: 45.0, much: 0.7 }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum PrismKind {
    /// Ghosts of the picture beside itself.
    #[default]
    Double,
    /// A band of rainbow light across it.
    Rainbow,
    /// An edge of glass cuts the picture and moves one side.
    Split,
    /// Many small faces around the middle.
    Facets,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Prism {
    pub kind: PrismKind,
    /// Where it is, 0 to 1 across and down.
    pub x: f32,
    pub y: f32,
    pub angle: f32,
    pub much: f32,
}
impl Default for Prism {
    fn default() -> Self {
        Self { kind: PrismKind::Double, x: 0.5, y: 0.5, angle: 20.0, much: 0.6 }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Mirrors {
    /// 3 to 12.
    pub count: u8,
    pub x: f32,
    pub y: f32,
    pub angle: f32,
}
impl Default for Mirrors {
    fn default() -> Self {
        Self { count: 6, x: 0.5, y: 0.5, angle: 0.0 }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum TiltKind {
    #[default]
    Line,
    Circle,
}

/// Only a line or a circle is sharp.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Tilt {
    pub kind: TiltKind,
    pub x: f32,
    pub y: f32,
    /// Half of what is sharp, in parts of the width.
    pub wide: f32,
    pub angle: f32,
    pub much: f32,
    /// Stronger colours, so that the world looks like a toy.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub small: bool,
}
impl Default for Tilt {
    fn default() -> Self {
        Self { kind: TiltKind::Line, x: 0.5, y: 0.55, wide: 0.16, angle: 0.0, much: 0.6, small: false }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Tint {
    pub colour: Hex,
    pub much: f32,
}
impl Default for Tint {
    fn default() -> Self {
        Self { colour: Hex([0xff, 0xc2, 0x1a]), much: 0.8 }
    }
}
impl Tint {
    /// What it lets through. Grey keeps its brightness, as with a meter behind the glass.
    pub fn light(&self) -> [f32; 3] {
        let c = self.colour.light();
        // No glass is so dense that nothing of a colour comes through.
        let c = c.map(|v| 1.0 + (v.max(0.03) - 1.0) * self.much.clamp(0.0, 1.0));
        let bright = c[0] * 0.2126 + c[1] * 0.7152 + c[2] * 0.0722;
        // Not all of it: a red glass makes a day darker.
        c.map(|v| v / bright.powf(0.8))
    }
}

/// Glass that is coloured or grey on one side only, for skies.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Graded {
    pub colour: Hex,
    pub much: f32,
    /// Where the change is, from top to bottom.
    pub at: f32,
    /// How soft it is.
    pub edge: f32,
    pub angle: f32,
}
impl Default for Graded {
    fn default() -> Self {
        Self { colour: Hex([0x3a, 0x62, 0xa8]), much: 0.7, at: 0.45, edge: 0.35, angle: 0.0 }
    }
}

/// The look of a wide film lens.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Cine {
    /// Lights as upright ovals.
    pub ovals: f32,
    /// Blue lines through lamps.
    pub streaks: f32,
    pub colour: Hex,
}
impl Default for Cine {
    fn default() -> Self {
        Self { ovals: 0.5, streaks: 0.5, colour: Hex([0x4a, 0x7d, 0xff]) }
    }
}

impl Glass {
    /// By how much a real front lens has to be stretched again.
    pub fn stretch(&self) -> f32 {
        if self.unsqueeze > 0.0 { self.unsqueeze.clamp(1.0, 2.5) } else { 1.0 }
    }
}
