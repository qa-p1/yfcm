//! What happens in front of the camera that is not there: cars at night, people who walk by, a sky that turns, lightning,
//! waves. Long light needs something that moves, or nothing of it could be seen without a device.

/// What is going on.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Play {
    #[default]
    Nothing,
    Cars,
    Walkers,
    /// A sky in a great hurry.
    Sky,
    Storm,
    Waves,
}

/// A round spot of one colour, in parts of the width of the frame.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Spot {
    pub x: f32,
    pub y: f32,
    pub r: f32,
    pub rgb: [u8; 3],
}

fn dice(n: u32) -> f32 {
    let mut z = n.wrapping_mul(0x9E37_79B9) ^ 0x5bd1_e995;
    z = (z ^ (z >> 15)).wrapping_mul(0x85EB_CA6B);
    z = (z ^ (z >> 13)).wrapping_mul(0xC2B2_AE35);
    (z ^ (z >> 16)) as f32 / u32::MAX as f32
}

/// Seconds between two flashes, and how long one lasts.
const BOLT: (f32, f32) = (2.6, 0.12);

impl Play {
    /// Where people stand now, from the left side of the scene.
    pub(crate) fn people(self, seconds: f32) -> Vec<f32> {
        if self != Self::Walkers {
            return Vec::new();
        }
        (0..3u8).map(|i| 0.22 + 0.56 * (seconds * (0.10 + 0.03 * f32::from(i)) + f32::from(i) / 3.0).fract()).collect()
    }

    /// The phone stands on something, as one does it for these.
    pub(crate) fn stands(self) -> bool {
        matches!(self, Self::Sky | Self::Storm | Self::Waves | Self::Cars)
    }

    /// Steps of light on top: a flash lights everything, and stars want a dark night.
    pub(crate) fn light(self, seconds: f32) -> f32 {
        match self {
            Self::Sky => -4.5,
            Self::Cars => -1.5,
            Self::Storm => self.flash(seconds),
            _ => 0.0,
        }
    }

    fn flash(self, seconds: f32) -> f32 {
        if self == Self::Storm && seconds > 1.0 && (seconds - 1.0).rem_euclid(BOLT.0) < BOLT.1 { 1.4 } else { 0.0 }
    }

    pub(crate) fn spots(self, seconds: f32, high: f32) -> Vec<Spot> {
        let mut out = Vec::new();
        match self {
            Self::Nothing | Self::Walkers => {}
            Self::Cars => {
                for i in 0..5u8 {
                    let i = f32::from(i);
                    let come = i % 2.0 == 0.0;
                    let t = (seconds * (0.16 + 0.02 * i) + i * 0.23).fract() * 1.4 - 0.2;
                    let (x, y) = if come { (t, 0.70 + 0.012 * i) } else { (1.0 - t, 0.62 + 0.008 * i) };
                    // The street leads away to the right.
                    let y = (y - 0.10 * (x - 0.5)) * high;
                    let rgb = if come { [255, 250, 225] } else { [255, 40, 26] };
                    out.extend([-0.012, 0.012].map(|d| Spot { x: x + d, y, r: 0.0042, rgb }));
                }
            }
            Self::Sky => {
                let (s, c) = (seconds * 0.012).sin_cos();
                for i in 0..110 {
                    let (u, v) = (dice(i * 3) * 2.2 - 1.1, dice(i * 3 + 1) * 2.2 - 1.1);
                    let light = 90.0 + 165.0 * dice(i * 3 + 2).powi(2);
                    let (x, y) = (0.42 + u * c - v * s, high * 0.30 + u * s + v * c);
                    if y < high * 0.56 {
                        out.push(Spot { x, y, r: 0.0013 + 0.0009 * dice(i * 5), rgb: [light as u8; 3] });
                    }
                }
            }
            Self::Storm => {
                if self.flash(seconds) > 0.0 {
                    let n = ((seconds - 1.0) / BOLT.0) as u32;
                    let mut x = 0.2 + 0.6 * dice(n * 77 + 5);
                    for i in 0..150 {
                        x += (dice(n * 77 + i / 4 + 9) - 0.5) * 0.008;
                        let y = i as f32 / 150.0 * high * 0.55;
                        out.push(Spot { x, y, r: 0.0024, rgb: [250, 248, 255] });
                    }
                }
            }
            Self::Waves => {
                let n = (seconds * 12.0) as u32;
                for i in 0..260 {
                    let y = 0.62 + 0.36 * dice(n * 971 + i * 2);
                    let x = dice(n * 971 + i * 2 + 1);
                    let light = 170.0 + 80.0 * dice(n + i);
                    let rgb = [light as u8, (light * 1.01).min(255.0) as u8, (light * 1.03).min(255.0) as u8];
                    let r = 0.0018 + 0.004 * (y - 0.6);
                    out.extend([-1.5, -0.5, 0.5, 1.5].map(|d| Spot { x: x + d * r, y: y * high, r, rgb }));
                }
            }
        }
        out
    }
}

/// The rows of a spot in a picture of `size`: first column, row, how many.
pub(crate) fn rows(s: &Spot, size: (u32, u32)) -> impl Iterator<Item = (u32, u32, u32)> {
    let w = size.0 as f32;
    let (x, y, r) = (s.x * w, s.y * w, (s.r * w).max(0.6));
    let first = (y - r).ceil().max(0.0) as i32;
    let last = ((y + r).floor() as i32).min(size.1 as i32 - 1);
    (first..=last.max(first)).filter_map(move |j| {
        if j < 0 || j >= size.1 as i32 {
            return None;
        }
        let half = (r * r - (j as f32 - y).powi(2)).max(0.2).sqrt();
        let (a, b) = ((x - half).round().max(0.0), (x + half).round().min(w));
        (b > a).then_some((a as u32, j as u32, (b - a) as u32))
    })
}
