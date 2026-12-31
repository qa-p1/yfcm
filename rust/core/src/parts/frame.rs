use serde::{Deserialize, Serialize};

use super::{Hex, Side, When};

/// What stands around a picture.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    /// No paper. Stickers and writing still lie on the picture.
    #[default]
    None,
    // instant paper
    Square,
    Mini,
    Wide,
    Classic,
    Peel,
    // film
    Film,
    Half,
    Contact,
    Medium,
    Holes,
    Gate,
    // slides
    Slide,
    // plain, prints, others
    Border,
    Print,
    Circle,
    Plate,
    Grid,
    /// A picture with a hole, from a file beside the shots.
    Own,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Pattern {
    #[default]
    None,
    Dots,
    Stripes,
    Checks,
    Hearts,
    Stars,
    Waves,
    Confetti,
}

/// What a plain border is made of.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Fill {
    #[default]
    Colour,
    /// The picture itself, large and soft.
    Blur,
    /// Colours taken from the picture.
    Own,
}

/// What holds a print.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Hold {
    #[default]
    None,
    Corners,
    Tape,
    Clip,
}

/// The rim of a print.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Shape {
    #[default]
    Plain,
    Deckle,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Frame {
    pub kind: Kind,
    /// The colour of the paper, the mount or the border. Each kind has its usual one.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub paper: Option<Hex>,
    #[serde(skip_serializing_if = "plain_pattern")]
    pub pattern: Pattern,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub second: Option<Hex>,
    /// Width of a border in parts of the picture.
    pub wide: f32,
    /// Round corners of the picture, 0 to 1.
    #[serde(skip_serializing_if = "zero")]
    pub round: f32,
    #[serde(skip_serializing_if = "plain_fill")]
    pub fill: Fill,
    /// Plastic in place of card, for a slide.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub plastic: bool,
    #[serde(skip_serializing_if = "plain_shape")]
    pub edge: Shape,
    #[serde(skip_serializing_if = "plain_hold")]
    pub hold: Hold,
    /// It lies on a table and throws a shadow. The colour is that of the table.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub table: Option<Hex>,
    /// Printed on film and slides, and written on a mount.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub date: Option<When>,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub note: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub data: Option<Data>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub strokes: Vec<Stroke>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub words: Vec<Words>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub stickers: Vec<Sticker>,
    /// Pictures side by side in a grid, 2 or 3.
    #[serde(skip_serializing_if = "two")]
    pub across: u32,
    /// The file of an own frame.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub file: Option<String>,
    /// Other finished pictures for the other places of a pair, a sheet or a grid.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub others: Vec<String>,
}

fn zero(v: &f32) -> bool {
    *v == 0.0
}
fn two(v: &u32) -> bool {
    *v == 2
}
fn plain_pattern(v: &Pattern) -> bool {
    *v == Pattern::None
}
fn plain_fill(v: &Fill) -> bool {
    *v == Fill::Colour
}
fn plain_shape(v: &Shape) -> bool {
    *v == Shape::Plain
}
fn plain_hold(v: &Hold) -> bool {
    *v == Hold::None
}

impl Default for Frame {
    fn default() -> Self {
        Self {
            kind: Kind::None,
            paper: None,
            pattern: Pattern::None,
            second: None,
            wide: 0.06,
            round: 0.0,
            fill: Fill::Colour,
            plastic: false,
            edge: Shape::Plain,
            hold: Hold::None,
            table: None,
            date: None,
            note: String::new(),
            data: None,
            strokes: Vec::new(),
            words: Vec::new(),
            stickers: Vec::new(),
            across: 2,
            file: None,
            others: Vec::new(),
        }
    }
}

/// The line under a photo: a name on the left, how it was taken on the right.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Data {
    pub name: String,
    pub under: String,
    pub right: String,
    pub right_under: String,
    /// When the photo is made, its own data take the place of `right`, and its date that of `under` if that is empty.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub facts: bool,
}

/// A line drawn with a finger. Places are parts of the whole framed picture, the width is a part of its width.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Stroke {
    pub ink: Hex,
    pub wide: f32,
    /// x, y, x, y and so on.
    pub points: Vec<f32>,
}
impl Default for Stroke {
    fn default() -> Self {
        Self { ink: Hex([0x1c, 0x22, 0x36]), wide: 0.007, points: Vec::new() }
    }
}

/// The ten typefaces for own words. `hand` is a pen, all others are printed.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Typeface {
    #[default]
    Hand,
    Sans,
    Serif,
    Round,
    Tall,
    Script,
    Typewriter,
    Mono,
    Groove,
    Pixel,
}
impl Typeface {
    fn is_hand(&self) -> bool {
        *self == Self::Hand
    }
}

/// Words that a person puts on a picture or its paper. Several lines stand under each other.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Words {
    pub text: String,
    pub ink: Hex,
    /// The middle of the words.
    pub at: [f32; 2],
    /// Height of a line, in parts of the width.
    pub size: f32,
    pub angle: f32,
    #[serde(skip_serializing_if = "Typeface::is_hand")]
    pub font: Typeface,
}
impl Default for Words {
    fn default() -> Self {
        Self {
            text: String::new(),
            ink: Hex([0x1c, 0x22, 0x36]),
            at: [0.5, 0.92],
            size: 0.09,
            angle: 0.0,
            font: Typeface::Hand,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Sticker {
    /// Its name in the drawn set, or a file with a hole-free edge that the person cut out.
    pub name: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub file: Option<String>,
    pub at: [f32; 2],
    pub size: f32,
    pub angle: f32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub colour: Option<Hex>,
}
impl Default for Sticker {
    fn default() -> Self {
        Self { name: "heart".into(), file: None, at: [0.8, 0.2], size: 0.16, angle: 0.0, colour: None }
    }
}

impl Frame {
    /// Whether anything of it is seen.
    pub fn draws(&self) -> bool {
        self.kind != Kind::None
            || self.round > 0.0
            || !(self.strokes.is_empty() && self.words.is_empty() && self.stickers.is_empty())
    }

    /// The side where the picture has room to write.
    pub fn note_side(&self) -> Side {
        if self.kind == Kind::Slide { Side::Top } else { Side::Bottom }
    }
}
