use std::fmt;

use serde::{Deserialize, Serialize};

use crate::Params;

/// How a camera looks from outside: shape, material, two colours, and what must be recognisable.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(from = "(String, String, String, String, String)", into = "(String, String, String, String, String)")]
pub struct Body {
    pub shape: String,
    pub material: String,
    pub main: String,
    pub second: String,
    pub special: String,
}
type BodyLine = (String, String, String, String, String);
impl From<BodyLine> for Body {
    fn from((shape, material, main, second, special): BodyLine) -> Self {
        Self { shape, material, main, second, special }
    }
}
impl From<Body> for BodyLine {
    fn from(b: Body) -> Self {
        (b.shape, b.material, b.main, b.second, b.special)
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Flash {
    #[default]
    None,
    Hard,
    Soft,
    Colour,
    Screen,
    Lamp,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Stamp {
    Orange,
    White,
    Green,
    Pink,
    Tape,
}

/// What is in front of the lens.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Front {
    Prism,
    Star,
}

/// How a camera makes its picture when it is not one press, one picture.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Mode {
    Wiggle,
    Sweep,
    #[serde(rename = "four in one")]
    FourInOne,
    Long,
    Double,
    Slides,
}

/// Width to height, and how many pictures stand beside each other.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(try_from = "String", into = "String")]
pub struct Aspect {
    pub wide: f32,
    pub high: f32,
    pub count: u8,
}
impl Aspect {
    pub fn ratio(self) -> f32 {
        self.wide * f32::from(self.count) / self.high
    }
}
impl TryFrom<String> for Aspect {
    type Error = String;
    fn try_from(s: String) -> Result<Self, String> {
        let wrong = || format!("\"{s}\" is not a shape");
        let (count, rest) = match s.split_once("x ") {
            Some((n, rest)) => (n.parse().map_err(|_| wrong())?, rest),
            None => (1, s.as_str()),
        };
        let (wide, high) = rest.split_once(':').unwrap_or((rest, "1"));
        let (wide, high): (f32, f32) = (wide.parse().map_err(|_| wrong())?, high.parse().map_err(|_| wrong())?);
        if wide > 0.0 && high > 0.0 && wide.is_finite() && high.is_finite() && count > 0 {
            Ok(Self { wide, high, count })
        } else {
            Err(wrong())
        }
    }
}
impl From<Aspect> for String {
    fn from(a: Aspect) -> Self {
        a.to_string()
    }
}
impl fmt::Display for Aspect {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        if self.count > 1 {
            write!(f, "{}x ", self.count)?;
        }
        if self.high == 1.0 && self.wide.fract() != 0.0 {
            write!(f, "{}", self.wide)
        } else {
            write!(f, "{}:{}", self.wide, self.high)
        }
    }
}

/// One line of `assets/cameras.jsonl`.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Camera {
    pub id: String,
    pub name: String,
    pub group: String,
    pub year: u16,
    pub note: String,
    /// What else a person may look for, for the search of the shelf.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub words: String,
    /// The sample pictures that suit it, the best one first.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub seen: Vec<String>,
    pub body: Body,
    #[serde(default)]
    pub p: Params,
    #[serde(default)]
    pub flash: Flash,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub stamp: Option<Stamp>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub lens: Option<Front>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mode: Option<Mode>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub fps: Option<f32>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub aspect: Option<Aspect>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub frame: Option<String>,
    /// What moves when it films.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub reel: Option<crate::parts::Reel>,
}

/// Reads a file of cameras. The error names the line.
pub fn cameras(lines: &str) -> Result<Vec<Camera>, String> {
    lines
        .lines()
        .enumerate()
        .filter(|(_, l)| !l.trim().is_empty())
        .map(|(i, l)| serde_json::from_str(l).map_err(|e| format!("line {}: {e}", i + 1)))
        .collect()
}
