//! What a camera is: its numbers, its colours, and the recipe of a shot. No graphics, no files.
mod camera;
pub mod colour;
mod cube;
pub mod cut;
mod exif;
pub mod look;
mod measure;
pub mod near;
pub mod own;
pub mod page;
mod params;
pub mod parts;
mod recipe;
mod sharp;
mod table;
mod usual;
pub mod zip;

pub use camera::{Aspect, Body, Camera, Flash, Front, Mode, Stamp, cameras};
pub use cube::{CubeError, read_cube, write_cube};
pub use exif::{Exif, read_exif, write_exif};
pub use measure::{Traits, measure, measure_by};
pub use params::Params;
pub use recipe::{RECIPE_VERSION, Recipe, RecipeError};
pub use sharp::sharpness;
pub use table::Table;
