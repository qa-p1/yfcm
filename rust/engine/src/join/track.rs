//! How one picture lies on another: first the shift by comparing waves, then patch by patch, with a small turn.
use std::f32::consts::{PI, TAU};

use super::Photo;

/// Brightness as an eye sees it, for comparing.
#[derive(Clone, Debug, PartialEq)]
pub struct Grey {
    pub wide: usize,
    pub high: usize,
    pub v: Vec<f32>,
}

impl Grey {
    pub fn new(wide: usize, high: usize, v: Vec<f32>) -> Self {
        debug_assert_eq!(v.len(), wide * high);
        Self { wide, high, v }
    }

    /// A small copy of a photo, `wide` pixels across.
    pub fn of(p: &Photo, wide: u32) -> Self {
        let s = p.small(wide);
        let (w, h) = (s.wide as usize, s.high as usize);
        // The third root is close to what an eye sees, and makes shadows count.
        let v = (s.as_light().as_chunks::<4>().0.iter())
            .map(|p| (p[0].to_f32() * 0.2126 + p[1].to_f32() * 0.7152 + p[2].to_f32() * 0.0722).max(0.0).cbrt())
            .collect();
        Self { wide: w, high: h, v }
    }

    /// Between four pixels, or nothing outside.
    pub fn at(&self, x: f32, y: f32) -> Option<f32> {
        if x < 0.0 || y < 0.0 || x > (self.wide - 1) as f32 || y > (self.high - 1) as f32 {
            return None;
        }
        let (i, j) = ((x as usize).min(self.wide.max(2) - 2), (y as usize).min(self.high.max(2) - 2));
        let (u, v) = (x - i as f32, y - j as f32);
        let g = |i: usize, j: usize| self.v[j * self.wide + i];
        Some((g(i, j) * (1.0 - u) + g(i + 1, j) * u) * (1.0 - v) + (g(i, j + 1) * (1.0 - u) + g(i + 1, j + 1) * u) * v)
    }

    /// Half as large.
    pub(crate) fn half(&self) -> Self {
        let (w, h) = ((self.wide / 2).max(1), (self.high / 2).max(1));
        let g = |x: usize, y: usize| self.v[y.min(self.high - 1) * self.wide + x.min(self.wide - 1)];
        let v = (0..w * h)
            .map(|i| {
                let (x, y) = (i % w * 2, i / w * 2);
                (g(x, y) + g(x + 1, y) + g(x, y + 1) + g(x + 1, y + 1)) / 4.0
            })
            .collect();
        Self { wide: w, high: h, v }
    }

    pub fn turned(&self) -> Self {
        // A quarter clockwise, as `Photo::turned(1, false)`.
        let (w, h) = (self.high, self.wide);
        Self { wide: w, high: h, v: (0..w * h).map(|i| self.v[(self.high - 1 - i % w) * self.wide + i / w]).collect() }
    }
}

/// A shift with a turn and a size around the middle: where a place of the first picture is in the second. Places are
/// counted from the middle of each picture.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Similar {
    pub x: f32,
    pub y: f32,
    /// Clockwise, in radians.
    pub turn: f32,
    pub size: f32,
}
impl Similar {
    pub const SAME: Self = Self { x: 0.0, y: 0.0, turn: 0.0, size: 1.0 };

    pub fn at(&self, p: [f32; 2]) -> [f32; 2] {
        let (s, c) = self.turn.sin_cos();
        [
            (c * p[0] - s * p[1]) * self.size + self.x, //
            (s * p[0] + c * p[1]) * self.size + self.y,
        ]
    }

    pub fn back(&self) -> Self {
        let k = 1.0 / self.size;
        let r = Self { x: 0.0, y: 0.0, turn: -self.turn, size: k };
        let t = r.at([self.x, self.y]);
        Self { x: -t[0], y: -t[1], ..r }
    }

    /// First `self`, then `next`.
    pub fn then(&self, next: &Self) -> Self {
        let t = next.at([self.x, self.y]);
        Self { x: t[0], y: t[1], turn: self.turn + next.turn, size: self.size * next.size }
    }

    /// The same for pictures `k` times as large.
    pub fn grown(&self, k: f32) -> Self {
        Self { x: self.x * k, y: self.y * k, ..*self }
    }
}

type C = [f32; 2];
fn times(a: C, b: C) -> C {
    [a[0] * b[0] - a[1] * b[1], a[0] * b[1] + a[1] * b[0]]
}

/// Waves of a row whose length is a power of two.
fn fft(v: &mut [C], back: bool) {
    let n = v.len();
    let mut j = 0;
    for i in 1..n {
        let mut bit = n >> 1;
        while j & bit != 0 {
            j ^= bit;
            bit >>= 1;
        }
        j |= bit;
        if i < j {
            v.swap(i, j);
        }
    }
    let mut len = 2;
    while len <= n {
        let a = if back { TAU } else { -TAU } / len as f32;
        let turns: Vec<C> = (0..len / 2).map(|k| [(a * k as f32).cos(), (a * k as f32).sin()]).collect();
        for part in v.chunks_mut(len) {
            let (l, r) = part.split_at_mut(len / 2);
            for ((l, r), t) in l.iter_mut().zip(r).zip(&turns) {
                let b = times(*r, *t);
                *r = [l[0] - b[0], l[1] - b[1]];
                *l = [l[0] + b[0], l[1] + b[1]];
            }
        }
        len <<= 1;
    }
}

fn fft2(v: &mut [C], n: usize, back: bool) {
    for _ in 0..2 {
        v.chunks_mut(n).for_each(|r| fft(r, back));
        for y in 0..n {
            for x in 0..y {
                v.swap(y * n + x, x * n + y);
            }
        }
    }
}

/// How alike two pictures are where they lie on each other when `b` is moved, from -1 to 1, and how much of them does.
fn alike(a: &Grey, b: &Grey, dx: i32, dy: i32) -> (f32, f32) {
    let (w, h) = (a.wide as i32, a.high as i32);
    let (x0, x1) = ((-dx).max(0), (b.wide as i32 - dx).min(w));
    let (y0, y1) = ((-dy).max(0), (b.high as i32 - dy).min(h));
    if x1 - x0 < 4 || y1 - y0 < 4 {
        return (-1.0, 0.0);
    }
    let (mut n, mut sa, mut sb, mut saa, mut sbb, mut sab) = (0.0f64, 0.0f64, 0.0f64, 0.0f64, 0.0f64, 0.0f64);
    let every = if (x1 - x0) * (y1 - y0) > 8000 { 2 } else { 1 };
    for y in (y0..y1).step_by(every) {
        for x in (x0..x1).step_by(every) {
            let p = f64::from(a.v[(y * w + x) as usize]);
            let q = f64::from(b.v[((y + dy) * b.wide as i32 + x + dx) as usize]);
            n += 1.0;
            sa += p;
            sb += q;
            saa += p * p;
            sbb += q * q;
            sab += p * q;
        }
    }
    let (va, vb) = (saa / n - sa * sa / n / n, sbb / n - sb * sb / n / n);
    let c = (sab / n - sa * sb / n / n) / (va * vb).sqrt().max(1e-9);
    (c as f32, ((x1 - x0) * (y1 - y0)) as f32 / (w * h) as f32)
}

/// By how many pixels `b` shows the same things further to the right and further down than `a`, and how sure that is, from
/// 0 to 1. Pictures of the same size, up to 256 pixels.
pub fn shift(a: &Grey, b: &Grey) -> (f32, f32, f32) {
    let n = a.wide.max(a.high).max(b.wide).max(b.high).next_power_of_two().min(512);
    let field = |g: &Grey| {
        let mean = g.v.iter().sum::<f32>() / g.v.len().max(1) as f32;
        let mut out = vec![[0.0f32; 2]; n * n];
        for y in 0..g.high.min(n) {
            // A soft rim. Without it the borders of the pictures would be the strongest thing in them.
            let wy = (PI * (y as f32 + 0.5) / g.high as f32).sin();
            for x in 0..g.wide.min(n) {
                let wx = (PI * (x as f32 + 0.5) / g.wide as f32).sin();
                out[y * n + x][0] = (g.v[y * g.wide + x] - mean) * (wx * wy).sqrt();
            }
        }
        fft2(&mut out, n, false);
        out
    };
    let (fa, fb) = (field(a), field(b));
    let mut c: Vec<C> = (fa.iter().zip(&fb))
        .map(|(a, b)| {
            let p = times([a[0], -a[1]], *b);
            // Not all waves the same: weak ones are only noise.
            let l = p[0].hypot(p[1]).powf(0.8).max(1e-9);
            [p[0] / l, p[1] / l]
        })
        .collect();
    fft2(&mut c, n, true);
    let v = |x: i32, y: i32| {
        let n = n as i32;
        c[(y.rem_euclid(n) * n + x.rem_euclid(n)) as usize][0]
    };
    // The five highest places, and each of them could be a shift to either side.
    let mut best = (0.0f32, 0.0f32, -1.0f32);
    let mut taken: Vec<(i32, i32)> = Vec::new();
    for _ in 0..5 {
        let mut top = (f32::MIN, 0, 0);
        for y in 0..n as i32 {
            for x in 0..n as i32 {
                let p = c[(y * n as i32 + x) as usize][0];
                if p > top.0 && !taken.iter().any(|t| (t.0 - x).abs() < 3 && (t.1 - y).abs() < 3) {
                    top = (p, x, y);
                }
            }
        }
        let (_, x, y) = top;
        taken.push((x, y));
        let m = n as i32;
        for (dx, dy) in [(x, y), (x - m, y), (x, y - m), (x - m, y - m)] {
            let (s, part) = alike(a, b, dx, dy);
            // A thin strip is alike by chance.
            let s = s * (part * 6.0).min(1.0).sqrt();
            if s > best.2 {
                // Between the pixels: the top of a parabola through three of them.
                let top = |l: f32, m: f32, r: f32| {
                    let d = l - 2.0 * m + r;
                    if d.abs() < 1e-9 { 0.0 } else { (0.5 * (l - r) / d).clamp(-0.5, 0.5) }
                };
                let px = top(v(x - 1, y), v(x, y), v(x + 1, y));
                let py = top(v(x, y - 1), v(x, y), v(x, y + 1));
                best = (dx as f32 + px, dy as f32 + py, s);
            }
        }
    }
    (best.0, best.1, best.2.max(0.0))
}

/// Follows one small square of `a` around `p` into `b`, beginning at `q`. Gives its place and how alike it is.
pub fn follow(a: &Grey, b: &Grey, p: [f32; 2], q: [f32; 2], r: i32) -> Option<([f32; 2], f32)> {
    let n = ((2 * r + 1) * (2 * r + 1)) as usize;
    let (mut t, mut gx, mut gy) = (Vec::with_capacity(n), Vec::with_capacity(n), Vec::with_capacity(n));
    let (mut xx, mut xy, mut yy) = (0.0f32, 0.0f32, 0.0f32);
    for j in -r..=r {
        for i in -r..=r {
            let (x, y) = (p[0] + i as f32, p[1] + j as f32);
            let dx = (a.at(x + 1.0, y)? - a.at(x - 1.0, y)?) / 2.0;
            let dy = (a.at(x, y + 1.0)? - a.at(x, y - 1.0)?) / 2.0;
            t.push(a.at(x, y)?);
            gx.push(dx);
            gy.push(dy);
            xx += dx * dx;
            xy += dx * dy;
            yy += dy * dy;
        }
    }
    let det = xx * yy - xy * xy;
    // A wall, or one long edge: nothing that a place could be told by.
    let small = (xx + yy) / 2.0 - (((xx - yy) / 2.0).powi(2) + xy * xy).sqrt();
    if small < 8e-6 * n as f32 || det < 1e-12 {
        return None;
    }
    let mt = t.iter().sum::<f32>() / n as f32;
    let mut at = q;
    let mut seen = vec![0.0; n];
    for _ in 0..12 {
        let mut k = 0;
        for j in -r..=r {
            for i in -r..=r {
                seen[k] = b.at(at[0] + i as f32, at[1] + j as f32)?;
                k += 1;
            }
        }
        let ms = seen.iter().sum::<f32>() / n as f32;
        let (mut ex, mut ey) = (0.0, 0.0);
        for k in 0..n {
            let e = (t[k] - mt) - (seen[k] - ms);
            ex += e * gx[k];
            ey += e * gy[k];
        }
        let (dx, dy) = ((yy * ex - xy * ey) / det, (xx * ey - xy * ex) / det);
        at = [at[0] + dx.clamp(-2.0, 2.0), at[1] + dy.clamp(-2.0, 2.0)];
        if dx.hypot(dy) < 0.01 {
            break;
        }
    }
    let ms = seen.iter().sum::<f32>() / n as f32;
    let (mut st, mut ss, mut both) = (1e-9, 1e-9, 0.0);
    for k in 0..n {
        let (x, y) = (t[k] - mt, seen[k] - ms);
        st += x * x;
        ss += y * y;
        both += x * y;
    }
    Some((at, both / (st * ss).sqrt()))
}

/// The shift, turn and size that most of the pairs agree on. With few pairs only the shift.
fn agree(pairs: &[([f32; 2], [f32; 2])], sized: bool) -> Option<(Similar, f32, usize)> {
    if pairs.is_empty() {
        return None;
    }
    let solve = |w: &[f32]| -> Similar {
        let all = w.iter().sum::<f32>().max(1e-9);
        let mean = |f: &dyn Fn(usize) -> f32| (0..pairs.len()).map(|i| f(i) * w[i]).sum::<f32>() / all;
        let (px, py) = (mean(&|i| pairs[i].0[0]), mean(&|i| pairs[i].0[1]));
        let (qx, qy) = (mean(&|i| pairs[i].1[0]), mean(&|i| pairs[i].1[1]));
        let (mut a, mut b, mut n) = (0.0, 0.0, 1e-9);
        for (i, (p, q)) in pairs.iter().enumerate() {
            let (x, y, u, v) = (p[0] - px, p[1] - py, q[0] - qx, q[1] - qy);
            a += w[i] * (x * u + y * v);
            b += w[i] * (x * v - y * u);
            n += w[i] * (x * x + y * y);
        }
        let turn = if pairs.len() < 4 { 0.0 } else { b.atan2(a) };
        let size = if sized && pairs.len() >= 6 { a.hypot(b) / n } else { 1.0 };
        let r = Similar { x: 0.0, y: 0.0, turn, size };
        let t = r.at([px, py]);
        Similar { x: qx - t[0], y: qy - t[1], ..r }
    };
    // Begin with the shift in the middle of all, so that a person who walks does not pull it away.
    let middle = |f: &dyn Fn(usize) -> f32| {
        let mut v: Vec<f32> = (0..pairs.len()).map(f).collect();
        v.sort_by(f32::total_cmp);
        v[v.len() / 2]
    };
    let mut now = Similar {
        x: middle(&|i| pairs[i].1[0] - pairs[i].0[0]),
        y: middle(&|i| pairs[i].1[1] - pairs[i].0[1]),
        ..Similar::SAME
    };
    let off = |s: &Similar, i: usize| {
        let q = s.at(pairs[i].0);
        (q[0] - pairs[i].1[0]).hypot(q[1] - pairs[i].1[1])
    };
    for round in 0..14 {
        let far = [12.0, 8.0, 5.0, 3.0, 2.0, 1.5][round.min(5)];
        let w: Vec<f32> = (0..pairs.len())
            .map(|i| {
                let t = off(&now, i) / far;
                if t < 1.0 { (1.0 - t * t).powi(2) } else { 0.0 }
            })
            .collect();
        if w.iter().filter(|w| **w > 0.0).count() < 3 {
            break;
        }
        now = solve(&w);
    }
    let good: Vec<f32> = (0..pairs.len()).map(|i| off(&now, i)).filter(|o| *o < 1.5).collect();
    let rms = (good.iter().map(|o| o * o).sum::<f32>() / good.len().max(1) as f32).sqrt();
    Some((now, rms, good.len()))
}

/// How `a` lies on `b`, beginning from a shift. The error is in pixels, and the last number says which part of the squares
/// that were found again agrees. `sized` looks for a change of size too.
pub fn fit(a: &Grey, b: &Grey, start: Similar, sized: bool) -> Option<(Similar, f32, f32)> {
    let (small_a, small_b) = (a.half(), b.half());
    let middle = |g: &Grey| [(g.wide as f32 - 1.0) / 2.0, (g.high as f32 - 1.0) / 2.0];
    let (ma, mb) = (middle(a), middle(b));
    let mut now = start;
    let mut last = None;
    for coarse in [true, false, false] {
        let (ga, gb, k) = if coarse { (&small_a, &small_b, 0.5) } else { (a, b, 1.0) };
        let (mx, my) = (13usize, 9usize);
        let mut pairs = Vec::new();

        for i in 0..mx * my {
            let u = [((i % mx) as f32 + 0.5) / mx as f32, ((i / mx) as f32 + 0.5) / my as f32];
            let p = [u[0] * a.wide as f32 - 0.5, u[1] * a.high as f32 - 0.5];
            let c = [p[0] - ma[0], p[1] - ma[1]];
            let q = now.at(c);
            let g = [q[0] + mb[0], q[1] + mb[1]];
            if g[0] < 8.0 || g[1] < 8.0 || g[0] > b.wide as f32 - 8.0 || g[1] > b.high as f32 - 8.0 {
                continue;
            }
            // In the small copy the middle of a pixel lies elsewhere.
            let to = |v: f32| (v + 0.5) * k - 0.5;
            let from = |v: f32| (v + 0.5) / k - 0.5;
            if let Some((at, s)) = follow(ga, gb, [to(p[0]), to(p[1])], [to(g[0]), to(g[1])], 6)
                && s > 0.8
            {
                pairs.push((c, [from(at[0]) - mb[0], from(at[1]) - mb[1]]));
            }
        }
        let (s, off, n) = agree(&pairs, sized)?;
        if n < 4 {
            return last;
        }
        now = s;
        last = Some((s, off, n as f32 / pairs.len() as f32));
    }
    last
}

/// Something with corners everywhere that never comes again, for tests.
#[cfg(test)]
pub fn world(x: f32, y: f32) -> f32 {
    let one = |k: f32, salt: u32| {
        let (u, v) = (x / k, y / k);
        let (i, j) = (u.floor(), v.floor());
        let soft = |t: f32| t * t * (3.0 - 2.0 * t);
        let (s, t) = (soft(u - i), soft(v - j));
        let dot = |i: f32, j: f32| {
            let h = (i as i32 as u32).wrapping_mul(0x9E37_79B1)
                ^ (j as i32 as u32).wrapping_mul(0x85EB_CA77)
                ^ salt.wrapping_mul(0xC2B2_AE3D);
            let h = (h ^ (h >> 15)).wrapping_mul(0x2C1B_3C6D);
            let h = (h ^ (h >> 12)).wrapping_mul(0x297A_2D39);
            (h ^ (h >> 15)) as f32 / u32::MAX as f32
        };
        let row = |j: f32| dot(i, j) * (1.0 - s) + dot(i + 1.0, j) * s;
        row(j) * (1.0 - t) + row(j + 1.0) * t
    };
    0.1 + 0.4 * one(37.0, 1) + 0.3 * one(15.0, 2) + 0.2 * one(7.0, 3)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn seen(s: Similar) -> Grey {
        let (w, h) = (160, 120);
        let v = (0..w * h)
            .map(|i| {
                let p = s.at([(i % w) as f32 - 79.5, (i / w) as f32 - 59.5]);
                world(p[0], p[1])
            })
            .collect();
        Grey::new(w, h, v)
    }

    #[test]
    fn waves_go_there_and_back() {
        let v: Vec<C> = (0..256).map(|i| [((i * 37) % 11) as f32, 0.0]).collect();
        let mut w = v.clone();
        fft2(&mut w, 16, false);
        fft2(&mut w, 16, true);
        for (a, b) in v.iter().zip(&w) {
            assert!((a[0] - b[0] / 256.0).abs() < 1e-3);
        }
    }

    #[test]
    fn a_shift_is_found_also_when_little_is_left_of_the_picture() {
        let a = seen(Similar::SAME);
        for (x, y) in [(3.0, 0.0), (0.0, -7.0), (-41.0, 6.0), (96.0, -9.0), (-110.0, 0.0)] {
            // The window moves by x, so the things in it move the other way.
            let b = seen(Similar { x, y, ..Similar::SAME });
            let (dx, dy, sure) = shift(&a, &b);
            assert!((dx + x).abs() < 1.0 && (dy + y).abs() < 1.0, "{x} {y}: {dx} {dy} {sure}");
            assert!(sure > 0.6, "{sure}");
        }
    }

    #[test]
    fn other_pictures_are_not_sure() {
        let a = seen(Similar::SAME);
        let b = seen(Similar { x: 4000.0, y: 900.0, turn: 1.0, size: 1.7 });
        assert!(shift(&a, &b).2 < 0.75, "{:?}", shift(&a, &b));
    }

    #[test]
    fn a_shift_with_a_turn_is_found_to_a_tenth_of_a_pixel() {
        let a = seen(Similar::SAME);
        for s in [
            Similar { x: 12.3, y: -4.6, turn: 0.02, size: 1.0 },
            Similar { x: -30.25, y: 2.5, turn: -0.035, size: 1.0 },
            Similar { x: 5.0, y: 1.0, turn: 0.01, size: 1.03 },
        ] {
            let b = seen(s);
            let (dx, dy, _) = shift(&a, &b);
            let (f, off, part) = fit(&a, &b, Similar { x: dx, y: dy, ..Similar::SAME }, true).unwrap();
            // `s` says where the second window looks in the world, `f` where a thing of the first is in the second.
            for p in [[0.0, 0.0], [40.0, 30.0], [-40.0, 20.0]] {
                let (got, want) = (f.at(p), s.back().at(p));
                assert!((got[0] - want[0]).hypot(got[1] - want[1]) < 0.12, "{s:?}: {got:?} not {want:?}, {off} {part}");
            }
        }
    }

    #[test]
    fn there_and_back_is_nothing() {
        let s = Similar { x: 5.0, y: -3.0, turn: 0.4, size: 1.2 };
        let n = s.then(&s.back());
        assert!(n.x.abs() < 1e-4 && n.y.abs() < 1e-4 && n.turn.abs() < 1e-6 && (n.size - 1.0).abs() < 1e-6);
    }
}
