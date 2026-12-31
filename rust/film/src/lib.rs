//! Films as files, and their sound. Pictures come in as brightness and colour (NV12) and go out into a film that is good
//! up to its last second at any moment, also when the app is killed.
//!
//! [`FilmWriter`] is what every way of writing has in common. [`Jpegs`] is our own one for systems without a codec that is
//! free of trouble. The codecs of the other systems stand behind the same trait in the bridge.
mod ears;
mod jpegs;
mod motion;
mod mp4;
mod nal;
mod packed;
mod planes;
mod ramp;
mod read;
mod spec;
mod voice;

pub use ears::{Ears, Fit, Hearing, Levels};
pub use jpegs::{Jpegs, frame_jpeg, jpeg_frame};
pub use motion::motion_photo;
pub use mp4::{Mp4, Sample, Track, TrackKind};
pub use nal::{avcc, hvcc, lengths};
pub use packed::Packed;
pub use planes::{Lies, Mix, Nv12, Planes, from_rgba, to_rgba};
pub use ramp::{Ramp, Times, slowed, stretched};
pub use read::{Film, FilmTrack, settle};
pub use spec::{FilmError, FilmWriter, Kind, LiveMark, Sound, Spec, Written, part};
pub use voice::{Voice, Voicing};
