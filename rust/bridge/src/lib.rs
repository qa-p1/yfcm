//! What Dart sees (`api`) and what the camera code of each system calls (`native`). Nothing is decided here.
pub mod api;
mod cut;
mod develop;
#[allow(clippy::undocumented_unsafe_blocks, clippy::unwrap_used, clippy::expect_used)]
mod frb_generated;
pub mod native;
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
mod planes;
mod rooms;
#[cfg(target_os = "android")]
mod screen;
mod watch;
