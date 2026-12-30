//! The same person several times: pictures of one place are laid on each other, and what stands in only one of them is
//! taken over with a soft edge.
use half::f16;

use super::{
    Photo, rows,
    track::{Grey, Similar, fit, shift},
};

const SMALL: u32 = 400;

/// A small copy that lies on the first one.
struct View {
    index: usize,
    /// From the first picture to this one, in small pixels from the middle.
    to: Similar,
    gain: [f32; 3],
    /// Colour as an eye sees it, by the places of the first picture. Nothing where this one does not reach.
    seen: Vec<Option<[f32; 3]>>,
    /// How much of it is taken, 0 to 1.
    mask: Vec<f32>,
}

/// Joins `count` pictures of one place. The first one is the ground. Pictures that show another place are left out.
pub fn clone(count: usize, load: &mut dyn FnMut(usize) -> Option<Photo>) -> Option<Photo> {
    let first = load(0)?;
    let small = first.small(SMALL.min(first.wide));
    let (w, h) = (small.wide as usize, small.high as usize);
    let ground = Grey::of(&small, small.wide);
    let mut views = vec![View {
        index: 0,
        to: Similar::SAME,
        gain: [1.0; 3],
        seen: looked(&small, &small, &Similar::SAME, [1.0; 3]),
        mask: vec![0.0; w * h],
    }];
    for index in 1..count {
        let Some(p) = load(index) else { continue };
        let s = p.small(SMALL.min(p.wide));
        let grey = Grey::of(&s, s.wide);
        let start = if (grey.wide, grey.high) == (ground.wide, ground.high) {
            let (x, y, sure) = shift(&ground, &grey);
            if sure > 0.3 { Similar { x, y, ..Similar::SAME } } else { Similar::SAME }
        } else {
            continue;
        };
        let Some((to, off, _)) = fit(&ground, &grey, start, true) else { continue };
        if off > 1.6 || (to.size - 1.0).abs() > 0.2 || to.turn.abs() > 0.35 {
            continue;
        }
        let gain = lighter(&small, &s, &to);
        views.push(View { index, to, gain, seen: looked(&small, &s, &to, gain), mask: vec![0.0; w * h] });
    }
    if views.len() > 1 {
        choose(&mut views, w, h);
    }

    let (fw, fh) = (first.wide as usize, first.high as usize);
    let mut all = vec![0.0f32; fw * fh * 4];
    rows(&mut all, fw * 4, |y, row| {
        for (x, o) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
            let c = first.between(x as f32 + 0.5, y as f32 + 0.5);
            *o = [c[0], c[1], c[2], 1.0];
        }
    });
    let k = fw as f32 / w as f32;
    for v in views.iter().skip(1) {
        if v.mask.iter().all(|m| *m <= 0.0) {
            continue;
        }
        let Some(p) = load(v.index) else { continue };
        let to = v.to.grown(k);
        let mask = Grey::new(w, h, v.mask.clone());
        rows(&mut all, fw * 4, |y, row| {
            let my = ((y as f32 + 0.5) / k - 0.5).clamp(0.0, h as f32 - 1.0);
            for (x, o) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                let m = mask.at(((x as f32 + 0.5) / k - 0.5).clamp(0.0, w as f32 - 1.0), my).unwrap_or(0.0);
                if m <= 0.0 {
                    continue;
                }
                let q = to.at([x as f32 + 0.5 - fw as f32 / 2.0, y as f32 + 0.5 - fh as f32 / 2.0]);
                let c = p.between(q[0] + p.wide as f32 / 2.0, q[1] + p.high as f32 / 2.0);
                (0..3).for_each(|n| o[n] += (c[n] * v.gain[n] - o[n]) * m);
            }
        });
    }
    let mut light = vec![f16::ONE; fw * fh * 4];
    rows(&mut light, fw * 4, |y, row| {
        for (o, c) in row.iter_mut().zip(&all[y * fw * 4..]) {
            *o = f16::from_f32(*c);
        }
    });
    Some(Photo::light(first.wide, first.high, light))
}

/// How much more light the second one needs to look like the first.
fn lighter(a: &Photo, b: &Photo, to: &Similar) -> [f32; 3] {
    let mut logs: [Vec<f32>; 3] = Default::default();
    for i in 0..2500 {
        let p = [((i % 50) as f32 + 0.5) / 50.0 * a.wide as f32, ((i / 50) as f32 + 0.5) / 50.0 * a.high as f32];
        let q = to.at([p[0] - a.wide as f32 / 2.0, p[1] - a.high as f32 / 2.0]);
        let q = [q[0] + b.wide as f32 / 2.0, q[1] + b.high as f32 / 2.0];
        if q[0] < 1.0 || q[1] < 1.0 || q[0] > b.wide as f32 - 1.0 || q[1] > b.high as f32 - 1.0 {
            continue;
        }
        let (x, y) = (a.between(p[0], p[1]), b.between(q[0], q[1]));
        for c in 0..3 {
            if x[c] > 0.01 && y[c] > 0.01 && x[c] < 2.0 && y[c] < 2.0 {
                logs[c].push((x[c] / y[c]).ln());
            }
        }
    }
    logs.map(|mut l| {
        l.sort_by(f32::total_cmp);
        if l.len() < 50 { 1.0 } else { l[l.len() / 2].clamp(-1.0, 1.0).exp() }
    })
}

fn looked(first: &Photo, p: &Photo, to: &Similar, gain: [f32; 3]) -> Vec<Option<[f32; 3]>> {
    let (w, h) = (first.wide as f32, first.high as f32);
    (0..first.wide * first.high)
        .map(|i| {
            let at = [(i % first.wide) as f32 + 0.5 - w / 2.0, (i / first.wide) as f32 + 0.5 - h / 2.0];
            let q = to.at(at);
            let (x, y) = (q[0] + p.wide as f32 / 2.0, q[1] + p.high as f32 / 2.0);
            let inside = x >= 0.4 && y >= 0.4 && x <= p.wide as f32 - 0.4 && y <= p.high as f32 - 0.4;
            inside.then(|| {
                let c = p.between(x, y);
                [0, 1, 2].map(|n| (c[n] * gain[n]).max(0.0).cbrt())
            })
        })
        .collect()
}

fn apart(a: [f32; 3], b: [f32; 3]) -> f32 {
    ((a[0] - b[0]).powi(2) + (a[1] - b[1]).powi(2) * 1.6 + (a[2] - b[2]).powi(2) * 0.8).sqrt()
}

/// The mean of a box, `r` pixels to each side.
fn calm(v: &[f32], w: usize, h: usize, r: usize) -> Vec<f32> {
    let pass = |v: &[f32], n: usize, m: usize| {
        // Along rows of `n`, and out as columns.
        let mut out = vec![0.0; v.len()];
        for y in 0..m {
            let row = &v[y * n..(y + 1) * n];
            let mut sum: f32 = row[..r.min(n)].iter().sum();
            for x in 0..n {
                if x + r < n {
                    sum += row[x + r];
                }
                if x > r {
                    sum -= row[x - r - 1];
                }
                out[x * m + y] = sum / ((x + r).min(n - 1) - x.saturating_sub(r) + 1) as f32;
            }
        }
        out
    };
    pass(&pass(v, w, h), h, w)
}

/// Finds in each picture what only this one shows.
fn choose(views: &mut [View], w: usize, h: usize) {
    let n = w * h;
    // With three and more, the empty place is what most of them show.
    let empty: Option<Vec<[f32; 3]>> = (views.len() > 2).then(|| {
        (0..n)
            .map(|i| {
                let all: Vec<[f32; 3]> = views.iter().filter_map(|v| v.seen[i]).collect();
                [0, 1, 2].map(|c| {
                    let mut l: Vec<f32> = all.iter().map(|p| p[c]).collect();
                    l.sort_by(f32::total_cmp);
                    // Of an even number the two in the middle, and the one that more are close to.
                    l[(l.len() - 1) / 2]
                })
            })
            .collect()
    });
    let ground: Vec<[f32; 3]> = views[0].seen.iter().map(|s| s.unwrap_or_default()).collect();
    let mut taken = vec![0.0f32; n];
    for view in views.iter_mut().skip(1) {
        let far: Vec<f32> = (0..n).map(|i| view.seen[i].map_or(0.0, |s| apart(s, ground[i]))).collect();
        let far = calm(&far, w, h, 1);
        // Noise and leaves in the wind: what is usual in this pair does not count.
        let mut l = far.clone();
        l.sort_by(f32::total_cmp);
        let edge = (l[n / 2] * 3.0).max(0.055);
        let mut on: Vec<bool> = far.iter().map(|f| *f > edge).collect();
        // Close small holes, and drop what is thinner than a hand.
        let near = calm(&on.iter().map(|o| f32::from(u8::from(*o))).collect::<Vec<_>>(), w, h, 3);
        on.iter_mut().zip(&near).for_each(|(o, m)| *o = *m > 0.42);
        let mut mask = vec![0.0f32; n];
        for part in parts(&on, w, h) {
            // Too small to be somebody.
            if part.len() < n / 900 {
                continue;
            }
            let inside: std::collections::HashSet<usize> = part.iter().copied().collect();
            let here = match &empty {
                Some(e) => {
                    let sum = |s: &dyn Fn(usize) -> Option<[f32; 3]>| {
                        part.iter().filter_map(|i| s(*i).map(|c| apart(c, e[*i]))).sum::<f32>()
                    };
                    sum(&|i| view.seen[i]) > sum(&|i| Some(ground[i]))
                }
                // With two pictures: around somebody there is an edge, around an empty place the wall goes on.
                None => {
                    rim(&part, &inside, w, h, &|i| view.seen[i]) > rim(&part, &inside, w, h, &|i| Some(ground[i]))
                }
            };
            if here {
                for i in part {
                    // Who came first stays in front.
                    if taken[i] < 0.5 {
                        mask[i] = 1.0;
                    }
                }
            }
        }
        // A little larger than the difference, because hair and shadows end softly, and then soft itself.
        let wide = calm(&mask, w, h, 4);
        let mut grown: Vec<f32> = wide.iter().map(|m| f32::from(u8::from(*m > 0.12))).collect();
        grown.iter_mut().enumerate().for_each(|(i, m)| {
            if view.seen[i].is_none() || taken[i] > 0.5 {
                *m = 0.0;
            }
        });
        view.mask = calm(&calm(&grown, w, h, 2), w, h, 1);
        taken.iter_mut().zip(&view.mask).for_each(|(t, m)| *t = t.max(*m));
    }
}

/// Fields that hang together.
fn parts(on: &[bool], w: usize, h: usize) -> Vec<Vec<usize>> {
    let mut left = on.to_vec();
    let mut out = Vec::new();
    for start in 0..on.len() {
        if !left[start] {
            continue;
        }
        left[start] = false;
        let (mut todo, mut part) = (vec![start], Vec::new());
        while let Some(i) = todo.pop() {
            part.push(i);
            let (x, y) = (i % w, i / w);
            let mut go = |j: usize| {
                if left[j] {
                    left[j] = false;
                    todo.push(j);
                }
            };
            if x > 0 {
                go(i - 1);
            }
            if x + 1 < w {
                go(i + 1);
            }
            if y > 0 {
                go(i - w);
            }
            if y + 1 < h {
                go(i + w);
            }
        }
        out.push(part);
    }
    out
}

/// How much the colour changes across the rim of a field.
fn rim(
    part: &[usize],
    inside: &std::collections::HashSet<usize>,
    w: usize,
    h: usize,
    seen: &dyn Fn(usize) -> Option<[f32; 3]>,
) -> f32 {
    let (mut sum, mut n) = (0.0, 0.0f32);
    for i in part {
        let (x, y) = ((i % w) as i32, (i / w) as i32);
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let next = |k: i32| {
                let (u, v) = (x + dx * k, y + dy * k);
                (u >= 0 && v >= 0 && u < w as i32 && v < h as i32).then_some((v * w as i32 + u) as usize)
            };
            if next(1).is_none_or(|j| inside.contains(&j)) {
                continue;
            }
            if let (Some(a), Some(b)) = (next(-3).and_then(seen), next(3).and_then(seen)) {
                sum += apart(a, b);
                n += 1.0;
            }
        }
    }
    sum / n.max(1.0)
}
