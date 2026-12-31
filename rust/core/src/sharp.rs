//! How sharp a photo is, to find the best one of many of the same thing.

/// The side of a piece in pixels.
const PIECE: usize = 24;

/// How sharp the sharpest tenth of a picture is. `luma` is its brightness, row after row. A face in front of a soft
/// background counts as sharp, and noise, which is the same everywhere, is taken off. Only good to compare photos of one
/// burst, because the thing itself decides how much there is to see.
pub fn sharpness(luma: &[u8], wide: usize) -> f32 {
    let high = luma.len().checked_div(wide).unwrap_or(0);
    if wide < 3 || high < 3 {
        return 0.0;
    }
    let mut pieces = Vec::with_capacity((wide / PIECE + 1) * (high / PIECE + 1));
    for top in (1..high - 1).step_by(PIECE) {
        for left in (1..wide - 1).step_by(PIECE) {
            let (mut sum, mut n) = (0u64, 0u64);
            for y in top..(top + PIECE).min(high - 1) {
                for x in left..(left + PIECE).min(wide - 1) {
                    let at = |x: usize, y: usize| i32::from(luma[y * wide + x]);
                    let (dx, dy) = (at(x + 1, y) - at(x - 1, y), at(x, y + 1) - at(x, y - 1));
                    sum += (dx * dx + dy * dy) as u64;
                    n += 1;
                }
            }
            // The square of the edge weighs hard edges more than many soft ones.
            pieces.push(sum as f32 / n.max(1) as f32);
        }
    }
    pieces.sort_by(|a, b| b.total_cmp(a));
    let tenth = (pieces.len() / 10).max(1);
    let best = pieces[..tenth].iter().sum::<f32>() / tenth as f32;
    let noise = pieces[pieces.len() - tenth..].iter().sum::<f32>() / tenth as f32;
    (best - noise).max(0.0).sqrt()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A board of squares in the middle, blurred by so many pixels, with noise.
    fn board(blur: usize, noise: i32) -> Vec<u8> {
        let (w, h) = (240usize, 180usize);
        let hard = |x: i32, y: i32| {
            let inside = (60..180).contains(&x) && (50..130).contains(&y);
            if inside && ((x / 12) + (y / 12)) % 2 == 0 { 200.0 } else { 90.0 }
        };
        let r = blur as i32;
        (0..h as i32)
            .flat_map(|y| (0..w as i32).map(move |x| (x, y)))
            .map(|(x, y)| {
                let n = (2 * r + 1) as f32;
                let mean = (-r..=r).map(|d| hard(x + d, y)).sum::<f32>() / n;
                let speck = ((x * 7919 + y * 104_729) % 11 - 5) * noise / 5;
                (mean as i32 + speck).clamp(0, 255) as u8
            })
            .collect()
    }

    #[test]
    fn less_blur_is_sharper() {
        let how: Vec<f32> = [0, 2, 5, 9].map(|b| sharpness(&board(b, 0), 240)).to_vec();
        assert!(how.windows(2).all(|w| w[0] > w[1] * 1.1), "{how:?}");
    }

    #[test]
    fn noise_is_not_sharp() {
        assert!(sharpness(&board(0, 0), 240) > sharpness(&board(9, 12), 240) * 1.5);
        let only: Vec<u8> = (0..240 * 180).map(|i: usize| (120 + (i * 7919) % 11) as u8).collect();
        assert!(sharpness(&only, 240) < sharpness(&board(2, 0), 240) * 0.3);
    }

    #[test]
    fn nothing_is_not_sharp() {
        assert!(sharpness(&[], 0) < 0.001);
        assert!(sharpness(&[9; 4], 2) < 0.001);
    }
}
