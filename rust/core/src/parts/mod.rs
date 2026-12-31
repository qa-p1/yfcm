//! What a person puts on a shot on top of its camera: glass in front of the lens, what is wrong with the film, the light
//! of a flash, the date, and the paper around it. Each part is one word of the recipe. A part that is not there does
//! nothing, and a number that is not there is the usual one.
mod depth;
pub mod edit;
mod frame;
mod glass;
mod layers;
mod noted;
mod reel;
mod second;
mod stamp;
mod texture;

use serde::{Deserialize, Deserializer, Serialize, Serializer, de::DeserializeOwned};

pub use depth::{Blades, Depth, Mark, Marks};
pub use edit::{Crop, Edit};
pub use frame::{Data, Fill, Frame, Hold, Kind, Pattern, Shape, Sticker, Stroke, Typeface, Words};
pub use glass::{Bend, Cine, Glass, Graded, Mirrors, Prism, PrismKind, Star, Tilt, TiltKind, Tint};
pub use layers::{Held, Join, Layers, Place, Way};
pub use noted::Noted;
pub use reel::{Moment, Moved, Reel, Rim};
pub use second::Second;
pub use stamp::{Corner, DateStamp, Line, Side, When, Written};
pub use texture::{Digital, Edges, Grain, LeakColour, LeakPlace, Leaks, Mist, MistKind, Pixels, Tape, Texture};

use crate::Flash;

/// A colour of the screen, written as `#rrggbb`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Hex(pub [u8; 3]);
impl Hex {
    pub const WHITE: Self = Self([255; 3]);
    pub const BLACK: Self = Self([0; 3]);

    pub fn read(s: &str) -> Option<Self> {
        let s = s.strip_prefix('#')?;
        if s.len() != 6 || !s.is_ascii() {
            return None;
        }
        let part = |i: usize| u8::from_str_radix(&s[i..i + 2], 16).ok();
        Some(Self([part(0)?, part(2)?, part(4)?]))
    }

    /// 0 to 1.
    pub fn part(self) -> [f32; 3] {
        self.0.map(|v| f32::from(v) / 255.0)
    }

    /// As light.
    pub fn light(self) -> [f32; 3] {
        self.part().map(crate::colour::to_linear)
    }
}
impl Serialize for Hex {
    fn serialize<S: Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        let [r, g, b] = self.0;
        s.serialize_str(&format!("#{r:02x}{g:02x}{b:02x}"))
    }
}
impl<'de> Deserialize<'de> for Hex {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        let s = String::deserialize(d)?;
        Self::read(&s).ok_or_else(|| serde::de::Error::custom(format!("\"{s}\" is not a colour")))
    }
}

/// Reads a part. One that a newer yfcm wrote in another way counts as not there: the shot still opens.
pub(crate) fn kindly<'de, D: Deserializer<'de>, T: DeserializeOwned>(d: D) -> Result<Option<T>, D::Error> {
    let v = serde_json::Value::deserialize(d)?;
    Ok(serde_json::from_value(v).ok())
}

/// The seven coloured glasses for a flash, and none.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Gel {
    #[default]
    White,
    Red,
    Orange,
    Yellow,
    Green,
    Blue,
    Violet,
    Pink,
}
impl Gel {
    /// What comes through, as light. A real gel lets a little of everything through.
    pub fn light(self) -> [f32; 3] {
        match self {
            Self::White => [1.0, 1.0, 1.0],
            Self::Red => [1.55, 0.16, 0.12],
            Self::Orange => [1.45, 0.58, 0.10],
            Self::Yellow => [1.25, 1.02, 0.12],
            Self::Green => [0.22, 1.35, 0.30],
            Self::Blue => [0.14, 0.42, 1.75],
            Self::Violet => [0.72, 0.20, 1.65],
            Self::Pink => [1.50, 0.34, 0.95],
        }
    }
}

/// How the light of a flash lies on a picture.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct FlashLight {
    /// `hard` is a small lamp close to the lens, `soft` a wide one. The others have their own shape.
    pub kind: Flash,
    pub colour: Gel,
    /// The right half has another colour.
    pub second: Option<Gel>,
    pub much: f32,
}
impl Default for FlashLight {
    fn default() -> Self {
        Self { kind: Flash::Hard, colour: Gel::White, second: None, much: 1.0 }
    }
}

/// The flash in a recipe: the word of a camera, which says only what kind it has, or its light on the picture.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum Flashed {
    Word(Flash),
    Light(FlashLight),
    /// Something of a newer yfcm. It is kept and does nothing.
    Other(serde_json::Value),
}
impl Default for Flashed {
    fn default() -> Self {
        Self::Word(Flash::None)
    }
}
impl Flashed {
    pub fn light(&self) -> Option<&FlashLight> {
        match self {
            Self::Light(l) if l.kind != Flash::None && l.much > 0.0 => Some(l),
            _ => None,
        }
    }
}
