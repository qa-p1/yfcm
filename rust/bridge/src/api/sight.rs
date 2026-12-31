//! What can be told about a photo without a person looking at it, and what a file says about itself.
use yfcm_engine::{Opened, open_photo, save, say, sight};

use crate::{
    develop::photo_of,
    native::{Seen, open_by_system},
};

/// See `Sight` in the engine. The colours are in the order of `sight_colours`.
#[derive(Default)]
pub struct SightOf {
    pub colours: Vec<f32>,
    pub light: f32,
    pub spread: f32,
    pub chroma: f32,
    pub sky: f32,
    pub edge: f32,
    pub sign: Vec<u8>,
    pub fields: Vec<u8>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn sight_colours() -> Vec<String> {
    yfcm_engine::COLOURS.iter().map(|c| (*c).to_owned()).collect()
}

/// Above this number `edge` says that nothing in the photo is sharp.
#[flutter_rust_bridge::frb(sync)]
pub fn sight_blurred() -> f32 {
    yfcm_engine::BLURRED
}

fn opened(path: &str) -> Option<Opened> {
    let data = std::fs::read(path).ok()?;
    match open_photo(&data).ok()? {
        Some(o) => Some(o),
        None => match open_by_system(path, 1600)? {
            Seen::Finished(o) => Some(o),
            Seen::Light(..) => None,
        },
    }
}

/// Looks at the finished picture, and at the original for what a look hides. An original that cannot be opened is left out.
pub fn sight_of(view: String, original: Option<String>) -> Result<SightOf, String> {
    let seen = opened(&view).ok_or("this photo cannot be opened")?;
    let first = original.filter(|o| *o != view).and_then(|o| opened(&o));
    let s = sight(&seen, first.as_ref());
    Ok(SightOf {
        colours: s.colours,
        light: s.light,
        spread: s.spread,
        chroma: s.chroma,
        sky: s.sky,
        edge: s.edge,
        sign: s.sign,
        fields: s.fields,
    })
}

/// Copies a JPEG with another place or without its data. The picture itself is not touched. False when it is no JPEG, and
/// then nothing is written.
pub fn photo_say(from: String, to: String, data: bool, place: Option<Vec<f64>>) -> Result<bool, String> {
    let bytes = std::fs::read(&from).map_err(|e| format!("the photo cannot be read: {e}"))?;
    let place = place.and_then(|p| <[f64; 2]>::try_from(p).ok());
    let Some(out) = say(&bytes, data, place) else { return Ok(false) };
    save(to.as_ref(), &out).map_err(|e| format!("the photo cannot be saved: {e}"))?;
    Ok(true)
}

/// Whether a photo opens to its end. Asked before an original is given up.
pub fn photo_whole(path: String) -> bool {
    photo_of(path.as_ref(), 0).is_ok()
}
