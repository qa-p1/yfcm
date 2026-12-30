//! Taking the look of a photo. The words and numbers are those of `reference/steal.py`.
use serde::{Deserialize, Serialize};

use crate::{
    Table,
    colour::{Rgb, to_lab, to_rgb},
};

/// Brightness of ordinary scenes in 33 steps.
const BASE_Q: [f32; 33] = [
    0.1546, 0.2169, 0.2596, 0.2912, 0.3094, 0.3281, 0.3468, 0.3666, 0.3865, 0.4071, 0.4292, 0.4526, 0.4792, 0.5074,
    0.535, 0.5601, 0.5845, 0.6102, 0.6375, 0.6614, 0.6834, 0.7032, 0.7228, 0.7432, 0.7643, 0.7837, 0.8005, 0.8146,
    0.831, 0.8568, 0.9061, 0.9658, 0.9975,
];
/// Ordinary scenes in the dark, the middle and the light: share, a, b, and how they spread.
const BASE_Z: [Zone; 3] = [
    [0.274_884, 0.010_69, 0.020_005, 0.000_371, 0.000_006, 0.000_543],
    [0.426_904, 0.007_686, 0.025_344, 0.001_035, 0.000_685, 0.002_636],
    [0.338_793, -0.000_924, -0.004_766, 0.000_917, 0.000_038, 0.002_599],
];
const ZONES: [f32; 3] = [0.25, 0.55, 0.85];
const STEPS: usize = 48;

type Zone = [f32; 6];
type Square = [[f32; 2]; 2];

/// The colours and tones of a photo as a few numbers, small enough for a QR code. The photo is not in it.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Look {
    /// Brightness that comes out for 49 even steps of brightness going in.
    pub tone: Vec<f32>,
    /// How colours turn and stretch, and where grey goes, in the dark, the middle and the light.
    pub parts: [Part; 3],
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Part {
    pub m: Square,
    pub d: [f32; 2],
}

fn zone(k: &[Rgb], at: f32, width: f32) -> Zone {
    let w: Vec<f64> = k.iter().map(|c| f64::from((-(c[0] - at).powi(2) / (2.0 * width * width)).exp())).collect();
    let sum: f64 = w.iter().sum();
    let mut m = [0.0f64; 2];
    for (c, w) in k.iter().zip(&w) {
        m[0] += w * f64::from(c[1]);
        m[1] += w * f64::from(c[2]);
    }
    m = m.map(|v| v / (sum + 1e-6));
    // Areas near grey tell the cast. A forest does not.
    for _ in 0..4 {
        let (mut all, mut next) = (0.0, [0.0; 2]);
        for (c, w) in k.iter().zip(&w) {
            let (a, b) = (f64::from(c[1]), f64::from(c[2]));
            let near = (a - m[0]).powi(2) + (b - m[1]).powi(2);
            let v = w * (-near / 0.0072).exp() * (-(a * a + b * b) / 0.012).exp();
            all += v;
            next[0] += v * a;
            next[1] += v * b;
        }
        if all > 1e-4 {
            m = next.map(|v| v / all);
        }
    }
    let mut c3 = [0.0f64; 3];
    for (c, w) in k.iter().zip(&w) {
        let (a, b) = (f64::from(c[1]) - m[0], f64::from(c[2]) - m[1]);
        c3[0] += w * a * a;
        c3[1] += w * a * b;
        c3[2] += w * b * b;
    }
    let c3 = c3.map(|v| (v / (sum + 1e-6)) as f32);
    [(sum / k.len() as f64) as f32, m[0] as f32, m[1] as f32, c3[0], c3[1], c3[2]]
}

fn times(a: Square, b: Square) -> Square {
    [0, 1].map(|i| [0, 1].map(|j| a[i][0] * b[0][j] + a[i][1] * b[1][j]))
}

/// The square root of a symmetric matrix.
fn root(m: Square) -> Square {
    let (a, b, c) = (m[0][0], (m[0][1] + m[1][0]) / 2.0, m[1][1]);
    let (middle, half) = ((a + c) / 2.0, ((a - c) / 2.0).hypot(b));
    let [big, small] = [middle + half, middle - half].map(|e| e.max(1e-14).sqrt());
    if half < 1e-20 {
        return [[big, 0.0], [0.0, big]];
    }
    let angle = 0.5 * b.atan2((a - c) / 2.0);
    let (s, co) = angle.sin_cos();
    let mixed = (big - small) * s * co;
    [[big * co * co + small * s * s, mixed], [mixed, big * s * s + small * co * co]]
}

/// The smallest move that gives colours spread like `from` the spread of `to`.
fn carry(from: Square, to: Square) -> Square {
    let s = root([[from[0][0] + 2e-5, from[0][1]], [from[1][0], from[1][1] + 2e-5]]);
    let det = s[0][0] * s[1][1] - s[0][1] * s[1][0];
    let back = [[s[1][1] / det, -s[0][1] / det], [-s[1][0] / det, s[0][0] / det]];
    times(times(back, root(times(times(s, to), s))), back)
}

/// A value between points whose places rise.
fn between(x: f32, xs: &[f32], ys: &[f32]) -> f32 {
    let i = xs.partition_point(|v| *v <= x);
    if i == 0 {
        ys[0]
    } else if i == xs.len() {
        ys[i - 1]
    } else {
        ys[i - 1] + (ys[i] - ys[i - 1]) * (x - xs[i - 1]) / (xs[i] - xs[i - 1]).max(1e-9)
    }
}

/// The look of one or more photos, joined. The longest side of each should be about 200, without cinema bars.
/// `None` when there are too few pixels to say anything.
pub fn steal(pixels: &[Rgb]) -> Option<Look> {
    if pixels.len() < 64 {
        return None;
    }
    let k: Vec<Rgb> = pixels.iter().map(|c| to_lab(*c)).collect();
    let mut sorted: Vec<f32> = k.iter().map(|c| c[0]).collect();
    sorted.sort_by(f32::total_cmp);
    let q: Vec<f32> = (0..33)
        .map(|i| {
            let at = (i as f32 / 32.0).clamp(0.004, 0.996) * (sorted.len() - 1) as f32;
            let low = (at as usize).min(sorted.len() - 2);
            sorted[low] + (sorted[low + 1] - sorted[low]) * (at - low as f32)
        })
        .collect();
    let wrap = |first: f32, middle: &[f32], last: f32| -> Vec<f32> {
        std::iter::once(first).chain(middle.iter().copied()).chain(std::iter::once(last)).collect()
    };
    let (xs, ys) = (wrap(0.0, &BASE_Q, 1.0), wrap(q[0] * 0.8, &q, (q[32] * 1.02).min(1.0)));
    let mut tone: Vec<f32> = (0..=STEPS)
        .map(|i| {
            let x = i as f32 / STEPS as f32;
            x + (between(x, &xs, &ys) - x) * 0.68
        })
        .collect();
    for _ in 0..10 {
        let old = tone.clone();
        for i in 1..STEPS {
            tone[i] = (old[i - 1] + 2.0 * old[i] + old[i + 1]) / 4.0;
        }
    }
    let steps: Vec<f32> =
        tone.windows(2).map(|w| (w[1] - w[0]).clamp(0.32 / STEPS as f32, 2.1 / STEPS as f32)).collect();
    for (i, s) in steps.iter().enumerate() {
        tone[i + 1] = tone[i] + s;
    }
    let top = tone[STEPS].max(1.0);
    tone.iter_mut().for_each(|v| *v /= top);

    let whole = zone(&k, 0.5, 9.0);
    let parts = [0, 1, 2].map(|i| {
        let (z, base) = (zone(&k, ZONES[i], 0.13), BASE_Z[i]);
        let w = (z[0] * 7.0).min(1.0);
        let u: Zone = std::array::from_fn(|n| whole[n] * (1.0 - w) + z[n] * w);
        let m = carry([[base[3], base[4]], [base[4], base[5]]], [[u[3], u[4]], [u[4], u[5]]]);
        let size = m.iter().flatten().map(|v| v * v).sum::<f32>().sqrt() / std::f32::consts::SQRT_2;
        let keep = if size < 0.35 { 1.0 } else { 0.62 };
        let scale = size.min(1.45) / size.max(1e-6) * keep;
        let plain = size.min(1.25) * (1.0 - keep);
        let m = [[m[0][0] * scale + plain, m[0][1] * scale], [m[1][0] * scale, m[1][1] * scale + plain]];
        let d = [(u[1] - base[1]) * 0.85, (u[2] - base[2]) * 0.85];
        let less = (0.085 / d[0].hypot(d[1]).max(1e-6)).min(1.0);
        Part { m, d: d.map(|v| v * less) }
    });
    Some(Look { tone, parts })
}

impl Look {
    /// What this look makes of a colour of the screen.
    pub fn at(&self, c: Rgb) -> Rgb {
        let [l, a, b] = to_lab(c);
        let w = ZONES.map(|z| (-(l - z).powi(2) / 0.045).exp() + 1e-5);
        let sum: f32 = w.iter().sum();
        let mut ab = [0.0; 2];
        for (i, part) in self.parts.iter().enumerate() {
            let o = [BASE_Z[i][1], BASE_Z[i][2]];
            let d = [a - o[0], b - o[1]];
            for (n, v) in ab.iter_mut().enumerate() {
                *v += w[i] / sum * (o[n] + part.d[n] + part.m[n][0] * d[0] + part.m[n][1] * d[1]);
            }
        }
        // Black and white stay without colour.
        let fade = (1.0 - (-l * 10.0).exp()) * (1.0 - 0.6 * ((l - 0.86) / 0.14).clamp(0.0, 1.0).powi(2));
        let last = self.tone.len().saturating_sub(1).max(1);
        let at = l.clamp(0.0, 1.0) * last as f32;
        let low = (at as usize).min(last - 1);
        let step = |i: usize| self.tone.get(i).copied().unwrap_or(l);
        to_rgb([step(low) + (step(low + 1) - step(low)) * (at - low as f32), ab[0] * fade, ab[1] * fade])
    }

    pub fn table(&self) -> Table {
        Table::of(33, |c| self.at(c))
    }
}
