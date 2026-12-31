use serde::{Deserialize, Serialize};

/// What several originals of one shot become.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Join {
    /// One on top of the other: a double exposure.
    #[default]
    Mix,
    /// Each in a place of its own: a half frame, four in one, a sheet. The frame says where.
    Places,
    /// The same place, and what moved in it seen in each.
    Clone,
    /// A long picture from many that lie side by side.
    Wide,
    /// Views from side to side. They move when one after the other is shown.
    Wiggle,
    /// The same picture with more and with less light.
    Bracket,
    /// The same picture with the lens at other distances.
    Focus,
}

/// Five ways to put light on light.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Way {
    /// As on film: light is added, and the exposures share it.
    #[default]
    Film,
    Screen,
    Lighten,
    Darken,
    Average,
}

/// Where a picture lies on the whole, and how strong it is.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Place {
    /// From the middle, in parts of the width and the height.
    #[serde(skip_serializing_if = "zero")]
    pub x: f32,
    #[serde(skip_serializing_if = "zero")]
    pub y: f32,
    /// 1 fills the whole.
    #[serde(skip_serializing_if = "one")]
    pub size: f32,
    /// Degrees clockwise.
    #[serde(skip_serializing_if = "zero")]
    pub turn: f32,
    /// 0 is nothing of it, 1 is all, 2 is twice its light.
    #[serde(skip_serializing_if = "one")]
    pub much: f32,
}
impl Default for Place {
    fn default() -> Self {
        Self { x: 0.0, y: 0.0, size: 1.0, turn: 0.0, much: 1.0 }
    }
}

/// One more original.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Held {
    /// A file beside the original, or with a `/` one inside of the home of yfcm.
    pub file: String,
    #[serde(flatten)]
    pub place: Place,
    /// Zoom that was left to the engine when it was taken. 0 is none.
    #[serde(skip_serializing_if = "zero")]
    pub cut: f32,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub mirror: bool,
    /// For `bracket`: steps of light more than the first one got.
    #[serde(skip_serializing_if = "zero")]
    pub ev: f32,
}

/// The other originals of a shot, and how they are put together. The first is always the original itself.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Layers {
    pub kind: Join,
    #[serde(skip_serializing_if = "usual")]
    pub way: Way,
    /// The place of the original itself.
    #[serde(skip_serializing_if = "usual")]
    pub own: Place,
    pub pictures: Vec<Held>,
    /// For `wiggle`: the point that stands still, 0 to 1 in the first view.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub at: Option<[f32; 2]>,
    /// For `wiggle`: views in a second.
    #[serde(skip_serializing_if = "zero")]
    pub pace: f32,
    /// For `wiggle`: starts again from the first view in place of going back.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub round: bool,
    /// For `wide`: it was pulled upwards.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub upright: bool,
    /// For `wide`: focal length of the lens in parts of the long side of a picture. 0 finds out by itself.
    #[serde(skip_serializing_if = "zero")]
    pub focal: f32,
}
impl Default for Layers {
    fn default() -> Self {
        Self {
            kind: Join::Mix,
            way: Way::Film,
            own: Place::default(),
            pictures: Vec::new(),
            at: None,
            pace: 0.0,
            round: false,
            upright: false,
            focal: 0.0,
        }
    }
}
impl Layers {
    /// More than this would only be grey.
    pub const MOST: usize = 9;

    /// The pictures that count: a double exposure has up to nine with the first, a long picture as many as it needs.
    pub fn held(&self) -> &[Held] {
        let most = match self.kind {
            Join::Mix | Join::Places | Join::Clone | Join::Bracket => Self::MOST - 1,
            Join::Focus => 40,
            Join::Wide | Join::Wiggle => 400,
        };
        &self.pictures[..self.pictures.len().min(most)]
    }

    /// Whether anything would be different without it.
    pub fn works(&self) -> bool {
        !self.pictures.is_empty() || (self.kind == Join::Mix && self.own != Place::default())
    }

    /// Whether the originals become one before the camera develops them.
    pub fn joins(&self) -> bool {
        self.works() && matches!(self.kind, Join::Mix | Join::Clone | Join::Wide | Join::Bracket | Join::Focus)
    }
}

fn zero(v: &f32) -> bool {
    *v == 0.0
}
fn one(v: &f32) -> bool {
    *v == 1.0
}
fn usual<T: Default + PartialEq>(v: &T) -> bool {
    *v == T::default()
}
