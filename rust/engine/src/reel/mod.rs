//! Films that were cut: their frames, their sound, and photos shown as by a projector for slides.
mod compose;
mod sound;

pub use compose::{Composer, Lay};
pub use sound::{Held, Mixer, RATE, Reading, Samples, soft};
