//! A photo in memory that gives its light at any place.
use std::{borrow::Cow, sync::OnceLock};

use half::f16;

use super::rows;
use crate::source::{film, film_back};

/// An original, standing upright.
#[derive(Clone, Debug)]
pub struct Photo {
    pub wide: u32,
    pub high: u32,
    px: Px,
}

#[derive(Clone, Debug)]
enum Px {
    /// A finished picture, four bytes for each pixel.
    Screen(Vec<u8>),
    /// Light of the scene, four half floats for each pixel.
    Light(Vec<f16>),
}

/// From the numbers of a finished picture back to light, as the shaders do it.
fn light_of() -> &'static [f32; 256] {
    static STEPS: OnceLock<[f32; 256]> = OnceLock::new();
    STEPS.get_or_init(|| std::array::from_fn(|i| film_back(i as f32 / 255.0)))
}

impl Photo {
    pub fn screen(wide: u32, high: u32, rgba: Vec<u8>) -> Self {
        debug_assert_eq!(rgba.len(), wide as usize * high as usize * 4);
        Self { wide, high, px: Px::Screen(rgba) }
    }

    pub fn light(wide: u32, high: u32, light: Vec<f16>) -> Self {
        debug_assert_eq!(light.len(), wide as usize * high as usize * 4);
        Self { wide, high, px: Px::Light(light) }
    }

    pub fn ratio(&self) -> f32 {
        self.wide as f32 / self.high as f32
    }

    /// Turned clockwise by quarters, then mirrored from left to right.
    pub fn turned(self, quarters: u8, mirror: bool) -> Self {
        if quarters.is_multiple_of(4) && !mirror {
            return self;
        }
        let (w, h) = (self.wide as usize, self.high as usize);
        let (nw, nh) = if quarters % 2 == 1 { (h, w) } else { (w, h) };
        let from = |x: usize, y: usize| {
            let x = if mirror { nw - 1 - x } else { x };
            let (sx, sy) = match quarters % 4 {
                0 => (x, y),
                1 => (y, h - 1 - x),
                2 => (w - 1 - x, h - 1 - y),
                _ => (w - 1 - y, x),
            };
            (sy * w + sx) * 4
        };
        fn turn<T: Copy + Default + Send + Sync>(
            v: &[T],
            nw: usize,
            nh: usize,
            from: impl Fn(usize, usize) -> usize + Sync,
        ) -> Vec<T> {
            let mut out = vec![T::default(); nw * nh * 4];
            rows(&mut out, nw * 4, |y, row| {
                for (x, o) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                    let i = from(x, y);
                    o.copy_from_slice(&v[i..i + 4]);
                }
            });
            out
        }
        let px = match &self.px {
            Px::Screen(v) => Px::Screen(turn(v, nw, nh, from)),
            Px::Light(v) => Px::Light(turn(v, nw, nh, from)),
        };
        Self { wide: nw as u32, high: nh as u32, px }
    }

    fn one(&self, x: i32, y: i32) -> [f32; 3] {
        let x = x.clamp(0, self.wide as i32 - 1) as usize;
        let y = y.clamp(0, self.high as i32 - 1) as usize;
        let i = (y * self.wide as usize + x) * 4;
        match &self.px {
            Px::Screen(v) => {
                let l = light_of();
                [l[v[i] as usize], l[v[i + 1] as usize], l[v[i + 2] as usize]]
            }
            Px::Light(v) => [v[i].to_f32(), v[i + 1].to_f32(), v[i + 2].to_f32()],
        }
    }

    /// Light at a place in pixels, where 0.5 is the middle of the first one.
    pub fn between(&self, x: f32, y: f32) -> [f32; 3] {
        let (x, y) = (x - 0.5, y - 0.5);
        let (i, j) = (x.floor(), y.floor());
        let (u, v) = (x - i, y - j);
        let (i, j) = (i as i32, j as i32);
        let (a, b, c, d) = (self.one(i, j), self.one(i + 1, j), self.one(i, j + 1), self.one(i + 1, j + 1));
        std::array::from_fn(|n| (a[n] * (1.0 - u) + b[n] * u) * (1.0 - v) + (c[n] * (1.0 - u) + d[n] * u) * v)
    }

    /// The mean light of `step` pixels around a place, so that a small copy has no jagged lines.
    pub fn at(&self, x: f32, y: f32, step: f32) -> [f32; 3] {
        let n = (step / 1.5).ceil().clamp(1.0, 8.0) as i32;
        if n == 1 {
            return self.between(x, y);
        }
        let mut sum = [0.0; 3];
        for j in 0..n {
            for i in 0..n {
                let off = |i: i32| ((i as f32 + 0.5) / n as f32 - 0.5) * step;
                let c = self.between(x + off(i), y + off(j));
                (0..3).for_each(|k| sum[k] += c[k]);
            }
        }
        sum.map(|v| v / (n * n) as f32)
    }

    /// A smaller copy, `wide` pixels across, as light.
    pub fn small(&self, wide: u32) -> Self {
        let wide = wide.clamp(1, self.wide);
        let k = self.wide as f32 / wide as f32;
        let high = ((self.high as f32 / k).round() as u32).max(1);
        let ky = self.high as f32 / high as f32;
        let mut out = vec![f16::ONE; (wide * high * 4) as usize];
        rows(&mut out, wide as usize * 4, |y, row| {
            for (x, o) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                let c = self.at((x as f32 + 0.5) * k, (y as f32 + 0.5) * ky, k);
                (0..3).for_each(|n| o[n] = f16::from_f32(c[n]));
            }
        });
        Self::light(wide, high, out)
    }

    /// As light, for the graphics card.
    pub fn as_light(&self) -> Cow<'_, [f16]> {
        match &self.px {
            Px::Light(v) => Cow::Borrowed(v),
            Px::Screen(v) => {
                let l = light_of().map(f16::from_f32);
                Cow::Owned(
                    v.as_chunks::<4>()
                        .0
                        .iter()
                        .flat_map(|p| [l[p[0] as usize], l[p[1] as usize], l[p[2] as usize], f16::ONE])
                        .collect(),
                )
            }
        }
    }

    /// As a finished picture without any look: what goes in as one comes out unchanged.
    pub fn as_screen(&self) -> Vec<u8> {
        match &self.px {
            Px::Screen(v) => v.clone(),
            Px::Light(v) => {
                let mut out = vec![255u8; v.len()];
                rows(&mut out, self.wide as usize * 4, |y, row| {
                    let from = &v[y * self.wide as usize * 4..];
                    for (o, p) in row.as_chunks_mut::<4>().0.iter_mut().zip(from.as_chunks::<4>().0) {
                        (0..3).for_each(|n| o[n] = (film(p[n].to_f32()) * 255.0 + 0.5) as u8);
                    }
                });
                out
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Red grows to the right, green downwards.
    fn slope() -> Photo {
        let px = (0..6 * 4).flat_map(|i| [(i % 6 * 40) as u8, (i / 6 * 60) as u8, 7, 255]).collect();
        Photo::screen(6, 4, px)
    }

    #[test]
    fn a_turned_photo_finds_its_corners() {
        let red = |p: &Photo, x, y| p.as_screen()[(y * p.wide as usize + x) * 4] / 40;
        let green = |p: &Photo, x, y| p.as_screen()[(y * p.wide as usize + x) * 4 + 1] / 60;
        let p = slope().turned(1, false);
        assert_eq!((p.wide, p.high), (4, 6));
        // What was at the lower left is at the upper left now.
        assert_eq!((red(&p, 0, 0), green(&p, 0, 0)), (0, 3));
        assert_eq!((red(&p, 3, 5), green(&p, 3, 5)), (5, 0));
        let p = slope().turned(3, false);
        assert_eq!((red(&p, 0, 0), green(&p, 0, 0)), (5, 0));
        let p = slope().turned(0, true);
        assert_eq!((red(&p, 0, 0), green(&p, 0, 0)), (5, 0));
    }

    #[test]
    fn light_and_screen_go_both_ways() {
        let p = slope();
        let back = Photo::light(6, 4, p.as_light().into_owned()).as_screen();
        for (a, b) in p.as_screen().iter().zip(&back) {
            assert!(a.abs_diff(*b) <= 1, "{a} became {b}");
        }
    }

    #[test]
    fn a_small_copy_is_the_mean() {
        let px = (0..64).flat_map(|i| [if i % 2 == 0 { 200 } else { 0 }, 0, 0, 255]).collect();
        let p = Photo::screen(8, 8, px).small(2);
        let mean = (light_of()[200] + light_of()[0]) / 2.0;
        assert!((p.between(1.0, 1.0)[0] - mean).abs() < 0.02, "{:?} {mean}", p.between(1.0, 1.0));
    }
}
