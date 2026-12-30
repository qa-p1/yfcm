//! Things that are found in a picture by looking at it: whether it is level, where the sky is, and what can cover a spot.
use crate::{Picture, edit::Grey};

/// A small picture to look at, brightness and colours from 0 to 1.
struct Seen {
    w: usize,
    h: usize,
    c: Vec<[f32; 3]>,
    l: Vec<f32>,
}
impl Seen {
    fn of(p: &Picture) -> Self {
        let c: Vec<[f32; 3]> = (0..p.wide * p.high).map(|i| p.at(i % p.wide, i / p.wide)).collect();
        let l = c.iter().map(|c| c[0] * 0.2126 + c[1] * 0.7152 + c[2] * 0.0722).collect();
        Self { w: p.wide as usize, h: p.high as usize, c, l }
    }
}

/// Means over a square of `r` cells to each side.
fn even(v: &[f32], w: usize, h: usize, r: usize) -> Vec<f32> {
    let line = |v: &[f32], n: usize, m: usize, step: usize, next: usize| {
        let mut out = vec![0.0; v.len()];
        for j in 0..m {
            let at = |i: usize| v[j * next + i * step];
            let mut sum: f32 = (0..=r.min(n - 1)).map(at).sum();
            for i in 0..n {
                let count = (i + r).min(n - 1) - i.saturating_sub(r) + 1;
                out[j * next + i * step] = sum / count as f32;
                if i + r + 1 < n {
                    sum += at(i + r + 1);
                }
                if i >= r {
                    sum -= at(i - r);
                }
            }
        }
        out
    };
    line(&line(v, w, h, 1, w), h, w, w, 1)
}

/// By how many degrees the picture should be turned clockwise so that its long straight lines lie flat or stand. `None`
/// when there are no lines that agree.
pub fn level(p: &Picture) -> Option<f32> {
    const STEP: f32 = 0.1;
    const MOST: f32 = 12.0;
    let s = Seen::of(p);
    if s.w < 64 || s.h < 64 {
        return None;
    }
    let soft = even(&even(&s.l, s.w, s.h, 2), s.w, s.h, 1);
    let bins = (2.0 * MOST / STEP) as usize + 1;
    let mut votes = vec![0f32; bins];
    let (mut gx, mut gy) = (vec![0f32; soft.len()], vec![0f32; soft.len()]);
    for y in 2..s.h - 2 {
        for x in 2..s.w - 2 {
            let at = |dx: isize, dy: isize| soft[(y as isize + dy) as usize * s.w + (x as isize + dx) as usize];
            let i = y * s.w + x;
            gx[i] = (at(1, 0) - at(-1, 0)) * 2.0 + at(1, 1) - at(-1, 1) + at(1, -1) - at(-1, -1) + at(2, 0) - at(-2, 0);
            gy[i] = (at(0, 1) - at(0, -1)) * 2.0 + at(1, 1) - at(1, -1) + at(-1, 1) - at(-1, -1) + at(0, 2) - at(0, -2);
        }
    }
    // The way of a line is asked of its whole neighbourhood, so that leaves and stones have no voice.
    let means = |f: &dyn Fn(usize) -> f32| even(&(0..soft.len()).map(f).collect::<Vec<_>>(), s.w, s.h, 5);
    let (xx, yy, xy) = (means(&|i| gx[i] * gx[i]), means(&|i| gy[i] * gy[i]), means(&|i| gx[i] * gy[i]));
    for i in 0..soft.len() {
        let strong = xx[i] + yy[i];
        let along = ((xx[i] - yy[i]).powi(2) + 4.0 * xy[i] * xy[i]).sqrt();
        if strong < 0.0015 || along < 0.94 * strong {
            continue;
        }
        // The way across the line. Of a line that lies flat it is 90 degrees.
        let across = 0.5 * (2.0 * xy[i]).atan2(xx[i] - yy[i]).to_degrees();
        let off = (across + 45.0).rem_euclid(90.0) - 45.0;
        if off.abs() < MOST {
            // A horizon counts more than the walls of a house, which run together by themselves.
            let lies = across.abs() > 45.0;
            votes[((off + MOST) / STEP) as usize] += strong.sqrt().min(0.5) * if lies { 1.5 } else { 1.0 };
        }
    }
    let smooth = even(&even(&votes, bins, 1, 4), bins, 1, 4);
    let (best, most) = smooth.iter().enumerate().max_by(|a, b| a.1.total_cmp(b.1))?;
    let mean = smooth.iter().sum::<f32>() / bins as f32;
    let heard = votes.iter().sum::<f32>();
    if heard < soft.len() as f32 * 0.0015 || *most < 2.6 * mean {
        return None;
    }
    // The middle of the votes around the best one.
    let near = best.saturating_sub(5)..(best + 6).min(bins);
    let all: f32 = near.clone().map(|i| smooth[i]).sum();
    let at: f32 = near.map(|i| smooth[i] * ((i as f32 + 0.5) * STEP - MOST)).sum::<f32>() / all;
    // Lines that fall to the right by some degrees are put right by turning the other way.
    Some(-at)
}

/// The sky, as a grey picture of the same size: 255 is sky. `None` when there is none that can be told from the rest.
pub fn sky(p: &Picture) -> Option<Grey> {
    let s = Seen::of(p);
    let (w, h) = (s.w, s.h);
    if w < 32 || h < 32 {
        return None;
    }
    let mean = even(&s.l, w, h, 2);
    let square = even(&s.l.iter().map(|v| v * v).collect::<Vec<_>>(), w, h, 2);
    let rough = |i: usize| (square[i] - mean[i] * mean[i]).max(0.0).sqrt();
    let middle = {
        let mut v = s.l.clone();
        v.sort_by(f32::total_cmp);
        v[v.len() / 2]
    };
    // Blue, or bright and nearly grey, or the warm light of an evening that is brighter than the ground.
    let like = |i: usize| {
        let [r, g, b] = s.c[i];
        let blue = b > r * 1.06 && b > g * 0.98 && b > 0.18;
        let pale = s.l[i] > 0.55 && r.max(g).max(b) - r.min(g).min(b) < 0.16;
        let warm = s.l[i] > (middle * 1.12).max(0.30) && b > 0.12;
        blue || pale || warm
    };
    let mut on = vec![false; w * h];
    let mut line: Vec<usize> = (0..w).filter(|x| like(*x) && rough(*x) < 0.035).collect();
    if line.len() * 5 < w {
        return None;
    }
    line.iter().for_each(|i| on[*i] = true);
    while let Some(i) = line.pop() {
        let (x, y) = (i % w, i / w);
        let near =
            [(x > 0).then(|| i - 1), (x + 1 < w).then(|| i + 1), (y > 0).then(|| i - w), (y + 1 < h).then(|| i + w)];
        for j in near.into_iter().flatten() {
            let step = (0..3).map(|k| (s.c[i][k] - s.c[j][k]).abs()).fold(0.0, f32::max);
            // Clouds are soft. A roof and leaves are not.
            if !on[j] && step < 0.045 && rough(j) < 0.05 && like(j) {
                on[j] = true;
                line.push(j);
            }
        }
    }
    let share = on.iter().filter(|v| **v).count() as f32 / (w * h) as f32;
    // Sky gets less from top to bottom. A white wall fills the picture down to the ground.
    let part =
        |from: usize, to: usize| on[from * w..to * w].iter().filter(|v| **v).count() as f32 / ((to - from) * w) as f32;
    if share < 0.04 || part(h * 9 / 10, h) > 0.5 || part(0, h / 5) < part(h * 4 / 5, h) + 0.15 {
        return None;
    }
    // Small holes, like wires and birds, belong to it; then its edge follows the picture.
    let mut v: Vec<f32> = on.iter().map(|b| f32::from(u8::from(*b))).collect();
    v = even(&v, w, h, 2).iter().map(|m| ((m - 0.35) / 0.3).clamp(0.0, 1.0)).collect();
    let guide: Vec<f32> = s.c.iter().map(|c| 0.25 * c[0] + 0.25 * c[1] + 0.5 * c[2]).collect();
    let r = (w.max(h) / 90).max(3);
    let mg = even(&guide, w, h, r);
    let mv = even(&v, w, h, r);
    let gg = even(&guide.iter().map(|v| v * v).collect::<Vec<_>>(), w, h, r);
    let gv = even(&guide.iter().zip(&v).map(|(a, b)| a * b).collect::<Vec<_>>(), w, h, r);
    let a: Vec<f32> = (0..w * h).map(|i| (gv[i] - mg[i] * mv[i]) / (gg[i] - mg[i] * mg[i] + 4e-4)).collect();
    let b: Vec<f32> = (0..w * h).map(|i| mv[i] - a[i] * mg[i]).collect();
    let (a, b) = (even(&a, w, h, r), even(&b, w, h, r));
    let cells =
        (0..w * h).map(|i| ((((a[i] * guide[i] + b[i]) - 0.12) / 0.76).clamp(0.0, 1.0) * 255.0 + 0.5) as u8).collect();
    Some(Grey { wide: w as u32, high: h as u32, cells })
}

/// Where to take the cover for a spot from: a place near it whose rim is like the rim of the spot, and which has no spot of
/// its own. Places are parts of the picture, `size` a part of its longer side.
pub fn cover(p: &Picture, at: [f32; 2], size: f32, others: &[[f32; 3]]) -> [f32; 2] {
    let (w, h) = (p.wide as f32, p.high as f32);
    let long = w.max(h);
    let r = (size * long).max(1.5);
    let look = |x: f32, y: f32| p.at((x.clamp(0.0, w - 1.0)) as u32, (y.clamp(0.0, h - 1.0)) as u32);
    let (cx, cy) = (at[0] * w, at[1] * h);
    let turns = |n: usize, of: usize| (n as f32 / of as f32 * std::f32::consts::TAU).sin_cos();
    let rim: Vec<([f32; 2], [f32; 3])> = (0..48)
        .map(|i| {
            let (s, c) = turns(i, 24);
            let far = r * if i < 24 { 1.08 } else { 1.35 };
            ([c * far, s * far], look(cx + c * far, cy + s * far))
        })
        .collect();
    let mut best = (f32::MAX, [0.0; 2]);
    for ring in 0..7 {
        let far = r * (2.3 + ring as f32 * 0.75);
        for n in 0..28 {
            let (s, c) = turns(n * 2 + ring % 2, 56);
            let (x, y) = (cx + c * far, cy + s * far);
            let inside = x > r && y > r && x < w - r && y < h - r;
            let busy = others.iter().any(|o| (o[0] * w - x).hypot(o[1] * h - y) < r + o[2] * long);
            if !inside || busy {
                continue;
            }
            let mut mean = [0.0; 3];
            let seen: Vec<[f32; 3]> = rim
                .iter()
                .map(|(d, own)| {
                    let c = look(x + d[0], y + d[1]);
                    [0, 1, 2].map(|k| c[k] - own[k])
                })
                .collect();
            seen.iter().for_each(|d| (0..3).for_each(|k| mean[k] += d[k] / rim.len() as f32));
            // An even difference is taken off when the spot is covered. What counts is whether the lines go on.
            let off: f32 =
                seen.iter().map(|d| (0..3).map(|k| (d[k] - mean[k]).powi(2)).sum::<f32>()).sum::<f32>() / 48.0;
            let step: f32 = mean.iter().map(|m| m * m).sum();
            // Something inside that the rim does not have is another spot.
            let around = [0, 1, 2].map(|k| rim.iter().map(|(d, _)| look(x + d[0], y + d[1])[k]).sum::<f32>() / 48.0);
            let odd = (0..13)
                .map(|i| {
                    let (s, c) = turns(i, 13);
                    let far = r * 0.7 * (i % 4) as f32 / 3.0;
                    let v = look(x + c * far, y + s * far);
                    (0..3).map(|k| (v[k] - around[k]).powi(2)).sum::<f32>()
                })
                .fold(0.0, f32::max);
            let bad = off + step * 0.08 + odd * 0.25 + far / r * 2e-5;
            if bad < best.0 {
                best = (bad, [x / w, y / h]);
            }
        }
    }
    if best.0 == f32::MAX { at } else { best.1 }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Pixels;

    fn picture(w: u32, h: u32, at: impl Fn(f32, f32) -> [f32; 3]) -> Picture {
        let pixels = (0..w * h)
            .flat_map(|i| {
                let c = at((i % w) as f32, (i / w) as f32);
                [c[0], c[1], c[2], 1.0].map(|v| (v.clamp(0.0, 1.0) * 255.0) as u8)
            })
            .collect();
        Picture { wide: w, high: h, pixels: Pixels::Eight(pixels) }
    }
    fn dice(x: f32, y: f32) -> f32 {
        let v = (x * 12.989_8 + y * 78.233).sin() * 43_758.547;
        v - v.floor()
    }

    #[test]
    fn a_crooked_horizon_is_found() {
        for degrees in [-7.3f32, -2.0, 0.0, 1.4, 5.0] {
            // The ground falls to the right by some degrees.
            let k = degrees.to_radians().tan();
            let p = picture(480, 360, |x, y| {
                let far = y - (180.0 + (x - 240.0) * k);
                let ground = (far + 0.5).clamp(0.0, 1.0);
                let grass = 0.06 * dice(x, y);
                [0, 1, 2].map(|i| [0.6, 0.75, 0.9][i] * (1.0 - ground) + ([0.25, 0.3, 0.15][i] + grass) * ground)
            });
            let got = level(&p).unwrap();
            assert!((got + degrees).abs() < 0.3, "{degrees} was found as {got}");
        }
    }

    #[test]
    fn a_picture_without_lines_is_left_alone() {
        assert_eq!(level(&picture(300, 300, |x, y| [dice(x, y); 3])), None);
        assert_eq!(level(&picture(300, 300, |_, _| [0.5; 3])), None);
        let round = picture(300, 300, |x, y| [((x - 150.0).hypot(y - 150.0) / 12.0).sin() * 0.4 + 0.5; 3]);
        assert_eq!(level(&round), None);
    }

    #[test]
    fn the_sky_ends_at_the_roofs() {
        let roof = |x: f32| 120.0 + if (100.0..180.0).contains(&x) { -50.0 } else { 0.0 } + 0.1 * x;
        let day = |x: f32, y: f32| {
            if y < roof(x) {
                let cloud = 0.12 * ((x / 60.0).sin() * (y / 40.0).cos()).max(0.0);
                [0.40 + cloud, 0.58 + cloud, 0.88]
            } else {
                [0.45 + 0.2 * dice(x, y), 0.35 + 0.2 * dice(y, x), 0.28]
            }
        };
        let g = sky(&picture(400, 300, day)).unwrap();
        let at = |x: u32, y: u32| g.cells[(y * 400 + x) as usize];
        assert!(at(50, 40) > 240 && at(300, 100) > 240 && at(140, 50) > 240);
        assert!(at(140, 100) < 20 && at(50, 200) < 10 && at(390, 290) < 10);
        let wrong = (0..400 * 300).filter(|i| {
            let (x, y) = ((i % 400) as f32, (i / 400) as f32);
            (y - roof(x)).abs() > 5.0
                && (x - 100.0).abs() > 5.0
                && (x - 180.0).abs() > 5.0
                && (g.cells[*i as usize] > 128) != (y < roof(x))
        });
        assert!(wrong.count() < 400);
    }

    #[test]
    fn a_room_has_no_sky() {
        assert!(sky(&picture(400, 300, |x, y| [0.3 + 0.1 * dice(x, y), 0.2, 0.1])).is_none());
        assert!(sky(&picture(400, 300, |_, _| [0.9; 3])).is_none(), "a white wall");
    }

    #[test]
    fn a_spot_is_covered_by_something_like_its_place() {
        // Left a wall, right the sea. The spot is on the wall near the sea.
        let p = picture(400, 300, |x, y| {
            if (x - 180.0).hypot(y - 150.0) < 6.0 {
                [0.0; 3]
            } else if x < 200.0 {
                [0.8, 0.6, 0.4]
            } else {
                [0.1, 0.3, 0.6 + 0.1 * (y / 5.0).sin()]
            }
        });
        let [x, _] = cover(&p, [0.45, 0.5], 0.02, &[]);
        assert!(x * 400.0 < 190.0, "{x}");
        // Not from another spot, and not from the outside.
        let [x, y] = cover(&p, [0.01, 0.01], 0.02, &[[0.45, 0.5, 0.02]]);
        assert!(x > 0.02 && y > 0.02 && (x * 400.0 - 180.0).hypot(y * 300.0 - 150.0) > 12.0);
    }
}
