//! How a hand has turned the camera since the first frame, to a small part of a pixel.
//!
//! A hand turns a phone much more than it moves it, and a turned camera sees the same picture through another window. So
//! three numbers are enough: a turn around the way across, the way down and the way ahead.
use crate::join::{Grey, shift};

/// A turn as an axis with its angle as length, in radians. Across, down, ahead, as the camera sees them.
pub type Turn = [f32; 3];
pub type Mat = [[f32; 3]; 3];

pub const STILL: Mat = [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]];

pub fn mul(a: &Mat, b: &Mat) -> Mat {
    std::array::from_fn(|r| std::array::from_fn(|c| (0..3).map(|k| a[r][k] * b[k][c]).sum()))
}
pub fn on(m: &Mat, v: [f32; 3]) -> [f32; 3] {
    std::array::from_fn(|r| (0..3).map(|k| m[r][k] * v[k]).sum())
}
pub fn flipped(m: &Mat) -> Mat {
    std::array::from_fn(|r| std::array::from_fn(|c| m[c][r]))
}

/// The matrix of a turn.
pub fn matrix(t: Turn) -> Mat {
    let a = (t[0] * t[0] + t[1] * t[1] + t[2] * t[2]).sqrt();
    if a < 1e-9 {
        return [[1.0, -t[2], t[1]], [t[2], 1.0, -t[0]], [-t[1], t[0], 1.0]];
    }
    let [x, y, z] = t.map(|v| v / a);
    let (s, c) = a.sin_cos();
    let k = 1.0 - c;
    [
        [c + x * x * k, x * y * k - z * s, x * z * k + y * s],
        [y * x * k + z * s, c + y * y * k, y * z * k - x * s],
        [z * x * k - y * s, z * y * k + x * s, c + z * z * k],
    ]
}

/// The turn of a matrix.
pub fn turn_of(m: &Mat) -> Turn {
    let v = [m[2][1] - m[1][2], m[0][2] - m[2][0], m[1][0] - m[0][1]];
    let s = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt() / 2.0;
    let c = (m[0][0] + m[1][1] + m[2][2] - 1.0) / 2.0;
    let a = s.atan2(c);
    if s < 1e-7 { v.map(|v| v / 2.0) } else { v.map(|v| v / (2.0 * s) * a) }
}

/// From a place in the first picture to the same place in a later one. Both count in parts of the long side from the
/// middle. `focal` is the length of the lens in the same unit.
pub fn window(turn: &Mat, focal: f32) -> Mat {
    // K R K⁻¹ with K = diag(f, f, 1).
    let mut m = *turn;
    for r in 0..2 {
        m[r][2] *= focal;
        m[2][r] /= focal;
    }
    m
}
pub fn through(m: &Mat, p: [f32; 2]) -> [f32; 2] {
    let v = on(m, [p[0], p[1], 1.0]);
    [v[0] / v[2], v[1] / v[2]]
}

/// Solves three equations. `None` when they say nothing.
pub(super) fn solve(mut a: [[f64; 4]; 3]) -> Option<[f64; 3]> {
    for i in 0..3 {
        let p = (i..3).max_by(|x, y| a[*x][i].abs().total_cmp(&a[*y][i].abs()))?;
        a.swap(i, p);
        if a[i][i].abs() < 1e-12 {
            return None;
        }
        for r in 0..3 {
            if r != i {
                let k = a[r][i] / a[i][i];
                for c in i..4 {
                    a[r][c] -= k * a[i][c];
                }
            }
        }
    }
    Some([0, 1, 2].map(|i| a[i][3] / a[i][i]))
}

/// A place of the first picture where something changes, so that a turn can be told by it.
struct Mark {
    x: f32,
    y: f32,
    v: f32,
}

struct Level {
    grey: Grey,
    marks: Vec<Mark>,
}

/// Where the camera looks now, against the first picture.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Aligned {
    pub turn: Mat,
    /// Part of the marks that are where they should be, 0 to 1. Things that move by themselves are not.
    pub sure: f32,
}

pub struct Aligner {
    focal: f32,
    levels: Vec<Level>,
    small: Grey,
    now: Mat,
}

fn halves(g: Grey, until: usize) -> Vec<Grey> {
    let mut out = vec![g];
    while let Some(last) = out.last()
        && last.wide.max(last.high) / 2 >= until
    {
        out.push(last.half());
    }
    out
}

impl Aligner {
    /// `first` is the picture that all others are laid on, 480 to 640 pixels large.
    pub fn new(first: Grey, focal: f32) -> Self {
        let mut a =
            Self { focal: focal.clamp(0.2, 20.0), levels: Vec::new(), small: Grey::new(0, 0, Vec::new()), now: STILL };
        a.anew(first);
        a
    }

    /// The same view with less noise, joined out of the frames so far.
    pub fn anew(&mut self, first: Grey) {
        let all = halves(first, 60);
        if let Some(s) = all.iter().find(|g| g.wide.max(g.high) <= 256).or(all.last()) {
            self.small = s.clone();
        }
        self.levels = all.into_iter().map(|g| Level { marks: marks(&g), grey: g }).collect();
    }

    /// Lays the next picture on the first. `hint` is what the motion sensors say.
    pub fn see(&mut self, g: Grey, hint: Option<Mat>) -> Aligned {
        let all = halves(g, 60);
        let mut best: Option<Aligned> = None;
        let mut starts = vec![self.now];
        starts.extend(hint);
        for start in starts {
            let found = self.follow(&all, start);
            if best.is_none_or(|b| found.sure > b.sure) {
                best = Some(found);
            }
            if found.sure > 0.6 {
                break;
            }
        }
        // It jumped, or this is the first look after a long way: the whole pictures are compared.
        if best.is_none_or(|b| b.sure < 0.45)
            && let Some(g) = all.iter().find(|g| (g.wide, g.high) == (self.small.wide, self.small.high))
        {
            let (dx, dy, _) = shift(&self.small, g);
            let f = self.focal * self.small.wide.max(self.small.high) as f32;
            // Things that are further right: the camera turned to the left.
            let found = self.follow(&all, matrix([-(dy / f).atan(), (dx / f).atan(), 0.0]));
            if best.is_none_or(|b| found.sure > b.sure) {
                best = Some(found);
            }
        }
        let out = best.unwrap_or(Aligned { turn: self.now, sure: 0.0 });
        if out.sure > 0.35 {
            self.now = out.turn;
        }
        out
    }

    fn follow(&self, all: &[Grey], start: Mat) -> Aligned {
        let mut turn = start;
        let mut sure = 0.0;
        for (n, (l, g)) in self.levels.iter().zip(all).enumerate().rev() {
            for _ in 0..if n == 0 { 5 } else { 9 } {
                let (step, part) = self.step(l, g, &turn);
                sure = part;
                let Some(d) = step else { break };
                turn = mul(&matrix(d), &turn);
                let f = self.focal * g.wide.max(g.high) as f32;
                if (d[0] * f).hypot(d[1] * f).max((d[2] * g.wide as f32 / 2.0).abs()) < 0.004 {
                    break;
                }
            }
        }
        // Errors of many small steps would make the matrix lean.
        Aligned { turn: matrix(turn_of(&turn)), sure }
    }

    /// One round: which small turn makes the marks fit better.
    fn step(&self, l: &Level, g: &Grey, turn: &Mat) -> (Option<Turn>, f32) {
        let long = g.wide.max(g.high) as f32;
        let f = self.focal * long;
        let (cx, cy) = ((l.grey.wide as f32 - 1.0) / 2.0, (l.grey.high as f32 - 1.0) / 2.0);
        let mut seen = Vec::with_capacity(l.marks.len());
        for m in &l.marks {
            let d = on(turn, [(m.x - cx) / f, (m.y - cy) / f, 1.0]);
            if d[2] < 0.1 {
                continue;
            }
            let (x, y) = (f * d[0] / d[2] + cx, f * d[1] / d[2] + cy);
            let Some(v) = g.at(x, y) else { continue };
            let (Some(a), Some(b)) = (g.at(x - 1.0, y), g.at(x + 1.0, y)) else { continue };
            let (Some(c), Some(e)) = (g.at(x, y - 1.0), g.at(x, y + 1.0)) else { continue };
            seen.push((v - m.v, (b - a) / 2.0, (e - c) / 2.0, d, m.v));
        }
        if seen.len() < 40 {
            return (None, 0.0);
        }
        // Another light everywhere is no movement: what fits best as `more · v + mid` is taken off.
        let middle = |v: &mut Vec<f32>| {
            let n = v.len() / 2;
            *v.select_nth_unstable_by(n, f32::total_cmp).1
        };
        let mut mid = middle(&mut seen.iter().map(|s| s.0).collect());
        let mut spread = middle(&mut seen.iter().map(|s| (s.0 - mid).abs()).collect()).max(0.004);
        let (mut n, mut sv, mut se, mut vv, mut ve) = (1e-6f32, 0.0, 0.0, 0.0, 0.0);
        for (e, .., v) in seen.iter().filter(|s| (s.0 - mid).abs() < 4.0 * spread) {
            (n, sv, se, vv, ve) = (n + 1.0, sv + v, se + e, vv + v * v, ve + v * e);
        }
        let more = ((ve - sv * se / n) / (vv - sv * sv / n).max(1e-6)).clamp(-0.5, 0.5);
        for s in &mut seen {
            s.0 -= more * s.4;
        }
        mid = middle(&mut seen.iter().map(|s| s.0).collect());
        spread = middle(&mut seen.iter().map(|s| (s.0 - mid).abs()).collect()).clamp(0.004, spread);
        let far = 3.0 * spread;
        let mut a = [[0.0f64; 4]; 3];
        let mut good = 0;
        for (e, gx, gy, d, _) in &seen {
            let e = e - mid;
            let t = e / far;
            // A mark fits when it is off by less than its own edge would make it for a third of a pixel.
            good += usize::from(e.abs() < (gx.hypot(*gy) * 0.5).max(0.012));
            if t.abs() >= 1.0 {
                continue;
            }
            let w = f64::from((1.0 - t * t).powi(2));
            let [x, y, z] = *d;
            // d × for each axis, seen through the lens.
            let to = |dx: f32, dy: f32, dz: f32| {
                let u = f * (dx * z - x * dz) / (z * z);
                let v = f * (dy * z - y * dz) / (z * z);
                f64::from(gx * u + gy * v)
            };
            let j = [to(0.0, -z, y), to(z, 0.0, -x), to(-y, x, 0.0)];
            for r in 0..3 {
                for c in 0..3 {
                    a[r][c] += w * j[r] * j[c];
                }
                a[r][3] -= w * j[r] * f64::from(e);
            }
        }
        for (r, row) in a.iter_mut().enumerate() {
            row[r] += 1e-9 + row[r] * 1e-6;
        }
        let part = good as f32 / l.marks.len().max(1) as f32;
        (solve(a).map(|d| d.map(|v| (v as f32).clamp(-0.2, 0.2))), part)
    }
}

/// Places with an edge, spread over the whole picture: a bright sign in a corner must not be all that counts.
fn marks(g: &Grey) -> Vec<Mark> {
    const CELL: usize = 8;
    let mut out = Vec::new();
    for by in (1..g.high.saturating_sub(1)).step_by(CELL) {
        for bx in (1..g.wide.saturating_sub(1)).step_by(CELL) {
            let mut all: Vec<(f32, usize, usize)> = Vec::with_capacity(CELL * CELL);
            for y in by..(by + CELL).min(g.high - 1) {
                for x in bx..(bx + CELL).min(g.wide - 1) {
                    let v = |x: usize, y: usize| g.v[y * g.wide + x];
                    let e = (v(x + 1, y) - v(x - 1, y)).hypot(v(x, y + 1) - v(x, y - 1)) / 2.0;
                    all.push((e, x, y));
                }
            }
            all.sort_by(|a, b| b.0.total_cmp(&a.0));
            out.extend(all.iter().take(8).filter(|m| m.0 > 0.006).map(|(_, x, y)| Mark {
                x: *x as f32,
                y: *y as f32,
                v: g.v[y * g.wide + x],
            }));
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::join::world;

    const F: f32 = 0.7;

    /// What a camera sees that was turned, with noise and somebody who walks by.
    fn seen(turn: &Mat, noise: f32, walks: Option<f32>, gain: f32) -> Grey {
        let (w, h) = (480usize, 360usize);
        // From a place in the later picture back to the first one.
        let m = window(&flipped(turn), F);
        // Noise is another one in each frame.
        let mut dice = turn.iter().flatten().fold(7u32, |d, v| d.rotate_left(5) ^ v.to_bits());
        let v = (0..w * h)
            .map(|i| {
                let p = [(i % w) as f32 - 239.5, (i / w) as f32 - 179.5];
                let q = through(&m, p.map(|v| v / 480.0)).map(|v| v * 480.0);
                dice = dice.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                let n = ((dice >> 16) as f32 / 32_768.0 - 1.0) * noise;
                match walks {
                    Some(x) if (p[0] - x).abs() < 50.0 && p[1] > -60.0 => 0.9 + n,
                    _ => (world(q[0] * 0.5 + 300.0, q[1] * 0.5 + 200.0)) * gain + n,
                }
            })
            .collect();
        Grey::new(w, h, v)
    }

    /// Pixels between where a corner is and where it was found.
    fn off(a: &Mat, b: &Mat) -> f32 {
        [[0.0, 0.0], [0.45, 0.3], [-0.45, 0.3], [0.45, -0.3]]
            .map(|p| {
                let (p, q) = (through(&window(a, F), p), through(&window(b, F), p));
                (p[0] - q[0]).hypot(p[1] - q[1]) * 480.0
            })
            .into_iter()
            .fold(0.0, f32::max)
    }

    #[test]
    fn a_turn_goes_into_a_matrix_and_back() {
        for t in [[0.0, 0.0, 0.0], [0.1, -0.2, 0.05], [0.0, 0.0, 1.5]] {
            let back = turn_of(&matrix(t));
            assert!((0..3).all(|i| (back[i] - t[i]).abs() < 1e-5), "{t:?} {back:?}");
        }
    }

    #[test]
    fn a_hand_is_followed_to_a_part_of_a_pixel() {
        let mut a = Aligner::new(seen(&STILL, 0.0, None, 1.0), F);
        // It drifts away and turns, frame by frame.
        for i in 1..=12 {
            let k = i as f32 / 12.0;
            let turn = matrix([0.03 * k, -0.05 * k, 0.04 * k]);
            let got = a.see(seen(&turn, 0.02, None, 1.0 + 0.1 * k), None);
            assert!(off(&got.turn, &turn) < 0.12, "{i}: {} sure {}", off(&got.turn, &turn), got.sure);
            assert!(got.sure > 0.6, "{i}: {}", got.sure);
        }
    }

    #[test]
    fn somebody_who_walks_by_does_not_pull_it_along() {
        let mut a = Aligner::new(seen(&STILL, 0.01, Some(-150.0), 1.0), F);
        for i in 1..=10 {
            let turn = matrix([0.002 * i as f32, 0.001 * i as f32, 0.0]);
            let got = a.see(seen(&turn, 0.01, Some(-150.0 + 30.0 * i as f32), 1.0), None);
            assert!(off(&got.turn, &turn) < 0.12, "{i}: {}", off(&got.turn, &turn));
        }
    }

    #[test]
    fn a_jump_is_found_and_another_place_is_not() {
        let mut a = Aligner::new(seen(&STILL, 0.01, None, 1.0), F);
        let turn = matrix([-0.08, 0.17, 0.02]);
        let got = a.see(seen(&turn, 0.01, None, 1.0), None);
        assert!(off(&got.turn, &turn) < 0.3 && got.sure > 0.4, "{} {}", off(&got.turn, &turn), got.sure);
        let before = a.now;
        let other = a.see(seen(&matrix([1.2, 0.9, 0.0]), 0.01, None, 1.0), None);
        assert!(other.sure < 0.35, "{}", other.sure);
        assert_eq!(a.now, before);
        // The sensors know where it went, further than the pictures can tell.
        let far = matrix([0.0, 0.42, 0.15]);
        let hint = mul(&matrix([0.004, -0.003, 0.002]), &far);
        let got = a.see(seen(&far, 0.0, None, 1.0), Some(hint));
        assert!(off(&got.turn, &far) < 0.4, "{} {}", off(&got.turn, &far), got.sure);
    }
}
