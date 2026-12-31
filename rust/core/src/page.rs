//! A page with several photos: a strip of the booth, a collage, a tall page, a contact sheet. It is a small document that
//! is kept beside what it became, so it can be opened and changed again.
use serde::{Deserialize, Serialize};

use crate::parts::{Hex, Pattern, Sticker, Stroke, kindly};

pub const PAGE_VERSION: u32 = 1;

/// Places are parts of the width and the height of the page, sizes are parts of its width, angles are degrees.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Page {
    pub version: u32,
    /// Width to height.
    pub ratio: f32,
    pub ground: Ground,
    /// Strips of film that lie on the ground, for a contact sheet.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub films: Vec<Film>,
    pub cells: Vec<Cell>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub words: Vec<Line>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub stickers: Vec<Sticker>,
    /// A pen or a pencil. `soft` ones look like a red wax pencil on photo paper.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub strokes: Vec<Mark>,
    pub seed: u32,
}
impl Default for Page {
    fn default() -> Self {
        Self {
            version: PAGE_VERSION,
            ratio: 1.0,
            ground: Ground::default(),
            films: Vec::new(),
            cells: Vec::new(),
            words: Vec::new(),
            stickers: Vec::new(),
            strokes: Vec::new(),
            seed: 1,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Ground {
    pub colour: Hex,
    /// The colour at the lower end, when it runs from one to another.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub to: Option<Hex>,
    #[serde(skip_serializing_if = "plain")]
    pub pattern: Pattern,
    /// The colour of the pattern.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub second: Option<Hex>,
    /// A photo, large and soft, in place of the colour: the number of its cell.
    #[serde(default, deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub blur: Option<u32>,
    /// How much of the tooth of paper is seen, 0 to 1.
    pub paper: f32,
}
impl Default for Ground {
    fn default() -> Self {
        Self { colour: Hex([0xf6, 0xf5, 0xf1]), to: None, pattern: Pattern::None, second: None, blur: None, paper: 0.4 }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum CellShape {
    #[default]
    Box,
    Oval,
    Heart,
    Arch,
    /// The corners are in `points`.
    Points,
}

/// A window for one photo.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Cell {
    /// Left, top, wide, high.
    pub at: [f32; 4],
    #[serde(skip_serializing_if = "a_box")]
    pub shape: CellShape,
    /// Corners of the shape in parts of `at`: x, y, x, y.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub points: Vec<f32>,
    #[serde(skip_serializing_if = "zero")]
    pub round: f32,
    #[serde(skip_serializing_if = "zero")]
    pub turn: f32,
    /// Files beside the page: one photo, or several that are shown one after the other.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub files: Vec<String>,
    /// A finished film beside the page that plays in the window. `files` has a picture of it for paper and for pages that
    /// stand still.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub film: Option<String>,
    /// How the files are developed. Without one they are finished photos.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub recipe: Option<serde_json::Value>,
    /// 1 just fills the window.
    pub zoom: f32,
    /// The part of the photo that is seen: from -1 to 1, of the room that is left.
    #[serde(skip_serializing_if = "middle")]
    pub shift: [f32; 2],
    /// A paper around the photo: its colour, width, and more of it below.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub edge: Option<Hex>,
    #[serde(skip_serializing_if = "zero")]
    pub rim: f32,
    #[serde(skip_serializing_if = "zero")]
    pub foot: f32,
    /// 0 to 1.
    #[serde(skip_serializing_if = "zero")]
    pub shadow: f32,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub tape: bool,
}
impl Default for Cell {
    fn default() -> Self {
        Self {
            at: [0.0, 0.0, 1.0, 1.0],
            shape: CellShape::Box,
            points: Vec::new(),
            round: 0.0,
            turn: 0.0,
            files: Vec::new(),
            film: None,
            recipe: None,
            zoom: 1.0,
            shift: [0.0; 2],
            edge: None,
            rim: 0.0,
            foot: 0.0,
            shadow: 0.0,
            tape: false,
        }
    }
}

/// A piece of film with its holes and numbers. The photos on it are cells.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Film {
    pub at: [f32; 4],
    /// Pictures on it, and the number of the first.
    pub count: u32,
    pub first: u32,
}
impl Default for Film {
    fn default() -> Self {
        Self { at: [0.0, 0.0, 1.0, 0.2], count: 6, first: 1 }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Hand {
    /// Handwriting.
    #[default]
    Hand,
    /// The letters of a recorder.
    Plain,
    /// Large and strong.
    Bold,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Align {
    Left,
    #[default]
    Middle,
    Right,
}

/// Words on a page. Several lines have a `\n` between them.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Line {
    pub text: String,
    pub font: Hand,
    pub ink: Hex,
    /// Their middle, or their left or right end.
    pub at: [f32; 2],
    /// Height of a line.
    pub size: f32,
    #[serde(skip_serializing_if = "zero")]
    pub turn: f32,
    #[serde(skip_serializing_if = "middle_")]
    pub align: Align,
    /// A label behind the words.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub back: Option<Hex>,
}
impl Default for Line {
    fn default() -> Self {
        Self {
            text: String::new(),
            font: Hand::Hand,
            ink: Hex([0x1c, 0x22, 0x36]),
            at: [0.5, 0.9],
            size: 0.08,
            turn: 0.0,
            align: Align::Middle,
            back: None,
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Mark {
    #[serde(flatten)]
    pub stroke: Stroke,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub soft: bool,
}

impl Page {
    pub fn read(json: &str) -> Result<Self, String> {
        let p: Self = serde_json::from_str(json).map_err(|e| format!("this page cannot be read: {e}"))?;
        if !p.ratio.is_finite() || !(0.05..=20.0).contains(&p.ratio) {
            return Err("this page has no shape".into());
        }
        Ok(p)
    }

    /// Pictures that a page which moves shows one after the other. 1 is a page that stands still. When photos have
    /// different numbers of pictures it goes on until all of them end together, if that is not too long.
    pub fn frames(&self) -> usize {
        const MOST: usize = 24;
        let each = || self.cells.iter().map(|c| c.files.len()).filter(|n| *n > 0);
        let all = each().fold(1, |a, b| {
            let (mut x, mut y) = (a, b);
            while y > 0 {
                (x, y) = (y, x % y);
            }
            (a / x).saturating_mul(b)
        });
        if all <= MOST { all } else { each().max().unwrap_or(1).min(MOST) }
    }
}

fn zero(v: &f32) -> bool {
    *v == 0.0
}
fn plain(v: &Pattern) -> bool {
    *v == Pattern::None
}
fn a_box(v: &CellShape) -> bool {
    *v == CellShape::Box
}
fn middle(v: &[f32; 2]) -> bool {
    *v == [0.0; 2]
}
fn middle_(v: &Align) -> bool {
    *v == Align::Middle
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_page_goes_there_and_back() {
        let p = Page::read(
            r##"{"ratio":0.5,"ground":{"colour":"#102030","pattern":"dots"},"cells":[{"at":[0,0,1,0.5],"files":["1.jpg"]},
            {"shape":"heart","files":["2.jpg","3.jpg"],"turn":-4}],"words":[{"text":"Goa","font":"bold"}],
            "strokes":[{"points":[0,0,1,1],"soft":true}]}"##,
        )
        .unwrap();
        assert_eq!((p.version, p.cells[0].zoom, p.frames()), (PAGE_VERSION, 1.0, 2));
        assert_eq!(Page::read(&serde_json::to_string(&p).unwrap()).unwrap(), p);
        assert!(p.strokes[0].soft && p.strokes[0].stroke.points.len() == 4);
    }

    #[test]
    fn photos_that_move_end_together() {
        let page = |n: &[usize]| Page {
            cells: n.iter().map(|n| Cell { files: vec!["1.jpg".into(); *n], ..Cell::default() }).collect(),
            ..Page::default()
        };
        assert_eq!(
            [page(&[]), page(&[1, 0, 1]), page(&[4, 6, 1]), page(&[14, 6]), page(&[40])].map(|p| p.frames()),
            [1, 1, 12, 14, 24]
        );
    }

    #[test]
    fn what_is_no_page_says_so() {
        assert!(Page::read("7").is_err());
        assert!(Page::read(r#"{"ratio":0}"#).is_err());
        assert_eq!(Page::read("{}").unwrap(), Page::default());
    }
}
