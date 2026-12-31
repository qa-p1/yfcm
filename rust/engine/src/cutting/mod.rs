//! Films that were cut: their frames, their sound, and photos shown as by a projector for slides.
mod compose;
mod slides;
mod sound;

pub use compose::{Composer, Lay};
pub use slides::{Projector, Rattle, Standing, read, standing};
pub use sound::{Held, Mixer, RATE, Reading, Samples, Voice, Voices, soft};
