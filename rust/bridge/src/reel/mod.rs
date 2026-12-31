//! Films that are cut: read, shown while they play, and written.
#[cfg(target_os = "android")]
mod android;
#[cfg(target_vendor = "apple")]
mod apple;
mod own;
pub mod read;
mod system;
mod tunes;
#[cfg(windows)]
mod windows;
