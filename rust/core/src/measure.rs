//! What a photo has besides its colours: grain, glow around white things, and dark edges.
use serde::{Deserialize, Serialize};

use crate::{Params, colour::Rgb};

/// Measured with the numbers that a camera uses.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Traits {
    pub grain: f32,
    /// Size of the grain, as `gs`.
    pub gs: f32,
    pub glow: f32,
    /// A red ring around lamps.
    pub halo: f32,
    pub vig: f32,
}

impl Traits {
    /// Of several photos: what most of them have.
    pub fn of(all: &[Self]) -> Self {
        let middle = |get: fn(&Self) -> f32| {
            let mut v: Vec<f32> = all.iter().map(get).collect();
            v.sort_by(f32::total_cmp);
            v.get(v.len() / 2).copied().unwrap_or(0.0)
        };
        Self {
            grain: middle(|t| t.grain),
            gs: middle(|t| t.gs),
            glow: middle(|t| t.glow),
            halo: middle(|t| t.halo),
            vig: middle(|t| t.vig),
        }
    }

    pub fn put(&self, p: &mut Params) {
        let round = |v: f32| (v * 10.0).round() / 10.0;
        p.grain = round(self.grain);
        if self.grain > 0.0 {
            p.gs = round(self.gs);
        }
        (p.glow, p.halo, p.vig) = (round(self.glow), round(self.halo), round(self.vig));
    }
}

fn bright(c: Rgb) -> f32 {
    c[0] * 0.2126 + c[1] * 0.7152 + c[2] * 0.0722
}

/// Measures a photo of the screen, rows of `wide` pixels. Grain is only right in full size, so nothing should be made
/// smaller before.
pub fn measure(wide: usize, pixels: &[Rgb]) -> Traits {
    measure_by(wide, pixels.len() / wide.max(1), |i| pixels[i])
}

/// The same for pixels in any form, because a photo of 48 million of them should not stand in the memory twice.
pub fn measure_by(wide: usize, high: usize, pixels: impl Fn(usize) -> Rgb) -> Traits {
    if wide < 64 || high < 64 {
        return Traits::default();
    }
    let (grain, gs) = grain(wide, high, &|i| bright(pixels(i)));
    let less = small(wide, high, &pixels, 500);
    let (glow, halo) = glow(&less);
    Traits { grain, gs, glow, halo, vig: edges(&less) }
}

/// The part of all grain that is seen at a brightness, as in the shader.
fn seen(l: f32) -> f32 {
    (1.0 - ((l - 0.42).abs() * 1.35).powf(1.6)).clamp(0.12, 1.0)
}

fn grain(w: usize, h: usize, l: &dyn Fn(usize) -> f32) -> (f32, f32) {
    // Grain grows with the picture, so the fields do too. An even number, for the quarters.
    let side = (w / 100).clamp(16, 80) / 2 * 2;
    struct Field {
        flat: f32,
        rough: f32,
        at: [usize; 2],
    }
    let mut fields = Vec::new();
    // About two thousand fields are enough for any size.
    let every = ((w / side) * (h / side) / 2000).max(1);
    let across = w / side;
    for n in (0..across * (h / side)).step_by(every) {
        let (x0, y0) = (n % across * side, n / across * side);
        let seen_here: Vec<f32> = (0..side * side).map(|i| l((y0 + i / side) * w + x0 + i % side)).collect();
        let at = |x: usize, y: usize| seen_here[y * side + x];
        let cells = (side * side) as f32;
        let mean = (0..side * side).map(|i| at(i % side, i / side)).sum::<f32>() / cells;
        if !(0.06..0.94).contains(&mean) {
            continue;
        }
        // A slope is no grain: the best even plane is taken off first.
        let half = (side as f32 - 1.0) / 2.0;
        let (mut a, mut b) = (0.0, 0.0);
        let square = cells * (side * side - 1) as f32 / 12.0;
        for i in 0..side * side {
            let (x, y) = (i % side, i / side);
            a += (x as f32 - half) * at(x, y) / square;
            b += (y as f32 - half) * at(x, y) / square;
        }
        let left = |x: usize, y: usize| at(x, y) - mean - a * (x as f32 - half) - b * (y as f32 - half);
        let rough = ((0..side * side).map(|i| left(i % side, i / side).powi(2)).sum::<f32>() / cells).sqrt();
        // Things differ from quarter to quarter, grain does not.
        let quarter = |qx: usize, qy: usize| {
            let q = side / 2;
            (0..q * q).map(|i| left(qx * q + i % q, qy * q + i / q)).sum::<f32>() / (q * q) as f32
        };
        let flat = [quarter(0, 0), quarter(1, 0), quarter(0, 1), quarter(1, 1)].map(f32::abs).into_iter().sum::<f32>();
        fields.push(Field { flat: (flat + rough * 0.4) / seen(mean), rough: rough / seen(mean), at: [x0, y0] });
    }
    if fields.len() < 20 {
        return (0.0, 12.0);
    }
    fields.sort_by(|a, b| a.flat.total_cmp(&b.flat));
    fields.truncate(fields.len().div_ceil(5));
    let mut rough: Vec<f32> = fields.iter().map(|f| f.rough).collect();
    rough.sort_by(f32::total_cmp);
    let rough = rough[rough.len() / 2];
    // Below this it is the noise of any good camera, or of its file.
    if rough < 0.0045 {
        return (0.0, 12.0);
    }
    // How alike two places near each other are tells the size of the grain.
    let u = (w as f32 / 1000.0).max(0.45);
    let lag = (u.round() as usize).max(1);
    let (mut same, mut next) = (0.0, 0.0);
    for f in &fields {
        let [x0, y0] = f.at;
        let here: Vec<f32> = (0..side * side).map(|i| l((y0 + i / side) * w + x0 + i % side)).collect();
        let mean = here.iter().sum::<f32>() / here.len() as f32;
        for y in 0..side - lag {
            for x in 0..side - lag {
                let v = |x: usize, y: usize| here[y * side + x] - mean;
                same += v(x, y).powi(2);
                next += v(x, y) * (v(x + lag, y) + v(x, y + lag)) / 2.0;
            }
        }
    }
    let alike = (next / f32::max(same, 1e-9)).clamp(0.02, 0.95);
    let soft = lag as f32 * (-1.0 / (4.0 * alike.ln())).sqrt();
    // A field that is not much larger than the grain has lost a part of it with its plane, and the calmest fields are
    // not as calm as the grain alone would be. The number comes from pictures that the engine made.
    let lost = 12.0 * std::f32::consts::PI * soft * soft / (side * side) as f32;
    let rough = rough * 0.81 / (1.0 - lost).max(0.3).sqrt();
    // The usual grain of the engine is about 1.1 times as soft as its size, in a picture 1000 px wide.
    ((rough / 0.10 * 100.0).min(100.0), (soft / u * 11.0).clamp(4.0, 40.0))
}

type Small = (usize, usize, Vec<Rgb>);
/// A smaller picture by means of squares.
fn small(w: usize, h: usize, p: &dyn Fn(usize) -> Rgb, to: usize) -> Small {
    let k = (w.max(h) as f32 / to as f32).max(1.0);
    let (nw, nh) = (((w as f32 / k) as usize).max(1), ((h as f32 / k) as usize).max(1));
    let step = ((k / 6.0) as usize).max(1);
    let out = (0..nw * nh)
        .map(|i| {
            let (x, y) = (i % nw, i / nw);
            let (x0, x1) = ((x as f32 * k) as usize, (((x + 1) as f32 * k) as usize).clamp(1, w));
            let (y0, y1) = ((y as f32 * k) as usize, (((y + 1) as f32 * k) as usize).clamp(1, h));
            let (mut sum, mut n) = ([0.0; 3], 0.0);
            for j in (y0.min(h - 1)..y1).step_by(step) {
                for i in (x0.min(w - 1)..x1).step_by(step) {
                    let c = p(j * w + i);
                    (0..3).for_each(|k| sum[k] += c[k]);
                    n += 1.0;
                }
            }
            sum.map(|v| v / f32::max(n, 1.0))
        })
        .collect();
    (nw, nh, out)
}

/// Rays from the rim of white areas outwards: with glow the light falls slowly, without it at once.
fn glow((w, h, p): &Small) -> (f32, f32) {
    let (w, h) = (*w, *h);
    let white = |x: usize, y: usize| bright(p[y * w + x]) > 0.93;
    let (mut near, mut red) = (Vec::new(), Vec::new());
    let far = (w / 16).max(24);
    for y in (1..h - 1).step_by(2) {
        for x in (1..w - 1).step_by(2) {
            if !white(x, y) {
                continue;
            }
            for (dx, dy) in [(1i32, 0i32), (-1, 0), (0, 1), (0, -1)] {
                let at = |n: usize| {
                    let (a, b) = (x as i32 + dx * n as i32, y as i32 + dy * n as i32);
                    (a >= 0 && b >= 0 && a < w as i32 && b < h as i32).then(|| p[b as usize * w + a as usize])
                };
                let (Some(first), Some(end)) = (at(1), at(far)) else { continue };
                if bright(first) > 0.93 || bright(end) > 0.45 || at(3).is_none_or(|c| bright(c) > 0.82) {
                    continue;
                }
                // Light that spreads falls all the way. Beside a bright wall it falls once, so the smallest step counts.
                let v = |n: usize| at(n).map_or(0.0, bright);
                let steps = [(3, 6, 1.0), (6, 11, 1.0), (11, 18, 1.2), (18, far, 1.4)];
                near.push(steps.map(|(a, b, k)| (v(a) - v(b)) * k).into_iter().fold(f32::MAX, f32::min));
                let first = at(2).unwrap_or(end);
                red.push((first[0] - first[1]) - (end[0] - end[1]));
            }
        }
    }
    if near.len() < 24 {
        return (0.0, 0.0);
    }
    let middle = |v: &mut Vec<f32>| {
        v.sort_by(f32::total_cmp);
        v[v.len() / 2]
    };
    let (near, red) = (middle(&mut near), middle(&mut red));
    ((((near - 0.012) / 0.021) * 60.0).clamp(0.0, 80.0), (((red - 0.06) / 0.25) * 60.0).clamp(0.0, 80.0))
}

/// Light of the scene for a number of the screen.
fn light(v: f32) -> f32 {
    let y = v.max(0.0).powf(2.2).min(0.995);
    let (a, b) = (2.51 - 2.43 * y, 0.03 - 0.59 * y);
    (-b + (b * b + 4.0 * a * 0.14 * y).sqrt()) / (2.0 * a)
}

/// How light falls towards the corners. A corner may be dark because a wall stands there, so not the corners are asked but
/// all small steps outwards: things get darker as often as they get lighter, and only a lens does it the same way
/// everywhere.
fn edges((w, h, p): &Small) -> f32 {
    const RINGS: usize = 7;
    let (w, h) = (*w, *h);
    let l: Vec<f32> = p.iter().map(|c| light(bright(*c)).max(1e-4).log2()).collect();
    let middle = [w as f32 / 2.0, h as f32 / 2.0];
    let far = middle[0].hypot(middle[1]);
    let step = 0.05;
    let mut rings: [Vec<f32>; RINGS] = Default::default();
    for y in 0..h {
        for x in 0..w {
            let d = [x as f32 + 0.5 - middle[0], y as f32 + 0.5 - middle[1]];
            let r = d[0].hypot(d[1]) / far;
            let ring = ((r - 0.30) / 0.10).floor();
            let (tx, ty) =
                (middle[0] + d[0] * (1.0 + step / r.max(0.01)), middle[1] + d[1] * (1.0 + step / r.max(0.01)));
            if ring < 0.0 || ring >= RINGS as f32 || tx < 0.0 || ty < 0.0 || tx >= w as f32 || ty >= h as f32 {
                continue;
            }
            let (a, b) = (l[y * w + x], l[ty as usize * w + tx as usize]);
            // An edge between two things says nothing, and black and white hide what falls.
            if (a - b).abs() < 0.6 && a > -7.0 && a < 2.0 {
                rings[ring as usize].push(b - a);
            }
        }
    }
    let mut falls = 0.0;
    for r in &mut rings {
        if r.len() < 40 {
            continue;
        }
        r.sort_by(f32::total_cmp);
        falls += r[r.len() / 2] * 0.10 / step;
    }
    let left = falls.min(0.0).exp2();
    if left > 0.86 { 0.0 } else { ((1.0 - left) / 0.85 * 100.0).clamp(0.0, 90.0) }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dice(i: usize) -> f32 {
        let v = (i as f32 * 12.989_8).sin() * 43_758.547;
        v - v.floor()
    }

    #[test]
    fn a_clean_picture_has_none_of_it() {
        let p: Vec<Rgb> = (0..600 * 400)
            .map(|i| {
                let (x, y) = ((i % 600) as f32 / 600.0, (i / 600) as f32 / 400.0);
                if (x - 0.5).hypot(y - 0.5) < 0.1 { [1.0; 3] } else { [0.2 + 0.2 * x, 0.3, 0.35 - 0.1 * y] }
            })
            .collect();
        let t = measure(600, &p);
        assert_eq!((t.grain, t.glow, t.halo, t.vig), (0.0, 0.0, 0.0, 0.0));
        assert_eq!(measure(10, &p[..100]), Traits::default());
    }

    #[test]
    fn grain_is_measured_and_large_grain_is_told_from_small() {
        let fine: Vec<Rgb> = (0..600 * 400).map(|i| [0.42 + 0.08 * (dice(i) - 0.5); 3]).collect();
        let large: Vec<Rgb> =
            (0..600 * 400).map(|i| [0.42 + 0.08 * (dice(i % 600 / 3 + i / 600 / 3 * 1000) - 0.5); 3]).collect();
        let (a, b) = (measure(600, &fine), measure(600, &large));
        assert!((a.grain - 18.0).abs() < 4.0 && (b.grain - 18.0).abs() < 5.0, "{a:?} {b:?}");
        assert!(b.gs > 1.6 * a.gs, "{a:?} {b:?}");
    }

    #[test]
    fn most_photos_decide() {
        let t = |g| Traits { grain: g, ..Traits::default() };
        assert_eq!(Traits::of(&[t(0.0), t(30.0), t(32.0)]).grain, 30.0);
    }
}
