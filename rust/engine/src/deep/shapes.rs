//! The shape of light that is out of focus: which pixels around one can reach it, and how strong their blur has to be.
use std::f32::consts::{PI, TAU};

use yfcm_core::parts::Blades;

use super::TAPS;

/// How far the edge of a shape is from its middle in each direction, right and down. A round one is at 1 everywhere, and
/// the others are as large as it is.
fn edge(shape: Blades, a: f32) -> f32 {
    /// The straight line between two corners at radius `r0` and `r1`, `wide` apart, seen at `t` from the first.
    fn line(r0: f32, r1: f32, wide: f32, t: f32) -> f32 {
        r0 * r1 * wide.sin() / (r0 * t.sin() + r1 * (wide - t).sin())
    }
    match shape {
        Blades::Round | Blades::Cat | Blades::Swirl => 1.0,
        Blades::Six | Blades::Eight => {
            let n = if shape == Blades::Six { 6.0 } else { 8.0 };
            let wide = TAU / n;
            // Blades are bent a little, so the corners are not sharp.
            let straight = line(1.0, 1.0, wide, (a + PI / 2.0).rem_euclid(wide));
            let k = (PI / (n / 2.0 * wide.sin())).sqrt();
            k * (straight * 0.85 + (wide / 2.0).cos().sqrt() * 0.15)
        }
        Blades::Star => {
            // A corner stands on top.
            let half = TAU / 10.0;
            let t = (a + PI / 2.0).rem_euclid(2.0 * half);
            let t = if t > half { 2.0 * half - t } else { t };
            // Area of ten triangles between a corner and a notch.
            let (r0, r1) = (1.0f32, 0.46f32);
            line(r0, r1, half, t) * (PI / (5.0 * r0 * r1 * half.sin())).sqrt()
        }
        Blades::Heart => {
            // The largest part of the way that is still inside.
            let (s, c) = a.sin_cos();
            let is_in = |r: f32| {
                let (x, y) = (r * c * 1.16, -r * s * 1.16 + 0.12);
                let q = x * x + y * y - 1.0;
                q * q * q - x * x * y * y * y <= 0.0
            };
            let (mut low, mut top) = (0.0f32, 2.0f32);
            for _ in 0..18 {
                let mid = (low + top) / 2.0;
                if is_in(mid) { low = mid } else { top = mid }
            }
            low * 1.07
        }
    }
}

/// Area of a shape of radius 1.
pub(super) fn area(shape: Blades) -> f32 {
    let n = 720;
    (0..n).map(|i| edge(shape, i as f32 / n as f32 * TAU).powi(2)).sum::<f32>() / 2.0 * TAU / n as f32
}

/// All places around a pixel that can reach it with a blur of up to `radius` pixels, those that need the least first.
/// `turn` brings right and down of the upright picture to those of the original.
pub(super) fn taps(shape: Blades, radius: f32, turn: [f32; 4]) -> Vec<[f32; 4]> {
    let far = (radius * 1.7).ceil() as i32;
    let sign = |v: f32| if v.abs() < 1e-6 { 0.0 } else { v.signum() };
    let t = turn.map(sign);
    let mut out = Vec::new();
    for y in -far..=far {
        for x in -far..=far {
            let (u, v) = (x as f32, y as f32);
            // Back to the upright picture, and mirrored: the light comes from there to here.
            let up = [-(t[0] * u + t[2] * v), -(t[1] * u + t[3] * v)];
            let r = up[0].hypot(up[1]);
            let need = if r == 0.0 { 0.0 } else { r / edge(shape, up[1].atan2(up[0])) };
            if need <= radius + 0.5 {
                out.push([u, v, need, 0.0]);
            }
        }
    }
    out.sort_by(|a, b| a[2].total_cmp(&b[2]));
    out.truncate(TAPS);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const ALL: [Blades; 5] = [Blades::Round, Blades::Six, Blades::Eight, Blades::Heart, Blades::Star];

    #[test]
    fn all_shapes_are_as_large_as_the_round_one() {
        for s in ALL {
            assert!((area(s) / PI - 1.0).abs() < 0.06, "{s:?}: {}", area(s) / PI);
        }
    }

    #[test]
    fn the_largest_shape_fits_and_starts_in_the_middle() {
        for s in ALL {
            let t = taps(s, 24.4, [1.0, 0.0, 0.0, 1.0]);
            assert!(t.len() <= TAPS && t.len() > 1700, "{s:?}: {}", t.len());
            assert_eq!(t[0], [0.0; 4]);
            assert!(t.windows(2).all(|w| w[0][2] <= w[1][2]));
        }
    }

    #[test]
    fn a_heart_stands_upright_also_on_a_sensor_that_lies() {
        // Its point is below: a light reaches further down than up, so a pixel is reached from further above.
        let far = |t: &[[f32; 4]], i: usize, sign: f32| {
            t.iter().filter(|p| p[1 - i] == 0.0).map(|p| p[i] * sign).fold(0.0, f32::max)
        };
        let up = taps(Blades::Heart, 20.0, [1.0, 0.0, 0.0, 1.0]);
        assert!(far(&up, 1, -1.0) > far(&up, 1, 1.0) + 3.0);
        // `View::turned(1, false)`: down in the picture is right on the sensor.
        let lies = taps(Blades::Heart, 20.0, [0.0, 1.0, -1.0, 0.0]);
        assert!(far(&lies, 0, -1.0) > far(&lies, 0, 1.0) + 3.0);
    }
}
