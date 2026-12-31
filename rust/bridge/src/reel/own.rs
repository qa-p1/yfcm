//! Films that yfcm wrote on systems without a codec: each picture a JPEG, the sound plain.
use std::path::Path;

use yfcm_engine::reel::Samples;

use super::read::Frames;

/// Nothing when it is a film of another kind.
pub fn film(_path: &Path) -> Option<Result<Box<dyn Frames>, String>> {
    None
}

pub fn sound(_path: &Path) -> Option<Box<dyn Samples>> {
    None
}
