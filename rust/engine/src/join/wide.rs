//! A long picture out of many that were taken while the camera went by.
use half::f16;

use super::{
    Photo, rows,
    track::{Grey, Similar, fit, shift},
};

/// A long picture, and how it was put together.
#[derive(Clone, Debug)]
pub struct Stitched {
    pub photo: Photo,
    /// The pictures that were used, from left to right, and where each lies, in parts of the long side of a picture.
    pub used: Vec<(usize, Similar)>,
    /// Focal length in parts of the long side. 0 when the camera went by in place of turning.
    pub focal: f32,
    /// How far things that belong together lie apart, in parts of the long side.
    pub off: f32,
}

/// Pictures are compared at this size.
const SMALL: u32 = 384;
/// More would not fit into the memory of a phone beside the camera.
const MOST: f32 = 14e6;

/// The way from a picture onto a cylinder around the camera. All in pixels from the middle.
#[derive(Clone, Copy)]
struct Lens {
    /// 0 is a flat wall.
    f: f32,
}
impl Lens {
    fn onto(self, p: [f32; 2]) -> [f32; 2] {
        if self.f <= 0.0 { p } else { [self.f * (p[0] / self.f).atan(), self.f * p[1] / p[0].hypot(self.f)] }
    }
    fn back(self, p: [f32; 2]) -> [f32; 2] {
        if self.f <= 0.0 {
            return p;
        }
        let a = (p[0] / self.f).clamp(-1.4, 1.4);
        [self.f * a.tan(), p[1] / a.cos()]
    }
    /// Half the size of what is always covered.
    fn room(self, wide: f32, high: f32) -> [f32; 2] {
        let x = self.onto([wide / 2.0, 0.0])[0];
        [x, self.onto([wide / 2.0, high / 2.0])[1]]
    }
}

struct Piece {
    index: usize,
    small: Photo,
    grey: Grey,
    /// From its own places on the cylinder to those of the whole.
    at: Similar,
    /// Light that it needs more or less of, for each colour.
    gain: [f32; 3],
}

/// The brightness of a picture on the cylinder.
fn bent(g: &Grey, lens: Lens) -> Grey {
    if lens.f <= 0.0 {
        return g.clone();
    }
    let room = lens.room(g.wide as f32, g.high as f32);
    let (w, h) = ((room[0] * 2.0) as usize, (room[1] * 2.0) as usize);
    let (cx, cy) = ((g.wide as f32 - 1.0) / 2.0, (g.high as f32 - 1.0) / 2.0);
    let (mx, my) = ((w as f32 - 1.0) / 2.0, (h as f32 - 1.0) / 2.0);
    let v = (0..w * h)
        .map(|i| {
            let p = lens.back([(i % w) as f32 - mx, (i / w) as f32 - my]);
            let x = (p[0] + cx).clamp(0.0, g.wide as f32 - 1.0);
            let y = (p[1] + cy).clamp(0.0, g.high as f32 - 1.0);
            g.at(x, y).unwrap_or(0.0)
        })
        .collect();
    Grey::new(w, h, v)
}

/// A quarter of the pixels, for finding the shift.
fn less(g: &Grey) -> Grey {
    let (w, h) = (g.wide / 2, g.high / 2);
    let v = (0..w * h)
        .map(|i| {
            let k = i / w * 2 * g.wide + i % w * 2;
            (g.v[k] + g.v[k + 1] + g.v[k + g.wide] + g.v[k + g.wide + 1]) / 4.0
        })
        .collect();
    Grey::new(w, h, v)
}

/// Where things of `a` are in `b`, with the error in pixels and the part that agrees.
fn beside(a: &Grey, b: &Grey) -> Option<(Similar, f32, f32)> {
    let (x, y, sure) = shift(&less(a), &less(b));
    if sure < 0.45 {
        return None;
    }
    let start = Similar { x: x * 2.0, y: y * 2.0, ..Similar::SAME };
    match fit(a, b, start, false).filter(|f| f.2 > 0.4 && f.1 < 1.2) {
        // A calm sky or water has few corners, and still lies well on itself.
        None if sure > 0.93 => Some((start, 1.0, 0.0)),
        found => found,
    }
}

/// Whether the camera turned or went by, and how wide its lens is. Some neighbours are enough to tell.
fn lens_of(greys: &[Grey], said: f32) -> f32 {
    let long = greys[0].wide.max(greys[0].high) as f32;
    let guesses: Vec<f32> =
        if said > 0.0 { vec![said, 0.0, said * 0.84, said * 1.19] } else { vec![0.0, 0.6, 0.75, 0.95, 1.3, 2.0] };
    let pairs: Vec<usize> = match greys.len() - 1 {
        n if n <= 4 => (0..n).collect(),
        n => (0..4).map(|i| (i * 2 + 1) * n / 8).collect(),
    };
    let mut best = (f32::MIN, 0.0);
    for f in guesses {
        let lens = Lens { f: f * long };
        let mut score = 0.0;
        for i in &pairs {
            if let Some((_, off, part)) = beside(&bent(&greys[*i], lens), &bent(&greys[i + 1], lens)) {
                // With the wrong lens nothing fits exactly.
                score += (1.0 / (off + 0.05)).ln().max(0.0) + part;
            }
        }
        if score > best.0 + 0.02 {
            best = (score, f);
        }
    }
    best.1
}

/// Puts pictures together that were taken one after the other while the camera turned or went to one side, or upwards with
/// `upright`. `focal` in parts of the long side, or 0 when nobody knows. `longest` pixels are enough, 0 is all there are,
/// and no side is longer than `most`. `places` says where the live picture saw each of them, in parts of a picture along and
/// across, for walls and skies where nothing can be recognised. `None` when they do not belong together.
pub fn stitch(
    count: usize,
    load: &mut dyn FnMut(usize) -> Option<Photo>,
    places: &[[f32; 2]],
    upright: bool,
    focal: f32,
    longest: u32,
    most: u32,
) -> Option<Stitched> {
    // One that goes up is laid on its side, and stands up again at the end.
    let mut load = |i: usize| load(i).map(|p| if upright { p.turned(1, false) } else { p });
    let mut found = Vec::new();
    let mut full = (0, 0);
    for i in 0..count {
        let Some(p) = load(i) else { continue };
        if full == (0, 0) {
            full = (p.wide, p.high);
        }
        if (p.wide, p.high) != full {
            continue;
        }
        let small = p.small((SMALL as f32 * (p.wide as f32 / p.wide.max(p.high) as f32)) as u32);
        let grey = Grey::of(&small, small.wide);
        found.push((i, small, grey));
    }
    if found.is_empty() {
        return None;
    }
    let long = found[0].1.wide.max(found[0].1.high) as f32;
    let greys: Vec<Grey> = found.iter().map(|f| f.2.clone()).collect();
    let focal = if found.len() < 2 { 0.0 } else { lens_of(&greys, focal) };
    let lens = Lens { f: focal * long };

    let mut pieces: Vec<Piece> = Vec::new();
    let mut off = 0.0f32;
    for (index, small, grey) in found {
        let grey = bent(&grey, lens);
        let at = match pieces.last() {
            None => Similar::SAME,
            Some(last) => {
                // One that does not fit is left out, and the next one is compared with the last good one.
                let to = match beside(&last.grey, &grey) {
                    Some((to, e, _)) => {
                        off = off.max(e);
                        to.back()
                    }
                    None => match (places.get(last.index), places.get(index)) {
                        (Some(a), Some(b)) => {
                            let k = [small.wide as f32, small.high as f32];
                            Similar { x: (b[0] - a[0]) * k[0], y: -(b[1] - a[1]) * k[1], ..Similar::SAME }
                        }
                        _ => continue,
                    },
                };
                to.then(&last.at)
            }
        };
        pieces.push(Piece { index, small, grey, at, gain: [1.0; 3] });
    }
    level(&mut pieces);
    pieces.sort_by(|a, b| a.at.x.total_cmp(&b.at.x));
    // Two of the same place are one too many.
    let step = pieces[0].grey.wide as f32 * 0.04;
    let mut last = f32::MIN;
    pieces.retain(|p| {
        let far = p.at.x - last >= step;
        if far {
            last = p.at.x;
        }
        far
    });
    even(&mut pieces, lens);

    // The part that is covered everywhere.
    let room = lens.room(pieces[0].small.wide as f32, pieces[0].small.high as f32);
    let left = pieces[0].at.x - room[0];
    let right = pieces[pieces.len() - 1].at.x + room[0];
    let (mut top, mut bottom) = (f32::MIN, f32::MAX);
    for (i, p) in pieces.iter().enumerate() {
        let to = |j: Option<&Piece>, end: f32| j.map_or(end, |q| (q.at.x - p.at.x) / 2.0);
        let l = to(i.checked_sub(1).and_then(|i| pieces.get(i)), -room[0]);
        let r = to(pieces.get(i + 1), room[0]);
        for x in [l, r] {
            let lean = p.at.turn.sin() * x;
            top = top.max(p.at.y - room[1] + lean);
            bottom = bottom.min(p.at.y + room[1] + lean);
        }
    }
    // A hand that went far up or down leaves little. Then the rims are drawn out rather than losing the picture.
    let least = room[1] * 0.7;
    if bottom - top < least {
        let middle = (top + bottom) / 2.0;
        (top, bottom) = (middle - least / 2.0, middle + least / 2.0);
    }
    let seams = seams(&pieces, lens, (top, bottom));

    let (wide, high) = (right - left, bottom - top);
    let mut k = full.0 as f32 / pieces[0].small.wide as f32;
    k = k.min(most as f32 / wide.max(high)).min((MOST / (wide * high)).sqrt());
    if longest > 0 {
        k = k.min(longest as f32 / wide.max(high));
    }
    let (w, h) = (((wide * k) as usize).max(1), ((high * k) as usize).max(1));
    let mut all = vec![0.0f32; w * h * 4];
    // Pixels of a file for each one that is made.
    let each = full.0 as f32 / pieces[0].small.wide as f32 / k;
    let soft = (pieces[0].small.wide as f32 * 0.012).max(1.5 / k);
    for (i, p) in pieces.iter().enumerate() {
        let Some(photo) = load(p.index) else { continue };
        let file = photo.wide as f32 / p.small.wide as f32;
        let back = p.at.back();
        rows(&mut all, w * 4, |y, row| {
            let cy = top + (y as f32 + 0.5) / k;
            let line = ((cy - top) as usize).min(seams.rows - 1);
            let l = if i == 0 { f32::MIN } else { seams.at(i - 1, line) };
            let r = if i + 1 == pieces.len() { f32::MAX } else { seams.at(i, line) };
            let from = (((l - soft - left) * k).floor().max(0.0)) as usize;
            let to = (((r + soft - left) * k).ceil().clamp(0.0, w as f32)) as usize;
            for x in from..to {
                let cx = left + (x as f32 + 0.5) / k;
                let a = if i == 0 { 1.0 } else { ((cx - l + soft) / (2.0 * soft)).clamp(0.0, 1.0) };
                let b = if i + 1 == pieces.len() { 1.0 } else { ((r + soft - cx) / (2.0 * soft)).clamp(0.0, 1.0) };
                let s = a * b;
                if s <= 0.0 {
                    continue;
                }
                let q = lens.back(back.at([cx, cy]));
                let c = photo.at(
                    (q[0] + p.small.wide as f32 / 2.0) * file,
                    (q[1] + p.small.high as f32 / 2.0) * file,
                    each,
                );
                let o = &mut row[x * 4..x * 4 + 4];
                (0..3).for_each(|n| o[n] += c[n] * p.gain[n] * s);
                o[3] += s;
            }
        });
    }
    let mut light = vec![f16::ONE; w * h * 4];
    rows(&mut light, w * 4, |y, row| {
        for (o, c) in row.as_chunks_mut::<4>().0.iter_mut().zip(all[y * w * 4..].as_chunks::<4>().0) {
            let m = 1.0 / c[3].max(1e-6);
            (0..3).for_each(|n| o[n] = f16::from_f32(c[n] * m));
        }
    });
    let mut photo = Photo::light(w as u32, h as u32, light);
    if upright {
        photo = photo.turned(3, false);
    }
    let used = pieces.iter().map(|p| (p.index, p.at.grown(1.0 / long))).collect();
    Some(Stitched { photo, used, focal, off: off / long })
}

/// People hold a camera level on the whole, so the mean of all turns is level.
fn level(pieces: &mut [Piece]) {
    let mean = pieces.iter().map(|p| p.at.turn).sum::<f32>() / pieces.len() as f32;
    let straight = Similar { turn: -mean, ..Similar::SAME };
    pieces.iter_mut().for_each(|p| p.at = p.at.then(&straight));
}

impl Piece {
    /// Its light at a place of the whole, if it is there.
    fn seen(&self, lens: Lens, back: &Similar, p: [f32; 2]) -> Option<[f32; 3]> {
        let q = lens.back(back.at(p));
        let (x, y) = (q[0] + self.small.wide as f32 / 2.0, q[1] + self.small.high as f32 / 2.0);
        let inside = x >= 0.5 && y >= 0.5 && x <= self.small.wide as f32 - 0.5 && y <= self.small.high as f32 - 0.5;
        inside.then(|| self.small.between(x, y))
    }
}

/// Finds out how much brighter each picture is than its neighbour, and shares the difference among all.
fn even(pieces: &mut [Piece], lens: Lens) {
    let n = pieces.len();
    if n < 2 {
        return;
    }
    let mut steps = vec![[0.0f32; 3]; n - 1];
    for (i, step) in steps.iter_mut().enumerate() {
        let (a, b) = (&pieces[i], &pieces[i + 1]);
        let (ba, bb) = (a.at.back(), b.at.back());
        let middle = [(a.at.x + b.at.x) / 2.0, (a.at.y + b.at.y) / 2.0];
        let reach = [(b.at.x - a.at.x).max(20.0) * 0.6, a.small.high as f32 * 0.4];
        let mut logs: [Vec<f32>; 3] = Default::default();
        for j in 0..900 {
            let u = [(j % 30) as f32 / 14.5 - 1.0, (j / 30) as f32 / 14.5 - 1.0];
            let p = [middle[0] + u[0] * reach[0], middle[1] + u[1] * reach[1]];
            if let (Some(x), Some(y)) = (a.seen(lens, &ba, p), b.seen(lens, &bb, p)) {
                for c in 0..3 {
                    // What is black or burnt out says nothing about light.
                    if x[c] > 0.01 && y[c] > 0.01 && x[c] < 2.0 && y[c] < 2.0 {
                        logs[c].push((x[c] / y[c]).ln());
                    }
                }
            }
        }
        for (s, l) in step.iter_mut().zip(&mut logs) {
            if l.len() > 30 {
                // The one in the middle, so that somebody who walks there does not count.
                l.sort_by(f32::total_cmp);
                *s = l[l.len() / 2].clamp(-1.4, 1.4);
            }
        }
    }
    // The smallest changes that make neighbours alike.
    const CALM: f32 = 0.02;
    for c in 0..3 {
        let mut diagonal: Vec<f32> =
            (0..n).map(|i| CALM + f32::from(u8::from(i > 0)) + f32::from(u8::from(i + 1 < n))).collect();
        let mut right: Vec<f32> = (0..n)
            .map(|i| if i > 0 { steps[i - 1][c] } else { 0.0 } - if i + 1 < n { steps[i][c] } else { 0.0 })
            .collect();
        for i in 1..n {
            let m = -1.0 / diagonal[i - 1];
            diagonal[i] += m;
            right[i] -= m * right[i - 1];
        }
        let mut x = vec![0.0; n];
        for i in (0..n).rev() {
            let next = if i + 1 < n { x[i + 1] } else { 0.0 };
            x[i] = (right[i] + next) / diagonal[i];
        }
        pieces.iter_mut().zip(&x).for_each(|(p, x)| p.gain[c] = x.exp());
    }
}

struct Seams {
    rows: usize,
    /// For each pair one place on each row of the small picture.
    x: Vec<f32>,
}
impl Seams {
    fn at(&self, pair: usize, row: usize) -> f32 {
        self.x[pair * self.rows + row]
    }
}

/// Where one picture ends and the next begins: along things that are alike in both, so that nobody is cut in two.
fn seams(pieces: &[Piece], lens: Lens, (top, bottom): (f32, f32)) -> Seams {
    let high = ((bottom - top).ceil() as usize).max(1);
    let mut all = Vec::with_capacity(high * pieces.len());
    for two in pieces.windows(2) {
        let (a, b) = (&two[0], &two[1]);
        let (ba, bb) = (a.at.back(), b.at.back());
        let far = b.at.x - a.at.x;
        let from = (a.at.x + b.at.x) / 2.0 - far * 0.45;
        let n = ((far * 0.9) as usize).max(3);
        let mut cost = vec![0.0f32; n * high];
        for y in 0..high {
            for x in 0..n {
                let p = [from + x as f32, top + y as f32 + 0.5];
                cost[y * n + x] = match (a.seen(lens, &ba, p), b.seen(lens, &bb, p)) {
                    (Some(u), Some(v)) => (0..3)
                        .map(|c| ((u[c] * a.gain[c]).max(0.0).cbrt() - (v[c] * b.gain[c]).max(0.0).cbrt()).abs())
                        .sum::<f32>(),
                    // Both are needed here.
                    _ => 3.0,
                } + 0.002
                    // The middle, when all else is the same.
                    + 0.01 * (x as f32 / n as f32 - 0.5).abs();
            }
        }
        // The cheapest way from top to bottom.
        let mut sum = cost.clone();
        for y in 1..high {
            for x in 0..n {
                let (l, r) = (x.saturating_sub(1), (x + 1).min(n - 1));
                let up = &sum[(y - 1) * n..y * n];
                let least = up[l..=r].iter().copied().fold(f32::MAX, f32::min);
                sum[y * n + x] += least;
            }
        }
        let mut way = vec![0.0; high];
        let last = &sum[(high - 1) * n..];
        let mut x = (0..n).min_by(|a, b| last[*a].total_cmp(&last[*b])).unwrap_or(n / 2);
        for y in (0..high).rev() {
            way[y] = from + x as f32;
            if y > 0 {
                let (l, r) = (x.saturating_sub(1), (x + 1).min(n - 1));
                x = (l..=r).min_by(|a, b| sum[(y - 1) * n + a].total_cmp(&sum[(y - 1) * n + b])).unwrap_or(x);
            }
        }
        all.extend(way);
    }
    Seams { rows: high, x: all }
}
