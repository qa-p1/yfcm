use yfcm_core::{Params, parts::Crop};

/// Which part of the source is seen, and how it is turned: from a place in the picture (0 to 1) to one in the source.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct View {
    pub turn: [f32; 4],
    pub move_by: [f32; 2],
}
impl View {
    pub const WHOLE: Self = Self { turn: [1.0, 0.0, 0.0, 1.0], move_by: [0.0, 0.0] };

    /// The source turned clockwise by quarters, then mirrored from left to right.
    pub fn turned(quarters: u8, mirror: bool) -> Self {
        let turned = match quarters % 4 {
            0 => Self::WHOLE,
            1 => Self { turn: [0.0, 1.0, -1.0, 0.0], move_by: [0.0, 1.0] },
            2 => Self { turn: [-1.0, 0.0, 0.0, -1.0], move_by: [1.0, 1.0] },
            _ => Self { turn: [0.0, -1.0, 1.0, 0.0], move_by: [1.0, 0.0] },
        };
        if mirror { turned.of(Self { turn: [-1.0, 0.0, 0.0, 1.0], move_by: [1.0, 0.0] }) } else { turned }
    }

    /// A part of the picture, from its upper left corner (0 to 1).
    pub fn part(x: f32, y: f32, wide: f32, high: f32) -> Self {
        Self { turn: [wide, 0.0, 0.0, high], move_by: [x, y] }
    }

    /// The largest part in the middle of a picture of `size` that has the shape `ratio`.
    pub fn middle(size: (f32, f32), ratio: f32) -> Self {
        let own = size.0 / size.1;
        let (w, h) = if own > ratio { (ratio / own, 1.0) } else { (1.0, own / ratio) };
        Self::part((1.0 - w) / 2.0, (1.0 - h) / 2.0, w, h)
    }

    /// First `inner`, then this one: `View::turned(1, false).of(View::part(..))` is a part of the turned source.
    pub fn of(self, inner: Self) -> Self {
        let (a, b, m) = (self.turn, inner.turn, inner.move_by);
        Self {
            turn: [
                a[0] * b[0] + a[1] * b[2],
                a[0] * b[1] + a[1] * b[3],
                a[2] * b[0] + a[3] * b[2],
                a[2] * b[1] + a[3] * b[3],
            ],
            move_by: [a[0] * m[0] + a[1] * m[1] + self.move_by[0], a[2] * m[0] + a[3] * m[1] + self.move_by[1]],
        }
    }

    /// The way back.
    pub fn back(self) -> Self {
        let (t, m) = (self.turn, self.move_by);
        let det = t[0] * t[3] - t[1] * t[2];
        if det == 0.0 {
            return Self::WHOLE;
        }
        let b = [t[3] / det, -t[1] / det, -t[2] / det, t[0] / det];
        Self { turn: b, move_by: [-(b[0] * m[0] + b[1] * m[1]), -(b[2] * m[0] + b[3] * m[1])] }
    }

    pub fn at(&self, x: f32, y: f32) -> (f32, f32) {
        let (t, m) = (self.turn, self.move_by);
        (t[0] * x + t[1] * y + m[0], t[2] * x + t[3] * y + m[1])
    }
}

/// The whole original, upright as the person saw it. Places in an edit are parts of it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Negative {
    /// From a place in it (0 to 1) to one in the source.
    pub upright: View,
    /// Its shape, in any unit.
    pub size: (f32, f32),
    /// From the picture to the negative, when the cut leans. A [`View`] cannot say that.
    pub lean: Option<[[f32; 3]; 3]>,
}
impl Negative {
    pub const PLAIN: Self = Self { upright: View::WHOLE, size: (1.0, 1.0), lean: None };

    pub fn new(upright: View, size: (f32, f32)) -> Self {
        Self { upright, size, lean: None }
    }

    /// The same negative with a cut, the view of its picture, and the size of it in the unit of the negative.
    pub fn with_crop(self, crop: &Crop) -> (Self, View, (f32, f32)) {
        let c = crop.fitted(self.size);
        let m = c.map(self.size);
        // Around the middle a leaning cut is nearly a straight one. That is enough to know how many pixels to look at.
        let d = m[2][0] * 0.5 + m[2][1] * 0.5 + m[2][2];
        let at = [0, 1].map(|i| (m[i][0] * 0.5 + m[i][1] * 0.5 + m[i][2]) / d);
        let turn = [0, 1].map(|i| [0, 1].map(|j| (m[i][j] - at[i] * m[2][j]) / d));
        let inner = View {
            turn: [turn[0][0], turn[0][1], turn[1][0], turn[1][1]],
            move_by: [0, 1].map(|i| at[i] - (turn[i][0] + turn[i][1]) * 0.5),
        };
        let lean = c.leans().then_some(m);
        (Self { lean, ..self }, self.upright.of(inner), c.size(self.size))
    }

    /// Three rows that bring a place of the picture to the negative, for a picture seen through `view`.
    pub(crate) fn cut(&self, view: &View) -> [[f32; 3]; 3] {
        if let Some(m) = self.lean {
            return m;
        }
        let v = self.upright.back().of(*view);
        [[v.turn[0], v.turn[1], v.move_by[0]], [v.turn[2], v.turn[3], v.move_by[1]], [0.0, 0.0, 1.0]]
    }
}

/// How large, from where, and with which dice.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Shot {
    pub size: (u32, u32),
    pub view: View,
    pub negative: Negative,
    /// Fixed for a photo by its recipe.
    pub seed: u32,
    /// Counts up while filming, so that grain lives.
    pub frame: u32,
    /// Counts up when dust and scratches change. Slower than `frame` in the live picture of a photo.
    pub marks: u32,
}
impl Shot {
    pub fn new(wide: u32, high: u32, seed: u32) -> Self {
        Self { size: (wide, high), view: View::WHOLE, negative: Negative::PLAIN, seed, frame: 0, marks: 0 }
    }
}

/// `struct Look` of the shader file.
#[repr(C)]
#[derive(Clone, Copy, Debug, bytemuck::Pod, bytemuck::Zeroable)]
pub(crate) struct LookNumbers {
    pub work: [f32; 2],
    pub out: [f32; 2],
    pub k: f32,
    pub u: f32,
    pub out_u: f32,
    pub hard: f32,
    pub gain: [f32; 3],
    pub fish: f32,
    pub ca: f32,
    pub split: f32,
    pub halo: f32,
    pub glow: f32,
    pub mist: f32,
    pub vig: f32,
    pub sharp: f32,
    pub cn: f32,
    pub grain: f32,
    pub cn_size: f32,
    pub grain_size: f32,
    pub pal: f32,
    pub bleed: f32,
    pub bleed_shift: f32,
    pub jit: f32,
    pub scan: f32,
    pub dust: f32,
    pub scr: f32,
    pub leak: f32,
    pub kind: f32,
    pub turn: [f32; 4],
    pub move_by: [f32; 2],
    pub dither: f32,
    pub pad0: f32,
    pub dice: [f32; 4],
    pub dice2: [f32; 4],
    pub table: f32,
    pub strength: f32,
    pub pad: [f32; 2],
    pub feed: [f32; 4],
}

/// `struct Step` of the shader file.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, bytemuck::Pod, bytemuck::Zeroable)]
pub(crate) struct StepNumbers {
    pub origin: [f32; 2],
    pub scale: [f32; 2],
    pub from0: [f32; 4],
    pub from1: [f32; 4],
    pub dir: [f32; 2],
    pub sigma: f32,
    pub extra: f32,
}

/// All sizes that follow from a camera and the size of the picture, in pixels of the sensor.
#[derive(Clone, Debug)]
pub(crate) struct Plan {
    /// Size of the sensor or film. A camera with fewer pixels than the picture works at its own size.
    pub work: (u32, u32),
    pub k: f32,
    /// Blur of the pixels of a sensor, in its pixels.
    pub pixel: f32,
    pub soft: f32,
    pub sharp: f32,
    pub cn_size: f32,
    pub grain_size: f32,
    /// How far colour runs: down and along.
    pub bleed: (f32, f32),
    pub bleed_shift: f32,
    /// Rows above and below a band that its own rows need.
    pub margin: u32,
}

impl Plan {
    pub fn new(p: &Params, (w, h): (u32, u32)) -> Self {
        let k = if p.px > 0.0 { p.px / w.max(h) as f32 } else { 1.0 };
        let coarse = p.px > 0.0 && k < 1.0;
        let size = |v: u32| if coarse { ((v as f32 * k) as u32).max(8) } else { v };
        let work = (size(w), size(h));
        let u = work.0 as f32 / 1000.0;
        let soft = p.soft / 100.0 * 5.0 * u;
        let fine = k.max(1.0);
        let (sharp, cn_size, grain_size) = if p.px > 0.0 {
            (1.1 / fine, 0.9 / fine, p.gs / 10.0 / fine)
        } else {
            (1.8 * u, 0.9 * u.max(0.45), p.gs / 10.0 * u.max(0.45))
        };
        let along = p.bleed / 100.0 * 16.0 * u;
        let bleed = if p.bleed > 0.0 { (u.max(0.3), along) } else { (0.0, 0.0) };
        let reach = 3.0 * soft + if p.sharp > 0.0 { 3.0 * sharp } else { 0.0 } + 3.0 * bleed.0;
        Self {
            work,
            k,
            pixel: if coarse { 0.45 } else { 0.0 },
            soft,
            sharp,
            cn_size,
            grain_size,
            bleed,
            bleed_shift: (along * 0.8).floor(),
            margin: reach.ceil() as u32 + 3,
        }
    }
}

/// Eight numbers from 0 to 1 out of a seed.
pub(crate) fn dice(seed: u32, turn: u32) -> [f32; 4] {
    let mut s = (u64::from(seed) << 32 | u64::from(turn)).wrapping_add(0x9E37_79B9_7F4A_7C15);
    std::array::from_fn(|_| {
        s = s.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = s;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        ((z ^ (z >> 31)) >> 40) as f32 / (1u64 << 24) as f32
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn close(a: (f32, f32), b: (f32, f32)) {
        assert!((a.0 - b.0).abs() < 1e-5 && (a.1 - b.1).abs() < 1e-5, "{a:?} is not {b:?}");
    }

    #[test]
    fn a_turned_picture_finds_its_corners() {
        // A clockwise quarter: what is left at the bottom of the source is at the upper left now.
        close(View::turned(1, false).at(0.0, 0.0), (0.0, 1.0));
        close(View::turned(1, false).at(1.0, 0.0), (0.0, 0.0));
        close(View::turned(2, false).at(0.0, 0.0), (1.0, 1.0));
        close(View::turned(3, false).at(0.0, 0.0), (1.0, 0.0));
        close(View::turned(0, true).at(0.0, 0.0), (1.0, 0.0));
        close(View::turned(1, true).at(0.0, 0.0), (0.0, 0.0));
    }

    #[test]
    fn a_part_of_a_turned_picture_is_taken_after_turning() {
        let v = View::turned(1, false).of(View::part(0.5, 0.0, 0.5, 1.0));
        close(v.at(0.0, 0.0), View::turned(1, false).at(0.5, 0.0));
        close(v.at(1.0, 1.0), View::turned(1, false).at(1.0, 1.0));
    }

    #[test]
    fn a_view_finds_its_way_back() {
        let v = View::turned(1, true).of(View::part(0.1, 0.2, 0.5, 0.3));
        close(v.of(v.back()).at(0.3, 0.8), (0.3, 0.8));
    }

    #[test]
    fn a_cut_of_a_negative_is_a_view_of_the_source() {
        let n = Negative::new(View::turned(1, false), (300.0, 400.0));
        let crop = Crop { x: 0.4, y: 0.5, wide: 0.4, high: 0.5, angle: 7.0, ..Crop::default() };
        let (cut, view, size) = n.with_crop(&crop);
        assert!((size.0 - 120.0).abs() < 1e-3 && (size.1 - 200.0).abs() < 1e-3 && cut.lean.is_none());
        close(view.at(0.5, 0.5), n.upright.at(0.4, 0.5));
        let m = cut.cut(&view);
        close((m[0][0] * 0.5 + m[0][1] * 0.5 + m[0][2], m[1][0] * 0.5 + m[1][1] * 0.5 + m[1][2]), (0.4, 0.5));
        let leaning = n.with_crop(&Crop { down: 0.5, ..crop }).0;
        assert!(leaning.lean.is_some());
    }

    #[test]
    fn the_middle_keeps_the_shape() {
        close(View::middle((4.0, 3.0), 1.0).at(0.0, 0.0), (0.125, 0.0));
        close(View::middle((3.0, 4.0), 1.0).at(1.0, 1.0), (1.0, 0.875));
    }

    #[test]
    fn a_camera_with_few_pixels_works_small() {
        let p = Params { px: 480.0, ..Params::default() };
        assert_eq!(Plan::new(&p, (4000, 3000)).work, (480, 360));
        assert_eq!(Plan::new(&p, (240, 180)).work, (240, 180));
        assert_eq!(Plan::new(&Params::default(), (4000, 3000)).work, (4000, 3000));
    }

    #[test]
    fn dice_are_the_same_for_the_same_seed_only() {
        assert_eq!(dice(5, 1), dice(5, 1));
        assert_ne!(dice(5, 1), dice(5, 2));
        assert_ne!(dice(5, 1), dice(6, 1));
        assert!(dice(5, 1).iter().all(|v| (0.0..1.0).contains(v)));
    }
}
