use yfcm_core::Recipe;
use yfcm_engine::{Layer, STICKERS, Sheet, sticker_picture};

use crate::{api::photo::Small, rooms};

/// A place for a picture in its frame, in parts of the width and height of the whole.
pub struct Hole {
    pub left: f64,
    pub top: f64,
    pub wide: f64,
    pub high: f64,
}

/// How large a frame is around a picture.
pub struct FrameShape {
    /// Width to height of the whole.
    pub ratio: f64,
    pub holes: Vec<Hole>,
}

fn sheet(recipe: &str) -> Option<Sheet> {
    Some(Sheet::of(&Recipe::read(recipe).ok()?)?.load(&rooms::home()))
}

/// The frame of a recipe around a picture of `ratio`. `None` when it has none.
pub fn frame_shape(recipe: String, ratio: f64) -> Option<FrameShape> {
    let l = sheet(&recipe)?.layout(ratio as f32);
    let high = 1.0 / l.ratio;
    let holes = (l.gates.iter())
        .map(|g| Hole { left: g.x.into(), top: (g.y / high).into(), wide: g.w.into(), high: (g.h / high).into() })
        .collect();
    Some(FrameShape { ratio: l.ratio.into(), holes })
}

fn small(l: Layer) -> Small {
    Small { wide: l.wide, high: l.high, rgba: l.rgba }
}

/// The paper alone, `wide` pixels across, with its holes open. Its colours are multiplied by how much there is of them.
pub fn frame_paper(recipe: String, ratio: f64, wide: u32) -> Option<Small> {
    Some(small(sheet(&recipe)?.layer(ratio as f32, wide.clamp(16, 4096), None)))
}

/// The names of the stickers that are drawn here.
#[flutter_rust_bridge::frb(sync)]
pub fn sticker_names() -> Vec<String> {
    STICKERS.iter().map(|n| (*n).to_owned()).collect()
}

pub fn sticker(name: String, side: u32) -> Option<Small> {
    sticker_picture(&name, side.clamp(16, 1024)).map(small)
}
