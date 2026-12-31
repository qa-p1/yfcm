//! Several exposures of one place become one picture of light: the dark ones bring back the sky, the bright ones the
//! shadows. Then the whole range is laid into what a photo can show, area by area, so that edges get no glow.
use half::f16;

use super::{
    Photo, rows,
    track::{Grey, Similar, fit, shift},
};
use crate::source::film;

const SMALL: u32 = 480;
/// More would not fit into the memory of a phone.
const MOST: f32 = 16e6;
/// Where highlights and shadows end, in steps of light from middle grey.
const TOP: f32 = 2.7;
const LOW: f32 = -3.6;

fn grey(c: [f32; 3]) -> f32 {
    c[0] * 0.2126 + c[1] * 0.7152 + c[2] * 0.0722
}
fn step(a: f32, b: f32, v: f32) -> f32 {
    let t = ((v - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}
fn brightest(c: [f32; 3]) -> f32 {
    film(c[0].max(c[1]).max(c[2]))
}
/// Neither black nor white, so its number can be believed.
fn sure(c: [f32; 3]) -> bool {
    let v = brightest(c);
    (0.10..0.93).contains(&v)
}

/// The mean of a box, `r` pixels to each side, cut at the rim.
pub(super) fn boxed(v: &[f32], w: usize, h: usize, r: usize) -> Vec<f32> {
    let mut sum = vec![0.0f64; (w + 1) * (h + 1)];
    for y in 0..h {
        let mut row = 0.0;
        for x in 0..w {
            row += f64::from(v[y * w + x]);
            sum[(y + 1) * (w + 1) + x + 1] = sum[y * (w + 1) + x + 1] + row;
        }
    }
    (0..w * h)
        .map(|i| {
            let (x, y) = (i % w, i / w);
            let (x0, y0, x1, y1) = (x.saturating_sub(r), y.saturating_sub(r), (x + r + 1).min(w), (y + r + 1).min(h));
            let at = |x: usize, y: usize| sum[y * (w + 1) + x];
            ((at(x1, y1) - at(x0, y1) - at(x1, y0) + at(x0, y0)) / ((x1 - x0) * (y1 - y0)) as f64) as f32
        })
        .collect()
}

/// A small copy with its light, on its way to the first picture.
struct Other {
    index: usize,
    to: Similar,
    /// Its light times this is light of the first picture.
    gain: f32,
    /// Where it shows the same things as the first one, 0 to 1.
    same: Grey,
}

/// By how much `b` has to be made brighter to look like `a`. `said` is what the files tell, for pictures that share too
/// little.
fn brighter(a: &Photo, b: &Photo, to: &Similar, said: f32) -> f32 {
    let mut logs = Vec::new();
    for i in 0..4900 {
        let p = [((i % 70) as f32 + 0.5) / 70.0 * a.wide as f32, ((i / 70) as f32 + 0.5) / 70.0 * a.high as f32];
        let q = to.at([p[0] - a.wide as f32 / 2.0, p[1] - a.high as f32 / 2.0]);
        let (x, y) = (a.between(p[0], p[1]), b.between(q[0] + b.wide as f32 / 2.0, q[1] + b.high as f32 / 2.0));
        if sure(x) && sure(y) {
            logs.push((grey(x) / grey(y)).ln());
        }
    }
    if logs.len() < 60 {
        return said;
    }
    logs.sort_by(f32::total_cmp);
    logs[logs.len() / 2].exp()
}

/// Brightness as both pictures can show it, so that white in one does not look like an edge.
fn shared(p: &Photo, gain: f32, most: f32) -> Grey {
    let v = p.as_light();
    let v = v.as_chunks::<4>().0.iter().map(|c| {
        let g = grey([c[0].to_f32(), c[1].to_f32(), c[2].to_f32()]) * gain;
        g.clamp(0.004, most).cbrt()
    });
    Grey::new(p.wide as usize, p.high as usize, v.collect())
}

/// Joins `count` exposures. The first one says where things stand and how light the whole is. `said` has the light of each
/// as its file tells it, compared with the first, or 1.
pub fn bracket(count: usize, load: &mut dyn FnMut(usize) -> Option<Photo>, said: &[f32]) -> Option<Photo> {
    let less = |p: Photo| {
        let k = (MOST / (p.wide as f32 * p.high as f32)).sqrt();
        if k < 1.0 { p.small((p.wide as f32 * k) as u32) } else { p }
    };
    let first = less(load(0)?);
    let small = first.small(SMALL.min(first.wide));
    let (w, h) = (small.wide as usize, small.high as usize);
    let mut others = Vec::new();
    for index in 1..count {
        let Some(p) = load(index) else { continue };
        let s = p.small(SMALL.min(p.wide));
        if (s.wide, s.high) != (small.wide, small.high) {
            continue;
        }
        let said = said.get(index).copied().filter(|v| *v > 0.0).unwrap_or(1.0);
        let mut to = Similar::SAME;
        let mut gain = brighter(&small, &s, &to, 1.0 / said);
        // Once more with what the first round found.
        for _ in 0..2 {
            let most = 1.6f32.min(1.6 * gain);
            let (a, b) = (shared(&small, 1.0, most), shared(&s, gain, most));
            let (x, y, sure) = shift(&a, &b);
            let start = if sure > 0.3 { Similar { x, y, ..Similar::SAME } } else { Similar::SAME };
            if let Some((found, off, _)) = fit(&a, &b, start, true)
                && off < 1.6
                && (found.size - 1.0).abs() < 0.1
                && found.turn.abs() < 0.2
            {
                to = found;
            }
            gain = brighter(&small, &s, &to, 1.0 / said);
        }
        let same = agrees(&small, &s, &to, gain);
        others.push(Other { index, to, gain, same });
    }

    // Only the darkest may keep its white, and only the brightest its black.
    let darkest = others.iter().map(|o| o.gain).fold(1.0, f32::max);
    let lightest = others.iter().map(|o| o.gain).fold(1.0, f32::min);
    let weight = move |c: [f32; 3], gain: f32| {
        let v = brightest(c);
        let up = if gain <= lightest { 1.0 } else { step(0.03, 0.22, v) };
        let down = if gain >= darkest { 1.0 } else { 1.0 - step(0.80, 0.97, v) };
        // More light has less noise.
        (up * down + 1e-4) / gain
    };
    let (fw, fh) = (first.wide as usize, first.high as usize);
    let mut all = vec![0.0f32; fw * fh * 4];
    rows(&mut all, fw * 4, |y, row| {
        for (x, o) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
            let c = first.between(x as f32 + 0.5, y as f32 + 0.5);
            let much = weight(c, 1.0);
            *o = [c[0] * much, c[1] * much, c[2] * much, much];
        }
    });
    drop(first);
    let k = fw as f32 / w as f32;
    for v in &others {
        let Some(p) = load(v.index).map(less) else { continue };
        let to = v.to.grown(k);
        rows(&mut all, fw * 4, |y, row| {
            let my = ((y as f32 + 0.5) / k - 0.5).clamp(0.0, h as f32 - 1.0);
            for (x, o) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                let same = v.same.at(((x as f32 + 0.5) / k - 0.5).clamp(0.0, w as f32 - 1.0), my).unwrap_or(0.0);
                if same <= 0.0 {
                    continue;
                }
                let q = to.at([x as f32 + 0.5 - fw as f32 / 2.0, y as f32 + 0.5 - fh as f32 / 2.0]);
                let c = p.between(q[0] + p.wide as f32 / 2.0, q[1] + p.high as f32 / 2.0);
                let much = weight(c, v.gain) * same;
                (0..3).for_each(|n| o[n] += c[n] * v.gain * much);
                o[3] += much;
            }
        });
    }
    let mut light = vec![f16::ONE; all.len()];
    rows(&mut light, fw * 4, |y, row| {
        for (o, s) in row.as_chunks_mut::<4>().0.iter_mut().zip(all[y * fw * 4..].as_chunks::<4>().0) {
            (0..3).for_each(|n| o[n] = f16::from_f32(s[n] / s[3].max(1e-9)));
        }
    });
    drop(all);
    Some(soften(Photo::light(fw as u32, fh as u32, light)))
}

/// Where a picture shows the same as the first one. Somebody who walked on is taken from the first alone.
fn agrees(first: &Photo, p: &Photo, to: &Similar, gain: f32) -> Grey {
    let (w, h) = (first.wide as usize, first.high as usize);
    let mut off = vec![0.0f32; w * h];
    let mut known = vec![0.0f32; w * h];
    let mut inside = vec![1.0f32; w * h];
    for i in 0..w * h {
        let at = [(i % w) as f32 + 0.5, (i / w) as f32 + 0.5];
        let q = to.at([at[0] - w as f32 / 2.0, at[1] - h as f32 / 2.0]);
        let q = [q[0] + p.wide as f32 / 2.0, q[1] + p.high as f32 / 2.0];
        if q[0] < 0.5 || q[1] < 0.5 || q[0] > p.wide as f32 - 0.5 || q[1] > p.high as f32 - 0.5 {
            inside[i] = 0.0;
            continue;
        }
        let (a, b) = (first.between(at[0], at[1]), p.between(q[0], q[1]));
        let (va, vb) = (brightest(a), brightest(b));
        // White here must be at least that bright there, black at most that dark.
        let far = (0..3).map(|n| (a[n].max(2e-3) / (b[n] * gain).max(2e-3)).log2().abs()).fold(0.0, f32::max);
        let hidden =
            (va >= 0.93 && grey(b) * gain >= grey(a) * 0.7) || (va <= 0.10 && grey(b) * gain <= grey(a) * 2.5 + 0.004);
        let blind = !(0.06..0.95).contains(&vb);
        if !hidden && !(blind && va > 0.06) {
            off[i] = f32::from(u8::from(far > 0.75));
            known[i] = 1.0;
        } else if hidden {
            known[i] = 0.3;
        }
    }
    let near = |v: &[f32], r| boxed(v, w, h, r);
    let (sum, all) = (near(&off, 2), near(&known, 2));
    let moved: Vec<f32> = (0..w * h).map(|i| f32::from(u8::from(sum[i] / all[i].max(0.05) > 0.45))).collect();
    // A little around it as well, with a soft edge.
    let moved: Vec<f32> = near(&moved, 4).iter().map(|v| f32::from(u8::from(*v > 0.02))).collect();
    let moved = near(&moved, 3);
    Grey::new(w, h, (0..w * h).map(|i| (1.0 - moved[i] * 1.02).max(0.0) * inside[i]).collect())
}

/// Bends steps of light so that `far` lands on `end`, and what is near the middle stays.
fn bend(far: f32, end: f32) -> impl Fn(f32) -> f32 {
    let r = if far <= end {
        f32::INFINITY
    } else {
        // Steps are taken from half a step above the middle on.
        let (mut a, mut b) = (0.05f32, 200.0f32);
        for _ in 0..40 {
            let r = (a + b) / 2.0;
            if r * (1.0 - (-far / r).exp()) > end { b = r } else { a = r }
        }
        (a + b) / 2.0
    };
    move |v: f32| if r.is_finite() { r * (1.0 - (-v / r).exp()) } else { v }
}

/// Lays a wide range of light into what a picture can show. Each area is made darker or lighter as a whole, so what is in
/// it keeps its contrast, and no light creeps around edges.
fn soften(p: Photo) -> Photo {
    let small = p.small(384.min(p.wide));
    let (w, h) = (small.wide as usize, small.high as usize);
    let steps = |c: &[f16; 4]| (grey([c[0].to_f32(), c[1].to_f32(), c[2].to_f32()]).max(1e-4) / 0.18).log2();
    let g: Vec<f32> = small.as_light().as_chunks::<4>().0.iter().map(steps).collect();
    let mut sorted = g.clone();
    sorted.sort_by(f32::total_cmp);
    let (low, top) = (sorted[w * h / 200], sorted[w * h - 1 - w * h / 200]);
    if top <= TOP && low >= LOW {
        return p;
    }
    let (up, down) = (bend(top, TOP), bend(-low, -LOW));
    let bent = |v: f32| if v > 0.0 { up(v) } else { -down(-v) };
    // The large even parts: how brightness follows the picture around each place.
    let r = (w.max(h) / 24).max(2);
    let mean = boxed(&g, w, h, r);
    let square = boxed(&g.iter().map(|v| v * v).collect::<Vec<_>>(), w, h, r);
    let a: Vec<f32> = mean
        .iter()
        .zip(&square)
        .map(|(m, s)| {
            let v = (s - m * m).max(0.0);
            v / (v + 0.35)
        })
        .collect();
    let b: Vec<f32> = mean.iter().zip(&a).map(|(m, a)| m * (1.0 - a)).collect();
    let (a, b) = (Grey::new(w, h, boxed(&a, w, h, r)), Grey::new(w, h, boxed(&b, w, h, r)));
    let light = p.as_light();
    let (fw, k) = (p.wide as usize, p.wide as f32 / w as f32);
    let mut out = vec![f16::ONE; light.len()];
    rows(&mut out, fw * 4, |y, row| {
        let my = ((y as f32 + 0.5) / k - 0.5).clamp(0.0, h as f32 - 1.0);
        for (x, (o, c)) in row.as_chunks_mut::<4>().0.iter_mut().zip(light[y * fw * 4..].as_chunks::<4>().0).enumerate()
        {
            let mx = ((x as f32 + 0.5) / k - 0.5).clamp(0.0, w as f32 - 1.0);
            let v = steps(c);
            let even = a.at(mx, my).unwrap_or(0.0) * v + b.at(mx, my).unwrap_or(v);
            let by = 2f32.powf(bent(even) - even);
            (0..3).for_each(|n| o[n] = f16::from_f32(c[n].to_f32() * by));
        }
    });
    Photo::light(p.wide, p.high, out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bending_keeps_the_middle_and_reaches_the_end() {
        let f = bend(6.0, 2.7);
        assert!((f(6.0) - 2.7).abs() < 0.01);
        assert!((f(0.2) - 0.2).abs() < 0.03);
        assert!((1..60).all(|i| f(i as f32 / 10.0) > f((i - 1) as f32 / 10.0)));
        assert_eq!(bend(2.0, 2.7)(1.3), 1.3);
    }

    #[test]
    fn a_box_is_the_mean_also_at_the_rim() {
        let v: Vec<f32> = (0..12).map(|i| i as f32).collect();
        let b = boxed(&v, 4, 3, 1);
        assert_eq!(b[5], v[0..3].iter().chain(&v[4..7]).chain(&v[8..11]).sum::<f32>() / 9.0);
        assert_eq!(b[0], (0.0 + 1.0 + 4.0 + 5.0) / 4.0);
    }
}
