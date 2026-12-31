//! Finds stars, and how the sky has turned around its pole.
use super::align::{Mat, matrix, mul, on, solve, turn_of};
use crate::join::Grey;

/// A star in pixels from the middle of the picture.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Star {
    pub x: f32,
    pub y: f32,
    pub bright: f32,
}

/// Points of light that are smaller than anything on the ground, the brightest first.
pub fn stars(g: &Grey, most: usize) -> Vec<Star> {
    const RING: [(i32, i32); 12] =
        [(4, 0), (3, 2), (2, 3), (0, 4), (-2, 3), (-3, 2), (-4, 0), (-3, -2), (-2, -3), (0, -4), (2, -3), (3, -2)];
    if g.wide < 16 || g.high < 16 {
        return Vec::new();
    }
    let v = |x: i32, y: i32| g.v[y as usize * g.wide + x as usize];
    // How much neighbours differ: the noise.
    let mut some: Vec<f32> = (g.v.chunks_exact(g.wide).step_by(7))
        .flat_map(|r| r.windows(2).step_by(5).map(|w| (w[0] - w[1]).abs()))
        .collect();
    let n = some.len() / 2;
    let noise = *some.select_nth_unstable_by(n, f32::total_cmp).1 * 1.05;
    let over = (noise * 5.0).max(0.02);
    let mut out = Vec::new();
    for y in 5..g.high as i32 - 5 {
        for x in 5..g.wide as i32 - 5 {
            let c = v(x, y);
            if c < v(x - 1, y) || c <= v(x + 1, y) || c < v(x, y - 1) || c <= v(x, y + 1) {
                continue;
            }
            // Brighter than all around it. A roof or a wire goes on in some direction.
            let rim = RING.iter().map(|(i, j)| v(x + i, y + j)).fold(f32::MIN, f32::max);
            if c - rim < over {
                continue;
            }
            let low = RING.iter().map(|(i, j)| v(x + i, y + j)).sum::<f32>() / RING.len() as f32;
            let (mut sx, mut sy, mut all) = (0.0, 0.0, 0.0);
            for j in -2..=2 {
                for i in -2..=2 {
                    let w = (v(x + i, y + j) - low).max(0.0).powi(2);
                    sx += w * i as f32;
                    sy += w * j as f32;
                    all += w;
                }
            }
            out.push(Star {
                x: x as f32 + sx / all.max(1e-9) - (g.wide as f32 - 1.0) / 2.0,
                y: y as f32 + sy / all.max(1e-9) - (g.high as f32 - 1.0) / 2.0,
                bright: c - low,
            });
        }
    }
    out.sort_by(|a, b| b.bright.total_cmp(&a.bright));
    out.truncate(most);
    out
}

/// The turn that brings `first` onto `now`, beginning from `start`. `f` is the length of the lens in pixels. `None` when too
/// few stars agree.
pub fn turned(first: &[Star], now: &[Star], f: f32, start: Mat) -> Option<(Mat, usize)> {
    let mut turn = start;
    let mut found = 0;
    for round in 0..12 {
        let near = [7.0f32, 5.0, 3.5, 2.5, 2.0, 1.5][round.min(5)];
        let mut a = [[0.0f64; 4]; 3];
        found = 0;
        for s in first {
            let d = on(&turn, [s.x / f, s.y / f, 1.0]);
            if d[2] < 0.05 {
                continue;
            }
            let p = [f * d[0] / d[2], f * d[1] / d[2]];
            let off = |t: &&Star| (t.x - p[0]).hypot(t.y - p[1]);
            let Some(t) = now.iter().min_by(|a, b| off(a).total_cmp(&off(b))).filter(|t| off(t) < near) else {
                continue;
            };
            found += 1;
            let k = off(&t) / near;
            let w = f64::from((1.0 - k * k).powi(2));
            let to = |r: [f32; 3]| {
                [
                    f64::from(f * (r[0] * d[2] - d[0] * r[2]) / (d[2] * d[2])),
                    f64::from(f * (r[1] * d[2] - d[1] * r[2]) / (d[2] * d[2])),
                ]
            };
            let j = [to([0.0, -d[2], d[1]]), to([d[2], 0.0, -d[0]]), to([-d[1], d[0], 0.0])];
            let e = [f64::from(t.x - p[0]), f64::from(t.y - p[1])];
            for r in 0..3 {
                for c in 0..3 {
                    a[r][c] += w * (j[r][0] * j[c][0] + j[r][1] * j[c][1]);
                }
                a[r][3] += w * (j[r][0] * e[0] + j[r][1] * e[1]);
            }
        }
        if found < 5 {
            return None;
        }
        let d = solve(a)?.map(|v| v as f32);
        turn = mul(&matrix(d), &turn);
        if round > 5 && d.iter().all(|v| v.abs() * f < 0.003) {
            break;
        }
    }
    let good = 5.max(first.len().min(now.len()) / 4);
    (found >= good).then(|| (matrix(turn_of(&turn)), found))
}

/// The point that the sky turns around, in parts of the long side from the middle. `None` while it has hardly turned, and
/// when the point is far behind the camera.
pub fn pole(turn: &Mat, focal: f32) -> Option<[f32; 2]> {
    let t = turn_of(turn);
    let a = (t[0] * t[0] + t[1] * t[1] + t[2] * t[2]).sqrt();
    if a < 5e-4 || (t[2] / a).abs() < 0.05 {
        return None;
    }
    Some([focal * t[0] / t[2], focal * t[1] / t[2]])
}

/// The turn after a time, when it was `turn` after another one.
pub fn goes_on(turn: &Mat, by: f32) -> Mat {
    matrix(turn_of(turn).map(|v| v * by))
}

#[cfg(test)]
mod tests {
    use super::*;

    const F: f32 = 900.0;

    fn sky(turn: &Mat, noise: f32) -> Grey {
        let (w, h) = (960usize, 720usize);
        let mut dice = 5u32;
        let mut next = move || {
            dice = dice.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            (dice >> 8) as f32 / (1u32 << 24) as f32
        };
        let places: Vec<[f32; 3]> =
            (0..70).map(|_| [(next() - 0.5) * 1400.0, (next() - 0.5) * 1100.0, 0.08 + 0.4 * next().powi(3)]).collect();
        let mut v: Vec<f32> = (0..w * h).map(|_| 0.2 + (next() - 0.5) * noise).collect();
        for s in places {
            let d = on(turn, [s[0] / F, s[1] / F, 1.0]);
            let (x, y) = (F * d[0] / d[2] + 479.5, F * d[1] / d[2] + 359.5);
            for j in -3..=3 {
                for i in -3..=3 {
                    let (px, py) = (x.round() + i as f32, y.round() + j as f32);
                    if px >= 0.0 && py >= 0.0 && px < w as f32 && py < h as f32 {
                        v[py as usize * w + px as usize] += s[2] * (-((px - x).powi(2) + (py - y).powi(2)) / 1.6).exp();
                    }
                }
            }
        }
        // A roof below.
        for y in 560..720 {
            for x in 0..w {
                v[y * w + x] = if (x / 40) % 2 == 0 { 0.1 } else { 0.35 };
            }
        }
        Grey::new(w, h, v)
    }

    #[test]
    fn a_sky_that_turns_is_followed_and_its_pole_found() {
        // Around a point left of the picture and above it.
        let axis = [-0.35f32, -0.5, 1.0];
        let long = axis.iter().map(|v| v * v).sum::<f32>().sqrt();
        let by = |a: f32| matrix(axis.map(|v| v / long * a));
        let first = stars(&sky(&by(0.0), 0.02), 60);
        assert!(first.len() >= 25, "{}", first.len());
        assert!(first.iter().all(|s| s.y < 205.0), "no star is on the roof: {first:?}");
        let mut now = by(0.0);
        for i in 1..=20 {
            let want = by(0.004 * i as f32);
            let start = if i > 1 { goes_on(&now, i as f32 / (i - 1) as f32) } else { now };
            let (got, n) = turned(&first, &stars(&sky(&want, 0.02), 60), F, start).expect("the stars are there");
            for p in [[0.0, 0.0], [400.0, 200.0], [-400.0, -250.0]] {
                let q = |m: &Mat| {
                    let d = on(m, [p[0] / F, p[1] / F, 1.0]);
                    [F * d[0] / d[2], F * d[1] / d[2]]
                };
                let (a, b) = (q(&got), q(&want));
                assert!((a[0] - b[0]).hypot(a[1] - b[1]) < 0.3, "{i}: {a:?} {b:?} with {n}");
            }
            now = got;
        }
        let p = pole(&now, F / 960.0).unwrap();
        assert!((p[0] - axis[0] * F / 960.0).abs() < 0.02 && (p[1] - axis[1] * F / 960.0).abs() < 0.02, "{p:?}");
    }

    #[test]
    fn a_wall_with_noise_has_no_stars() {
        let mut dice = 9u32;
        let v = (0..400 * 300)
            .map(|_| {
                dice = dice.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                0.3 + ((dice >> 16) as f32 / 65_536.0 - 0.5) * 0.1
            })
            .collect();
        assert!(stars(&Grey::new(400, 300, v), 50).len() < 3);
        assert!(turned(&[], &[], F, matrix([0.0; 3])).is_none());
    }
}
