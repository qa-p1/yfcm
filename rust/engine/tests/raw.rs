//! RAW files that the test makes itself, in every way in which they are packed.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use yfcm_core::Exif;
use yfcm_engine::{EngineError, Raw as Opened, f16, open_raw};

struct Raw {
    wide: u32,
    high: u32,
    light: Vec<f16>,
    exif: Exif,
}

fn open_dng(data: &[u8]) -> Result<Option<Raw>, EngineError> {
    Ok(match open_raw(data, 0)? {
        Some(Opened::Light { wide, high, light, exif }) => Some(Raw { wide, high, light, exif }),
        _ => None,
    })
}

/// How a file is made.
#[derive(Clone, Copy)]
struct Kind {
    little: bool,
    bits: u32,
    /// 0 plain, else the way in which a number is guessed.
    guess: u8,
    /// Side of the tiles, or 0 for strips.
    tile: usize,
    pattern: [u8; 4],
    linear: bool,
}
const PLAIN: Kind = Kind { little: true, bits: 16, guess: 0, tile: 0, pattern: [0, 1, 1, 2], linear: false };
const W: usize = 160;
const H: usize = 120;
const BLACK: [f32; 4] = [500.0, 510.0, 505.0, 495.0];
const NEUTRAL: [f64; 3] = [0.5, 1.0, 0.625];
/// XYZ to the colours of a sensor that sees what a screen shows.
const MATRIX: [f64; 9] = [3.2406, -1.5372, -0.4986, -0.9689, 1.8758, 0.0415, 0.0557, -0.2040, 1.0570];

/// Kind, count and bytes.
type Values = (u16, usize, Vec<u8>);

struct Bits(Vec<u8>, u32, u32);
impl Bits {
    fn put(&mut self, v: u32, n: u32, jpeg: bool) {
        for i in (0..n).rev() {
            self.1 = self.1 << 1 | (v >> i & 1);
            self.2 += 1;
            if self.2 == 8 {
                self.0.push(self.1 as u8);
                if jpeg && self.1 as u8 == 0xFF {
                    self.0.push(0);
                }
                (self.1, self.2) = (0, 0);
            }
        }
    }
    fn end(&mut self, jpeg: bool) {
        while self.2 != 0 {
            self.put(1, 1, jpeg);
        }
    }
}

/// A JPEG without loss, two numbers beside each other as cameras do.
fn packed(v: &[u16], wide: usize, high: usize, how: u8, depth: u8) -> Vec<u8> {
    let (count, w) = (2, wide / 2);
    let mut out = vec![0xFF, 0xD8, 0xFF, 0xC3, 0, 14, depth];
    out.extend([(high >> 8) as u8, high as u8, (w >> 8) as u8, w as u8, 2, 0, 0x11, 0, 1, 0x11, 0]);
    // Seventeen words, all five bits long but the first few.
    out.extend([0xFF, 0xC4, 0, 19 + 17, 0, 0, 0, 0, 0, 17]);
    out.extend([0; 11]);
    out.extend(0..17u8);
    out.extend([0xFF, 0xDA, 0, 10, 2, 0, 0, 1, 0, how, 0, 0]);
    let mut b = Bits(out, 0, 0);
    let at = |x: usize, y: usize, k: usize| i32::from(v[y * wide + x * count + k]);
    for y in 0..high {
        for x in 0..w {
            for k in 0..count {
                let guess = match (x, y) {
                    (0, 0) => 1 << (depth - 1),
                    (_, 0) => at(x - 1, y, k),
                    (0, _) => at(x, y - 1, k),
                    _ => {
                        let (a, b, c) = (at(x - 1, y, k), at(x, y - 1, k), at(x - 1, y - 1, k));
                        match how {
                            1 => a,
                            2 => b,
                            3 => c,
                            4 => a + b - c,
                            5 => a + ((b - c) >> 1),
                            6 => b + ((a - c) >> 1),
                            _ => (a + b) >> 1,
                        }
                    }
                };
                let d = at(x, y, k) - guess;
                let size = 32 - d.unsigned_abs().leading_zeros();
                b.put(size, 5, true);
                b.put(if d < 0 { (d - 1) as u32 } else { d as u32 }, size, true);
            }
        }
    }
    b.end(true);
    b.0.extend([0xFF, 0xD9]);
    b.0
}

fn dng(k: Kind, light: impl Fn(f32, f32) -> [f32; 3]) -> Vec<u8> {
    // What the sensor sees: grey comes out as NEUTRAL.
    let most = if k.bits == 16 { 16_000.0 } else { ((1u32 << k.bits) - 1) as f32 };
    let dark = |y: usize, x: usize| if k.bits == 16 { BLACK[(y % 2) * 2 + x % 2] } else { 100.0 };
    let each = if k.linear { 3 } else { 1 };
    let mut v = Vec::new();
    for y in 0..H {
        for x in 0..W {
            let c = light((x as f32 + 0.5) / W as f32, (y as f32 + 0.5) / H as f32);
            for j in 0..each {
                let i = if k.linear { j } else { k.pattern[(y % 2) * 2 + x % 2] as usize };
                let seen = (c[i] * NEUTRAL[i] as f32).min(1.0);
                let d = if k.linear { 0.0 } else { dark(y, x) };
                v.push((d + seen * (most - d) + 0.5) as u16);
            }
        }
    }
    let (tw, th) = if k.tile > 0 { (k.tile, k.tile) } else { (W, 50) };
    let mut parts = Vec::new();
    for y in (0..H).step_by(th) {
        for x in (0..W).step_by(tw) {
            let rows = if k.tile > 0 { th } else { th.min(H - y) };
            let part: Vec<u16> = (0..rows * tw * each)
                .map(|i| {
                    let (px, py) = (i / each % tw, i / each / tw);
                    v[((y + py).min(H - 1) * W + (x + px).min(W - 1)) * each + i % each]
                })
                .collect();
            parts.push(if k.guess > 0 {
                packed(&part, tw * each, rows, k.guess, k.bits as u8)
            } else if k.bits == 16 {
                part.iter().flat_map(|v| if k.little { v.to_le_bytes() } else { v.to_be_bytes() }).collect()
            } else {
                let mut b = Bits(Vec::new(), 0, 0);
                for row in part.chunks(tw * each) {
                    row.iter().for_each(|v| b.put(u32::from(*v), k.bits, false));
                    b.end(false);
                }
                b.0
            });
        }
    }
    let n2 = |v: u16| if k.little { v.to_le_bytes() } else { v.to_be_bytes() };
    let n4 = |v: u32| if k.little { v.to_le_bytes() } else { v.to_be_bytes() };
    let long = |v: &[u32]| (4u16, v.len(), v.iter().flat_map(|v| n4(*v)).collect::<Vec<u8>>());
    let short = |v: &[u16]| (3u16, v.len(), v.iter().flat_map(|v| n2(*v)).collect::<Vec<u8>>());
    let ratio = |v: &[f64]| {
        (
            10u16,
            v.len(),
            v.iter().flat_map(|v| [n4((v * 10_000.0).round() as i32 as u32), n4(10_000)].concat()).collect::<Vec<u8>>(),
        )
    };
    let build = |offsets: &[u32]| -> Vec<u8> {
        let counts: Vec<u32> = parts.iter().map(|p| p.len() as u32).collect();
        let mut raw = vec![
            (254, long(&[0])),
            (256, long(&[W as u32])),
            (257, long(&[H as u32])),
            (258, short(&vec![k.bits as u16; each])),
            (259, short(&[if k.guess > 0 { 7 } else { 1 }])),
            (262, short(&[if k.linear { 34_892 } else { 32_803 }])),
            (277, short(&[each as u16])),
            (50_717, long(&[most as u32])),
            (50_719, long(&[4, 2])),
            (50_720, long(&[W as u32 - 8, H as u32 - 4])),
        ];
        if !k.linear {
            raw.push((33_421, short(&[2, 2])));
            raw.push((33_422, (1, 4, k.pattern.to_vec())));
            raw.push((50_713, short(&[2, 2])));
            raw.push((50_714, long(&[dark(0, 0), dark(0, 1), dark(1, 0), dark(1, 1)].map(|v| v as u32))));
        }
        if k.tile > 0 {
            raw.extend([
                (322, long(&[tw as u32])),
                (323, long(&[th as u32])),
                (324, long(offsets)),
                (325, long(&counts)),
            ]);
        } else {
            raw.extend([(273, long(offsets)), (278, long(&[th as u32])), (279, long(&counts))]);
        }
        raw.sort_by_key(|e| e.0);
        let list = |entries: &[(u16, Values)], at: usize| -> Vec<u8> {
            let mut out = n2(entries.len() as u16).to_vec();
            let mut more: Vec<u8> = Vec::new();
            let after = at + 2 + entries.len() * 12 + 4;
            for (tag, (kind, count, data)) in entries {
                out.extend(n2(*tag));
                out.extend(n2(*kind));
                out.extend(n4(*count as u32));
                if data.len() <= 4 {
                    out.extend(data.iter().copied().chain([0; 4]).take(4));
                } else {
                    out.extend(n4((after + more.len()) as u32));
                    more.extend(data);
                }
            }
            out.extend([0; 4]);
            out.extend(more);
            out
        };
        let main = |sub: u32| {
            list(
                &[
                    (254, long(&[1])),
                    (256, long(&[16])),
                    (274, short(&[6])),
                    (330, long(&[sub])),
                    (50_706, (1, 4, vec![1, 4, 0, 0])),
                    (50_721, ratio(&MATRIX.iter().enumerate().map(|(i, v)| v * NEUTRAL[i / 3]).collect::<Vec<_>>())),
                    (50_728, ratio(&NEUTRAL)),
                    (50_778, short(&[21])),
                ],
                8,
            )
        };
        let sub = 8 + main(0).len();
        let head = if k.little { b"II*\0" } else { b"MM\0*" };
        [head.as_slice(), &n4(8), &main(sub as u32), &list(&raw, sub)].concat()
    };
    let start = build(&vec![0; parts.len()]).len() as u32;
    let mut at = start;
    let offsets: Vec<u32> = parts
        .iter()
        .map(|p| {
            let o = at;
            at += p.len() as u32;
            o
        })
        .collect();
    let mut out = build(&offsets);
    assert_eq!(out.len() as u32, start);
    parts.iter().for_each(|p| out.extend(p));
    out
}

fn smooth(x: f32, y: f32) -> [f32; 3] {
    [0.15 + 0.35 * x, 0.30 + 0.12 * (x * 9.0).sin() * (y * 7.0).cos(), 0.10 + 0.4 * y]
}

/// The mean difference from the light that went in.
fn far(r: &Raw, light: impl Fn(f32, f32) -> [f32; 3]) -> f32 {
    let mut sum = 0.0;
    for y in 0..r.high {
        for x in 0..r.wide {
            let want = light((x as f32 + 4.5) / W as f32, (y as f32 + 2.5) / H as f32);
            let i = ((y * r.wide + x) * 4) as usize;
            (0..3).for_each(|k| sum += (r.light[i + k].to_f32() - want[k]).abs());
        }
    }
    sum / (r.wide * r.high * 3) as f32
}

#[test]
fn every_way_of_packing_gives_the_same_light() {
    let mut kinds = vec![
        PLAIN,
        Kind { little: false, ..PLAIN },
        Kind { bits: 12, ..PLAIN },
        Kind { bits: 14, little: false, ..PLAIN },
        Kind { bits: 10, tile: 64, ..PLAIN },
        Kind { linear: true, ..PLAIN },
        Kind { tile: 64, ..PLAIN },
    ];
    kinds.extend([[1, 0, 2, 1], [1, 2, 0, 1], [2, 1, 1, 0]].map(|pattern| Kind { pattern, ..PLAIN }));
    kinds.extend((1..=7).map(|guess| Kind { guess, tile: if guess % 2 == 0 { 64 } else { 0 }, ..PLAIN }));
    kinds.push(Kind { guess: 1, bits: 12, linear: true, tile: 32, ..PLAIN });
    for (i, k) in kinds.iter().enumerate() {
        let r = open_dng(&dng(*k, smooth)).unwrap().unwrap();
        assert_eq!((r.wide, r.high, r.exif.orientation), (W as u32 - 8, H as u32 - 4, Some(6)));
        let d = far(&r, smooth);
        assert!(d < 0.004, "{i}: {d}");
    }
}

#[test]
fn edges_get_no_teeth_and_no_colours() {
    // Grey things: a slanted edge, thin lines, a circle.
    let things = |x: f32, y: f32| {
        let (px, py) = (x * W as f32, y * H as f32);
        let edge = (px - 40.0 - py * 0.3).clamp(0.0, 1.0);
        let ring = (((px - 110.0).hypot(py - 60.0) - 30.0).abs() - 2.0).clamp(0.0, 1.0);
        [0.05 + 0.5 * edge * ring; 3]
    };
    let r = open_dng(&dng(PLAIN, things)).unwrap().unwrap();
    assert!(far(&r, things) < 0.006, "{}", far(&r, things));
    let coloured = r.light.chunks(4).filter(|c| (c[0].to_f32() - c[1].to_f32()).abs() > 0.08).count();
    assert!(coloured < (r.wide * r.high / 150) as usize, "{coloured}");
}

#[test]
fn a_lamp_is_white_and_not_pink() {
    let r = open_dng(&dng(PLAIN, |_, _| [4.0; 3])).unwrap().unwrap();
    let c = [0, 1, 2].map(|i| r.light[4000 + i].to_f32());
    assert!((c[0] - c[1]).abs() < 0.01 && (c[2] - c[1]).abs() < 0.01 && c[1] > 0.95, "{c:?}");
}

#[test]
fn broken_files_are_errors_and_strange_ones_nothing() {
    assert!(open_dng(b"II*\0").unwrap().is_none());
    assert!(open_dng(b"no picture").unwrap().is_none());
    // A TIFF that is no DNG.
    assert!(open_dng(b"II*\0\x08\0\0\0\0\0\0\0\0\0").unwrap().is_none());
    let whole = dng(Kind { guess: 1, ..PLAIN }, smooth);
    assert!(open_dng(&whole[..whole.len() / 2]).is_err());
    // Nothing that is changed in a file brings the reader down.
    for i in (0..900.min(whole.len())).step_by(3) {
        let mut w = whole.clone();
        w[i] = w[i].wrapping_add(113);
        let _ = open_dng(&w);
    }
}
