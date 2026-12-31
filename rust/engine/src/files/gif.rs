//! Moving pictures as GIF: 255 colours chosen for all frames together, errors spread over the neighbours, and what does
//! not change from one frame to the next is not written again, so a wall stays calm and the file small.
use std::collections::HashMap;

use crate::{EngineError, Picture, Pixels};

const COLOURS: usize = 255;
/// The last one is nothing: the frame before is seen.
const CLEAR: u8 = 255;

type Rgb = [f32; 3];

/// Distances here are close to what an eye sees: green counts most, blue least.
const EYE: Rgb = [0.55, 0.77, 0.36];

fn far(a: Rgb, b: Rgb) -> f32 {
    (0..3).map(|i| ((a[i] - b[i]) * EYE[i]).powi(2)).sum()
}

/// The colours that all frames share.
#[derive(Clone, Debug)]
struct Palette {
    colours: Vec<Rgb>,
    /// The nearest colour for each of 32 by 32 by 32 fields, filled when asked for.
    near: Vec<u16>,
}

struct Bin {
    c: Rgb,
    n: f32,
}

impl Palette {
    fn of(frames: &[&[u8]]) -> Self {
        // Count colours in fields of 32 steps. A few hundred thousand pixels tell enough.
        let all: usize = frames.iter().map(|f| f.len() / 4).sum();
        let every = (all / 400_000).max(1);
        let mut fields: HashMap<u16, ([f64; 3], f64)> = HashMap::new();
        for f in frames {
            for p in f.as_chunks::<4>().0.iter().step_by(every) {
                let k = u16::from(p[0] >> 3) << 10 | u16::from(p[1] >> 3) << 5 | u16::from(p[2] >> 3);
                let e = fields.entry(k).or_default();
                (0..3).for_each(|i| e.0[i] += f64::from(p[i]));
                e.1 += 1.0;
            }
        }
        let mut bins: Vec<(u16, Bin)> = (fields.into_iter())
            // Small things count more than their size, or a red coat in a green park would turn grey.
            .map(|(k, (s, n))| (k, Bin { c: s.map(|v| (v / n) as f32), n: (n as f32).powf(0.7) }))
            .collect();
        bins.sort_by_key(|b| b.0);
        let mut bins: Vec<Bin> = bins.into_iter().map(|b| b.1).collect();
        // Cut the box that is spread most, across its longest side, until there are enough.
        let mut boxes = vec![(0, bins.len())];
        while boxes.len() < COLOURS {
            let spread = |b: &(usize, usize)| -> (f32, usize) {
                let part = &bins[b.0..b.1];
                let n: f32 = part.iter().map(|b| b.n).sum();
                let v: [f32; 3] = std::array::from_fn(|i| {
                    let m = part.iter().map(|b| b.c[i] * b.n).sum::<f32>() / n;
                    part.iter().map(|b| (b.c[i] - m).powi(2) * b.n).sum::<f32>() * EYE[i] * EYE[i]
                });
                let i = (0..3).max_by(|a, b| v[*a].total_cmp(&v[*b])).unwrap_or(1);
                (v[i], i)
            };
            let Some((at, (v, axis))) = boxes
                .iter()
                .enumerate()
                .filter(|(_, b)| b.1 - b.0 > 1)
                .map(|(i, b)| (i, spread(b)))
                .max_by(|a, b| a.1.0.total_cmp(&b.1.0))
            else {
                break;
            };
            if v <= 0.0 {
                break;
            }
            let (from, to) = boxes[at];
            bins[from..to].sort_by(|a, b| a.c[axis].total_cmp(&b.c[axis]));
            let part = &bins[from..to];
            let n: f32 = part.iter().map(|b| b.n).sum();
            let mean = part.iter().map(|b| b.c[axis] * b.n).sum::<f32>() / n;
            let cut = part.partition_point(|b| b.c[axis] < mean).clamp(1, to - from - 1) + from;
            boxes[at] = (from, cut);
            boxes.push((cut, to));
        }
        let mean = |b: &(usize, usize)| -> Rgb {
            let part = &bins[b.0..b.1];
            let n: f32 = part.iter().map(|b| b.n).sum::<f32>().max(1e-6);
            std::array::from_fn(|i| part.iter().map(|b| b.c[i] * b.n).sum::<f32>() / n)
        };
        let mut colours: Vec<Rgb> = boxes.iter().filter(|b| b.1 > b.0).map(mean).collect();
        if colours.is_empty() {
            colours.push([0.0; 3]);
        }
        // Then each colour moves to the middle of what is nearest to it, a few times.
        for _ in 0..5 {
            let mut sums = vec![([0.0f32; 3], 0.0f32); colours.len()];
            for b in &bins {
                let i = nearest(&colours, b.c);
                (0..3).for_each(|k| sums[i].0[k] += b.c[k] * b.n);
                sums[i].1 += b.n;
            }
            for (c, (s, n)) in colours.iter_mut().zip(&sums) {
                if *n > 0.0 {
                    *c = s.map(|v| v / n);
                }
            }
        }
        // As they are written.
        colours.iter_mut().for_each(|c| *c = c.map(|v| v.round().clamp(0.0, 255.0)));
        Self { colours, near: vec![u16::MAX; 32 * 32 * 32] }
    }

    fn at(&mut self, c: Rgb) -> u8 {
        let part = |v: f32| (v.clamp(0.0, 255.0) as usize) >> 3;
        let k = part(c[0]) << 10 | part(c[1]) << 5 | part(c[2]);
        if self.near[k] == u16::MAX {
            let middle = [k >> 10, k >> 5 & 31, k & 31].map(|v| v as f32 * 8.0 + 3.5);
            self.near[k] = nearest(&self.colours, middle) as u16;
        }
        // The field says where to look, and its neighbours decide for the exact colour.
        let first = self.near[k] as usize;
        let mut best = (far(c, self.colours[first]), first);
        for d in [(1i32, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)] {
            let q = [part(c[0]) as i32 + d.0, part(c[1]) as i32 + d.1, part(c[2]) as i32 + d.2];
            if q.iter().any(|v| !(0..32).contains(v)) {
                continue;
            }
            let i = self.near[(q[0] << 10 | q[1] << 5 | q[2]) as usize];
            if i != u16::MAX {
                let e = far(c, self.colours[i as usize]);
                if e < best.0 {
                    best = (e, i as usize);
                }
            }
        }
        best.1 as u8
    }
}

fn nearest(colours: &[Rgb], c: Rgb) -> usize {
    let mut best = (f32::MAX, 0);
    for (i, o) in colours.iter().enumerate() {
        let d = far(c, *o);
        if d < best.0 {
            best = (d, i);
        }
    }
    best.1
}

/// Turns finished pictures into one that moves for ever. `show` names the pictures in the order they are seen, each with
/// its time in hundredths of a second.
pub fn gif(frames: &[Picture], show: &[(usize, u16)]) -> Result<Vec<u8>, EngineError> {
    let wrong = |s: &str| EngineError::Size(s.to_owned());
    let first = frames.first().ok_or_else(|| wrong("a picture that moves needs pictures"))?;
    let (wide, high) = (first.wide, first.high);
    let (Ok(w16), Ok(h16)) = (u16::try_from(wide), u16::try_from(high)) else { return Err(wrong("too large")) };
    let mut px = Vec::with_capacity(frames.len());
    for f in frames {
        match &f.pixels {
            Pixels::Eight(v) if (f.wide, f.high) == (wide, high) => px.push(v.as_slice()),
            _ => return Err(wrong("the pictures of a GIF have one size and 8 bits")),
        }
    }
    let mut palette = Palette::of(&px);

    let mut out = Vec::new();
    out.extend(b"GIF89a");
    out.extend(w16.to_le_bytes());
    out.extend(h16.to_le_bytes());
    out.extend([0xF7, 0, 0]);
    for i in 0..256 {
        out.extend(palette.colours.get(i).copied().unwrap_or([0.0; 3]).map(|v| v as u8));
    }
    // For ever.
    out.extend(b"\x21\xFF\x0BNETSCAPE2.0\x03\x01\x00\x00\x00");

    let n = (wide * high) as usize;
    // What stands on the screen: the colour it was meant to be, and the one it became.
    let mut meant = vec![0u8; n * 3];
    let mut shown = vec![CLEAR; n];
    for (k, (which, time)) in show.iter().enumerate() {
        let f = px.get(*which).ok_or_else(|| wrong("a picture is missing"))?;
        let index = dither(f, wide as usize, &mut palette, &mut meant, &mut shown, k == 0);
        // Only the box in which something changed.
        let (mut l, mut t, mut r, mut b) = (wide as usize, high as usize, 0, 0);
        for (y, row) in index.chunks(wide as usize).enumerate() {
            if let Some(a) = row.iter().position(|v| *v != CLEAR) {
                let z = row.iter().rposition(|v| *v != CLEAR).unwrap_or(a);
                (l, r) = (l.min(a), r.max(z + 1));
                (t, b) = (t.min(y), y + 1);
            }
        }
        if r <= l {
            (l, t, r, b) = (0, 0, 1, 1);
        }
        out.extend([0x21, 0xF9, 4, 0b0000_0101]);
        out.extend(time.max(&2).to_le_bytes());
        out.extend([CLEAR, 0]);
        out.push(0x2C);
        for v in [l, t, r - l, b - t] {
            out.extend((v as u16).to_le_bytes());
        }
        out.push(0);
        let part = (t..b).flat_map(|y| index[y * wide as usize + l..y * wide as usize + r].iter().copied());
        pack(part, &mut out);
    }
    out.push(0x3B);
    Ok(out)
}

/// The numbers of the colours. The error of each pixel goes to its neighbours that are not done yet.
fn dither(f: &[u8], w: usize, p: &mut Palette, meant: &mut [u8], shown: &mut [u8], first: bool) -> Vec<u8> {
    let h = f.len() / 4 / w;
    let mut out = vec![CLEAR; w * h];
    let mut now = vec![[0.0f32; 3]; w + 2];
    let mut next = vec![[0.0f32; 3]; w + 2];
    for y in 0..h {
        let back = y % 2 == 1;
        for k in 0..w {
            let x = if back { w - 1 - k } else { k };
            let i = y * w + x;
            let want = &f[i * 4..i * 4 + 3];
            // A little noise is not a change.
            let same = !first && (0..3).all(|c| want[c].abs_diff(meant[i * 3 + c]) <= 5);
            let c: Rgb = std::array::from_fn(|c| f32::from(want[c]) + now[x + 1][c]);
            let to = if same { shown[i] } else { p.at(c) };
            if !same {
                out[i] = to;
                shown[i] = to;
                meant[i * 3..i * 3 + 3].copy_from_slice(want);
            }
            let got = p.colours[to as usize];
            // Not all of the error, and never more than a step: else it runs far over the picture.
            let e: Rgb = std::array::from_fn(|n| ((c[n] - got[n]) * 0.9).clamp(-28.0, 28.0));
            let (fore, aft) = if back { (x, x + 2) } else { (x + 2, x) };
            for n in 0..3 {
                now[fore][n] += e[n] * 7.0 / 16.0;
                next[aft][n] += e[n] * 3.0 / 16.0;
                next[x + 1][n] += e[n] * 5.0 / 16.0;
                next[fore][n] += e[n] / 16.0;
            }
        }
        std::mem::swap(&mut now, &mut next);
        next.iter_mut().for_each(|v| *v = [0.0; 3]);
    }
    out
}

/// The packing of GIF: words that were seen before get a short number.
fn pack(px: impl Iterator<Item = u8>, out: &mut Vec<u8>) {
    const START: u16 = 256;
    const END: u16 = 257;
    out.push(8);
    let mut block = Vec::with_capacity(255);
    let (mut bits, mut count) = (0u32, 0);
    let mut put = |code: u16, size: u32, out: &mut Vec<u8>| {
        bits |= u32::from(code) << count;
        count += size;
        while count >= 8 {
            block.push(bits as u8);
            bits >>= 8;
            count -= 8;
            if block.len() == 255 {
                out.push(255);
                out.append(&mut block);
            }
        }
        if code == END {
            if count > 0 {
                block.push(bits as u8);
            }
            if !block.is_empty() {
                out.push(block.len() as u8);
                out.append(&mut block);
            }
        }
    };
    let mut size = 9;
    put(START, size, out);
    // The word so far and the next pixel give the longer word.
    let mut words = vec![0u16; 4096 * 256];
    let mut used: Vec<usize> = Vec::with_capacity(4096);
    let mut free = END + 1;
    let mut now: Option<u16> = None;
    for v in px {
        let Some(word) = now else {
            now = Some(u16::from(v));
            continue;
        };
        let k = usize::from(word) << 8 | usize::from(v);
        if words[k] != 0 {
            now = Some(words[k]);
            continue;
        }
        put(word, size, out);
        if free < 4096 {
            words[k] = free;
            used.push(k);
            if u32::from(free) == 1 << size {
                size += 1;
            }
            free += 1;
        } else {
            put(START, size, out);
            used.drain(..).for_each(|k| words[k] = 0);
            (free, size) = (END + 1, 9);
        }
        now = Some(u16::from(v));
    }
    if let Some(word) = now {
        put(word, size, out);
        // The one who reads has one word more by now.
        if u32::from(free) == 1 << size && size < 12 {
            size += 1;
        }
    }
    put(END, size, out);
    out.push(0);
}
