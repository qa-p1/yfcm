//! How far away everything is, and what that is good for: blur, another ground behind somebody, the light of a flash.
use serde::{Deserialize, Serialize};

use super::{Hex, kindly};

/// The shape that a point of light has when it is out of focus.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Blades {
    #[default]
    Round,
    Six,
    Eight,
    Heart,
    Star,
    /// Round in the middle and narrower to the corners.
    Cat,
    /// The blur turns around the middle.
    Swirl,
}

/// A line that was drawn over somebody, or beside them.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Mark {
    /// x, y, x, y, parts of the upright negative.
    pub points: Vec<f32>,
    /// Radius in parts of its long side.
    pub size: f32,
    /// It says "this is far away", and not "this is near".
    pub away: bool,
}

/// What a person said about near and far. The file is made of this and of what the camera knew.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Marks {
    /// Middle, half width and half height of an oval around somebody.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub oval: Option<[f32; 4]>,
    /// Where the ground ends: 0 is the upper edge, 1 the lower one. Without it everything behind is equally far.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub ground: Option<f32>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub lines: Vec<Mark>,
}
impl Marks {
    pub fn is_empty(&self) -> bool {
        self.oval.is_none() && self.ground.is_none() && self.lines.is_empty()
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Depth {
    /// A grey PNG in which near is white, upright as the person saw the picture, named from the home of yfcm. The live
    /// picture has none and uses what the camera sees.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub file: Option<String>,
    /// What the camera knew, before a person corrected it, and their marks. Only the editor needs both.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub base: Option<String>,
    #[serde(deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub marks: Option<Marks>,
    /// From 1.2 (much blur) to 16. Without it everything stays sharp.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub f: Option<f32>,
    /// What is sharp: a place in the upright negative.
    pub x: f32,
    pub y: f32,
    /// Nobody was tapped: what stands in front near the middle is sharp.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub auto: bool,
    pub shape: Blades,
    /// What is behind it: darker, without colour, or in another one. From 0 to 1.
    pub darker: f32,
    pub grey: f32,
    #[serde(deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub colour: Option<Hex>,
    /// How much of that colour.
    pub much: f32,
    /// How quickly light gets less with the distance, as it does with a flash. From 0 to 1.
    pub fall: f32,
}
impl Default for Depth {
    fn default() -> Self {
        Self {
            file: None,
            base: None,
            marks: None,
            f: None,
            x: 0.5,
            y: 0.5,
            auto: false,
            shape: Blades::Round,
            darker: 0.0,
            grey: 0.0,
            colour: None,
            much: 1.0,
            fall: 0.0,
        }
    }
}
impl Depth {
    /// The radius of the blur of something as far away as can be, in parts of the long side of the picture.
    pub fn blur(&self) -> f32 {
        match self.f {
            Some(f) if f.is_finite() => 0.030 * 1.2 / f.clamp(1.2, 22.0),
            _ => 0.0,
        }
    }

    /// Whether the ground behind is changed.
    pub fn behind(&self) -> bool {
        self.darker > 0.0 || self.grey > 0.0 || (self.colour.is_some() && self.much > 0.0)
    }

    pub fn does(&self) -> bool {
        self.f.is_some() || self.behind() || self.fall > 0.0
    }
}
