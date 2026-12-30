//! A window onto a drawing. Everything is drawn by its place in the whole, so a photo can be made in bands.
use super::path::{Cover, Path, Point, Window};

/// Red, green, blue and how much of it, 0 to 1. Not multiplied.
pub type Ink = [f32; 4];

pub struct Board {
    /// Pixels for one unit. The unit of a drawing is its width.
    pub scale: f32,
    pub window: Window,
    /// Multiplied by how much there is.
    pub px: Vec<[f32; 4]>,
}

pub fn ink(c: [u8; 3]) -> Ink {
    [f32::from(c[0]) / 255.0, f32::from(c[1]) / 255.0, f32::from(c[2]) / 255.0, 1.0]
}
pub fn thin(c: Ink, a: f32) -> Ink {
    [c[0], c[1], c[2], c[3] * a]
}
pub fn blend(a: Ink, b: Ink, t: f32) -> Ink {
    std::array::from_fn(|i| a[i] + (b[i] - a[i]) * t)
}
/// Below 0 darker, above 0 lighter.
pub fn shade(c: Ink, by: f32) -> Ink {
    let to = if by < 0.0 { 0.0 } else { 1.0 };
    let t = by.abs().min(1.0);
    [c[0] + (to - c[0]) * t, c[1] + (to - c[1]) * t, c[2] + (to - c[2]) * t, c[3]]
}
pub fn light_of(c: Ink) -> f32 {
    c[0] * 0.2126 + c[1] * 0.7152 + c[2] * 0.0722
}

pub fn dots(x: i32, y: i32, salt: u32) -> f32 {
    let mut h =
        (x as u32).wrapping_mul(0x9E37_79B1) ^ (y as u32).wrapping_mul(0x85EB_CA77) ^ salt.wrapping_mul(0xC2B2_AE3D);
    h = (h ^ (h >> 15)).wrapping_mul(0x2C1B_3C6D);
    h = (h ^ (h >> 12)).wrapping_mul(0x297A_2D39);
    (h ^ (h >> 15)) as f32 / u32::MAX as f32
}

/// Smooth noise from -1 to 1, one wave for each whole number.
pub fn waves(x: f32, y: f32, salt: u32) -> f32 {
    let (i, j) = (x.floor(), y.floor());
    let s = |t: f32| t * t * (3.0 - 2.0 * t);
    let (u, v) = (s(x - i), s(y - j));
    let (i, j) = (i as i32, j as i32);
    let row = |j| dots(i, j, salt) + (dots(i + 1, j, salt) - dots(i, j, salt)) * u;
    let (a, b) = (row(j), row(j + 1));
    (a + (b - a) * v) * 2.0 - 1.0
}
pub fn cloud(x: f32, y: f32, salt: u32) -> f32 {
    waves(x, y, salt) * 0.6
        + waves(x * 2.1 + 5.0, y * 2.1, salt + 1) * 0.28
        + waves(x * 4.3, y * 4.3 + 9.0, salt + 2) * 0.12
}
pub fn step(a: f32, b: f32, v: f32) -> f32 {
    let t = ((v - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

impl Board {
    pub fn new(scale: f32, window: Window) -> Self {
        let n = (window[2] - window[0]) * (window[3] - window[1]);
        Self { scale, window, px: vec![[0.0; 4]; n] }
    }

    pub fn wide(&self) -> usize {
        self.window[2] - self.window[0]
    }

    /// Lays `ink` on what `cover` covers. The ink gets places in units.
    pub fn lay(&mut self, cover: Option<Cover>, ink: impl Fn(f32, f32) -> Ink) {
        let Some(c) = cover else { return };
        let wide = self.wide();
        for y in 0..c.high {
            let to = (c.top + y - self.window[1]) * wide + c.left - self.window[0];
            let v = (c.top + y) as f32 + 0.5;
            for (x, (k, o)) in c.v[y * c.wide..(y + 1) * c.wide].iter().zip(&mut self.px[to..to + c.wide]).enumerate() {
                if *k <= 0.0 {
                    continue;
                }
                let i = ink(((c.left + x) as f32 + 0.5) / self.scale, v / self.scale);
                let a = i[3] * k;
                for n in 0..3 {
                    o[n] = o[n] * (1.0 - a) + i[n] * a;
                }
                o[3] = o[3] * (1.0 - a) + a;
            }
        }
    }

    fn px(&self, path: &Path) -> Path {
        path.map(|p| [p[0] * self.scale, p[1] * self.scale])
    }

    pub fn fill(&mut self, path: &Path, ink: Ink) {
        self.fill_by(path, |_, _| ink);
    }
    pub fn fill_by(&mut self, path: &Path, ink: impl Fn(f32, f32) -> Ink) {
        self.lay(Cover::fill(&self.px(path), self.window), ink);
    }

    /// Everything, without a shape.
    pub fn flood(&mut self, ink: impl Fn(f32, f32) -> Ink) {
        let [l, t, r, b] = self.window;
        let c = Cover { left: l, top: t, wide: r - l, high: b - t, v: vec![1.0; (r - l) * (b - t)] };
        self.lay(Some(c), ink);
    }

    /// Takes everything away inside a shape, so that the picture below is seen.
    pub fn cut(&mut self, path: &Path) {
        let Some(c) = Cover::fill(&self.px(path), self.window) else { return };
        let wide = self.wide();
        for y in 0..c.high {
            let to = (c.top + y - self.window[1]) * wide + c.left - self.window[0];
            for (k, o) in c.v[y * c.wide..(y + 1) * c.wide].iter().zip(&mut self.px[to..to + c.wide]) {
                *o = o.map(|v| v * (1.0 - k));
            }
        }
    }

    pub fn line(&mut self, points: &[Point], wide: f32, ink: Ink) {
        let p: Vec<_> = points.iter().map(|p| (*p, 1.0)).collect();
        self.pen(&p, wide, |_, _| ink);
    }

    /// A line that gets thicker and thinner.
    pub fn pen(&mut self, points: &[(Point, f32)], wide: f32, ink: impl Fn(f32, f32) -> Ink) {
        let s = self.scale;
        let p: Vec<_> = points.iter().map(|(p, w)| ([p[0] * s, p[1] * s], w * wide * s)).collect();
        self.lay(Cover::lines(&p, self.window), ink);
    }

    pub fn grown(&mut self, path: &Path, by: f32, ink: impl Fn(f32, f32) -> Ink) {
        self.lay(Cover::grown(&self.px(path), by * self.scale, self.window), ink);
    }

    /// The outline of a shape as a line.
    pub fn outline(&mut self, path: &Path, wide: f32, ink: Ink) {
        for o in &path.0 {
            let mut p = o.clone();
            p.extend(o.first().copied());
            self.line(&p, wide, ink);
        }
    }

    /// A shadow or a glow: the shape, blurred. It is made small, on a net that is the same for every window.
    pub fn soft(&mut self, path: &Path, sigma: f32, ink: impl Fn(f32, f32) -> Ink) {
        let Some(b) = path.around() else { return };
        let cell = (sigma / 2.5).max(1.0 / self.scale);
        let s = sigma / cell;
        let far = (s * 3.0).ceil() + 1.0;
        let (x0, y0) = ((b[0] / cell).floor() - far, (b[1] / cell).floor() - far);
        let (w, h) = (((b[2] / cell).ceil() + far - x0) as usize, ((b[3] / cell).ceil() + far - y0) as usize);
        if w * h > 4_000_000 {
            return;
        }
        // Rows that do not reach the window are not worth the work.
        let small = path.map(|p| [p[0] / cell - x0, p[1] / cell - y0]);
        let Some(c) = Cover::fill(&small, [0, 0, w, h]) else { return };
        let mut v = vec![0.0f32; w * h];
        for y in 0..c.high {
            v[(c.top + y) * w + c.left..][..c.wide].copy_from_slice(&c.v[y * c.wide..(y + 1) * c.wide]);
        }
        let n = (s * 3.0).ceil() as isize;
        let k: Vec<f32> = (-n..=n).map(|i| (-(i * i) as f32 / (2.0 * s * s)).exp()).collect();
        let all: f32 = k.iter().sum();
        for across in [true, false] {
            let old = v.clone();
            for y in 0..h as isize {
                for x in 0..w as isize {
                    let mut sum = 0.0;
                    for (i, k) in (-n..=n).zip(&k) {
                        let (a, b) = if across { (x + i, y) } else { (x, y + i) };
                        if a >= 0 && b >= 0 && a < w as isize && b < h as isize {
                            sum += k * old[b as usize * w + a as usize];
                        }
                    }
                    v[y as usize * w + x as usize] = sum / all;
                }
            }
        }
        let k = 1.0 / (cell * self.scale);
        let reach =
            [x0 * cell, y0 * cell, (x0 + w as f32 - 1.0) * cell, (y0 + h as f32 - 1.0) * cell].map(|v| v * self.scale);
        let left = (reach[0].max(self.window[0] as f32)) as usize;
        let top = (reach[1].max(self.window[1] as f32)) as usize;
        let right = reach[2].clamp(0.0, self.window[2] as f32) as usize;
        let bottom = reach[3].clamp(0.0, self.window[3] as f32) as usize;
        if left >= right || top >= bottom {
            return;
        }
        let mut out = Cover { left, top, wide: right - left, high: bottom - top, v: Vec::new() };
        out.v.reserve(out.wide * out.high);
        for y in top..bottom {
            let fy = ((y as f32 + 0.5) * k - y0 - 0.5).clamp(0.0, h as f32 - 1.001);
            let (j, ty) = (fy as usize, fy.fract());
            for x in left..right {
                let fx = ((x as f32 + 0.5) * k - x0 - 0.5).clamp(0.0, w as f32 - 1.001);
                let (i, tx) = (fx as usize, fx.fract());
                let row = |j: usize| v[j * w + i] * (1.0 - tx) + v[j * w + i + 1] * tx;
                out.v.push(row(j) * (1.0 - ty) + row(j + 1) * ty);
            }
        }
        self.lay(Some(out), ink);
    }

    /// Light that shines on the film: it is added and takes nothing away.
    pub fn shine(&mut self, path: &Path, sigma: f32, c: Ink) {
        let mut b = Self::new(self.scale, self.window);
        b.soft(path, sigma, |_, _| c);
        for (o, s) in self.px.iter_mut().zip(&b.px) {
            for n in 0..3 {
                o[n] = 1.0 - (1.0 - o[n]) * (1.0 - s[n]);
            }
        }
    }

    /// Lays a picture with its own transparency, turned around its middle. `at` is the middle, `wide` its width in units.
    pub fn picture(&mut self, p: &Cutout, at: Point, wide: f32, angle: f32) {
        let high = wide * p.high as f32 / p.wide as f32;
        let path = Path::rect(-wide / 2.0, -high / 2.0, wide, high).placed(at, 1.0, angle);
        let (s, c) = angle.sin_cos();
        let k = p.wide as f32 / wide;
        // Pixels of the file for each one drawn.
        let step = (k / self.scale).max(1.0);
        self.fill_by(&path, |x, y| {
            let d = [x - at[0], y - at[1]];
            let q = [(d[0] * c + d[1] * s + wide / 2.0) * k, (d[1] * c - d[0] * s + high / 2.0) * k];
            p.at(q[0], q[1], step)
        });
    }

    /// Four bytes for each pixel, multiplied by how much there is.
    pub fn bytes(&self) -> Vec<u8> {
        self.px.iter().flatten().map(|v| (v.clamp(0.0, 1.0) * 255.0 + 0.5) as u8).collect()
    }
}

/// A picture with transparency out of a file.
#[derive(Clone, Debug, PartialEq)]
pub struct Cutout {
    pub wide: u32,
    pub high: u32,
    /// Four bytes for each pixel, not multiplied.
    pub rgba: Vec<u8>,
}
impl Cutout {
    /// The mean around a place, `step` pixels wide.
    pub fn at(&self, x: f32, y: f32, step: f32) -> Ink {
        let n = (step.ceil() as i32).clamp(1, 6);
        let mut sum = [0.0f32; 4];
        for j in 0..n {
            for i in 0..n {
                let off = |i: i32| ((i as f32 + 0.5) / n as f32 - 0.5) * step;
                let c = self.between(x + off(i), y + off(j));
                (0..4).for_each(|k| sum[k] += c[k]);
            }
        }
        let a = sum[3] / (n * n) as f32;
        let m = 1.0 / sum[3].max(1e-6);
        [sum[0] * m, sum[1] * m, sum[2] * m, a]
    }

    /// Between four pixels, multiplied.
    fn between(&self, x: f32, y: f32) -> [f32; 4] {
        let (x, y) = (x - 0.5, y - 0.5);
        let (i, j) = (x.floor(), y.floor());
        let (u, v) = (x - i, y - j);
        let get = |i: f32, j: f32| {
            let i = i.clamp(0.0, self.wide as f32 - 1.0) as usize;
            let j = j.clamp(0.0, self.high as f32 - 1.0) as usize;
            let p = &self.rgba[(j * self.wide as usize + i) * 4..][..4];
            let a = f32::from(p[3]) / 255.0;
            [f32::from(p[0]) / 255.0 * a, f32::from(p[1]) / 255.0 * a, f32::from(p[2]) / 255.0 * a, a]
        };
        let (a, b, c, d) = (get(i, j), get(i + 1.0, j), get(i, j + 1.0), get(i + 1.0, j + 1.0));
        std::array::from_fn(|n| (a[n] * (1.0 - u) + b[n] * u) * (1.0 - v) + (c[n] * (1.0 - u) + d[n] * u) * v)
    }
}
