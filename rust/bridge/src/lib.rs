//! What Dart sees (`api`) and what the camera code of each system calls (`native`). Nothing is decided here.
pub mod api;
#[allow(clippy::undocumented_unsafe_blocks, clippy::unwrap_used, clippy::expect_used)]
mod frb_generated;
pub mod native;
mod rooms;
