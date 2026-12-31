//! What can be said about a finished photo by plain counting: its colours, its light, how sharp it is, and a small sign to
//! find doubles by. No model, no guess at what somebody meant.
use yfcm_core::colour::to_lab;

use crate::{Opened, Picture, Pixels, sky};

/// Colours as people call them.
pub const COLOURS: [&str; 12] =
    ["red", "orange", "yellow", "green", "teal", "blue", "violet", "pink", "brown", "white", "grey", "black"];

/// See [`Sight::edge`].
pub const BLURRED: f32 = 6.4;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Sight {
    /// How much of the picture each of [`COLOURS`] takes, 0 to 1.
    pub colours: Vec<f32>,
    /// The mean light, 0 to 1, and how far most of the picture is spread around it.
    pub light: f32,
    pub spread: f32,
    /// How much colour there is. A black and white photo has next to none.
    pub chroma: f32,
    /// How much of it is sky.
    pub sky: f32,
    /// How wide the sharpest edges are, in thousandths of the longer side. Above [`BLURRED`] nothing in the picture is sharp.
    /// 0 when there is no edge to measure, as in fog.
    pub edge: f32,
    /// Two photos of one thing have signs that differ in few of the 128 bits.
    pub sign: Vec<u8>,
    /// Sixteen fields with their colour, so that two empty skies are not taken for one photo.
    pub fields: Vec<u8>,
}

/// A small copy, each pixel the mean of what lies under it.
fn small(o: &Opened, w: usize, h: usize) -> Vec<[f32; 3]> {
    let (wide, high) = (o.wide as usize, o.high as usize);
    let mut out = Vec::with_capacity(w * h);
    for y in 0..h {
        let (y0, y1) = (y * high / h, ((y + 1) * high / h).max(y * high / h + 1).min(high));
        for x in 0..w {
            let (x0, x1) = (x * wide / w, ((x + 1) * wide / w).max(x * wide / w + 1).min(wide));
            let mut sum = [0u32; 3];
            for row in y0..y1 {
                for p in o.rgba[(row * wide + x0) * 4..(row * wide + x1) * 4].as_chunks::<4>().0 {
                    (0..3).for_each(|k| sum[k] += u32::from(p[k]));
                }
            }
            let n = ((y1 - y0) * (x1 - x0)) as f32 * 255.0;
            out.push(sum.map(|v| v as f32 / n));
        }
    }
    out
}

fn grey(c: [f32; 3]) -> f32 {
    0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]
}

/// The place of a colour in [`COLOURS`].
fn name(rgb: [f32; 3]) -> usize {
    let [l, a, b] = to_lab(rgb);
    let chroma = a.hypot(b);
    let hue = b.atan2(a).to_degrees().rem_euclid(360.0);
    let pale = if l > 0.9 { 0.025 } else { 0.045 };
    if chroma < pale || l < 0.17 {
        return if l < 0.3 {
            11
        } else if l > 0.88 {
            9
        } else {
            10
        };
    }
    match hue {
        h if !(12.0..350.0).contains(&h) => {
            if l > 0.68 {
                7
            } else {
                0
            }
        }
        h if h < 36.0 => {
            if l > 0.76 {
                7
            } else {
                0
            }
        }
        h if h < 78.0 => {
            if l < 0.56 || (chroma < 0.085 && l < 0.7) {
                8
            } else {
                1
            }
        }
        h if h < 112.0 => {
            if l < 0.52 {
                8
            } else {
                2
            }
        }
        h if h < 165.0 => 3,
        h if h < 215.0 => 4,
        h if h < 285.0 => 5,
        h if h < 322.0 => 6,
        _ => 7,
    }
}

/// How wide the sharpest edges are, in thousandths of the longer side. An edge is a step of light, and its width is the
/// whole step divided by its steepest part.
fn edge(o: &Opened) -> f32 {
    let long = o.wide.max(o.high) as usize;
    // The same size for every photo, so that numbers can be compared.
    let by = (long as f32 / 1600.0).max(1.0);
    let (w, h) = ((o.wide as f32 / by) as usize, (o.high as f32 / by) as usize);
    if w < 64 || h < 64 {
        return 0.0;
    }
    let l: Vec<f32> = small(o, w, h).into_iter().map(grey).collect();
    let mut widths = Vec::new();
    const TILE: usize = 16;
    // The step is looked for in a wider field than its steepest part, or half a step would pass for a whole one.
    const ROUND: usize = 12;
    for ty in 1..(h / TILE).saturating_sub(1) {
        for tx in 1..(w / TILE).saturating_sub(1) {
            let (x0, y0) = (tx * TILE, ty * TILE);
            let mut steep = 0f32;
            for y in y0..y0 + TILE {
                for x in x0..x0 + TILE {
                    let v = l[y * w + x];
                    // Over two pixels, so that a grain of noise is no edge.
                    steep = steep.max((l[y * w + x + 2] - v).abs()).max((l[(y + 2) * w + x] - v).abs());
                }
            }
            // Nothing but noise and soft light.
            if steep < 0.012 {
                continue;
            }
            let (mut low, mut high) = (1f32, 0f32);
            for y in y0 - ROUND..y0 + TILE + ROUND {
                for v in &l[y * w + x0 - ROUND..y * w + x0 + TILE + ROUND] {
                    (low, high) = (low.min(*v), high.max(*v));
                }
            }
            if high - low > 0.16 {
                widths.push((high - low) / (steep / 2.0));
            }
        }
    }
    if widths.len() < 6 {
        return 0.0;
    }
    widths.sort_by(f32::total_cmp);
    // The sharpest twentieth: a face in front of a soft wall is a sharp photo.
    widths[widths.len() / 20] * 1000.0 / w.max(h) as f32
}

/// Whether each field is brighter than the next one, to the right and downwards.
fn sign(o: &Opened) -> Vec<u8> {
    let l: Vec<f32> = small(o, 9, 9).into_iter().map(grey).collect();
    let mut out = vec![0u8; 16];
    for i in 0..64 {
        let (x, y) = (i % 8, i / 8);
        let here = l[y * 9 + x];
        if here > l[y * 9 + x + 1] {
            out[i / 8] |= 1 << (i % 8);
        }
        if here > l[(y + 1) * 9 + x] {
            out[8 + i / 8] |= 1 << (i % 8);
        }
    }
    out
}

/// Looks at a photo. `original` is what the lens saw, when it can be opened: a look may be soft on purpose.
pub fn sight(o: &Opened, original: Option<&Opened>) -> Sight {
    let (wide, high) = (o.wide.max(1), o.high.max(1));
    let by = (wide.max(high) as f32 / 96.0).max(1.0);
    let (w, h) = (((wide as f32 / by) as usize).max(1), ((high as f32 / by) as usize).max(1));
    let s = small(o, w, h);
    let n = s.len() as f32;
    let mut colours = vec![0f32; COLOURS.len()];
    let mut chroma = 0.0;
    for c in &s {
        colours[name(*c)] += 1.0 / n;
        let [_, a, b] = to_lab(*c);
        chroma += a.hypot(b) / n;
    }
    let light = s.iter().map(|c| grey(*c)).sum::<f32>() / n;
    let spread = (s.iter().map(|c| (grey(*c) - light).powi(2)).sum::<f32>() / n).sqrt();
    let first = original.unwrap_or(o);
    let sky = {
        let p = Picture {
            wide: w as u32,
            high: h as u32,
            pixels: Pixels::Eight(s.iter().flat_map(|c| [c[0], c[1], c[2], 1.0].map(|v| (v * 255.0) as u8)).collect()),
        };
        sky(&p)
            .map_or(0.0, |g| g.cells.iter().map(|v| f32::from(*v) / 255.0).sum::<f32>() / g.cells.len().max(1) as f32)
    };
    Sight {
        colours,
        light,
        spread,
        chroma,
        sky,
        edge: edge(first),
        sign: sign(first),
        fields: small(first, 4, 4).iter().flat_map(|c| c.map(|v| (v * 255.0) as u8)).collect(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn made(wide: u32, high: u32, how: impl Fn(f32, f32) -> [f32; 3]) -> Opened {
        let rgba = (0..wide * high)
            .flat_map(|i| {
                let c = how((i % wide) as f32 / wide as f32, (i / wide) as f32 / high as f32);
                [c[0], c[1], c[2], 1.0].map(|v| (v * 255.0).round() as u8)
            })
            .collect();
        Opened { wide, high, rgba, exif: Default::default() }
    }
    fn at(name: &str) -> usize {
        COLOURS.iter().position(|c| *c == name).unwrap()
    }

    #[test]
    fn colours_have_the_names_that_people_give_them() {
        for (rgb, name) in [
            ([0.8, 0.1, 0.1], "red"),
            ([1.0, 0.55, 0.1], "orange"),
            ([0.95, 0.85, 0.2], "yellow"),
            ([0.2, 0.6, 0.2], "green"),
            ([0.35, 0.45, 0.2], "green"),
            ([0.1, 0.6, 0.6], "teal"),
            ([0.2, 0.35, 0.85], "blue"),
            ([0.55, 0.75, 0.95], "blue"),
            ([0.5, 0.2, 0.7], "violet"),
            ([0.98, 0.6, 0.75], "pink"),
            ([0.4, 0.25, 0.12], "brown"),
            ([0.97, 0.97, 0.96], "white"),
            ([0.5, 0.5, 0.52], "grey"),
            ([0.05, 0.05, 0.06], "black"),
        ] {
            assert_eq!(COLOURS[super::name(rgb)], name, "{rgb:?}");
        }
    }

    #[test]
    fn how_much_of_each_colour_and_how_much_light() {
        let s = sight(&made(400, 300, |x, _| if x < 0.25 { [0.8, 0.1, 0.1] } else { [0.05, 0.05, 0.06] }), None);
        assert!((s.colours[at("red")] - 0.25).abs() < 0.03);
        assert!((s.colours[at("black")] - 0.75).abs() < 0.03);
        assert!(s.light < 0.2 && s.chroma > 0.02);
        let grey = sight(&made(400, 300, |x, _| [x, x, x]), None);
        assert!(grey.chroma < 0.004 && (grey.light - 0.5).abs() < 0.02);
    }

    /// Dark posts before a bright wall, with edges that are `soft` pixels wide.
    fn posts(soft: f32, shift: f32) -> Opened {
        made(1200, 900, move |x, y| {
            let p = ((x + shift) * 1200.0).rem_euclid(120.0);
            let step = |a: f32| ((a / soft) + 0.5).clamp(0.0, 1.0);
            let v = 0.2 + 0.6 * (step(p - 30.0) - step(p - 80.0));
            [v, v * (0.6 + 0.4 * y), v * 0.8]
        })
    }

    #[test]
    fn a_blurred_photo_is_told_from_a_sharp_one() {
        let (sharp, soft) = (sight(&posts(1.0, 0.0), None).edge, sight(&posts(14.0, 0.0), None).edge);
        assert!(sharp > 0.5 && sharp < 3.0, "{sharp}");
        assert!(soft > BLURRED, "{soft}");
        // Fog has no edges, and nobody should be told that it is blurred.
        assert_eq!(sight(&made(800, 600, |x, _| [0.6 + 0.02 * x; 3]), None).edge, 0.0);
        // The original decides, not the soft look.
        assert_eq!(sight(&posts(14.0, 0.0), Some(&posts(1.0, 0.0))).edge, sharp);
    }

    #[test]
    fn doubles_have_signs_that_are_close() {
        let scene = |x: f32, y: f32, much: f32| {
            let v = ((x * 7.0).sin() * (y * 5.0 + x * 3.0).cos() * 0.4 + 0.5) * much;
            [v, v * 0.9, 1.0 - v]
        };
        let far = |a: &Sight, b: &Sight| -> u32 { a.sign.iter().zip(&b.sign).map(|(p, q)| (p ^ q).count_ones()).sum() };
        let one = sight(&made(1200, 900, |x, y| scene(x, y, 1.0)), None);
        // Another size and a little darker, moved by a hair.
        let two = sight(&made(800, 600, |x, y| scene(x + 0.004, y, 0.93)), None);
        let other = sight(&made(1200, 900, |x, y| scene(y * 1.7 + 0.3, x, 1.0)), None);
        assert!(far(&one, &two) <= 8, "{}", far(&one, &two));
        assert!(far(&one, &other) > 30, "{}", far(&one, &other));
        assert_eq!((one.sign.len(), one.fields.len()), (16, 48));
    }
}
