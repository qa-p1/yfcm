//! Light on light: the five ways of a double exposure.
use half::f16;
use yfcm_core::parts::{Place, Way};

use super::{Photo, rows};
use crate::{
    EngineError, Gpu, Source,
    source::{film, film_back},
};

/// Exposures on their way to one picture. Each one is added and can be forgotten.
pub struct Mixed {
    pub wide: u32,
    pub high: u32,
    way: Way,
    /// Red, green and blue as the way wants them, and how much lies on each pixel.
    sum: Vec<f32>,
}

/// What is under the live picture while the next exposure is taken.
#[derive(Clone)]
pub struct Under {
    pub(crate) view: wgpu::TextureView,
    /// The number of the way in the shader file.
    pub(crate) way: f32,
}

fn starts(way: Way) -> f32 {
    // White takes nothing away when the darker one wins, and nothing was let through yet for `screen`.
    if matches!(way, Way::Darken | Way::Screen) { 1.0 } else { 0.0 }
}

impl Mixed {
    pub fn new(wide: u32, high: u32, way: Way) -> Self {
        let s = starts(way);
        let sum = [s, s, s, 0.0].repeat(wide as usize * high as usize);
        Self { wide, high, way, sum }
    }

    /// One more exposure. It fills the picture, its middle in the middle, and is then moved, made smaller and turned. `cut`
    /// is a zoom into its middle.
    pub fn add(&mut self, p: &Photo, place: &Place, cut: f32) {
        let much = place.much.clamp(0.0, 2.0);
        if much <= 0.0 {
            return;
        }
        let (w, h) = (self.wide as f32, self.high as f32);
        // Pixels of the photo for each one of the picture.
        let fill = (p.wide as f32 / w).min(p.high as f32 / h);
        let size = place.size.clamp(0.02, 20.0);
        let k = fill / cut.max(1.0) / size;
        let (s, c) = (-place.turn.to_radians()).sin_cos();
        let middle = [w * (0.5 + place.x), h * (0.5 + place.y)];
        // What the picture showed of it, before it was made smaller.
        let half = [w / 2.0 * size, h / 2.0 * size];
        let whole = place.size >= 1.0 && place.x == 0.0 && place.y == 0.0 && place.turn == 0.0;
        let way = self.way;
        rows(&mut self.sum, self.wide as usize * 4, |y, row| {
            for (x, o) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                let d = [x as f32 + 0.5 - middle[0], y as f32 + 0.5 - middle[1]];
                let q = [d[0] * c - d[1] * s, d[0] * s + d[1] * c];
                let there = if whole {
                    1.0
                } else {
                    // Its rim is one pixel soft.
                    (half[0] - q[0].abs() + 0.5).clamp(0.0, 1.0) * (half[1] - q[1].abs() + 0.5).clamp(0.0, 1.0)
                };
                if there > 0.0 {
                    let l = p.at(q[0] * k + p.wide as f32 / 2.0, q[1] * k + p.high as f32 / 2.0, k);
                    lay(way, o, l, much * there);
                }
            }
        });
    }

    /// The light of all of them together.
    pub fn done(&self) -> Photo {
        let mut out = vec![f16::ONE; self.sum.len()];
        rows(&mut out, self.wide as usize * 4, |y, row| {
            let from = &self.sum[y * self.wide as usize * 4..];
            for (o, s) in row.as_chunks_mut::<4>().0.iter_mut().zip(from.as_chunks::<4>().0) {
                let l = finish(self.way, s);
                (0..3).for_each(|n| o[n] = f16::from_f32(l[n]));
            }
        });
        Photo::light(self.wide, self.high, out)
    }

    /// For the live picture, which adds the next exposure by itself.
    pub fn under(&self, gpu: &std::sync::Arc<Gpu>) -> Result<Under, EngineError> {
        let sum: Vec<f16> = self.sum.iter().map(|v| f16::from_f32(*v)).collect();
        let s = Source::linear(gpu, self.wide, self.high, &sum)?;
        Ok(Under { view: s.first, way: self.way as u8 as f32 })
    }
}

/// Adds light to one pixel. `lay` of the shader file does the same.
fn lay(way: Way, o: &mut [f32; 4], l: [f32; 3], much: f32) {
    let seen = |n: usize| film(l[n]);
    match way {
        Way::Film => (0..3).for_each(|n| o[n] += l[n] * much),
        Way::Average => (0..3).for_each(|n| o[n] += seen(n) * much),
        Way::Screen => (0..3).for_each(|n| o[n] *= 1.0 - (seen(n) * much).min(1.0)),
        Way::Lighten => (0..3).for_each(|n| o[n] = o[n].max((seen(n) * much).min(1.0))),
        Way::Darken => (0..3).for_each(|n| o[n] = o[n].min((1.0 - (1.0 - seen(n)) * much).max(0.0))),
    }
    o[3] += much;
}

fn finish(way: Way, s: &[f32; 4]) -> [f32; 3] {
    let c = [s[0], s[1], s[2]];
    // White has no end on the way back to light. A little less is as white to the eye.
    let light = |v: f32| film_back(v.clamp(0.0, 0.998));
    match way {
        // Exposures share the light. A single weak one stays weak.
        Way::Film => c.map(|v| v / s[3].max(1.0)),
        Way::Average => c.map(|v| light(v / s[3].max(1.0))),
        Way::Screen => c.map(|v| light(1.0 - v)),
        Way::Lighten => c.map(light),
        Way::Darken => {
            if s[3] <= 0.0 {
                [0.0; 3]
            } else {
                c.map(light)
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plain(v: u8) -> Photo {
        Photo::screen(8, 6, [v, v, v, 255].repeat(48))
    }
    fn mixed(way: Way, all: &[(u8, f32)]) -> f32 {
        let mut m = Mixed::new(8, 6, way);
        for (v, much) in all {
            m.add(&plain(*v), &Place { much: *much, ..Place::default() }, 1.0);
        }
        f32::from(m.done().as_screen()[4 * 20])
    }

    #[test]
    fn each_way_does_what_it_says() {
        let two = [(200, 1.0), (60, 1.0)];
        assert!((mixed(Way::Average, &two) - 130.0).abs() <= 1.0);
        assert!((mixed(Way::Lighten, &two) - 200.0).abs() <= 1.0);
        assert!((mixed(Way::Darken, &two) - 60.0).abs() <= 1.0);
        let screen = 255.0 * (1.0 - (1.0 - 200.0 / 255.0) * (1.0 - 60.0 / 255.0));
        assert!((mixed(Way::Screen, &two) - screen).abs() <= 1.0);
        // Half the light of both, and light of 200 is far more than that of 60.
        let l = (film_back(200.0 / 255.0) + film_back(60.0 / 255.0)) / 2.0;
        assert!((mixed(Way::Film, &two) - film(l) * 255.0).abs() <= 1.0);
        assert!(mixed(Way::Film, &two) > mixed(Way::Average, &two));
    }

    #[test]
    fn the_same_picture_twice_is_that_picture() {
        for way in [Way::Film, Way::Average, Way::Lighten, Way::Darken] {
            for n in 1..=9 {
                assert!((mixed(way, &vec![(120, 1.0); n]) - 120.0).abs() <= 1.0, "{way:?} {n}");
            }
        }
    }

    #[test]
    fn nothing_of_a_picture_is_nothing_in_every_way() {
        for way in [Way::Film, Way::Screen, Way::Lighten, Way::Darken, Way::Average] {
            assert!((mixed(way, &[(120, 1.0), (240, 0.0)]) - 120.0).abs() <= 1.0, "{way:?}");
        }
    }

    #[test]
    fn a_small_one_lies_where_it_was_put() {
        let mut m = Mixed::new(80, 60, Way::Lighten);
        m.add(&plain(40), &Place::default(), 1.0);
        m.add(&plain(220), &Place { x: 0.25, y: -0.25, size: 0.5, turn: 0.0, much: 1.0 }, 1.0);
        let s = m.done().as_screen();
        let at = |x: usize, y: usize| s[(y * 80 + x) * 4];
        assert_eq!((at(60, 15), at(20, 45), at(20, 15), at(60, 45)), (220, 40, 40, 40));
        // A quarter turn makes a lying picture stand.
        let mut m = Mixed::new(80, 60, Way::Lighten);
        m.add(&plain(220), &Place { size: 0.75, turn: 90.0, ..Place::default() }, 1.0);
        let s = m.done().as_screen();
        let at = |x: usize, y: usize| s[(y * 80 + x) * 4];
        assert!(at(40, 2) > 200 && at(40, 57) > 200 && at(12, 30) < 5 && at(68, 30) < 5);
    }
}
