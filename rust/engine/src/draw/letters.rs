//! Words as shapes: handwriting, the plain letters of film edges and recorders, and numbers of glowing segments.
use std::sync::OnceLock;

use ttf_parser::{Face, OutlineBuilder};
use yfcm_core::parts::Typeface;

use super::path::{Path, Point, curve};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Font {
    Hand,
    Plain,
    /// One of those for own words. They hold the letters of Latin scripts and nothing else, to be small.
    Own(Typeface),
    /// The letters of the yf series, strong.
    Bold,
}

fn face(f: Font) -> Option<&'static Face<'static>> {
    macro_rules! file {
        ($name:literal) => {{
            static FACE: OnceLock<Option<Face<'static>>> = OnceLock::new();
            FACE.get_or_init(|| Face::parse(include_bytes!(concat!("../../fonts/", $name, ".ttf")), 0).ok()).as_ref()
        }};
    }
    match f {
        Font::Hand | Font::Own(Typeface::Hand) => file!("Caveat"),
        Font::Plain | Font::Own(Typeface::Mono) => file!("ShareTechMono"),
        Font::Own(Typeface::Sans) => file!("WordsSans"),
        Font::Own(Typeface::Serif) => file!("WordsSerif"),
        Font::Own(Typeface::Round) => file!("WordsRound"),
        Font::Own(Typeface::Tall) => file!("WordsTall"),
        Font::Own(Typeface::Script) => file!("WordsScript"),
        Font::Own(Typeface::Typewriter) => file!("WordsTypewriter"),
        Font::Own(Typeface::Groove) => file!("WordsGroove"),
        Font::Own(Typeface::Pixel) => file!("WordsPixel"),
        Font::Bold => {
            static BOLD: OnceLock<Option<Face<'static>>> = OnceLock::new();
            BOLD.get_or_init(|| {
                let font = include_bytes!("../../../../packages/yf_kit/fonts/BricolageGrotesque.ttf");
                let mut face = Face::parse(font, 0).ok()?;
                face.set_variation(ttf_parser::Tag::from_bytes(b"wght"), 750.0);
                Some(face)
            })
            .as_ref()
        }
    }
}

/// Collects a glyph, with y going down.
struct Pen {
    path: Path,
    now: Point,
    x: f32,
}
impl Pen {
    fn at(&self, x: f32, y: f32) -> Point {
        [self.x + x, -y]
    }
    fn add(&mut self, p: Point) {
        if let Some(o) = self.path.0.last_mut() {
            o.push(p);
        }
        self.now = p;
    }
    fn bend(&mut self, a: Point, b: Point, c: Point) {
        let now = self.now;
        if let Some(o) = self.path.0.last_mut() {
            curve(o, now, a, b, c);
        }
        self.now = c;
    }
}
impl OutlineBuilder for Pen {
    fn move_to(&mut self, x: f32, y: f32) {
        self.now = self.at(x, y);
        self.path.0.push(vec![self.now]);
    }
    fn line_to(&mut self, x: f32, y: f32) {
        self.add(self.at(x, y));
    }
    fn quad_to(&mut self, x1: f32, y1: f32, x: f32, y: f32) {
        let (a, b, n) = (self.at(x1, y1), self.at(x, y), self.now);
        let third = |p: Point| [p[0] + (a[0] - p[0]) * 2.0 / 3.0, p[1] + (a[1] - p[1]) * 2.0 / 3.0];
        self.bend(third(n), third(b), b);
    }
    fn curve_to(&mut self, x1: f32, y1: f32, x2: f32, y2: f32, x: f32, y: f32) {
        self.bend(self.at(x1, y1), self.at(x2, y2), self.at(x, y));
    }
    fn close(&mut self) {}
}

/// A line of words from 0 to the right, standing on 0, with letters of `size`. Returns how wide it is too.
/// What the font does not have is left out.
pub fn words(font: Font, text: &str, size: f32) -> (Path, f32) {
    let Some(face) = face(font) else { return (Path::default(), 0.0) };
    let k = size / f32::from(face.units_per_em());
    let mut pen = Pen { path: Path::default(), now: [0.0; 2], x: 0.0 };
    for c in text.chars() {
        let Some(g) = face.glyph_index(c) else { continue };
        face.outline_glyph(g, &mut pen);
        pen.x += f32::from(face.glyph_hor_advance(g).unwrap_or(0));
    }
    (pen.path.map(|p| [p[0] * k, p[1] * k]), pen.x * k)
}

/// Whether anything of a text can be drawn.
#[cfg(test)]
pub fn knows(font: Font, c: char) -> bool {
    face(font).is_some_and(|f| f.glyph_index(c).is_some())
}

// Segments of a display. The seven of a number: top, upper right, lower right, bottom, lower left, upper left, middle (in
// two halves for letters), and for letters the two in the middle and four across.
const A: u16 = 1;
const B: u16 = 2;
const C: u16 = 4;
const D: u16 = 8;
const E: u16 = 16;
const F: u16 = 32;
const G: u16 = 64;
const H: u16 = 128;
const UP: u16 = 256;
const DOWN: u16 = 512;
/// From the upper left to the middle, from the upper right, from the lower left, from the lower right.
const NW: u16 = 1024;
const NE: u16 = 2048;
const SW: u16 = 4096;
const SE: u16 = 8192;

fn lit(c: char) -> u16 {
    match c {
        '0' | 'O' => A | B | C | D | E | F,
        '1' => B | C,
        '2' => A | B | G | H | E | D,
        '3' => A | B | G | H | C | D,
        '4' => F | G | H | B | C,
        '5' | 'S' => A | F | G | H | C | D,
        '6' => A | F | E | D | C | G | H,
        '7' => A | B | C,
        '8' => A | B | C | D | E | F | G | H,
        '9' => A | B | C | D | F | G | H,
        'A' => A | B | C | E | F | G | H,
        'B' => F | E | D | C | G | H,
        'C' => A | F | E | D,
        'D' => B | C | D | E | G | H,
        'E' => A | F | E | D | G | H,
        'F' => A | F | E | G | H,
        'G' => A | F | E | D | C | H,
        'J' => B | C | D | E,
        'L' => F | E | D,
        'M' => F | E | B | C | NW | NE,
        'N' => F | E | B | C | NW | SE,
        'P' => A | B | F | E | G | H,
        'R' => A | B | F | E | G | H | SE,
        'T' => A | UP | DOWN,
        'U' => F | E | D | C | B,
        'V' => F | E | SW | NE,
        'Y' => NW | NE | DOWN,
        '-' => G | H,
        _ => 0,
    }
}

/// Numbers of glowing segments, 1 high, standing on 0, and how wide they are.
pub fn segments(text: &str) -> (Path, f32) {
    const WIDE: f32 = 0.54;
    const THICK: f32 = 0.105;
    const GAP: f32 = 0.014;
    let mut all = Path::default();
    let mut x = 0.0;
    let t = THICK;
    // A bar with pointed ends, lying or standing.
    let lying = |x0: f32, x1: f32, y: f32| {
        let (h, a, b) = (t / 2.0, x0 + GAP, x1 - GAP);
        Path::poly(&[[a, y], [a + h, y - h], [b - h, y - h], [b, y], [b - h, y + h], [a + h, y + h]])
    };
    let standing = |x: f32, y0: f32, y1: f32| {
        let (h, a, b) = (t / 2.0, y0 + GAP, y1 - GAP);
        Path::poly(&[[x, a], [x + h, a + h], [x + h, b - h], [x, b], [x - h, b - h], [x - h, a + h]])
    };
    let across = |a: Point, b: Point| {
        let d = [b[0] - a[0], b[1] - a[1]];
        let l = d[0].hypot(d[1]);
        let n = [-d[1] / l * t * 0.36, d[0] / l * t * 0.36];
        let at = |f: f32, s: f32| [a[0] + d[0] * f + n[0] * s, a[1] + d[1] * f + n[1] * s];
        Path::poly(&[at(0.20, -1.0), at(0.20, 1.0), at(0.90, 1.0), at(0.90, -1.0)])
    };
    for c in text.chars() {
        let mut one = Path::default();
        let (l, r, m) = (t / 2.0, WIDE - t / 2.0, WIDE / 2.0);
        let (up, mid, low) = (-1.0 + t / 2.0, -0.5, -t / 2.0);
        let mut wide = WIDE;
        match c {
            ' ' => wide = 0.36,
            '\'' => {
                one = Path::poly(&[[0.02, -1.0], [0.13, -1.0], [0.11, -0.72], [0.04, -0.72]]);
                wide = 0.14;
            }
            '.' => {
                one = Path::rect(0.0, -0.12, 0.12, 0.12);
                wide = 0.12;
            }
            ':' => {
                one = Path::rect(0.02, -0.76, 0.12, 0.12).with(Path::rect(0.02, -0.34, 0.12, 0.12));
                wide = 0.16;
            }
            _ => {
                let on = lit(c.to_ascii_uppercase());
                for (bit, part) in [
                    (A, lying(l, r, up)),
                    (B, standing(r, up, mid)),
                    (C, standing(r, mid, low)),
                    (D, lying(l, r, low)),
                    (E, standing(l, mid, low)),
                    (F, standing(l, up, mid)),
                    (UP, standing(m, up, mid)),
                    (DOWN, standing(m, mid, low)),
                    (NW, across([l, up], [m, mid])),
                    (NE, across([r, up], [m, mid])),
                    (SW, across([l, low], [m, mid])),
                    (SE, across([r, low], [m, mid])),
                ] {
                    if on & bit != 0 {
                        one = one.with(part);
                    }
                }
                match (on & G != 0, on & H != 0) {
                    (true, true) => one = one.with(lying(l, r, mid)),
                    (true, false) => one = one.with(lying(l, m, mid)),
                    (false, true) => one = one.with(lying(m, r, mid)),
                    _ => {}
                }
            }
        }
        // Displays lean a little to the right.
        all = all.with(one.map(|p| [p[0] + x - p[1] * 0.10, p[1]]));
        x += wide + 0.17;
    }
    (all, (x - 0.17).max(0.0))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn words_have_a_width_and_a_shape() {
        use Typeface::{Groove, Pixel, Round, Sans, Script, Serif, Tall, Typewriter};
        let own = [Sans, Serif, Round, Tall, Script, Typewriter, Groove, Pixel].map(Font::Own);
        for f in [Font::Hand, Font::Plain, Font::Bold].into_iter().chain(own) {
            let (p, w) = words(f, "Goa 2026", 1.0);
            let b = p.around().unwrap();
            assert!(w > 1.2 && b[2] <= w + 0.2 && b[1] < -0.3, "{f:?} {w} {b:?}");
            assert_eq!(words(f, "", 1.0).1, 0.0);
            assert!("ABCXYZabcxyz0123456789:/.,'-+".chars().all(|c| knows(f, c)), "{f:?}");
        }
        // Letters of other scripts are left out, not drawn as boxes.
        assert_eq!(words(Font::Plain, "\u{0928}", 1.0).0, Path::default());
    }

    #[test]
    fn every_sign_of_a_date_has_segments() {
        for c in "0123456789JANFEBMARAPRMAYJUNJULAUGSEPOCTNOVDEC'.:".chars() {
            assert!(!segments(&c.to_string()).0.0.is_empty(), "{c}");
        }
        let (one, eight) = (segments("1").0.0.len(), segments("8").0.0.len());
        assert_eq!((one, eight), (2, 7));
    }
}
