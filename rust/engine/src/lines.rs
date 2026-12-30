use crate::Picture;

/// Draws the edges of a picture as thin white lines on nothing, four bytes for each pixel, colour already multiplied. It
/// is laid over the live picture to find the place where an older photo was taken.
pub fn lines(p: &Picture) -> Vec<u8> {
    let (w, h) = (p.wide as usize, p.high as usize);
    let mut out = vec![0; w * h * 4];
    if w < 5 || h < 5 {
        return out;
    }
    let mut grey: Vec<f32> = (0..w * h)
        .map(|i| {
            let [r, g, b] = p.at((i % w) as u32, (i / w) as u32);
            r * 0.2126 + g * 0.7152 + b * 0.0722
        })
        .collect();
    // Leaves and gravel would fill the page. A little blur leaves houses, horizons and people.
    let sigma = w.max(h) as f32 / 330.0;
    soften(&mut grey, w, h, sigma.max(0.8));
    let at = |x: usize, y: usize| grey[y * w + x];
    let mut steep = vec![[0f32; 3]; w * h];
    for y in 1..h - 1 {
        for x in 1..w - 1 {
            let row = |y: usize| (at(x + 1, y) - at(x - 1, y), at(x - 1, y) + 2.0 * at(x, y) + at(x + 1, y));
            let ((a, up), (b, _), (c, down)) = (row(y - 1), row(y), row(y + 1));
            let (gx, gy) = (a + 2.0 * b + c, down - up);
            steep[y * w + x] = [gx, gy, gx.hypot(gy)];
        }
    }
    // What counts as an edge depends on the picture: fog has faint ones.
    let mut all: Vec<f32> = steep.iter().map(|s| s[2]).collect();
    all.sort_by(f32::total_cmp);
    let share = |part: f32| all[((all.len() - 1) as f32 * part) as usize];
    let (low, high) = (share(0.8).max(0.025), share(0.92).max(0.07));
    let mut strong = vec![0u8; w * h];
    let mut open = Vec::new();
    for y in 1..h - 1 {
        for x in 1..w - 1 {
            let i = y * w + x;
            let [gx, gy, g] = steep[i];
            if g < low {
                continue;
            }
            // Only the ridge of an edge is drawn, so that a line is thin.
            let (dx, dy) = if gx.abs() > gy.abs() * 2.4 {
                (1, 0)
            } else if gy.abs() > gx.abs() * 2.4 {
                (0, 1)
            } else if gx * gy > 0.0 {
                (1, 1)
            } else {
                (-1, 1)
            };
            let side = |k: isize| steep[(i as isize + k * (dx + dy * w as isize)) as usize][2];
            if g < side(1) || g < side(-1) {
                continue;
            }
            strong[i] = 1;
            if g >= high {
                open.push(i);
            }
        }
    }
    // A faint piece stays when it goes on from a clear one.
    while let Some(i) = open.pop() {
        if strong[i] != 1 {
            continue;
        }
        strong[i] = 2;
        let (x, y) = (i % w, i / w);
        for ny in y.saturating_sub(1)..=(y + 1).min(h - 1) {
            for nx in x.saturating_sub(1)..=(x + 1).min(w - 1) {
                if strong[ny * w + nx] == 1 {
                    open.push(ny * w + nx);
                }
            }
        }
    }
    let mut ink: Vec<f32> = strong.iter().map(|s| f32::from(u8::from(*s == 2))).collect();
    soften(&mut ink, w, h, 0.65);
    for (o, v) in out.as_chunks_mut::<4>().0.iter_mut().zip(ink) {
        *o = [((v * 1.9).min(1.0) * 255.0 + 0.5) as u8; 4];
    }
    out
}

fn soften(field: &mut Vec<f32>, w: usize, h: usize, sigma: f32) {
    let far = (sigma * 3.0).ceil() as isize;
    let weights: Vec<f32> = (-far..=far).map(|d| (-(d * d) as f32 / (2.0 * sigma * sigma)).exp()).collect();
    let all: f32 = weights.iter().sum();
    for across in [true, false] {
        let old = field.clone();
        for y in 0..h {
            for x in 0..w {
                let v: f32 = weights
                    .iter()
                    .zip(-far..=far)
                    .map(|(k, d)| {
                        let (x, y) = if across { (x as isize + d, y as isize) } else { (x as isize, y as isize + d) };
                        k * old[y.clamp(0, h as isize - 1) as usize * w + x.clamp(0, w as isize - 1) as usize]
                    })
                    .sum();
                field[y * w + x] = v / all;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use crate::{Picture, Pixels};

    #[test]
    fn a_square_becomes_its_outline() {
        let (w, h) = (80u32, 60u32);
        let inside = |x: u32, y: u32| (20..60).contains(&x) && (15..45).contains(&y);
        let rgba = (0..w * h).flat_map(|i| if inside(i % w, i / w) { [220; 4] } else { [40; 4] }).collect();
        let out = super::lines(&Picture { wide: w, high: h, pixels: Pixels::Eight(rgba) });
        let at = |x: u32, y: u32| out[((y * w + x) * 4 + 3) as usize];
        assert!((18..22).any(|x| at(x, 30) > 150), "the left side is a line");
        assert!((13..17).any(|y| at(40, y) > 150), "the top is a line");
        assert_eq!((at(40, 30), at(5, 5)), (0, 0), "nothing is drawn where nothing changes");
        // Thin: a row crosses two lines and little more.
        assert!((0..w).filter(|x| at(*x, 30) > 60).count() <= 8);
    }

    #[test]
    fn an_even_picture_has_no_lines() {
        let out = super::lines(&Picture { wide: 40, high: 40, pixels: Pixels::Eight(vec![128; 6400]) });
        assert!(out.iter().all(|v| *v == 0));
    }
}
