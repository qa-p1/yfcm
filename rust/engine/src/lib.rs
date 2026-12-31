//! Makes pictures out of light: the live picture, the photo, the film, the thumbnails and the samples, with one set of
//! shaders on all systems.
//!
//! [`Engine`] owns the graphics card. A [`Source`] is light from a camera or a file, a [`Look`] is a camera ready to use,
//! a [`Shot`] says how large and with which dice. The same steps run for a tile of a large photo and for a live frame.
mod compose;
pub mod cutting;
pub mod deep;
mod draw;
mod edit;
mod extras;
mod fake;
mod files;
mod find;
mod gpu;
mod hdr;
pub mod join;
mod lines;
mod live;
pub mod long;
mod look;
mod picture;
mod plan;
mod play;
mod reel;
mod room;
mod scope;
pub mod show;
mod sight;
mod source;

pub use compose::{Around, inside, pair};
pub use draw::{
    Cutout, Gate, Layer, Layout, Part, Room, STICKERS, Sheet, Shown, film_gates, layout, page_layer, page_picture,
    shown, sticker_picture, wanted,
};
pub use edit::Grey;
pub use fake::{FAKE_ISO, FAKE_SHUTTER, Fake, FakeSettings, Hand, Metered};
pub use files::{
    JpegPlane, Opened, Paper, Printed, Raw, Space, gif, in_space, is_light_file, jpeg, jpeg_exif, jpeg_in, jpeg_planes,
    jpeg_size, light_file, open_photo, open_raw, pdf, photo_size, png, save, say, tiff,
};
pub use find::{cover, level, sky};
pub use gpu::{EngineError, Gpu};
pub use half::f16;
pub use hdr::{Light, read_hdr};
pub use lines::lines;
pub use live::{Frame, GLANCE, Live, LiveSettings, Way};
pub use look::Look;
pub use picture::{Picture, Pixels};
pub use plan::{Negative, Shot, View};
pub use play::Play;
pub use reel::{FileMix, Files, Grab, Inset, Screen, StageSettings};
pub use room::{Beside, Engine};
pub use scope::{Loupe, Marker, Marks, SCOPE_ACROSS, SCOPE_LEVELS, Scope, Scopes};
pub use sight::{BLURRED, COLOURS, Sight, sight};
pub use source::{Curve, Matrix, Mix, Plane, Planes, Source, measure_curve};
pub use wgpu;
