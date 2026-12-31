//! Films that are cut: read, shown while they play, and written.
pub mod alive;
#[cfg(target_os = "android")]
mod android;
#[cfg(target_vendor = "apple")]
mod apple;
pub mod export;
pub mod leaf;
mod own;
pub mod player;
pub mod read;
pub mod slides;
mod speaker;
pub mod stage;
pub mod system;
mod tunes;
#[cfg(windows)]
mod windows;

/// A recipe that changes nothing.
pub const PLAIN: &str = r#"{"version":3,"camera":"none","strength":0,"seed":1}"#;
