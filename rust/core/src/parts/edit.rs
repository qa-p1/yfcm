//! What a person changes on the negative and on the print: light, colour, curves, detail, parts of the picture, the cut,
//! spots, and the faults of a lens. `docs/engine.md` says what each word does and where it stands in the order.
use serde::{Deserialize, Serialize};

fn none(v: &f32) -> bool {
    *v == 0.0
}
fn is<T: Default + PartialEq>(v: &T) -> bool {
    *v == T::default()
}

/// Everything that belongs to the shot and not to a camera. What is not there does nothing.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Edit {
    #[serde(skip_serializing_if = "is")]
    pub light: Light,
    #[serde(skip_serializing_if = "is")]
    pub colour: Colour,
    #[serde(skip_serializing_if = "is")]
    pub colours: Eight,
    #[serde(skip_serializing_if = "is")]
    pub curves: Curves,
    #[serde(skip_serializing_if = "is")]
    pub wheels: Wheels,
    #[serde(skip_serializing_if = "is")]
    pub detail: Detail,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub local: Vec<Local>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub crop: Option<Crop>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub heal: Vec<Spot>,
    #[serde(skip_serializing_if = "is")]
    pub lens: Repair,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub lamp: Option<Lamp>,
}

/// All from -1 to 1, but `ev`, which is steps of light.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Light {
    #[serde(skip_serializing_if = "none")]
    pub ev: f32,
    #[serde(skip_serializing_if = "none")]
    pub contrast: f32,
    #[serde(skip_serializing_if = "none")]
    pub highlights: f32,
    #[serde(skip_serializing_if = "none")]
    pub shadows: f32,
    #[serde(skip_serializing_if = "none")]
    pub white: f32,
    #[serde(skip_serializing_if = "none")]
    pub black: f32,
    #[serde(skip_serializing_if = "none")]
    pub brilliance: f32,
}

/// All from -1 to 1.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Colour {
    #[serde(skip_serializing_if = "none")]
    pub warmth: f32,
    #[serde(skip_serializing_if = "none")]
    pub tint: f32,
    #[serde(skip_serializing_if = "none")]
    pub saturation: f32,
    #[serde(skip_serializing_if = "none")]
    pub vibrance: f32,
}

/// Turn of the hue, strength and brightness of each colour of the scene, from -1 to 1.
pub type One = [f32; 3];
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Eight {
    #[serde(skip_serializing_if = "is")]
    pub red: One,
    #[serde(skip_serializing_if = "is")]
    pub orange: One,
    #[serde(skip_serializing_if = "is")]
    pub yellow: One,
    #[serde(skip_serializing_if = "is")]
    pub green: One,
    #[serde(skip_serializing_if = "is")]
    pub aqua: One,
    #[serde(skip_serializing_if = "is")]
    pub blue: One,
    #[serde(skip_serializing_if = "is")]
    pub violet: One,
    #[serde(skip_serializing_if = "is")]
    pub pink: One,
}
/// Where the eight colours stand on the circle of hues, in degrees of Oklab.
pub const HUES: [f32; 8] = [27.0, 58.0, 104.0, 143.0, 197.0, 258.0, 303.0, 350.0];
impl Eight {
    pub fn all(&self) -> [One; 8] {
        [self.red, self.orange, self.yellow, self.green, self.aqua, self.blue, self.violet, self.pink]
    }
}

/// Points from (0, 0) to (1, 1) on the finished picture. An empty line changes nothing.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Curves {
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub all: Vec<[f32; 2]>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub red: Vec<[f32; 2]>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub green: Vec<[f32; 2]>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub blue: Vec<[f32; 2]>,
    /// Brightness alone. Colours keep their strength.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub bright: Vec<[f32; 2]>,
}

fn flat(points: &[[f32; 2]]) -> bool {
    points.iter().all(|p| p[0] == p[1])
        && (points.len() < 2 || (points[0][0] <= 0.0 && points[points.len() - 1][0] >= 1.0))
}

/// A smooth line through points that never swings back: where the points rise, it rises. `steps` values from 0 to 1.
pub fn bent(points: &[[f32; 2]], steps: usize) -> Vec<f32> {
    let mut p: Vec<[f32; 2]> =
        points.iter().filter(|p| p[0].is_finite() && p[1].is_finite()).map(|p| p.map(|v| v.clamp(0.0, 1.0))).collect();
    p.sort_by(|a, b| a[0].total_cmp(&b[0]));
    p.dedup_by(|b, a| b[0] - a[0] < 1e-4);
    let last = steps.max(2) - 1;
    let along = |i: usize| i as f32 / last as f32;
    if p.len() < 2 {
        return (0..=last).map(along).collect();
    }
    let n = p.len();
    let rise: Vec<f32> = p.windows(2).map(|w| (w[1][1] - w[0][1]) / (w[1][0] - w[0][0])).collect();
    // The way of Fritsch and Carlson: the slope at a point is held back where the line would overshoot.
    let mut slope: Vec<f32> = (0..n)
        .map(|i| match i {
            0 => rise[0],
            i if i == n - 1 => rise[n - 2],
            i if rise[i - 1] * rise[i] <= 0.0 => 0.0,
            i => (rise[i - 1] + rise[i]) / 2.0,
        })
        .collect();
    for i in 0..n - 1 {
        if rise[i] == 0.0 {
            (slope[i], slope[i + 1]) = (0.0, 0.0);
            continue;
        }
        let (a, b) = (slope[i] / rise[i], slope[i + 1] / rise[i]);
        let far = a.hypot(b);
        if far > 3.0 {
            (slope[i], slope[i + 1]) = (3.0 / far * a * rise[i], 3.0 / far * b * rise[i]);
        }
    }
    (0..=last)
        .map(|i| {
            let x = along(i);
            if x <= p[0][0] {
                return p[0][1];
            }
            if x >= p[n - 1][0] {
                return p[n - 1][1];
            }
            let k = p.partition_point(|q| q[0] <= x) - 1;
            let wide = p[k + 1][0] - p[k][0];
            let t = (x - p[k][0]) / wide;
            let (t2, t3) = (t * t, t * t * t);
            let y = (2.0 * t3 - 3.0 * t2 + 1.0) * p[k][1]
                + (t3 - 2.0 * t2 + t) * wide * slope[k]
                + (3.0 * t2 - 2.0 * t3) * p[k + 1][1]
                + (t3 - t2) * wide * slope[k + 1];
            y.clamp(0.0, 1.0)
        })
        .collect()
}

impl Curves {
    pub fn is_flat(&self) -> bool {
        [&self.all, &self.red, &self.green, &self.blue, &self.bright].iter().all(|c| flat(c))
    }

    /// Red, green and blue after the line for all of them, and brightness, for `steps` values from 0 to 1.
    pub fn table(&self, steps: usize) -> Vec<[f32; 4]> {
        let all = bent(&self.all, steps);
        let own = [&self.red, &self.green, &self.blue].map(|c| bent(c, 1024));
        let bright = bent(&self.bright, steps);
        let at = |line: &[f32], x: f32| {
            let p = x * (line.len() - 1) as f32;
            let i = (p as usize).min(line.len() - 2);
            line[i] + (line[i + 1] - line[i]) * (p - i as f32)
        };
        all.iter().zip(bright).map(|(x, l)| [at(&own[0], *x), at(&own[1], *x), at(&own[2], *x), l]).collect()
    }
}

/// Colours of the dark, the middle and the light of the print. A wheel is hue in degrees, strength from 0 to 1, and
/// brightness from -1 to 1.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Wheels {
    #[serde(skip_serializing_if = "is")]
    pub shadows: One,
    #[serde(skip_serializing_if = "is")]
    pub middle: One,
    #[serde(skip_serializing_if = "is")]
    pub lights: One,
    /// Split tone, which colours the dark and the light like a bath for paper: hue and strength.
    #[serde(skip_serializing_if = "is")]
    pub split_shadows: [f32; 2],
    #[serde(skip_serializing_if = "is")]
    pub split_lights: [f32; 2],
    /// Where the split is: -1 gives more to the dark, 1 more to the light.
    #[serde(skip_serializing_if = "none")]
    pub balance: f32,
}

/// From 0 to 1, but texture, clarity and haze, which go from -1 to 1.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Detail {
    #[serde(skip_serializing_if = "none")]
    pub sharp: f32,
    #[serde(skip_serializing_if = "none")]
    pub texture: f32,
    #[serde(skip_serializing_if = "none")]
    pub clarity: f32,
    /// Above 0 takes haze away, below 0 adds some.
    #[serde(skip_serializing_if = "none")]
    pub haze: f32,
    #[serde(skip_serializing_if = "none")]
    pub noise: f32,
    #[serde(skip_serializing_if = "none")]
    pub colour_noise: f32,
    /// Smooths skin and keeps its texture.
    #[serde(skip_serializing_if = "none")]
    pub skin: f32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Where {
    #[default]
    Circle,
    Line,
    Brush,
    Sky,
    Person,
    Background,
}

/// One line of a brush. Places are parts of the upright negative, so they stay on their things when the picture is cut.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Dab {
    /// x, y, x, y and so on.
    pub points: Vec<f32>,
    /// Half of its width, in parts of the longer side.
    pub size: f32,
    /// 0 is hard, 1 all soft.
    pub soft: f32,
    pub much: f32,
    /// Takes away instead.
    #[serde(skip_serializing_if = "is")]
    pub wipe: bool,
}
impl Default for Dab {
    fn default() -> Self {
        Self { points: Vec::new(), size: 0.05, soft: 0.6, much: 1.0, wipe: false }
    }
}

/// A part of the picture with light and colour of its own.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Local {
    pub kind: Where,
    /// The middle of a circle, or a place on the line where the change is half done. Parts of the upright negative.
    pub x: f32,
    pub y: f32,
    /// Half of a circle along and across, or half of the soft change of a line, in parts of the longer side.
    pub wide: f32,
    pub high: f32,
    /// Degrees. At 0 a line lies flat and works on what is above it.
    pub angle: f32,
    pub soft: f32,
    pub much: f32,
    #[serde(skip_serializing_if = "is")]
    pub invert: bool,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub strokes: Vec<Dab>,
    /// What was found by the device or by yfcm: a grey PNG over the whole upright negative.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub file: Option<String>,
    #[serde(skip_serializing_if = "is")]
    pub light: Light,
    #[serde(skip_serializing_if = "is")]
    pub colour: Colour,
    #[serde(skip_serializing_if = "none")]
    pub clarity: f32,
    #[serde(skip_serializing_if = "none")]
    pub haze: f32,
}
impl Default for Local {
    fn default() -> Self {
        Self {
            kind: Where::Circle,
            x: 0.5,
            y: 0.5,
            wide: 0.25,
            high: 0.25,
            angle: 0.0,
            soft: 0.6,
            much: 1.0,
            invert: false,
            strokes: Vec::new(),
            file: None,
            light: Light::default(),
            colour: Colour::default(),
            clarity: 0.0,
            haze: 0.0,
        }
    }
}
impl Local {
    /// Whether it needs a drawn picture of where it is.
    pub fn is_drawn(&self) -> bool {
        !matches!(self.kind, Where::Circle | Where::Line)
    }

    pub fn changes(&self) -> bool {
        self.much > 0.0
            && (!is(&self.light) || !is(&self.colour) || self.clarity != 0.0 || self.haze != 0.0)
            && match self.kind {
                Where::Circle | Where::Line => true,
                Where::Brush => self.strokes.iter().any(|s| s.points.len() > 1) || self.invert,
                _ => self.file.is_some(),
            }
    }
}

/// What is cut out of the whole upright negative. With it the shape in which the shot was taken no longer counts, so
/// a picture can get back what its camera cut off.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Crop {
    /// The middle, and the size in parts of the width and height of the negative.
    pub x: f32,
    pub y: f32,
    pub wide: f32,
    pub high: f32,
    /// Degrees. More turns the picture clockwise.
    #[serde(skip_serializing_if = "none")]
    pub angle: f32,
    /// Lines that run together sideways and upwards are made parallel, from -1 to 1.
    #[serde(skip_serializing_if = "none")]
    pub across: f32,
    #[serde(skip_serializing_if = "none")]
    pub down: f32,
    /// Whole turns by 90 degrees, clockwise.
    #[serde(skip_serializing_if = "is")]
    pub quarters: u8,
    #[serde(skip_serializing_if = "is")]
    pub mirror: bool,
}
impl Default for Crop {
    fn default() -> Self {
        Self { x: 0.5, y: 0.5, wide: 1.0, high: 1.0, angle: 0.0, across: 0.0, down: 0.0, quarters: 0, mirror: false }
    }
}

/// How strong the strongest perspective is.
const LEAN: f32 = 0.35;

impl Crop {
    /// Numbers that make sense, whatever stood in the file.
    fn sane(mut self) -> Self {
        let ok = |v: f32, usual: f32, low: f32, high: f32| if v.is_finite() { v.clamp(low, high) } else { usual };
        self.x = ok(self.x, 0.5, 0.0, 1.0);
        self.y = ok(self.y, 0.5, 0.0, 1.0);
        self.wide = ok(self.wide, 1.0, 0.01, 1.0);
        self.high = ok(self.high, 1.0, 0.01, 1.0);
        self.angle = ok(self.angle, 0.0, -45.0, 45.0);
        self.across = ok(self.across, 0.0, -1.0, 1.0);
        self.down = ok(self.down, 0.0, -1.0, 1.0);
        self.quarters %= 4;
        self
    }

    pub fn leans(&self) -> bool {
        self.across != 0.0 || self.down != 0.0
    }

    /// Where a place of the picture is, seen from the middle of the cut, for a negative of `size`. `s` and `t` go from -1
    /// to 1.
    fn off(&self, (w, h): (f32, f32), s: f32, t: f32) -> [f32; 2] {
        // Never less than 1, so that the leaning picture lies inside of the straight one.
        let d = 1.0 + LEAN * (self.across.abs() + self.down.abs() + self.across * s + self.down * t);
        let (x, y) = (s * self.wide * w / 2.0 / d, t * self.high * h / 2.0 / d);
        // The picture turns clockwise when the cut turns the other way.
        let (sin, cos) = (-self.angle.to_radians()).sin_cos();
        [x * cos - y * sin, x * sin + y * cos]
    }

    /// The same cut moved, and made smaller if it must be, so that nothing outside of the negative is in it.
    pub fn fitted(self, (w, h): (f32, f32)) -> Self {
        let mut c = self.sane();
        let ends = |c: &Self| {
            let mut out = [f32::MAX, f32::MAX, f32::MIN, f32::MIN];
            for (s, t) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)] {
                let [x, y] = c.off((w, h), s, t);
                out = [out[0].min(x), out[1].min(y), out[2].max(x), out[3].max(y)];
            }
            out
        };
        let e = ends(&c);
        let k = (w / (e[2] - e[0])).min(h / (e[3] - e[1])).min(1.0);
        (c.wide, c.high) = (c.wide * k, c.high * k);
        let e = ends(&c);
        // A cut that fills a side has no room to move, and rounding must not turn the ends around.
        let inside = |v: f32, low: f32, high: f32| if low < high { v.clamp(low, high) } else { (low + high) / 2.0 };
        c.x = inside(c.x * w, -e[0], w - e[2]) / w;
        c.y = inside(c.y * h, -e[1], h - e[3]) / h;
        c
    }

    /// Size of the picture in pixels of a negative of `size`.
    pub fn size(&self, (w, h): (f32, f32)) -> (f32, f32) {
        let c = self.sane();
        let (a, b) = (c.wide * w, c.high * h);
        if c.quarters % 2 == 1 { (b, a) } else { (a, b) }
    }

    /// From a place in the picture (0 to 1) to a place in the upright negative (0 to 1), as three rows of a projective map.
    pub fn map(&self, (w, h): (f32, f32)) -> [[f32; 3]; 3] {
        let c = self.sane();
        // First back through the mirror and the quarters, to s and t from -1 to 1.
        let m = if c.mirror { [-2.0, 1.0] } else { [2.0, -1.0] };
        let (s, t) = match c.quarters {
            0 => ([m[0], 0.0, m[1]], [0.0, 2.0, -1.0]),
            1 => ([0.0, 2.0, -1.0], [-m[0], 0.0, -m[1]]),
            2 => ([-m[0], 0.0, -m[1]], [0.0, -2.0, 1.0]),
            _ => ([0.0, -2.0, 1.0], [m[0], 0.0, m[1]]),
        };
        let mix = |a: f32, b: f32, one: f32| [0, 1, 2].map(|i| a * s[i] + b * t[i] + if i == 2 { one } else { 0.0 });
        let least = 1.0 + LEAN * (c.across.abs() + c.down.abs());
        let d = mix(LEAN * c.across, LEAN * c.down, least);
        let (sin, cos) = (-c.angle.to_radians()).sin_cos();
        let (hw, hh) = (c.wide * w / 2.0, c.high * h / 2.0);
        let x = mix(hw * cos / w, -hh * sin / w, 0.0);
        let y = mix(hw * sin / h, hh * cos / h, 0.0);
        [[0, 1, 2].map(|i| x[i] + c.x * d[i]), [0, 1, 2].map(|i| y[i] + c.y * d[i]), d]
    }
}

/// A small spot that is covered with what is around it. Places are parts of the upright negative.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Spot {
    pub x: f32,
    pub y: f32,
    /// Half of its width, in parts of the longer side.
    pub size: f32,
    /// The middle of the place that covers it.
    pub from: [f32; 2],
}

/// Faults of a lens, taken back. From -1 to 1.
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Repair {
    /// Lines that bend outwards (above 0) or inwards become straight.
    #[serde(skip_serializing_if = "none")]
    pub bend: f32,
    /// How much larger red and blue are made, so that their edges meet green.
    #[serde(skip_serializing_if = "none")]
    pub red: f32,
    #[serde(skip_serializing_if = "none")]
    pub blue: f32,
    /// Dark corners get light.
    #[serde(skip_serializing_if = "none")]
    pub corners: f32,
}

/// A soft lamp in front of a face. It needs a picture of depth: near is white.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Lamp {
    pub x: f32,
    pub y: f32,
    /// How far in front of the face, 0 to 1.
    pub near: f32,
    pub much: f32,
    pub warmth: f32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub depth: Option<String>,
}
impl Default for Lamp {
    fn default() -> Self {
        Self { x: 0.35, y: 0.3, near: 0.5, much: 0.5, warmth: 0.0, depth: None }
    }
}

impl Edit {
    /// What can be used for other shots and live: nothing that belongs to a place in one picture.
    pub fn general(&self) -> Self {
        Self { local: Vec::new(), crop: None, heal: Vec::new(), lamp: None, ..self.clone() }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_curve_goes_through_its_points_and_never_swings_back() {
        let points = [[0.0, 0.0], [0.2, 0.05], [0.25, 0.7], [0.8, 0.72], [1.0, 1.0]];
        let line = bent(&points, 1001);
        for [x, y] in points {
            assert!((line[(x * 1000.0).round() as usize] - y).abs() < 0.004, "{x} {y}");
        }
        assert!(line.windows(2).all(|w| w[1] >= w[0] - 1e-6));
        assert!(line.iter().all(|v| (0.0..=1.0).contains(v)));
        // Falling points are allowed: a negative of a picture.
        let turned = bent(&[[0.0, 1.0], [1.0, 0.0]], 11);
        assert!((turned[3] - 0.7).abs() < 1e-5);
    }

    #[test]
    fn a_curve_without_points_is_straight() {
        assert_eq!(bent(&[], 5), [0.0, 0.25, 0.5, 0.75, 1.0]);
        assert_eq!(bent(&[[f32::NAN, 0.3], [0.5, 0.5]], 3), [0.0, 0.5, 1.0]);
        assert!(Curves::default().is_flat());
        assert!(Curves { all: vec![[0.0, 0.0], [0.4, 0.4], [1.0, 1.0]], ..Default::default() }.is_flat());
        assert!(!Curves { red: vec![[0.0, 0.1], [1.0, 1.0]], ..Default::default() }.is_flat());
        assert!(!Curves { red: vec![[0.2, 0.2], [0.8, 0.8]], ..Default::default() }.is_flat(), "it cuts off both ends");
    }

    fn at(m: [[f32; 3]; 3], u: f32, v: f32) -> [f32; 2] {
        let r = m.map(|r| r[0] * u + r[1] * v + r[2]);
        [r[0] / r[2], r[1] / r[2]]
    }
    fn near(a: [f32; 2], b: [f32; 2]) {
        assert!((a[0] - b[0]).abs() < 1e-5 && (a[1] - b[1]).abs() < 1e-5, "{a:?} is not {b:?}");
    }

    #[test]
    fn a_cut_finds_its_corners() {
        let size = (400.0, 300.0);
        near(at(Crop::default().map(size), 0.3, 0.9), [0.3, 0.9]);
        let part = Crop { x: 0.4, y: 0.5, wide: 0.2, high: 0.4, ..Crop::default() };
        near(at(part.map(size), 0.0, 0.0), [0.3, 0.3]);
        near(at(part.map(size), 1.0, 1.0), [0.5, 0.7]);
        near(at(Crop { mirror: true, ..part }.map(size), 0.0, 0.0), [0.5, 0.3]);
        // A quarter clockwise: the lower left corner comes to the upper left.
        near(at(Crop { quarters: 1, ..part }.map(size), 0.0, 0.0), [0.3, 0.7]);
        near(at(Crop { quarters: 2, ..part }.map(size), 0.0, 0.0), [0.5, 0.7]);
        near(at(Crop { quarters: 3, ..part }.map(size), 0.0, 0.0), [0.5, 0.3]);
        // Mirrored is what is seen after turning.
        near(at(Crop { quarters: 1, mirror: true, ..part }.map(size), 0.0, 0.0), [0.3, 0.3]);
        assert_eq!(Crop { quarters: 1, ..part }.size(size), (120.0, 80.0));
    }

    #[test]
    fn a_turned_cut_stays_inside_of_the_negative() {
        for (angle, across, down) in [(10.0, 0.0, 0.0), (-45.0, 0.3, 0.0), (3.0, -1.0, 1.0), (0.0, 0.0, 0.5)] {
            for (x, y) in [(0.5, 0.5), (0.05, 0.9), (1.0, 0.0)] {
                let size = (400.0, 300.0);
                let c = Crop { x, y, angle, across, down, ..Crop::default() }.fitted(size);
                let m = c.map(size);
                for (u, v) in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0), (0.5, 0.0), (0.0, 0.5)] {
                    let [a, b] = at(m, u, v);
                    assert!((-1e-4..=1.0001).contains(&a) && (-1e-4..=1.0001).contains(&b), "{c:?} {u} {v}: {a} {b}");
                }
                assert!(c.wide > 0.3, "{c:?} is too small");
            }
        }
        let small = Crop { x: 0.5, y: 0.5, wide: 0.5, high: 0.5, angle: 5.0, ..Crop::default() };
        assert_eq!(small.fitted((400.0, 300.0)), small, "what fits stays as it is");
        let c = Crop { x: f32::NAN, wide: 9.0, ..Crop::default() }.fitted((4.0, 3.0));
        assert_eq!((c.x, c.wide), (0.5, 1.0));
    }

    #[test]
    fn an_edit_that_does_nothing_is_an_empty_word() {
        assert_eq!(serde_json::to_string(&Edit::default()).unwrap(), "{}");
        let e: Edit = serde_json::from_str(r#"{"light":{"ev":1},"local":[{"kind":"sky","file":"a.png"}]}"#).unwrap();
        assert_eq!(serde_json::from_str::<Edit>(&serde_json::to_string(&e).unwrap()).unwrap(), e);
        assert!(!e.local[0].changes(), "a place without a change");
        assert_eq!(e.general().local.len(), 0);
    }
}
