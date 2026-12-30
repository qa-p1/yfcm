use serde::{Deserialize, Serialize};

use super::Hex;
use crate::Stamp;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Corner {
    #[default]
    Right,
    Left,
    Middle,
    #[serde(rename = "top right")]
    TopRight,
    #[serde(rename = "top left")]
    TopLeft,
}

/// The ways to write a date.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Written {
    /// '26 12 30
    #[default]
    Year,
    /// 30 12 '26
    Day,
    /// 12 30 '26
    Month,
    /// 30.12.2026
    Long,
    /// DEC 30 2026
    Word,
    /// 30 20:14
    Time,
}

/// A moment without a place on earth: what a clock on the wall said.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(try_from = "String", into = "String")]
pub struct When {
    pub year: u16,
    pub month: u8,
    pub day: u8,
    pub hour: u8,
    pub minute: u8,
}
impl TryFrom<String> for When {
    type Error = String;
    /// `2026-12-30T20:14`, and anything after it.
    fn try_from(s: String) -> Result<Self, String> {
        let wrong = || format!("\"{s}\" is not a date");
        let (date, time) = s.split_once(['T', ' ']).unwrap_or((&s, "0:0"));
        let mut d = date.split('-').map(|v| v.parse::<u16>());
        let mut t = time.split(':').map(|v| v.parse::<u16>());
        let next = |of: &mut dyn Iterator<Item = Result<u16, std::num::ParseIntError>>, most: u16| match of.next() {
            Some(Ok(v)) if v <= most => Ok(v),
            _ => Err(wrong()),
        };
        let (year, month, day) = (next(&mut d, 9999)?, next(&mut d, 12)?, next(&mut d, 31)?);
        let (hour, minute) = (next(&mut t, 23)?, next(&mut t, 59)?);
        if month == 0 || day == 0 {
            return Err(wrong());
        }
        Ok(Self { year, month: month as u8, day: day as u8, hour: hour as u8, minute: minute as u8 })
    }
}
impl From<When> for String {
    fn from(w: When) -> Self {
        format!("{:04}-{:02}-{:02}T{:02}:{:02}", w.year, w.month, w.day, w.hour, w.minute)
    }
}

impl Written {
    pub fn say(self, w: When) -> String {
        const MONTHS: [&str; 12] = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"];
        let short = w.year % 100;
        // Single digits stand behind a gap, as on the glass of an old display.
        let (m, d) = (format!("{:>2}", w.month), format!("{:>2}", w.day));
        match self {
            Self::Year => format!("'{short:02} {m} {d}"),
            Self::Day => format!("{d} {m} '{short:02}"),
            Self::Month => format!("{m} {d} '{short:02}"),
            Self::Long => format!("{:02}.{:02}.{:04}", w.day, w.month, w.year),
            Self::Word => format!("{} {d} {:04}", MONTHS[usize::from(w.month - 1) % 12], w.year),
            Self::Time => format!("{d} {:>2}:{:02}", w.hour, w.minute),
        }
    }
}

/// The date in the corner of a photo.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct DateStamp {
    /// Orange, white, green, pink, or the white text of a recorder.
    pub style: Stamp,
    /// In place of the colour of the style.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub colour: Option<Hex>,
    /// Without a date only the line is drawn.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub date: Option<When>,
    pub written: Written,
    pub place: Corner,
    /// Where a finger put it, 0 to 1. It wins over `place`.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub at: Option<[f32; 2]>,
    pub size: f32,
    pub glow: f32,
    /// What the counter of a recorder says. Before a film it stands at nothing.
    #[serde(skip_serializing_if = "String::is_empty")]
    pub counter: String,
    /// A line of words at the edge.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub line: Option<Line>,
}
impl Default for DateStamp {
    fn default() -> Self {
        Self {
            style: Stamp::Orange,
            colour: None,
            date: None,
            written: Written::Year,
            place: Corner::Right,
            at: None,
            size: 1.0,
            glow: 0.5,
            counter: String::new(),
            line: None,
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Side {
    #[default]
    Bottom,
    Top,
    Left,
    Right,
}

/// Own words, a place, the name of the camera or the data of the film, already put together by the app.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Line {
    pub text: String,
    /// The data of the photo follow the words when it is made.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub facts: bool,
    pub side: Side,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub colour: Option<Hex>,
}
