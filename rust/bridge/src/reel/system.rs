//! Which code opens a film on this system.
use std::path::Path;

use yfcm_engine::reel::Samples;

use super::read::Frames;

/// What a person reads when a film is of a kind that this device does not know.
pub const STRANGE: &str = "strange";

pub fn film(_path: &Path) -> Result<Box<dyn Frames>, String> {
    Err(STRANGE.into())
}

pub fn sound(_path: &Path) -> Option<Box<dyn Samples>> {
    None
}
