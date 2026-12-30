//! The light of a RAW file in the open DNG format, for systems that cannot open one. Written from the published
//! description of the format: sensors with a pattern of two by two, or with all three colours, unpacked or packed without
//! loss.
use half::f16;
use yfcm_core::{Exif, read_exif};

use crate::EngineError;

/// Linear light, middle grey at 0.18, four halves for each pixel.
#[derive(Clone, Debug)]
pub struct Raw {
    pub wide: u32,
    pub high: u32,
    pub light: Vec<f16>,
    pub exif: Exif,
}

/// The most pixels that are believed. More is a broken file.
const MOST: usize = 250_000_000;

struct Tiff<'a> {
    b: &'a [u8],
    little: bool,
}
type Entry = (u16, u16, usize, usize);
impl Tiff<'_> {
    fn n(&self, at: usize, len: usize) -> Option<usize> {
        let b = self.b.get(at..at.checked_add(len)?)?;
        let join = |v: usize, x: &u8| v << 8 | *x as usize;
        Some(if self.little { b.iter().rev().fold(0, join) } else { b.iter().fold(0, join) })
    }

    /// Tag, kind, count and place of the values, and where the next list is.
    fn list(&self, at: usize) -> Option<Vec<Entry>> {
        let count = self.n(at, 2)?;
        (0..count)
            .map(|i| {
                let e = at + 2 + i * 12;
                let (tag, kind, n) = (self.n(e, 2)?, self.n(e + 2, 2)?, self.n(e + 4, 4)?);
                let size = Self::size(kind as u16).saturating_mul(n);
                Some((tag as u16, kind as u16, n, if size <= 4 { e + 8 } else { self.n(e + 8, 4)? }))
            })
            .collect()
    }

    fn size(kind: u16) -> usize {
        match kind {
            3 | 8 => 2,
            4 | 9 | 11 => 4,
            5 | 10 | 12 => 8,
            _ => 1,
        }
    }

    fn values(&self, list: &[Entry], tag: u16) -> Vec<f64> {
        let Some((_, kind, count, at)) = list.iter().find(|e| e.0 == tag) else { return Vec::new() };
        let signed = |v: usize, bits: u32| ((v as i64) << (64 - bits)) >> (64 - bits);
        (0..(*count).min(1 << 20))
            .map_while(|i| {
                let a = at + i * Self::size(*kind);
                Some(match kind {
                    3 => self.n(a, 2)? as f64,
                    4 => self.n(a, 4)? as f64,
                    5 => self.n(a, 4)? as f64 / self.n(a + 4, 4)?.max(1) as f64,
                    8 => signed(self.n(a, 2)?, 16) as f64,
                    9 => signed(self.n(a, 4)?, 32) as f64,
                    10 => signed(self.n(a, 4)?, 32) as f64 / signed(self.n(a + 4, 4)?, 32).max(1) as f64,
                    11 => f64::from(f32::from_bits(self.n(a, 4)? as u32)),
                    12 => f64::from_bits(self.n(a, 8)? as u64),
                    _ => self.n(a, 1)? as f64,
                })
            })
            .collect()
    }
}

/// `None` when it is no DNG, or one of a kind that is not read here.
pub fn open_dng(b: &[u8]) -> Result<Option<Raw>, EngineError> {
    let little = match b.get(..4) {
        Some(b"II*\0") => true,
        Some(b"MM\0*") => false,
        _ => return Ok(None),
    };
    let t = Tiff { b, little };
    let broken = |why: &str| EngineError::Size(format!("this RAW file cannot be read: {why}"));
    let main = t.n(4, 4).and_then(|at| t.list(at)).ok_or_else(|| broken("no list"))?;
    // The version of DNG is what makes it one.
    if t.values(&main, 50_706).is_empty() {
        return Ok(None);
    }
    let mut lists = vec![main.clone()];
    lists.extend(t.values(&main, 330).iter().filter_map(|at| t.list(*at as usize)));
    let is_raw = |l: &&Vec<Entry>| {
        let one = |tag| t.values(l, tag).first().copied();
        one(254).unwrap_or(0.0) == 0.0 && matches!(one(262), Some(32_803.0 | 34_892.0))
    };
    let Some(l) = lists.iter().find(is_raw) else { return Ok(None) };
    let own = |tag| t.values(l, tag);
    let first = |tag, usual: f64| own(tag).first().copied().unwrap_or(usual);

    let (w, h) = (first(256, 0.0) as usize, first(257, 0.0) as usize);
    let mosaic = first(262, 0.0) == 32_803.0;
    let each = if mosaic { 1 } else { first(277, 3.0) as usize };
    let bits = first(258, 16.0) as u32;
    let packing = first(259, 1.0) as u32;
    let square = own(33_421);
    if w < 4 || h < 4 || w.saturating_mul(h) > MOST {
        return Err(broken("a strange size"));
    }
    if !matches!(packing, 1 | 7)
        || !matches!(bits, 8..=16)
        || (mosaic && square != [2.0, 2.0])
        || (!mosaic && each != 3)
        || first(339, 1.0) != 1.0
    {
        return Ok(None);
    }

    // Tiles or strips, it is the same.
    let (tw, th, offsets, counts) = if own(324).is_empty() {
        (w, first(278, h as f64) as usize, own(273), own(279))
    } else {
        (first(322, 0.0) as usize, first(323, 0.0) as usize, own(324), own(325))
    };
    let across = w.div_ceil(tw.max(1));
    if tw == 0
        || th == 0
        || tw > 4 * w + 4096
        || offsets.len() < across * h.div_ceil(th)
        || counts.len() < offsets.len()
    {
        return Err(broken("parts are missing"));
    }
    let mut cells = vec![0u16; w * h * each];
    let parts: Vec<Option<Vec<u16>>> = std::thread::scope(|s| {
        let threads = std::thread::available_parallelism().map_or(4, |n| n.get()).min(8);
        let (offsets, counts, t) = (&offsets, &counts, &t);
        let jobs: Vec<_> = (0..threads)
            .map(|k| {
                s.spawn(move || {
                    (k..offsets.len())
                        .step_by(threads)
                        .map(|i| {
                            let data = t.b.get(offsets[i] as usize..(offsets[i] + counts[i]) as usize)?;
                            let rows = if tw == w { th.min(h.saturating_sub(i * th)) } else { th };
                            let cells =
                                if packing == 7 { unpack(data)? } else { plain(data, tw * each, rows, bits, little)? };
                            (cells.len() >= tw * rows * each).then_some(cells)
                        })
                        .collect::<Vec<_>>()
                })
            })
            .collect();
        let mut out: Vec<_> = (0..offsets.len()).map(|_| None).collect();
        for (k, j) in jobs.into_iter().enumerate() {
            for (i, p) in j.join().unwrap_or_default().into_iter().enumerate() {
                out[k + i * threads] = p;
            }
        }
        out
    });
    for (i, part) in parts.into_iter().enumerate().take(across * h.div_ceil(th)) {
        let part = part.ok_or_else(|| broken("a part is damaged"))?;
        let (x, y) = (i % across * tw, i / across * th);
        let n = tw.min(w - x) * each;
        for j in 0..th.min(h - y) {
            let to = ((y + j) * w + x) * each;
            cells[to..to + n].copy_from_slice(&part[j * tw * each..j * tw * each + n]);
        }
    }

    // From the numbers of the sensor to parts of all light it can take.
    let line = own(50_712);
    if !line.is_empty() {
        cells.iter_mut().for_each(|c| *c = line[(*c as usize).min(line.len() - 1)] as u16);
    }
    let whole = own(50_829);
    let area = if whole.len() == 4 { [0, 1, 2, 3].map(|i| whole[i] as usize) } else { [0, 0, h, w] };
    let [top, left, bottom, right] = area;
    if bottom > h || right > w || top + 4 > bottom || left + 4 > right {
        return Err(broken("a strange place"));
    }
    let black = own(50_714);
    let repeat = own(50_713);
    let (br, bc) = if repeat.len() == 2 { (repeat[0].max(1.0) as usize, repeat[1].max(1.0) as usize) } else { (1, 1) };
    let white = own(50_717);
    let dark = |y: usize, x: usize, k: usize| {
        let i = ((y % br) * bc + x % bc) * each + k;
        black.get(i).or(black.first()).copied().unwrap_or(0.0) as f32
    };
    let most = |k: usize| white.get(k).or(white.first()).copied().unwrap_or(f64::from((1u32 << bits) - 1)) as f32;

    let colours = Colours::read(&t, &main)?;
    let (rw, rh) = (right - left, bottom - top);
    let pattern: Vec<usize> = own(33_422).iter().map(|v| *v as usize).collect();
    if mosaic && (pattern.len() < 4 || pattern.iter().any(|p| *p > 2)) {
        return Ok(None);
    }
    let at = |y: usize, x: usize| pattern[(y % 2) * 2 + x % 2];
    let rgb = if mosaic {
        let one: Vec<f32> = (0..rw * rh)
            .map(|i| {
                let (y, x) = (i / rw, i % rw);
                let d = dark(y, x, 0);
                let v = (f32::from(cells[(top + y) * w + left + x]) - d) / (most(0) - d).max(1.0);
                v.max(-0.02) * colours.gain[at(y, x)]
            })
            .collect();
        drop(cells);
        filled(&one, rw, rh, &at)
    } else {
        (0..rw * rh)
            .map(|i| {
                let (y, x) = (i / rw, i % rw);
                [0, 1, 2].map(|k| {
                    let d = dark(y, x, k);
                    (f32::from(cells[((top + y) * w + left + x) * 3 + k]) - d) / (most(k) - d).max(1.0)
                        * colours.gain[k]
                })
            })
            .collect()
    };

    // What the maker wants to be seen of it.
    let (from, size) = (own(50_719), own(50_720));
    let cut = if from.len() == 2 && size.len() == 2 {
        let (x, y) = (from[0].max(0.0) as usize, from[1].max(0.0) as usize);
        let (cw, ch) = (size[0] as usize, size[1] as usize);
        if cw > 3 && ch > 3 && x + cw <= rw && y + ch <= rh { [x, y, cw, ch] } else { [0, 0, rw, rh] }
    } else {
        [0, 0, rw, rh]
    };
    let ev = t.values(&main, 50_730).first().copied().unwrap_or(0.0).clamp(-4.0, 4.0).exp2() as f32;
    // Where one colour is full, all are cut there, so that a lamp is white and not pink.
    let full = colours.gain.iter().copied().fold(f32::MAX, f32::min);
    let m = colours.to_srgb;
    let mut light = Vec::with_capacity(cut[2] * cut[3] * 4);
    for y in cut[1]..cut[1] + cut[3] {
        for c in &rgb[y * rw + cut[0]..y * rw + cut[0] + cut[2]] {
            let c = c.map(|v| v.min(full) / full);
            let out = m.map(|r| (r[0] * c[0] + r[1] * c[1] + r[2] * c[2]) * ev);
            light.extend([out[0], out[1], out[2], 1.0].map(|v| f16::from_f32(v.max(0.0))));
        }
    }
    let mut exif = read_exif(b).unwrap_or_default();
    exif.orientation = t.values(&main, 274).first().map(|v| *v as u16).or(exif.orientation);
    Ok(Some(Raw { wide: cut[2] as u32, high: cut[3] as u32, light, exif }))
}

/// Numbers of 8 to 16 bits that stand close together, each row beginning with a new byte.
fn plain(data: &[u8], wide: usize, high: usize, bits: u32, little: bool) -> Option<Vec<u16>> {
    let line = if bits == 16 { wide * 2 } else { (wide * bits as usize).div_ceil(8) };
    if data.len() < line * high {
        return None;
    }
    let mut out = Vec::with_capacity(wide * high);
    for row in data.chunks_exact(line).take(high) {
        match bits {
            8 => out.extend(row.iter().map(|v| u16::from(*v))),
            16 => out.extend(
                row.as_chunks::<2>()
                    .0
                    .iter()
                    .map(|v| if little { u16::from_le_bytes(*v) } else { u16::from_be_bytes(*v) }),
            ),
            _ => {
                let (mut have, mut n) = (0u32, 0u32);
                let mut from = row.iter();
                for _ in 0..wide {
                    while n < bits {
                        have = have << 8 | u32::from(*from.next()?);
                        n += 8;
                    }
                    n -= bits;
                    out.push((have >> n & ((1 << bits) - 1)) as u16);
                }
            }
        }
    }
    Some(out)
}

/// A JPEG without loss, as DNG uses it: numbers of up to 16 bits, each told from its neighbours.
fn unpack(d: &[u8]) -> Option<Vec<u16>> {
    struct Tree {
        /// For each sixteen bits that may come: how long the word is and what it says.
        look: Vec<(u8, u8)>,
    }
    let two = |at: usize| Some(usize::from(*d.get(at)?) << 8 | usize::from(*d.get(at + 1)?));
    if two(0)? != 0xFFD8 {
        return None;
    }
    let mut trees: [Option<Tree>; 4] = [None, None, None, None];
    let (mut wide, mut high, mut count, mut depth, mut every) = (0usize, 0usize, 0usize, 0u32, 0usize);
    let mut at = 2;
    let (which, how, shift) = loop {
        let mark = two(at)?;
        let long = two(at + 2)?;
        let b = d.get(at + 4..at + 2 + long)?;
        match mark {
            0xFFC3 => {
                depth = u32::from(*b.first()?);
                (high, wide, count) = (two(at + 5)?, two(at + 7)?, usize::from(*b.get(5)?));
            }
            0xFFC4 => {
                let mut i = 0;
                while i + 17 <= b.len() {
                    let id = usize::from(b[i] & 15);
                    let lengths = &b[i + 1..i + 17];
                    let all: usize = lengths.iter().map(|v| usize::from(*v)).sum();
                    let words = b.get(i + 17..i + 17 + all)?;
                    let mut look = vec![(0u8, 0u8); 1 << 16];
                    let (mut code, mut n) = (0usize, 0);
                    for (k, c) in lengths.iter().enumerate() {
                        for _ in 0..*c {
                            let free = 15 - k;
                            look.get_mut(code << free..(code + 1) << free)?.fill((k as u8 + 1, words[n]));
                            (code, n) = (code + 1, n + 1);
                        }
                        code <<= 1;
                    }
                    *trees.get_mut(id)? = Some(Tree { look });
                    i += 17 + all;
                }
            }
            0xFFDD => every = two(at + 4)?,
            0xFFDA => {
                let n = usize::from(*b.first()?);
                let which: Vec<usize> = (0..n).filter_map(|i| Some(usize::from(b.get(2 + i * 2)? >> 4))).collect();
                let how = *b.get(1 + n * 2)?;
                let shift = u32::from(b.get(3 + n * 2)? & 15);
                at += 2 + long;
                break (which, how, shift);
            }
            // Pictures with loss are another kind.
            0xFFC0..=0xFFC2 => return None,
            _ => {}
        }
        at += 2 + long;
    };
    if wide == 0
        || high == 0
        || which.len() != count
        || !(1..=4).contains(&count)
        || !(2..=16).contains(&depth)
        || wide * high * count > MOST
    {
        return None;
    }
    let trees: Vec<&Tree> = which.iter().map(|i| trees.get(*i)?.as_ref()).collect::<Option<_>>()?;
    let line = wide * count;
    let mut out = vec![0u16; line * high];
    let (mut have, mut n) = (0u64, 0u32);
    let fill = |have: &mut u64, n: &mut u32, at: &mut usize| {
        while *n <= 48 {
            let b = d.get(*at).copied().unwrap_or(0);
            if b == 0xFF {
                if d.get(*at + 1).copied() != Some(0) {
                    // A mark, or the end. What is still asked for is nothing.
                    *have <<= 8;
                    *n += 8;
                    continue;
                }
                *at += 1;
            }
            *at += 1;
            *have = *have << 8 | u64::from(b);
            *n += 8;
        }
    };
    let first = 1i32 << (depth - shift - 1);
    let mut left = every;
    let mut fresh = true;
    for y in 0..high {
        for x in 0..wide {
            if every > 0 && left == 0 {
                // Everything begins anew after a mark.
                (have, n) = (0, 0);
                while two(at).is_some_and(|m| !(0xFFD0..=0xFFD7).contains(&m)) {
                    at += 1;
                }
                at += 2;
                (left, fresh) = (every, true);
            }
            left = left.wrapping_sub(1);
            for (k, tree) in trees.iter().enumerate() {
                fill(&mut have, &mut n, &mut at);
                let (long, size) = tree.look[(have >> (n - 16) & 0xFFFF) as usize];
                if long == 0 || size > 16 {
                    return None;
                }
                n -= u32::from(long);
                let size = u32::from(size);
                let step = match size {
                    0 => 0,
                    16 => 32_768,
                    _ => {
                        n -= size;
                        let v = (have >> n & ((1 << size) - 1)) as i32;
                        if v < 1 << (size - 1) { v - (1 << size) + 1 } else { v }
                    }
                };
                let i = y * line + x * count + k;
                let (a, b) = (|| i32::from(out[i - count]), || i32::from(out[i - line]));
                let guess = if fresh {
                    first
                } else if y == 0 {
                    a()
                } else if x == 0 {
                    b()
                } else {
                    let c = i32::from(out[i - line - count]);
                    match how {
                        1 => a(),
                        2 => b(),
                        3 => c,
                        4 => a() + b() - c,
                        5 => a() + ((b() - c) >> 1),
                        6 => b() + ((a() - c) >> 1),
                        7 => (a() + b()) >> 1,
                        _ => return None,
                    }
                };
                out[i] = (guess + step) as u16;
            }
            fresh = false;
        }
    }
    if shift > 0 {
        out.iter_mut().for_each(|v| *v <<= shift);
    }
    Some(out)
}

type Square = [[f64; 3]; 3];
fn times(a: &Square, b: &Square) -> Square {
    a.map(|r| [0, 1, 2].map(|j| r[0] * b[0][j] + r[1] * b[1][j] + r[2] * b[2][j]))
}
fn on(m: &Square, v: [f64; 3]) -> [f64; 3] {
    m.map(|r| r[0] * v[0] + r[1] * v[1] + r[2] * v[2])
}
fn back(m: &Square) -> Option<Square> {
    let c = |i: usize, j: usize| {
        let (a, b) = ((i + 1) % 3, (i + 2) % 3);
        let (d, e) = ((j + 1) % 3, (j + 2) % 3);
        m[a][d] * m[b][e] - m[a][e] * m[b][d]
    };
    let det = m[0][0] * c(0, 0) + m[0][1] * c(0, 1) + m[0][2] * c(0, 2);
    (det.abs() > 1e-12).then(|| [0, 1, 2].map(|i| [0, 1, 2].map(|j| c(j, i) / det)))
}

/// The light of a printing room, which the matrices of a DNG speak of.
const D50: [f64; 3] = [0.9642, 1.0, 0.8249];
/// From there to the light of the screen.
const TO_SRGB: Square = [
    [3.133_856_1, -1.616_866_7, -0.490_614_6],
    [-0.978_768_4, 1.916_141_5, 0.033_454],
    [0.071_945_3, -0.228_991_4, 1.405_242_7],
];

struct Colours {
    /// What each colour is made stronger by, so that grey is grey. Green is 1.
    gain: [f32; 3],
    to_srgb: [[f32; 3]; 3],
}
impl Colours {
    fn read(t: &Tiff<'_>, l: &[Entry]) -> Result<Self, EngineError> {
        let square = |tag| -> Option<Square> {
            let v = t.values(l, tag);
            (v.len() == 9).then(|| [0, 1, 2].map(|i| [0, 1, 2].map(|j| v[i * 3 + j])))
        };
        let (c1, c2) = (square(50_721), square(50_722));
        // A sensor that says nothing about its colours is taken as a screen.
        let Some(first) = c1.or(c2) else {
            return Ok(Self { gain: [1.0; 3], to_srgb: [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]] });
        };
        let warm = |tag, usual: f64| -> f64 {
            match t.values(l, tag).first().copied().unwrap_or(usual) as u32 {
                17 | 3 => 2856.0,
                20 => 5503.0,
                22 => 7504.0,
                23 => 5003.0,
                24 => 3200.0,
                _ => 6504.0,
            }
        };
        let (t1, t2) = (warm(50_778, 17.0), warm(50_779, 21.0));
        let mix = |a: Square, b: Option<Square>, kelvin: f64| match b {
            Some(b) if (t1 - t2).abs() > 1.0 => {
                let k = ((1.0 / kelvin - 1.0 / t2) / (1.0 / t1 - 1.0 / t2)).clamp(0.0, 1.0);
                [0, 1, 2].map(|i| [0, 1, 2].map(|j| a[i][j] * k + b[i][j] * (1.0 - k)))
            }
            _ => a,
        };
        let broken = || EngineError::Size("the colours of this RAW file make no sense".into());
        let said = t.values(l, 50_728);
        let xy = t.values(l, 50_729);
        let mut kelvin = 5500.0;
        let neutral = if said.len() == 3 && said.iter().all(|v| *v > 0.0) {
            // The matrix depends on the light, and the light is found with the matrix. A few turns are enough.
            for _ in 0..12 {
                let m = back(&mix(first, c2, kelvin)).ok_or_else(broken)?;
                let [x, y, z] = on(&m, [said[0], said[1], said[2]]);
                kelvin = kelvin_of(x / (x + y + z), y / (x + y + z));
            }
            [said[0], said[1], said[2]]
        } else {
            let (x, y) = if xy.len() == 2 { (xy[0], xy[1]) } else { (0.3127, 0.3290) };
            kelvin = kelvin_of(x, y);
            on(&mix(first, c2, kelvin), [x / y, 1.0, (1.0 - x - y) / y])
        };
        if neutral.iter().any(|v| !v.is_finite() || *v <= 0.0) {
            return Err(broken());
        }
        let gain = neutral.map(|v| neutral[1] / v);
        // From light in which grey is even to the light of a printing room.
        let to_room = match (square(50_964), square(50_965)) {
            (Some(f), second) => mix(f, second, kelvin),
            _ => {
                let m = back(&mix(first, c2, kelvin)).ok_or_else(broken)?;
                let white = on(&m, neutral);
                let even = times(&adapt(white)?, &m);
                let k = 1.0 / on(&even, neutral)[1];
                even.map(|r| [0, 1, 2].map(|j| r[j] * neutral[j] * k))
            }
        };
        let to = times(&TO_SRGB, &to_room);
        // Grey is exactly grey, whatever was lost on the way.
        let to_srgb = to.map(|r| {
            let sum: f64 = r.iter().sum();
            r.map(|v| (v / sum) as f32)
        });
        Ok(Self { gain: gain.map(|v| v as f32), to_srgb })
    }
}

/// How warm a light is, after McCamy.
fn kelvin_of(x: f64, y: f64) -> f64 {
    let n = (x - 0.3320) / (0.1858 - y);
    (449.0 * n.powi(3) + 3525.0 * n * n + 6823.3 * n + 5520.33).clamp(2000.0, 25_000.0)
}

/// From one white to the one of a printing room, after Bradford.
fn adapt(white: [f64; 3]) -> Result<Square, EngineError> {
    const EYE: Square = [[0.8951, 0.2664, -0.1614], [-0.7502, 1.7135, 0.0367], [0.0389, -0.0685, 1.0296]];
    let (a, b) = (on(&EYE, white), on(&EYE, D50));
    let k = [0, 1, 2].map(|i| b[i] / a[i]);
    let there = [0, 1, 2].map(|i| EYE[i].map(|v| v * k[i]));
    let home = back(&EYE).ok_or_else(|| EngineError::Size("no way back".into()))?;
    Ok(times(&home, &there))
}

/// Puts the two missing colours into each pixel. Green comes first, along the way in which the picture changes least; red and
/// blue follow by how far they are from green, which changes slowly.
fn filled(v: &[f32], w: usize, h: usize, at: &(dyn Fn(usize, usize) -> usize + Sync)) -> Vec<[f32; 3]> {
    // Neighbours over the edge are those on the other side of it, which have the same colour.
    let fold = |i: isize, n: usize| {
        let n = n as isize;
        (if i < 0 {
            -i
        } else if i >= n {
            2 * n - 2 - i
        } else {
            i
        })
        .clamp(0, n - 1) as usize
    };
    let get = |y: isize, x: isize| v[fold(y, h) * w + fold(x, w)];
    let rows = |f: &(dyn Fn(usize, usize) -> f32 + Sync)| by_rows(w, h, f);
    // How much changes along and down at each pixel.
    let change = |along: bool| {
        rows(&move |y, x| {
            let (y, x) = (y as isize, x as isize);
            let g = |d: isize| if along { get(y, x + d) } else { get(y + d, x) };
            (g(-1) - g(1)).abs() + (2.0 * g(0) - g(-2) - g(2)).abs()
        })
    };
    let (dx, dy) = (change(true), change(false));
    let near = |d: &[f32], y: usize, x: usize| {
        let mut sum = 0.0;
        for j in -2..=2isize {
            for i in -2..=2isize {
                sum += d[fold(y as isize + j, h) * w + fold(x as isize + i, w)];
            }
        }
        sum
    };
    let green = rows(&|y, x| {
        if at(y, x) == 1 {
            return v[y * w + x];
        }
        let (a, b) = (near(&dx, y, x) + 1e-4, near(&dy, y, x) + 1e-4);
        let (y, x) = (y as isize, x as isize);
        let own = get(y, x);
        let line = |p: [f32; 4]| {
            let [l2, l1, r1, r2] = p;
            let even = (l1 + r1) / 2.0;
            // The bend of the colour that is there says how green bends. It may not leave what stands around it too far.
            let v = even + (2.0 * own - l2 - r2) / 4.0;
            let (low, top) = (l1.min(r1), l1.max(r1));
            let room = (top - low) * 0.5 + 0.25 * (2.0 * own - l2 - r2).abs();
            v.clamp(low - room, top + room)
        };
        let across = line([get(y, x - 2), get(y, x - 1), get(y, x + 1), get(y, x + 2)]);
        let down = line([get(y - 2, x), get(y - 1, x), get(y + 1, x), get(y + 2, x)]);
        let (p, q) = (1.0 / (a * a), 1.0 / (b * b));
        (across * p + down * q) / (p + q)
    });
    let solid = green.as_slice();
    let part = |colour: usize| {
        // How far red or blue is from green, first where it was measured.
        let off = |y: isize, x: isize| {
            let i = fold(y, h) * w + fold(x, w);
            v[i] - solid[i]
        };
        rows(&move |y, x| {
            let i = y * w + x;
            if at(y, x) == colour {
                return v[i];
            }
            let g = solid[i];
            let (yy, xx) = (y as isize, x as isize);
            let places: &[(isize, isize)] = if at(y, x) != 1 {
                &[(-1, -1), (-1, 1), (1, -1), (1, 1)]
            } else if at(y, x + 1) == colour {
                &[(0, -1), (0, 1)]
            } else {
                &[(-1, 0), (1, 0)]
            };
            let (mut sum, mut all) = (0.0, 0.0);
            for (j, k) in places {
                let there = solid[fold(yy + j, h) * w + fold(xx + k, w)];
                // Those whose green is like this one belong to the same thing.
                let weight = 1.0 / (0.01 + (there - g).abs());
                sum += off(yy + j, xx + k) * weight;
                all += weight;
            }
            g + sum / all
        })
    };
    let (red, blue) = (part(0), part(2));
    (0..w * h).map(|i| [red[i], green[i], blue[i]]).collect()
}

fn by_rows(w: usize, h: usize, f: &(dyn Fn(usize, usize) -> f32 + Sync)) -> Vec<f32> {
    let mut out = vec![0.0; w * h];
    let threads = std::thread::available_parallelism().map_or(4, |n| n.get()).min(8);
    let rows = h.div_ceil(threads);
    std::thread::scope(|s| {
        for (k, part) in out.chunks_mut(rows * w).enumerate() {
            s.spawn(move || part.iter_mut().enumerate().for_each(|(i, v)| *v = f(k * rows + i / w, i % w)));
        }
    });
    out
}
