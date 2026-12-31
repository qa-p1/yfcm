//! Views from side to side that are laid on one point, so that everything else moves around it.
use half::f16;

use super::{
    Photo, rows,
    track::{Grey, Similar, fit, follow, shift},
};

const SMALL: u32 = 480;

/// Where each view lies on the first one when the point `at` (0 to 1 in the first) stands still. Counted from the middle,
/// in parts of the width of a view. A view in which the point is not found is left out.
pub fn hold_still(views: &[Photo], at: [f32; 2]) -> Vec<(usize, Similar)> {
    let Some(first) = views.first() else { return Vec::new() };
    let greys: Vec<Grey> = views.iter().map(|v| Grey::of(v, SMALL.min(v.wide))).collect();
    let (w, h) = (greys[0].wide as f32, greys[0].high as f32);
    let middle = [(w - 1.0) / 2.0, (h - 1.0) / 2.0];
    let home = [at[0].clamp(0.02, 0.98) * w - 0.5, at[1].clamp(0.02, 0.98) * h - 0.5];
    let mut out = vec![(0, Similar::SAME)];
    // The point and the turn, going from one view to the next.
    let (mut p, mut turn, mut last) = (home, 0.0, 0);
    for i in 1..greys.len() {
        let (a, b) = (&greys[last], &greys[i]);
        if (a.wide, a.high) != (b.wide, b.high) || (views[i].wide, views[i].high) != (first.wide, first.high) {
            continue;
        }
        let (x, y, _) = shift(&half(a), &half(b));
        let start = Similar { x: x * 2.0, y: y * 2.0, ..Similar::SAME };
        // The turn of the hand, from everything together.
        let whole = fit(a, b, start, false).map(|f| f.0);
        let guess = whole.unwrap_or(start);
        let c = [p[0] - middle[0], p[1] - middle[1]];
        let q = guess.at(c);
        // The thing at the point may move more than the rest, so it is looked for on its own.
        let Some(found) = search(a, b, p, [q[0] + middle[0], q[1] + middle[1]]) else { continue };
        turn += guess.turn;
        p = found;
        last = i;
        // From the first view to this one: turned around the point, and the point where it is now.
        let r = Similar { turn, ..Similar::SAME };
        let t = r.at([home[0] - middle[0], home[1] - middle[1]]);
        let to = Similar { x: p[0] - middle[0] - t[0], y: p[1] - middle[1] - t[1], ..r };
        out.push((i, to.grown(1.0 / w)));
    }
    out
}

fn half(g: &Grey) -> Grey {
    let (w, h) = (g.wide / 2, g.high / 2);
    let v = (0..w * h)
        .map(|i| {
            let k = i / w * 2 * g.wide + i % w * 2;
            (g.v[k] + g.v[k + 1] + g.v[k + g.wide] + g.v[k + g.wide + 1]) / 4.0
        })
        .collect();
    Grey::new(w, h, v)
}

/// Finds a square of `a` again in `b`, first near `q` in larger steps, then exactly.
fn search(a: &Grey, b: &Grey, p: [f32; 2], q: [f32; 2]) -> Option<[f32; 2]> {
    // A square at the rim is moved inside, and its place is moved back at the end.
    let inside = |r: i32| {
        let room = |v: f32, n: usize| v.clamp(r as f32 + 2.0, n as f32 - r as f32 - 3.0);
        [room(p[0], a.wide), room(p[1], a.high)]
    };
    // A plain shirt says nothing about its place, so the square grows until it has corners.
    let r = [12, 20, 30, 42].into_iter().find(|r| says(a, inside(*r), *r)).unwrap_or(30);
    let c = inside(r);
    let off = [c[0] - p[0], c[1] - p[1]];
    // The square itself, and a larger one around it: in stripes the small one fits in many places.
    let squares = [(r, 1.0), (r * 2 + 8, 0.6)].map(|(r, w)| (r, w, around(a, c, r)));
    let alike = |t: [f32; 2]| {
        let (mut sum, mut all) = (0.0, 0.0);
        for (r, w, square) in &squares {
            sum += w * same(square, &around(b, t, *r), *r)?;
            all += w;
        }
        Some(sum / all)
    };
    let mut best = (f32::MIN, q);
    // Somebody close by goes across a good part of the picture when the phone moves by a hand. So the whole way is looked
    // over in steps, and then the places around the best one.
    let far = (a.wide as f32 * 0.24) as i32;
    for (dy, dx) in (-6..=6).step_by(2).flat_map(|y| (-far..=far).step_by(4).map(move |x| (y, x))) {
        let t = [q[0] + off[0] + dx as f32, q[1] + off[1] + dy as f32];
        let Some(s) = alike(t) else { continue };
        // A little better when it is close to where everything went.
        let s = s - 0.03 * ((dx * dx + dy * dy) as f32).sqrt() / far.max(1) as f32;
        if s > best.0 {
            best = (s, t);
        }
    }
    let near = best.1;
    best.0 = f32::MIN;
    for (dy, dx) in (-1..=1).flat_map(|y| (-3..=3).map(move |x| (y, x))) {
        let t = [near[0] + dx as f32, near[1] + dy as f32];
        if let Some(s) = alike(t).filter(|s| *s > best.0) {
            best = (s, t);
        }
    }
    if best.0 < 0.35 {
        return None;
    }
    // Between the pixels, when it stays there.
    let to = follow(a, b, c, best.1, r)
        .map(|f| f.0)
        .filter(|t| (t[0] - best.1[0]).hypot(t[1] - best.1[1]) < 1.5 && alike(*t).is_some_and(|s| s >= best.0 - 0.01))
        .unwrap_or(best.1);
    Some([to[0] - off[0], to[1] - off[1]])
}

/// Whether a square has edges in both directions.
fn says(g: &Grey, p: [f32; 2], r: i32) -> bool {
    let (mut xx, mut xy, mut yy, mut n) = (0.0f32, 0.0f32, 0.0f32, 0.0f32);
    for j in -r..=r {
        for i in -r..=r {
            let at = |dx: f32, dy: f32| g.at(p[0] + i as f32 + dx, p[1] + j as f32 + dy).unwrap_or(0.0);
            let (dx, dy) = ((at(1.0, 0.0) - at(-1.0, 0.0)) / 2.0, (at(0.0, 1.0) - at(0.0, -1.0)) / 2.0);
            xx += dx * dx;
            xy += dx * dy;
            yy += dy * dy;
            n += 1.0;
        }
    }
    let spread = (((xx - yy) / 2.0).powi(2) + xy * xy).sqrt();
    let (small, large) = ((xx + yy) / 2.0 - spread, (xx + yy) / 2.0 + spread);
    small > 6e-5 * n && small > large * 0.12
}

/// Every other pixel of a square. Not a number where it hangs over the rim.
fn around(g: &Grey, p: [f32; 2], r: i32) -> Vec<f32> {
    let one = |i: i32, j: i32| g.at(p[0] + i as f32, p[1] + j as f32).unwrap_or(f32::NAN);
    (-r..=r).step_by(2).flat_map(|j| (-r..=r).step_by(2).map(move |i| one(i, j))).collect()
}

/// How much of a square is the same in both, from 0 to 1. What lies behind the thing at the point goes elsewhere, so a part
/// that differs only does not count, and the middle counts most. One of the two may be a little brighter. Nothing when
/// too much hangs over the rim.
fn same(a: &[f32], b: &[f32], r: i32) -> Option<f32> {
    let mut off: Vec<f32> = a.iter().zip(b).map(|(x, y)| y - x).filter(|o| !o.is_nan()).collect();
    if off.len() * 2 < a.len() {
        return None;
    }
    let half = off.len() / 2;
    let m = off.select_nth_unstable_by(half, f32::total_cmp).1.clamp(-0.05, 0.05);
    let (mut all, mut sum) = (0.0, 0.0);
    for (k, (x, y)) in a.iter().zip(b).enumerate() {
        let o = y - x - m;
        let u = |v: usize| (v as i32 * 2 - r) as f32 / r as f32;
        let (x, y) = (u(k % (r as usize + 1)), u(k / (r as usize + 1)));
        if !o.is_nan() {
            let w = (-(x * x + y * y)).exp();
            all += w;
            sum += w * (-(o / 0.05).powi(2)).exp();
        }
    }
    Some(sum / all)
}

/// The views on each other, cut to the part that all of them have, in the shape of the first. `longest` as everywhere.
pub fn still(views: &[Photo], places: &[(usize, Similar)], longest: u32) -> Vec<Photo> {
    let Some(first) = views.first() else { return Vec::new() };
    let (w, h) = (first.wide as f32, first.high as f32);
    // By how much each view hangs over, in parts of the width. The middle of all of them stands in the middle.
    let mean = |f: &dyn Fn(&Similar) -> f32| {
        let v = places.iter().map(|p| f(&p.1));
        (v.clone().fold(f32::MAX, f32::min) + v.fold(f32::MIN, f32::max)) / 2.0
    };
    let c = [-mean(&|s| s.back().x), -mean(&|s| s.back().y)];
    let tall = h / w;
    // The largest zoom at which no corner looks outside of its view.
    let fits = |k: f32| {
        places.iter().all(|(_, s)| {
            [[-0.5, -0.5], [0.5, -0.5], [-0.5, 0.5], [0.5, 0.5]].iter().all(|u| {
                let q = s.at([u[0] * k - c[0], u[1] * k * tall - c[1]]);
                q[0].abs() <= 0.5 && q[1].abs() <= 0.5 * tall
            })
        })
    };
    let (mut lo, mut hi) = (0.3, 1.0);
    for _ in 0..24 {
        let m = (lo + hi) / 2.0;
        if fits(m) { lo = m } else { hi = m }
    }
    let part = lo;
    let k = if longest > 0 { (longest as f32 / (w.max(h) * part)).min(1.0) } else { 1.0 };
    let (nw, nh) = (((w * part * k) as usize).max(1), ((h * part * k) as usize).max(1));
    places
        .iter()
        .filter_map(|(i, s)| {
            let v = views.get(*i)?;
            let mut out = vec![f16::ONE; nw * nh * 4];
            rows(&mut out, nw * 4, |y, row| {
                for (x, o) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                    let u = [(x as f32 + 0.5) / nw as f32 - 0.5, (y as f32 + 0.5) / nh as f32 - 0.5];
                    let q = s.at([u[0] * part - c[0], u[1] * part * tall - c[1]]);
                    let l = v.at((q[0] + 0.5) * w, q[1] * w + h / 2.0, 1.0 / k);
                    (0..3).for_each(|n| o[n] = f16::from_f32(l[n]));
                }
            });
            Some(Photo::light(nw as u32, nh as u32, out))
        })
        .collect()
}

/// The order in which `n` views are shown: there and back, or around.
pub fn order(n: usize, round: bool) -> Vec<usize> {
    if round || n < 3 { (0..n).collect() } else { (0..n).chain((1..n - 1).rev()).collect() }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_loop_goes_there_and_back_without_standing_still() {
        assert_eq!(order(4, false), [0, 1, 2, 3, 2, 1]);
        assert_eq!(order(3, true), [0, 1, 2]);
        assert_eq!(order(2, false), [0, 1]);
    }
}
