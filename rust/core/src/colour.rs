//! Colour in Oklab. The words and numbers are those of `reference/engine.py`.
use std::f32::consts::PI;

use crate::Params;

pub type Rgb = [f32; 3];

const M1: [[f32; 3]; 3] = [
    [0.412_221_46, 0.536_332_55, 0.051_445_995],
    [0.211_903_5, 0.680_699_5, 0.107_396_96],
    [0.088_302_46, 0.281_718_85, 0.629_978_7],
];
const M2: [[f32; 3]; 3] = [
    [0.210_454_26, 0.793_617_8, -0.004_072_047],
    [1.977_998_5, -2.428_592_2, 0.450_593_7],
    [0.025_904_037, 0.782_771_77, -0.808_675_77],
];
/// The way back: the two matrices above, turned round.
const M1_BACK: [[f32; 3]; 3] = [
    [4.076_741_7, -3.307_711_6, 0.230_969_94],
    [-1.268_438, 2.609_757_4, -0.341_319_4],
    [-0.004_196_086_3, -0.703_418_6, 1.707_614_7],
];
const M2_BACK: [[f32; 3]; 3] =
    [[1.0, 0.396_337_78, 0.215_803_76], [1.0, -0.105_561_346, -0.063_854_17], [1.0, -0.089_484_18, -1.291_485_5]];

fn mul(m: &[[f32; 3]; 3], v: Rgb) -> Rgb {
    [0, 1, 2].map(|i| m[i][0] * v[0] + m[i][1] * v[1] + m[i][2] * v[2])
}

pub fn to_linear(v: f32) -> f32 {
    if v <= 0.04045 { v / 12.92 } else { ((v + 0.055) / 1.055).powf(2.4) }
}

pub fn to_srgb(v: f32) -> f32 {
    if v <= 0.003_130_8 { 12.92 * v } else { 1.055 * v.powf(1.0 / 2.4) - 0.055 }
}

/// Oklab of a colour of the screen.
pub fn to_lab(c: Rgb) -> Rgb {
    mul(&M2, mul(&M1, c.map(to_linear)).map(f32::cbrt))
}

fn raw_rgb(k: Rgb) -> Rgb {
    mul(&M1_BACK, mul(&M2_BACK, k).map(|v| v * v * v))
}

/// A colour of the screen. What does not fit loses strength first and is never cut off in one channel.
pub fn to_rgb(mut k: Rgb) -> Rgb {
    k[0] = k[0].clamp(0.0, 1.0);
    for _ in 0..8 {
        let r = raw_rgb(k);
        if r.iter().any(|v| *v < -0.003 || *v > 1.003) {
            k[1] *= 0.86;
            k[2] *= 0.86;
        }
    }
    raw_rgb(k).map(|v| to_srgb(v.clamp(0.0, 1.0)).clamp(0.0, 1.0))
}

/// Light of the scene, middle grey at 0.18, as the screen shows it.
pub fn film(x: f32) -> f32 {
    ((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14)).clamp(0.0, 1.0).powf(1.0 / 2.2)
}

/// What a camera makes of one colour of the screen.
pub fn look(c: Rgb, p: &Params) -> Rgb {
    let [bright, a, b] = to_lab(c);
    let mut l = bright + p.con / 100.0 * 0.16 * ((bright - 0.5) * 2.0 * PI).sin() * (1.0 - (bright - 0.5).abs() * 0.6);
    l = (p.lo / 100.0 + (p.hi - p.lo) / 100.0 * l).clamp(0.0, 1.0).powf(p.gam);
    let mut hue = b.atan2(a);
    let strong = a.hypot(b);
    let skin = (-(hue - 0.95).powi(2) / 0.18).exp() * (strong * 9.0).min(1.0);
    let mut s = p.sat / 100.0;
    s += (1.0 - s) * 0.45 * skin;
    for (turn_more, at, wide) in [(p.red, 0.45, 0.22), (p.green, 2.1, 0.35), (p.blue, -1.65, 0.35)] {
        let d = (hue - at).sin().atan2((hue - at).cos());
        let w = (-d * d / wide).exp();
        hue += turn_more[0].to_radians() * w;
        s *= 1.0 + turn_more[1] / 100.0 * w;
    }
    if p.mono != 0.0 {
        s = 0.0;
        let seen = (c[0] * p.mw[0] + c[1] * p.mw[1] + c[2] * p.mw[2]) / 100.0;
        l += 0.55 * (seen - (c[0] * 0.3 + c[1] * 0.59 + c[2] * 0.11));
    }
    let shade = (1.0 - bright).powi(2) * (1.0 - (-bright * 9.0).exp());
    let middle = 4.0 * bright * (1.0 - bright);
    let light = bright.max(0.0).powf(1.8) * (1.0 - 0.55 * bright.powi(8));
    let mut out = [l.clamp(0.0, 1.0), hue.cos() * strong * s, hue.sin() * strong * s];
    for (tone, w) in [(p.sh, shade), (p.mid, middle), (p.hl, light)] {
        out[1] += tone[0] / 700.0 * w;
        out[2] += tone[1] / 700.0 * w;
    }
    to_rgb(out)
}
