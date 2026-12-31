use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::{Mix, Planes};

/// How the pictures are packed.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    /// What this system does best.
    #[default]
    Usual,
    /// Each picture alone. Every system reads it, and it takes much room.
    Jpeg,
    Avc,
    Hevc,
    /// HEVC with 10 bits, for light that was stored as a logarithm.
    Hevc10,
    ProRes,
}
impl Kind {
    pub fn name(self) -> &'static str {
        match self {
            Self::Usual => "usual",
            Self::Jpeg => "jpeg",
            Self::Avc => "avc",
            Self::Hevc => "hevc",
            Self::Hevc10 => "hevc10",
            Self::ProRes => "prores",
        }
    }
    pub fn of(name: &str) -> Self {
        [Self::Jpeg, Self::Avc, Self::Hevc, Self::Hevc10, Self::ProRes]
            .into_iter()
            .find(|k| k.name() == name)
            .unwrap_or_default()
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Sound {
    /// Numbers in a second for each channel.
    pub rate: u32,
    pub channels: u16,
}

/// What ties the film of a live photo to its photo.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct LiveMark {
    /// The same in both files.
    pub id: String,
    /// The second in the film that the photo shows.
    pub still: f64,
}

/// What a film is before its first picture. As JSON it goes to the code of the system too.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Spec {
    pub wide: u32,
    pub high: u32,
    /// Pictures in a second. Times that are given with the pictures count, this only helps the packing.
    pub fps: f64,
    pub kind: Kind,
    /// Millions of bits in a second. 0 is what suits the size.
    pub mbit: f32,
    pub sound: Option<Sound>,
    /// Quarters clockwise that bring the pictures upright. The file only says so, the pictures lie as they came.
    pub quarters: u8,
    /// `2026-12-30T20:15:00+05:30`.
    pub taken: String,
    /// Latitude, longitude.
    pub place: Option<(f64, f64)>,
    /// The name of the look, or of the device.
    pub camera: String,
    pub live: Option<LiveMark>,
    /// Frames since midnight or since zero, for the first picture.
    pub timecode: Option<u32>,
}
impl Default for Spec {
    fn default() -> Self {
        Self {
            wide: 1920,
            high: 1080,
            fps: 30.0,
            kind: Kind::Usual,
            mbit: 0.0,
            sound: None,
            quarters: 0,
            taken: String::new(),
            place: None,
            camera: String::new(),
            live: None,
            timecode: None,
        }
    }
}
impl Spec {
    /// Millions of bits in a second that look good at this size and speed.
    pub fn usual_mbit(&self) -> f32 {
        let pixels = f64::from(self.wide) * f64::from(self.high);
        // More pictures in a second look more alike, so they need less than their number.
        let speed = (self.fps.max(1.0) / 30.0).powf(0.6);
        let each = match self.kind {
            Kind::Hevc | Kind::Hevc10 => 0.12,
            // Each picture alone, whatever the one before was.
            Kind::Jpeg => return (pixels * self.fps * 1.9 / 1e6) as f32,
            Kind::ProRes => return (pixels * self.fps * 3.5 / 1e6) as f32,
            _ => 0.19,
        };
        (pixels * 30.0 * each * speed / 1e6).max(1.0) as f32
    }
    pub fn mbit(&self) -> f32 {
        if self.mbit > 0.0 { self.mbit } else { self.usual_mbit() }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum FilmError {
    /// The disk has no room. What was written until now can be kept.
    Full,
    /// The file cannot be read as a film.
    Unknown(String),
    Failed(String),
}
impl std::fmt::Display for FilmError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Full => write!(f, "full"),
            Self::Unknown(w) | Self::Failed(w) => write!(f, "{w}"),
        }
    }
}
impl std::error::Error for FilmError {}
impl From<std::io::Error> for FilmError {
    fn from(e: std::io::Error) -> Self {
        match e.kind() {
            std::io::ErrorKind::StorageFull | std::io::ErrorKind::QuotaExceeded => Self::Full,
            _ => Self::Failed(e.to_string()),
        }
    }
}

/// What came out.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Written {
    pub frames: u32,
    pub seconds: f64,
    pub bytes: u64,
}

/// One film on its way to the disk. It is written under another name ([`part`]) and gets its own at the end, so a film with
/// its right name is always whole.
pub trait FilmWriter: Send {
    /// How the colours of its pictures have to be mixed.
    fn mix(&self) -> Mix;
    /// The next picture, `time` seconds after the first one. Times only go up.
    fn frame(&mut self, picture: &Planes<'_>, time: f64) -> Result<(), FilmError>;
    /// The next sound, one after the other without gaps, channels beside each other, from -1 to 1.
    fn sound(&mut self, samples: &[f32]) -> Result<(), FilmError>;
    /// The end. When it fails, what was written stays under the other name, and [`crate::settle`] makes a film of it.
    fn end(self: Box<Self>) -> Result<Written, FilmError>;
}

/// The name of a film while it is written.
pub fn part(path: &Path) -> PathBuf {
    let mut p = path.as_os_str().to_owned();
    p.push(".part");
    p.into()
}
