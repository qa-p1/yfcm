use std::fmt;

use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

use crate::{
    Camera, Exif, Params,
    look::Look,
    parts::{DateStamp, Depth, Edit, Flashed, Frame, Glass, Layers, Noted, Reel, Second, Texture, kindly},
};

/// 2 brought glass, texture, flash, stamp and frame, 3 brought layers, edits and a second camera, 4 brought
/// what moves in a film.
pub const RECIPE_VERSION: u32 = 4;

/// What was done to a shot. The original beside it is never changed, so this is all it takes to make the picture again.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Recipe {
    pub version: u32,
    /// Id of the camera, for the name and the shelf. The numbers are kept here too, so an old shot never changes
    /// when a camera does.
    pub camera: String,
    #[serde(default)]
    pub p: Params,
    /// Colours taken from a photo. They come in place of the colours of the numbers.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub look: Option<Look>,
    /// A `.cube` file inside of the folder of yfcm, in place of the colours of the numbers.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub table: Option<String>,
    /// 0 is no look, 1 is all of it.
    #[serde(default = "all", skip_serializing_if = "is_all")]
    pub strength: f32,
    #[serde(default)]
    pub flash: Flashed,
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub glass: Option<Glass>,
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub texture: Option<Texture>,
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub stamp: Option<DateStamp>,
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub frame: Option<Frame>,
    /// Another camera on the same picture, and how much of it.
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub second: Option<Second>,
    /// What was changed afterwards. It came with version 3.
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub edit: Option<Edit>,
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub layers: Option<Layers>,
    /// What a person wrote into the data of the photo.
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub data: Option<Noted>,
    /// What moves in a film. It came with version 4, and a photo does not look at it.
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub reel: Option<Reel>,
    /// How far away things are, and what is done with it.
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub depth: Option<Depth>,
    /// Everything that is thrown like dice comes from this number.
    pub seed: u32,
    /// What a newer yfcm wrote. It is kept, so opening a shot in an old one loses nothing.
    #[serde(flatten)]
    pub rest: Map<String, Value>,
}

fn all() -> f32 {
    1.0
}
fn is_all(v: &f32) -> bool {
    *v == 1.0
}

#[derive(Debug)]
pub enum RecipeError {
    /// Not a recipe at all.
    Broken(serde_json::Error),
}
impl fmt::Display for RecipeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let Self::Broken(e) = self;
        write!(f, "this recipe cannot be read: {e}")
    }
}
impl std::error::Error for RecipeError {}

impl Recipe {
    pub fn of(camera: &Camera, seed: u32) -> Self {
        Self {
            version: RECIPE_VERSION,
            camera: camera.id.clone(),
            p: camera.p.clone(),
            look: None,
            table: None,
            strength: 1.0,
            flash: Flashed::Word(camera.flash),
            glass: None,
            texture: None,
            stamp: None,
            frame: None,
            second: None,
            edit: None,
            layers: None,
            data: None,
            reel: None,
            depth: None,
            seed,
            rest: Map::new(),
        }
    }

    /// Reads any version there ever was. A newer one keeps its number and what this version does not know.
    pub fn read(json: &str) -> Result<Self, RecipeError> {
        let mut r: Self = serde_json::from_str(json).map_err(RecipeError::Broken)?;
        r.version = r.version.max(RECIPE_VERSION);
        Ok(r)
    }

    /// Puts the data of a photo into the words that asked for them.
    pub fn told(&mut self, facts: &Exif) {
        let light = facts.light();
        if let Some(d) = self.frame.as_mut().and_then(|f| f.data.as_mut()).filter(|d| d.facts) {
            if !light.is_empty() {
                d.right.clone_from(&light);
            }
            if let Some(t) = facts.taken.as_ref().filter(|t| d.under.is_empty() && t.len() >= 16 && t.is_ascii()) {
                d.under = format!("{}.{}.{} {}", &t[8..10], &t[5..7], &t[..4], &t[11..16]);
            }
        }
        if let Some(l) = self.stamp.as_mut().and_then(|s| s.line.as_mut()).filter(|l| l.facts && !light.is_empty()) {
            let words = l.text.trim();
            l.text = if words.is_empty() { light } else { format!("{words}  {light}") };
            // Once is enough.
            l.facts = false;
        }
    }

    pub fn write(&self) -> String {
        serde_json::to_string_pretty(self).unwrap_or_default()
    }
}
