use serde::{Deserialize, Serialize};

use crate::{Params, look::Look};

/// Another camera on the same picture. Its numbers are kept here like those of the first one, so an old shot never
/// changes when a camera does.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Second {
    pub camera: String,
    #[serde(default)]
    pub p: Params,
    /// Colours taken from a photo, in place of the colours of the numbers.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub look: Option<Look>,
    /// How much of its own look it has, 0 to 1.
    #[serde(default = "all")]
    pub strength: f32,
    /// 0 is only the first camera, 1 only this one.
    #[serde(default = "half")]
    pub mix: f32,
}

fn all() -> f32 {
    1.0
}
fn half() -> f32 {
    0.5
}
