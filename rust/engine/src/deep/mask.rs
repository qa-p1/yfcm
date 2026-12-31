//! Depth by hand, for photos of which nobody knows any: a few lines over somebody, a few beside them, and where the ground
//! ends. No learned model is used. What a line marks grows over everything that looks like it.
use std::{cmp::Reverse, collections::BinaryHeap};

use yfcm_core::parts::Marks;

use crate::{Grey, Picture};

/// Long side of the picture in which marks grow.
const LONG: usize = 288;
/// Depth of somebody who was marked, and of a wall behind them.
const NEAR: f32 = 0.88;
const FAR: f32 = 0.16;

struct Small {
    wide: usize,
    high: usize,
    c: Vec<[f32; 3]>,
}

/// A small copy in which equal steps look equal.
fn small(p: &Picture) -> Small {
    let k = LONG as f32 / p.wide.max(p.high) as f32;
    let side = |v: u32| ((v as f32 * k).round() as usize).max(8);
    let (wide, high) = (side(p.wide), side(p.high));
    let mut c = Vec::with_capacity(wide * high);
    for y in 0..high {
        for x in 0..wide {
            let range = |i: usize, n: usize, of: u32| {
                let a = (i * of as usize / n) as u32;
                (a, (((i + 1) * of as usize / n) as u32).max(a + 1).min(of))
            };
            let ((x0, x1), (y0, y1)) = (range(x, wide, p.wide), range(y, high, p.high));
            let (mut sum, mut n) = ([0.0f32; 3], 0.0);
            let (sx, sy) = (((x1 - x0) / 3).max(1) as usize, ((y1 - y0) / 3).max(1) as usize);
            for j in (y0..y1).step_by(sy) {
                for i in (x0..x1).step_by(sx) {
                    let q = p.at(i, j);
                    (0..3).for_each(|k| sum[k] += q[k]);
                    n += 1.0;
                }
            }
            let [r, g, b] = sum.map(|v| v / n);
            // Brightness, and two differences that a shadow changes less.
            let l = 0.30 * r + 0.59 * g + 0.11 * b;
            c.push([l, (r - g) * 1.5, (b - g) * 1.3]);
        }
    }
    Small { wide, high, c }
}

/// How many cells of a brush fall on each cell: 0 or 1.
fn drawn(s: (usize, usize), points: &[f32], size: f32, mut each: impl FnMut(usize)) {
    let long = s.0.max(s.1) as f32;
    let r = (size.clamp(0.002, 0.5) * long).max(0.8);
    let p: Vec<[f32; 2]> = points
        .as_chunks::<2>()
        .0
        .iter()
        .filter(|p| p[0].is_finite() && p[1].is_finite())
        .map(|p| [p[0] * s.0 as f32, p[1] * s.1 as f32])
        .collect();
    for i in 0..p.len() {
        let (a, b) = (p[i.saturating_sub(1)], p[i]);
        let d = [b[0] - a[0], b[1] - a[1]];
        let along = (d[0] * d[0] + d[1] * d[1]).max(1e-9);
        let range = |k: usize, most: usize| {
            let low = (a[k].min(b[k]) - r).max(0.0) as usize;
            (low, ((a[k].max(b[k]) + r + 1.0).max(0.0) as usize).min(most))
        };
        let ((x0, x1), (y0, y1)) = (range(0, s.0), range(1, s.1));
        for y in y0..y1 {
            for x in x0..x1 {
                let q = [x as f32 + 0.5 - a[0], y as f32 + 0.5 - a[1]];
                let t = ((q[0] * d[0] + q[1] * d[1]) / along).clamp(0.0, 1.0);
                if (q[0] - d[0] * t).hypot(q[1] - d[1] * t) < r {
                    each(y * s.0 + x);
                }
            }
        }
    }
}

/// How far each cell is from the marked ones, when steps over an edge are long.
fn ways(s: &Small, from: &[bool], noise: f32) -> Vec<f32> {
    let mut far = vec![f32::MAX; from.len()];
    let mut heap = BinaryHeap::new();
    // Bits of numbers above 0 are in the same order as the numbers.
    for (i, _) in from.iter().enumerate().filter(|(_, on)| **on) {
        far[i] = 0.0;
        heap.push(Reverse((0u32, i)));
    }
    while let Some(Reverse((bits, i))) = heap.pop() {
        let own = f32::from_bits(bits);
        if own > far[i] {
            continue;
        }
        let (x, y) = (i % s.wide, i / s.wide);
        for (dx, dy) in [(-1i32, 0i32), (1, 0), (0, -1), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)] {
            let (u, v) = (x as i32 + dx, y as i32 + dy);
            if u < 0 || v < 0 || u >= s.wide as i32 || v >= s.high as i32 {
                continue;
            }
            let j = v as usize * s.wide + u as usize;
            let (a, b) = (s.c[i], s.c[j]);
            let apart = (0..3).map(|k| (a[k] - b[k]).powi(2)).sum::<f32>().sqrt();
            let long = if dx != 0 && dy != 0 { std::f32::consts::SQRT_2 } else { 1.0 };
            let to = own + long * (0.012 + (apart - noise).max(0.0) * 3.0);
            if to < far[j] {
                far[j] = to;
                heap.push(Reverse((to.to_bits(), j)));
            }
        }
    }
    far
}

/// How far the ground is at a height of the picture, 0 to 1 from above.
fn ground(y: f32, horizon: f32) -> f32 {
    let h = horizon.clamp(0.0, 0.98);
    // On even ground depth grows evenly from the horizon to the feet.
    if y <= h { FAR * 0.4 } else { FAR * 0.4 + (y - h) / (1.0 - h) * (NEAR - FAR * 0.4) }
}

/// Depth out of marks alone. `photo` is the upright negative, small.
pub fn by_hand(photo: &Picture, marks: &Marks) -> Grey {
    let s = small(photo);
    let n = s.wide * s.high;
    let (mut near, mut away) = (vec![false; n], vec![false; n]);
    if let Some([x, y, w, h]) = marks.oval.filter(|o| o.iter().all(|v| v.is_finite())) {
        let (w, h) = (w.abs().max(0.01), h.abs().max(0.01));
        for i in 0..n {
            let u = ((i % s.wide) as f32 + 0.5) / s.wide as f32 - x;
            let v = ((i / s.wide) as f32 + 0.5) / s.high as f32 - y;
            let r = (u / w).hypot(v / h);
            near[i] = r < 0.62;
            // What stands below them may still be a part of them.
            away[i] = r > 1.25 && (v < h * 0.5 || u.abs() > w * 1.35);
        }
    }
    for l in &marks.lines {
        drawn((s.wide, s.high), &l.points, l.size, |i| (near[i], away[i]) = (!l.away, l.away));
    }
    let has = |v: &[bool]| v.iter().any(|b| *b);
    if has(&near) && !has(&away) {
        // Then the edge of the picture is behind them, where no line comes near it.
        for i in 0..n {
            let (x, y) = (i % s.wide, i / s.wide);
            away[i] = !near[i] && (y == 0 || x == 0 || x == s.wide - 1);
        }
    }
    let part: Vec<f32> = if has(&near) {
        let mut steps: Vec<f32> = (0..n - s.wide - 1)
            .step_by(3)
            .map(|i| (0..3).map(|k| (s.c[i][k] - s.c[i + 1][k]).powi(2)).sum::<f32>().sqrt())
            .collect();
        steps.sort_by(f32::total_cmp);
        // Even grounds are not quite even.
        let noise = steps[steps.len() / 2].min(0.03);
        let (a, b) = (ways(&s, &near, noise), ways(&s, &away, noise));
        a.iter()
            .zip(&b)
            .map(|(a, b)| {
                let k = b / (a + b).max(1e-9);
                let t = ((k - 0.38) / 0.24).clamp(0.0, 1.0);
                t * t * (3.0 - 2.0 * t)
            })
            .collect()
    } else {
        vec![0.0; n]
    };
    // Somebody is as near as the ground under their feet.
    let feet = (0..s.high).rev().find(|y| (0..s.wide).any(|x| part[y * s.wide + x] > 0.5)).unwrap_or(s.high);
    let feet = (feet as f32 + 1.0) / s.high as f32;
    let own = marks.ground.map_or(NEAR, |g| ground(feet, g).max(0.45));
    let cells = (0..n)
        .map(|i| {
            let y = ((i / s.wide) as f32 + 0.5) / s.high as f32;
            let behind = marks.ground.map_or(FAR, |g| ground(y, g));
            let v = behind + (own - behind) * part[i];
            (v * 255.0 + 0.5) as u8
        })
        .collect();
    Grey { wide: s.wide as u32, high: s.high as u32, cells }
}

/// Marks for the live picture, where nothing has time to grow: an oval with a soft edge. Colours find the edge afterwards.
pub fn sketch(marks: &Marks) -> Grey {
    let (wide, high) = (96usize, 96usize);
    let oval = marks.oval.filter(|o| o.iter().all(|v| v.is_finite()));
    let own = marks.ground.map_or(NEAR, |g| oval.map_or(NEAR, |o| ground((o[1] + o[3].abs()).min(1.0), g).max(0.45)));
    let cells = (0..wide * high)
        .map(|i| {
            let (x, y) = (((i % wide) as f32 + 0.5) / wide as f32, ((i / wide) as f32 + 0.5) / high as f32);
            let behind = marks.ground.map_or(FAR, |g| ground(y, g));
            let k = oval.map_or(0.0, |[a, b, w, h]| {
                let r = ((x - a) / w.abs().max(0.01)).hypot((y - b) / h.abs().max(0.01));
                1.0 - ((r - 0.85) / 0.35).clamp(0.0, 1.0)
            });
            ((behind + (own - behind) * k * k * (3.0 - 2.0 * k)) * 255.0 + 0.5) as u8
        })
        .collect();
    Grey { wide: wide as u32, high: high as u32, cells }
}

/// Depth that the camera knew, with what a person drew over it. `sharp` is the depth of what is in focus.
pub fn corrected(base: &Grey, marks: &Marks, sharp: f32) -> Grey {
    let size = (base.wide as usize, base.high as usize);
    let mut sorted = base.cells.clone();
    sorted.sort_unstable();
    let far = sorted.get(sorted.len() / 8).copied().unwrap_or(0);
    let near = (sharp.clamp(0.0, 1.0) * 255.0 + 0.5) as u8;
    let mut out = base.clone();
    for l in &marks.lines {
        let to = if l.away { far.min(near.saturating_sub(70)) } else { near };
        drawn(size, &l.points, l.size, |i| out.cells[i] = to);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Pixels;
    use yfcm_core::parts::Mark;

    /// Somebody in red before a green wall with a pattern, over a grey floor.
    fn scene() -> (Picture, impl Fn(f32, f32) -> bool) {
        let who = |x: f32, y: f32| {
            ((x - 0.5) / 0.10).hypot((y - 0.30) / 0.09) < 1.0 || ((x - 0.5).abs() < 0.16 && y > 0.37 && y < 0.88)
        };
        let (w, h) = (600u32, 800u32);
        let rgba = (0..w * h)
            .flat_map(|i| {
                let (x, y) = ((i % w) as f32 / w as f32, (i / w) as f32 / h as f32);
                let n = ((i * 7919) % 17) as f32 - 8.0;
                let c = if who(x, y) {
                    if y < 0.37 { [205.0, 160.0, 130.0] } else { [170.0, 40.0 + 30.0 * (y * 90.0).sin(), 40.0] }
                } else if y > 0.7 {
                    [120.0, 118.0, 112.0]
                } else {
                    [60.0, 110.0 + 18.0 * (x * 40.0).sin(), 70.0]
                };
                c.map(|v| (v + n) as u8).into_iter().chain([255])
            })
            .collect();
        (Picture { wide: w, high: h, pixels: Pixels::Eight(rgba) }, who)
    }

    /// Part of the cells that are on the wrong side.
    fn wrong(d: &Grey, who: &impl Fn(f32, f32) -> bool, line: u8) -> f32 {
        let bad = d
            .cells
            .iter()
            .enumerate()
            .filter(|(i, v)| {
                let (x, y) = ((*i as u32 % d.wide) as f32 + 0.5, (*i as u32 / d.wide) as f32 + 0.5);
                who(x / d.wide as f32, y / d.high as f32) != (**v > line)
            })
            .count();
        bad as f32 / d.cells.len() as f32
    }

    #[test]
    fn an_oval_around_somebody_finds_their_edge() {
        let (p, who) = scene();
        let d = by_hand(&p, &Marks { oval: Some([0.5, 0.55, 0.2, 0.36]), ..Marks::default() });
        assert!(wrong(&d, &who, 130) < 0.02, "{}", wrong(&d, &who, 130));
    }

    #[test]
    fn a_line_over_somebody_is_enough_and_another_beside_them_helps() {
        let (p, who) = scene();
        let over = Mark { points: vec![0.5, 0.25, 0.5, 0.8], size: 0.02, away: false };
        let one = by_hand(&p, &Marks { lines: vec![over.clone()], ..Marks::default() });
        assert!(wrong(&one, &who, 130) < 0.05, "{}", wrong(&one, &who, 130));
        let beside = Mark { points: vec![0.1, 0.1, 0.1, 0.9, 0.5, 0.96, 0.9, 0.9, 0.9, 0.1], size: 0.02, away: true };
        let two = by_hand(&p, &Marks { lines: vec![over, beside], ..Marks::default() });
        assert!(wrong(&two, &who, 130) < 0.015, "{}", wrong(&two, &who, 130));
    }

    #[test]
    fn ground_comes_nearer_to_the_feet() {
        let (p, _) = scene();
        let d = by_hand(&p, &Marks { ground: Some(0.5), ..Marks::default() });
        let at = |y: f32| d.at(0.1, y);
        assert!(at(0.2) == at(0.45) && at(0.6) < at(0.8) && at(0.8) < at(0.97));
        // Who stands on it is as near as the ground that they stand on.
        let d = by_hand(&p, &Marks { ground: Some(0.5), oval: Some([0.5, 0.55, 0.2, 0.36]), ..Marks::default() });
        assert!((d.at(0.5, 0.5) - d.at(0.1, 0.88)).abs() < 12.0, "{} {}", d.at(0.5, 0.5), d.at(0.1, 0.88));
    }

    #[test]
    fn a_brush_corrects_what_the_camera_thought() {
        let base = Grey { wide: 40, high: 40, cells: (0..1600).map(|i| if i % 40 < 20 { 40 } else { 200 }).collect() };
        let m = |away: bool, x: f32| Marks {
            lines: vec![Mark { points: vec![x, 0.2, x, 0.8], size: 0.1, away }],
            ..Marks::default()
        };
        assert_eq!(corrected(&base, &m(false, 0.2), 0.8).at(0.2, 0.5), 204.0);
        assert_eq!(corrected(&base, &m(true, 0.8), 0.8).at(0.8, 0.5), 40.0);
        assert_eq!(corrected(&base, &m(true, 0.8), 0.8).at(0.8, 0.05), 200.0);
    }

    #[test]
    fn a_sketch_is_near_in_the_oval_and_far_beside_it() {
        let d = sketch(&Marks { oval: Some([0.4, 0.5, 0.2, 0.3]), ..Marks::default() });
        assert!(d.at(0.4, 0.5) > 215.0 && d.at(0.9, 0.5) < 50.0 && d.at(0.4, 0.05) < 50.0);
        assert_eq!(sketch(&Marks::default()).cells.iter().max(), sketch(&Marks::default()).cells.iter().min());
    }

    #[test]
    fn a_picture_of_depth_turns_as_photos_do() {
        let g = Grey { wide: 3, high: 2, cells: vec![1, 2, 3, 4, 5, 6] };
        assert_eq!(g.turned(1, false).cells, [4, 1, 5, 2, 6, 3]);
        assert_eq!(g.turned(3, false).cells, [3, 6, 2, 5, 1, 4]);
        assert_eq!(g.turned(2, false).cells, [6, 5, 4, 3, 2, 1]);
        assert_eq!(g.turned(0, true).cells, [3, 2, 1, 6, 5, 4]);
    }

    #[test]
    fn marks_from_nowhere_do_no_harm() {
        let (p, _) = scene();
        let bad = Marks {
            oval: Some([f32::NAN; 4]),
            ground: Some(4.0),
            lines: vec![Mark { points: vec![f32::NAN, 0.0, 9.0, -9.0], size: 99.0, away: false }, Mark::default()],
        };
        assert_eq!(by_hand(&p, &bad).cells.len(), 216 * 288);
    }
}
