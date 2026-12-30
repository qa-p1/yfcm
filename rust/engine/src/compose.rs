//! Finished pictures put together: into a shape for another app without cutting anything off, or two beside each other.
use crate::{Picture, Pixels};

/// What fills the room around a picture.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Around {
    Colour([u8; 3]),
    /// The picture itself, large and out of focus.
    Blur,
}

fn bytes(p: &Picture) -> Vec<u8> {
    match &p.pixels {
        Pixels::Eight(v) => v.clone(),
        Pixels::Deep(v) => v.iter().map(|v| (v.to_f32().clamp(0.0, 1.0) * 255.0 + 0.5) as u8).collect(),
    }
}

/// The whole picture in the middle of a shape of width to height `ratio`. `rim` is what is free on the nearer sides, in
/// parts of the longer side of the picture.
pub fn inside(p: &Picture, ratio: f32, rim: f32, around: Around) -> Picture {
    let (w, h) = (p.wide as f32, p.high as f32);
    let edge = w.max(h) * rim.clamp(0.0, 0.5) * 2.0;
    let (iw, ih) = (w + edge, h + edge);
    let (wide, high) = if iw / ih < ratio { (ih * ratio, ih) } else { (iw, iw / ratio) };
    let (wide, high) = ((wide.round() as u32).max(p.wide), (high.round() as u32).max(p.high));
    let own = bytes(p);
    let line = wide as usize * 4;
    let mut out = match around {
        Around::Colour([r, g, b]) => [r, g, b, 255].repeat((wide * high) as usize),
        Around::Blur => blurred(p, wide, high),
    };
    let (x, y) = (((wide - p.wide) / 2) as usize * 4, ((high - p.high) / 2) as usize);
    for (i, row) in own.chunks_exact(p.wide as usize * 4).enumerate() {
        let at = (y + i) * line + x;
        out[at..at + row.len()].copy_from_slice(row);
    }
    Picture { wide, high, pixels: Pixels::Eight(out) }
}

/// The picture so large that it fills a shape, very soft and a little darker.
fn blurred(p: &Picture, wide: u32, high: u32) -> Vec<u8> {
    const SIDE: usize = 64;
    let k = (p.wide as f32 / wide as f32).min(p.high as f32 / high as f32);
    let (cw, ch) = (wide as f32 * k, high as f32 * k);
    let (x0, y0) = ((p.wide as f32 - cw) / 2.0, (p.high as f32 - ch) / 2.0);
    let mut small: Vec<[f32; 3]> = (0..SIDE * SIDE)
        .map(|i| {
            let mut sum = [0.0; 3];
            for j in 0..16 {
                let at = |n: usize, k: usize| (n as f32 + (k as f32 + 0.5) / 4.0) / SIDE as f32;
                let (x, y) = (x0 + at(i % SIDE, j % 4) * cw, y0 + at(i / SIDE, j / 4) * ch);
                let c = p.at((x as u32).min(p.wide - 1), (y as u32).min(p.high - 1));
                (0..3).for_each(|k| sum[k] += c[k] / 16.0);
            }
            sum
        })
        .collect();
    // Many small rounds are one wide soft one.
    for _ in 0..6 {
        for step in [1, SIDE] {
            let old = small.clone();
            for (i, c) in small.iter_mut().enumerate() {
                let n = i / step % SIDE;
                let near = |d: isize| {
                    old[(i as isize + ((n as isize + d).clamp(0, SIDE as isize - 1) - n as isize) * step as isize)
                        as usize]
                };
                let (a, b, d) = (near(-1), near(0), near(1));
                *c = [0, 1, 2].map(|k| (a[k] + b[k] + d[k]) / 3.0);
            }
        }
    }
    let at = |x: f32, y: f32| {
        let (x, y) = (
            (x * SIDE as f32 - 0.5).clamp(0.0, SIDE as f32 - 1.0),
            (y * SIDE as f32 - 0.5).clamp(0.0, SIDE as f32 - 1.0),
        );
        let (i, j) = (x as usize, y as usize);
        let (a, b) = (x - i as f32, y - j as f32);
        let c = |i: usize, j: usize| small[j.min(SIDE - 1) * SIDE + i.min(SIDE - 1)];
        [0, 1, 2].map(|k| {
            (c(i, j)[k] * (1.0 - a) + c(i + 1, j)[k] * a) * (1.0 - b)
                + (c(i, j + 1)[k] * (1.0 - a) + c(i + 1, j + 1)[k] * a) * b
        })
    };
    (0..wide * high)
        .flat_map(|i| {
            let (x, y) = (i % wide, i / wide);
            let c = at((x as f32 + 0.5) / wide as f32, (y as f32 + 0.5) / high as f32);
            // A little noise, or the soft steps would be seen.
            let n = ((x.wrapping_mul(73_856_093) ^ y.wrapping_mul(19_349_663)) >> 8 & 255) as f32 / 255.0;
            [c[0], c[1], c[2], 1.0 / 0.88].map(|v| (v * 0.88 * 255.0 + n).min(255.0) as u8)
        })
        .collect()
}

/// Before and after as one picture. Both must be of one size: `across` puts them beside each other, else one is above the
/// other. `half` shows the left half of the one and the right half of the other instead.
pub fn pair(before: &Picture, after: &Picture, across: bool, half: bool) -> Option<Picture> {
    if (before.wide, before.high) != (after.wide, after.high) {
        return None;
    }
    let (w, h) = (before.wide as usize, before.high as usize);
    let (a, b) = (bytes(before), bytes(after));
    let line = (w.max(h) / 400).max(2);
    let white = |n: usize| std::iter::repeat_n(255u8, n * 4);
    let rows = |v: &[u8], y: usize, x0: usize, x1: usize| v[(y * w + x0) * 4..(y * w + x1) * 4].to_vec();
    let mut out = Vec::new();
    let (wide, high) = if half {
        let m = w / 2;
        for y in 0..h {
            out.extend(rows(&a, y, 0, m - line / 2));
            out.extend(white(line));
            out.extend(rows(&b, y, m - line / 2 + line, w));
        }
        (w, h)
    } else if across {
        for y in 0..h {
            out.extend(rows(&a, y, 0, w));
            out.extend(white(line * 3));
            out.extend(rows(&b, y, 0, w));
        }
        (2 * w + line * 3, h)
    } else {
        out.extend(&a);
        out.extend(white(w * line * 3));
        out.extend(&b);
        (w, 2 * h + line * 3)
    };
    Some(Picture { wide: wide as u32, high: high as u32, pixels: Pixels::Eight(out) })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn one(w: u32, h: u32, c: [u8; 3]) -> Picture {
        Picture { wide: w, high: h, pixels: Pixels::Eight([c[0], c[1], c[2], 255].repeat((w * h) as usize)) }
    }

    #[test]
    fn nothing_is_cut_off_to_fit_a_shape() {
        let p = one(300, 200, [200, 30, 30]);
        let q = inside(&p, 1.0, 0.0, Around::Colour([255; 3]));
        assert_eq!((q.wide, q.high), (300, 300));
        assert_eq!((q.at(150, 20), q.at(0, 60)), ([1.0; 3], p.at(0, 0)));
        let q = inside(&p, 9.0 / 16.0, 0.05, Around::Blur);
        assert_eq!((q.wide, q.high), (330, 587));
        assert_eq!(q.at(165, 290), p.at(0, 0));
        assert!((q.at(5, 5)[0] - 0.88 * 200.0 / 255.0).abs() < 0.01);
    }

    #[test]
    fn before_and_after_stand_beside_each_other() {
        let (a, b) = (one(100, 60, [0; 3]), one(100, 60, [250; 3]));
        let p = pair(&a, &b, true, false).unwrap();
        assert_eq!((p.wide, p.high), (206, 60));
        assert!(p.at(10, 30)[0] < 0.1 && p.at(103, 30)[0] == 1.0 && p.at(190, 30)[0] < 0.99);
        let p = pair(&a, &b, false, false).unwrap();
        assert_eq!((p.wide, p.high), (100, 126));
        let p = pair(&a, &b, true, true).unwrap();
        assert_eq!((p.wide, p.high), (100, 60));
        assert!(p.at(10, 30)[0] < 0.1 && p.at(90, 30)[0] > 0.9);
        assert!(pair(&a, &one(9, 9, [0; 3]), true, false).is_none());
    }
}
