//! RAW files, for systems that cannot open them by themselves: DNG as linear light, and of the files of real cameras the
//! finished picture that the camera put into them. All of these are TIFF files.
use half::f16;
use yfcm_core::{Exif, read_exif};
use zune_jpeg::zune_core::bytestream::ZCursor;

use super::{Opened, open_photo};
use crate::{EngineError, files::ljpeg};

/// What was in a RAW file. It lies as in the file: `exif.orientation` says how it is turned.
#[derive(Clone, Debug)]
pub enum Raw {
    /// Linear light in the colours of sRGB, four numbers for each pixel.
    Light { wide: u32, high: u32, light: Vec<f16>, exif: Exif },
    /// The finished picture of the camera, because its own kind of RAW is not known here.
    Finished(Opened),
}

fn broken(why: &str) -> EngineError {
    EngineError::Size(format!("this RAW file cannot be read: {why}"))
}

/// Opens a RAW file. `None` when it is no such file, or one that is not known. When `longest` pixels are enough, a large one
/// is made in half its size, which is much quicker.
pub fn open_raw(data: &[u8], longest: u32) -> Result<Option<Raw>, EngineError> {
    let Some(t) = Tiff::of(data) else { return Ok(None) };
    let folders = t.folders();
    let exif = read_exif(data).unwrap_or_default();
    if let Some(main) = folders.first().filter(|f| f.has(DNG_VERSION)) {
        let best = (folders.iter())
            .filter(|f| f.n(KIND).unwrap_or(0) == 0 && matches!(f.n(PHOTOMETRIC), Some(MOSAIC | LINEAR)))
            .max_by_key(|f| f.n(WIDE).unwrap_or(0) * f.n(HIGH).unwrap_or(0));
        if let Some(best) = best
            && let Some((wide, high, light)) = light(&t, main, best, longest)?
        {
            return Ok(Some(Raw::Light { wide, high, light, exif }));
        }
    }
    Ok(preview(&t, &folders).map(|o| Raw::Finished(Opened { exif, ..o })))
}

// ---- the file ----

const KIND: u16 = 0xFE;
const WIDE: u16 = 0x100;
const HIGH: u16 = 0x101;
const BITS: u16 = 0x102;
const PACKING: u16 = 0x103;
const PHOTOMETRIC: u16 = 0x106;
const STRIPS: u16 = 0x111;
const SAMPLES: u16 = 0x115;
const ROWS: u16 = 0x116;
const STRIP_BYTES: u16 = 0x117;
const TILE_WIDE: u16 = 0x142;
const TILE_HIGH: u16 = 0x143;
const TILES: u16 = 0x144;
const TILE_BYTES: u16 = 0x145;
const INSIDE: u16 = 0x14A;
const JPEG_AT: u16 = 0x201;
const JPEG_BYTES: u16 = 0x202;
const PATTERN: u16 = 0x828E;
const PATTERN_SIZE: u16 = 0x828D;
const DNG_VERSION: u16 = 0xC612;
const TABLE: u16 = 0xC618;
const BLACK_SIZE: u16 = 0xC619;
const BLACK: u16 = 0xC61A;
const WHITE: u16 = 0xC61D;
const CROP_FROM: u16 = 0xC61F;
const CROP_SIZE: u16 = 0xC620;
const COLOUR_1: u16 = 0xC621;
const COLOUR_2: u16 = 0xC622;
const NEUTRAL: u16 = 0xC628;
const WHITE_AT: u16 = 0xC629;
const BRIGHTER: u16 = 0xC62A;
const LAMP_1: u16 = 0xC65A;
const LAMP_2: u16 = 0xC65B;
const ACTIVE: u16 = 0xC68D;
const FORWARD_1: u16 = 0xC714;
const FORWARD_2: u16 = 0xC715;

/// Colours in a mosaic, and light that has all three in each pixel.
const MOSAIC: usize = 32_803;
const LINEAR: usize = 34_892;

struct Tiff<'a> {
    b: &'a [u8],
    little: bool,
}

/// One list of tags: tag, type, how many, and where they are.
struct Folder<'a> {
    t: &'a Tiff<'a>,
    tags: Vec<(u16, u16, usize, usize)>,
}

impl<'a> Tiff<'a> {
    fn of(b: &'a [u8]) -> Option<Self> {
        let little = match b.get(..4)? {
            // The second number is another one in the files of two makers.
            [0x49, 0x49, 0x2A | 0x55 | 0x52, 0x00 | 0x4F] => true,
            [0x4D, 0x4D, 0x00 | 0x4F, 0x2A | 0x52] => false,
            _ => return None,
        };
        Some(Self { b, little })
    }

    fn n(&self, at: usize, len: usize) -> Option<u64> {
        let s = self.b.get(at..at.checked_add(len)?)?;
        let add = |n: u64, v: &u8| n << 8 | u64::from(*v);
        Some(if self.little { s.iter().rev().fold(0, add) } else { s.iter().fold(0, add) })
    }

    fn folder(&'a self, at: usize) -> Option<(Folder<'a>, usize)> {
        let count = self.n(at, 2)? as usize;
        let tags = (0..count.min(1024))
            .filter_map(|i| {
                let e = at + 2 + i * 12;
                let (tag, ty, n) = (self.n(e, 2)? as u16, self.n(e + 2, 2)? as u16, self.n(e + 4, 4)? as usize);
                let far = n.checked_mul(size_of_type(ty))? > 4;
                Some((tag, ty, n, if far { self.n(e + 8, 4)? as usize } else { e + 8 }))
            })
            .collect();
        Some((Folder { t: self, tags }, self.n(at + 2 + count * 12, 4).unwrap_or(0) as usize))
    }

    /// The main list first, then all others, also those that are inside of one.
    fn folders(&'a self) -> Vec<Folder<'a>> {
        let mut out: Vec<Folder<'a>> = Vec::new();
        let (mut open, mut seen) = (vec![self.n(4, 4).unwrap_or(0) as usize], Vec::new());
        while let Some(at) = open.pop() {
            // A list that names itself must not go on for ever.
            if at == 0 || seen.contains(&at) || out.len() >= 32 {
                continue;
            }
            seen.push(at);
            let Some((f, next)) = self.folder(at) else { continue };
            open.push(next);
            open.extend(f.all(INSIDE).iter().map(|v| *v as usize));
            out.push(f);
        }
        out
    }
}

fn size_of_type(ty: u16) -> usize {
    match ty {
        3 | 8 => 2,
        4 | 9 | 11 | 13 => 4,
        5 | 10 | 12 => 8,
        _ => 1,
    }
}

impl Folder<'_> {
    fn has(&self, tag: u16) -> bool {
        self.tags.iter().any(|t| t.0 == tag)
    }

    /// All numbers of a tag. A wild count reads only what the file has.
    fn all(&self, tag: u16) -> Vec<f64> {
        let Some(&(_, ty, n, at)) = self.tags.iter().find(|t| t.0 == tag) else { return Vec::new() };
        let each = size_of_type(ty);
        (0..n)
            .map_while(|i| {
                let at = at.checked_add(i.checked_mul(each)?)?;
                let t = self.t;
                Some(match ty {
                    5 => t.n(at, 4)? as f64 / t.n(at + 4, 4)?.max(1) as f64,
                    10 => f64::from(t.n(at, 4)? as u32 as i32) / f64::from((t.n(at + 4, 4)? as u32 as i32).max(1)),
                    11 => f64::from(f32::from_bits(t.n(at, 4)? as u32)),
                    12 => f64::from_bits(t.n(at, 8)?),
                    6 => f64::from(t.n(at, 1)? as u8 as i8),
                    8 => f64::from(t.n(at, 2)? as u16 as i16),
                    9 => f64::from(t.n(at, 4)? as u32 as i32),
                    _ => t.n(at, each)? as f64,
                })
            })
            .collect()
    }

    fn n(&self, tag: u16) -> Option<usize> {
        self.all(tag).first().map(|v| *v as usize)
    }

    fn matrix(&self, tag: u16) -> Option<M> {
        let v = self.all(tag);
        (v.len() == 9).then(|| [[v[0], v[1], v[2]], [v[3], v[4], v[5]], [v[6], v[7], v[8]]])
    }
}

/// The largest finished picture that a camera put into its file.
fn preview(t: &Tiff<'_>, folders: &[Folder<'_>]) -> Option<Opened> {
    let mut all: Vec<&[u8]> = (folders.iter())
        .flat_map(|f| {
            let whole = |at: u16, bytes: u16| {
                let (a, n) = (f.all(at), f.all(bytes));
                (a.len() == 1 && n.len() == 1).then(|| (a[0] as usize, n[0] as usize))
            };
            [whole(JPEG_AT, JPEG_BYTES), whole(STRIPS, STRIP_BYTES)]
        })
        .flatten()
        .filter_map(|(at, n)| t.b.get(at..at.checked_add(n)?))
        // RAW data can be packed like a JPEG as well, but not as one that a screen knows.
        .filter(|b| {
            b.starts_with(&[0xFF, 0xD8]) && zune_jpeg::JpegDecoder::new(ZCursor::new(b)).decode_headers().is_ok()
        })
        .collect();
    all.sort_by_key(|b| std::cmp::Reverse(b.len()));
    all.into_iter().find_map(|b| open_photo(b).ok().flatten())
}

// ---- light ----

type M = [[f64; 3]; 3];
type V = [f64; 3];

fn times(a: &M, b: &M) -> M {
    std::array::from_fn(|r| std::array::from_fn(|c| (0..3).map(|i| a[r][i] * b[i][c]).sum()))
}
fn on(m: &M, v: V) -> V {
    m.map(|r| r[0] * v[0] + r[1] * v[1] + r[2] * v[2])
}
fn slope(v: V) -> M {
    [[v[0], 0.0, 0.0], [0.0, v[1], 0.0], [0.0, 0.0, v[2]]]
}
fn back(m: &M) -> Option<M> {
    let c = |r: usize, k: usize| {
        let (a, b) = ((r + 1) % 3, (r + 2) % 3);
        let (x, y) = ((k + 1) % 3, (k + 2) % 3);
        m[a][x] * m[b][y] - m[a][y] * m[b][x]
    };
    let d = m[0][0] * c(0, 0) + m[0][1] * c(0, 1) + m[0][2] * c(0, 2);
    (d.abs() > 1e-9).then(|| std::array::from_fn(|r| std::array::from_fn(|k| c(k, r) / d)))
}

/// White of the screen and of printing light.
const D65: V = [0.950_47, 1.0, 1.088_83];
const D50: V = [0.964_22, 1.0, 0.825_21];
pub(super) const TO_SCREEN: M = [
    [3.240_454_2, -1.537_138_5, -0.498_531_4],
    [-0.969_266, 1.876_010_8, 0.041_556],
    [0.055_643_4, -0.204_025_9, 1.057_225_2],
];
/// From colours to what the eye sees them with, after Bradford.
const EYE: M = [[0.8951, 0.2664, -0.1614], [-0.7502, 1.7135, 0.0367], [0.0389, -0.0685, 1.0296]];

/// Colours seen in the light of `white` as they look by day.
fn by_day(white: V) -> Option<M> {
    let (from, to) = (on(&EYE, white), on(&EYE, D65));
    Some(times(&back(&EYE)?, &times(&slope(std::array::from_fn(|i| to[i] / from[i])), &EYE)))
}

/// Kelvin of the lamps that a profile was measured with, by their numbers in the format.
fn kelvin(lamp: usize) -> f64 {
    match lamp {
        3 | 17 => 2856.0,
        2 | 14 => 4230.0,
        23 => 5003.0,
        1 | 4 | 9 | 18 | 20 => 5500.0,
        22 => 7504.0,
        24 => 3200.0,
        _ => 6504.0,
    }
}

/// From balanced numbers of the sensor to linear light of the screen. White of the scene is `neutral` on the sensor.
fn colours(main: &Folder<'_>, neutral: V) -> Option<M> {
    let (one, two) = (main.matrix(COLOUR_1), main.matrix(COLOUR_2));
    let (one, two) = (one.or(two)?, two.or(one)?);
    let warm = kelvin(main.n(LAMP_1).unwrap_or(17));
    let cold = kelvin(main.n(LAMP_2).unwrap_or(21));
    let mix = |a: &M, b: &M, t: f64| -> M {
        let k = if (cold - warm).abs() < 1.0 { 0.0 } else { (1.0 / t - 1.0 / warm) / (1.0 / cold - 1.0 / warm) };
        let k = k.clamp(0.0, 1.0);
        std::array::from_fn(|r| std::array::from_fn(|c| a[r][c] * (1.0 - k) + b[r][c] * k))
    };
    // The matrix depends on the light, and the light is only known through the matrix.
    let (mut t, mut white, mut sees) = (5000.0, D50, one);
    for _ in 0..6 {
        sees = mix(&one, &two, t);
        white = on(&back(&sees)?, neutral);
        let sum: f64 = white.iter().sum();
        if !(sum > 1e-6 && white[1] > 1e-6) {
            return None;
        }
        // Temperature of a colour after McCamy.
        let n = (white[0] / sum - 0.332) / (0.1858 - white[1] / sum);
        t = (449.0 * n.powi(3) + 3525.0 * n * n + 6823.3 * n + 5520.33).clamp(2000.0, 12_000.0);
    }
    if let Some(f) = main.matrix(FORWARD_1).or(main.matrix(FORWARD_2)) {
        let f = mix(&f, &main.matrix(FORWARD_2).unwrap_or(f), t);
        return Some(times(&TO_SCREEN, &times(&by_day(D50)?, &f)));
    }
    let white = white.map(|v| v / white[1]);
    let sees = times(&back(&sees)?, &slope(neutral));
    let bright = on(&sees, [1.0; 3])[1];
    Some(times(&TO_SCREEN, &times(&by_day(white)?, &sees.map(|r| r.map(|v| v / bright)))))
}

/// Runs `work` on bands of rows, a few at the same time.
fn in_bands<T: Send>(rows: &mut [T], row: usize, work: impl Fn(usize, &mut [T]) + Sync) {
    let threads = std::thread::available_parallelism().map_or(2, |n| n.get()).min(8);
    let band = (rows.len() / row.max(1)).div_ceil(threads).max(1);
    std::thread::scope(|s| {
        for (i, part) in rows.chunks_mut(band * row).enumerate() {
            let work = &work;
            s.spawn(move || {
                for (y, r) in part.chunks_mut(row).enumerate() {
                    work(i * band + y, r);
                }
            });
        }
    });
}

type Seen = Option<(u32, u32, Vec<f16>)>;

/// The picture of a DNG as light. `None` when it is packed in a way that is not known here.
fn light(t: &Tiff<'_>, main: &Folder<'_>, f: &Folder<'_>, longest: u32) -> Result<Seen, EngineError> {
    let (Some(wide), Some(high)) = (f.n(WIDE), f.n(HIGH)) else { return Err(broken("it has no size")) };
    let each = f.n(SAMPLES).unwrap_or(1);
    let mosaic = f.n(PHOTOMETRIC) == Some(MOSAIC);
    if wide < 16 || high < 16 || wide.saturating_mul(high) > 400_000_000 {
        return Err(broken("its size makes no sense"));
    }
    if (mosaic && each != 1) || (!mosaic && each != 3) {
        return Ok(None);
    }
    // Which colour stands where. Other mosaics than two by two are rare and not known here.
    let pattern: Vec<usize> = f.all(PATTERN).iter().map(|v| *v as usize).collect();
    if mosaic
        && (f.all(PATTERN_SIZE) != [2.0, 2.0] || !matches!(pattern[..], [0 | 2, 1, 1, 0 | 2] | [1, 0 | 2, 0 | 2, 1]))
    {
        return Ok(None);
    }
    let Some(numbers) = samples(t, f, (wide, high), each)? else { return Ok(None) };

    // Black, white and balance.
    let bits = f.n(BITS).unwrap_or(16).clamp(1, 16);
    let table: Vec<f32> = f.all(TABLE).iter().map(|v| *v as f32).collect();
    let blacks = f.all(BLACK);
    let repeat = match f.all(BLACK_SIZE)[..] {
        [r, c] if r >= 1.0 && c >= 1.0 && blacks.len() >= r as usize * c as usize * each => (r as usize, c as usize),
        _ => (1, 1),
    };
    let whites = f.all(WHITE);
    let limit = ((1u32 << bits) - 1) as f64;
    let neutral: V = match main.all(NEUTRAL)[..] {
        [r, g, b] if r > 0.0 && g > 0.0 && b > 0.0 => [r / g, 1.0, b / g],
        _ => match main.all(WHITE_AT)[..] {
            // Seldom: the white is said as a place among the colours.
            [x, y] if y > 0.0 => {
                let white = [x / y, 1.0, (1.0 - x - y) / y];
                let sees = main.matrix(COLOUR_2).or(main.matrix(COLOUR_1)).ok_or_else(|| broken("no colours"))?;
                let n = on(&sees, white);
                [n[0] / n[1], 1.0, n[2] / n[1]]
            }
            _ => [1.0; 3],
        },
    };
    let Some(matrix) = colours(main, neutral) else { return Ok(None) };
    let brighter = 2f64.powf(main.all(BRIGHTER).first().copied().unwrap_or(0.0).clamp(-5.0, 5.0));
    let matrix: [[f32; 3]; 3] = matrix.map(|r| r.map(|v| (v * brighter) as f32));

    let active = match f.all(ACTIVE)[..] {
        [t, l, b, r] if b > t && r > l && b as usize <= high && r as usize <= wide => {
            (l as usize, t as usize, r as usize, b as usize)
        }
        _ => (0, 0, wide, high),
    };
    // A number of the sensor in balanced light: 1 is where the first colour is full. Above that all colours are cut, so that
    // white stays white.
    let value = |x: usize, y: usize, c: usize, plane: usize| -> f32 {
        let raw = numbers[(y * wide + x) * each + plane];
        let v = match table.last() {
            Some(last) => table.get(usize::from(raw)).copied().unwrap_or(*last),
            None => f32::from(raw),
        };
        let (ay, ax) = (y.wrapping_sub(active.1) % repeat.0, x.wrapping_sub(active.0) % repeat.1);
        let black = blacks.get((ay * repeat.1 + ax) * each + plane).or(blacks.first()).copied().unwrap_or(0.0);
        let white = whites.get(plane).or(whites.first()).copied().unwrap_or(limit).max(black + 1.0);
        let v = (f64::from(v) - black) / (white - black) / neutral[c];
        v.clamp(-0.02, 1.0) as f32
    };
    let colour = |v: [f32; 3]| -> [f16; 4] {
        let c = matrix.map(|r| f16::from_f32(r[0] * v[0] + r[1] * v[1] + r[2] * v[2]));
        [c[0], c[1], c[2], f16::ONE]
    };

    // What is meant to be seen.
    let (mut from, mut size) = ((active.0, active.1), (active.2 - active.0, active.3 - active.1));
    if let ([x, y], [w, h]) = (&f.all(CROP_FROM)[..], &f.all(CROP_SIZE)[..]) {
        let (x, y, w, h) = (x.round() as usize, y.round() as usize, *w as usize, *h as usize);
        if w >= 16 && h >= 16 && x + w <= size.0 && y + h <= size.1 {
            (from, size) = ((from.0 + x, from.1 + y), (w, h));
        }
    }
    let first = |x: usize, y: usize| pattern[(y.wrapping_sub(active.1) % 2) * 2 + x.wrapping_sub(active.0) % 2];
    let half = longest > 0 && size.0.max(size.1) / 2 >= longest as usize;

    if !mosaic {
        let step = if half { 2 } else { 1 };
        let out = (size.0 / step, size.1 / step);
        let mut light = vec![[f16::ZERO; 4]; out.0 * out.1];
        in_bands(&mut light, out.0, |y, row| {
            for (x, p) in row.iter_mut().enumerate() {
                let (x, y) = (from.0 + x * step, from.1 + y * step);
                *p = colour(std::array::from_fn(|c| value(x, y, c, c)));
            }
        });
        return Ok(Some((out.0 as u32, out.1 as u32, light.into_flattened())));
    }
    if half {
        // Four numbers of the mosaic are one pixel.
        let out = (size.0 / 2, size.1 / 2);
        let mut light = vec![[f16::ZERO; 4]; out.0 * out.1];
        in_bands(&mut light, out.0, |y, row| {
            for (x, p) in row.iter_mut().enumerate() {
                let (mut sum, mut n) = ([0.0; 3], [0.0f32; 3]);
                for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                    let (x, y) = ((from.0 + x * 2 + dx).min(wide - 1), (from.1 + y * 2 + dy).min(high - 1));
                    let c = first(x, y);
                    sum[c] += value(x, y, c, 0);
                    n[c] += 1.0;
                }
                *p = colour(std::array::from_fn(|c| sum[c] / n[c].max(1.0)));
            }
        });
        return Ok(Some((out.0 as u32, out.1 as u32, light.into_flattened())));
    }
    let mut flat = vec![0.0f32; wide * high];
    in_bands(&mut flat, wide, |y, row| {
        for (x, v) in row.iter_mut().enumerate() {
            *v = value(x, y, first(x, y), 0);
        }
    });
    let mut light = vec![[f16::ZERO; 4]; size.0 * size.1];
    in_bands(&mut light, size.0, |y, row| {
        for (x, p) in row.iter_mut().enumerate() {
            let at = (from.0 + x, from.1 + y);
            *p = colour(guess(&flat, (wide, high), at, &first));
        }
    });
    Ok(Some((size.0 as u32, size.1 as u32, light.into_flattened())))
}

/// All three colours at a place of the mosaic, after Malvar, He and Cutler: a mean of the neighbours, made sharper by what
/// the own colour does there.
fn guess(
    m: &[f32],
    (wide, high): (usize, usize),
    (x, y): (usize, usize),
    first: &impl Fn(usize, usize) -> usize,
) -> [f32; 3] {
    // At an edge the picture is seen in a mirror, which keeps the order of the colours.
    let turn = |v: isize, n: usize| -> usize {
        let n = n as isize;
        (if v < 0 {
            -v
        } else if v >= n {
            2 * n - 2 - v
        } else {
            v
        }) as usize
    };
    let at = |dx: isize, dy: isize| m[turn(y as isize + dy, high) * wide + turn(x as isize + dx, wide)];
    let own = at(0, 0);
    let side = at(-1, 0) + at(1, 0);
    let tall = at(0, -1) + at(0, 1);
    let far_side = at(-2, 0) + at(2, 0);
    let far_tall = at(0, -2) + at(0, 2);
    let corners = at(-1, -1) + at(1, -1) + at(-1, 1) + at(1, 1);
    let here = first(x, y);
    let mut out = [0.0; 3];
    out[here] = own;
    if here == 1 {
        // Green: one colour stands beside it, the other above.
        let beside = first(x + 1, y);
        out[beside] = (5.0 * own + 4.0 * side - corners - far_side + 0.5 * far_tall) / 8.0;
        out[2 - beside] = (5.0 * own + 4.0 * tall - corners - far_tall + 0.5 * far_side) / 8.0;
    } else {
        out[1] = (4.0 * own + 2.0 * (side + tall) - far_side - far_tall) / 8.0;
        out[2 - here] = (6.0 * own + 2.0 * corners - 1.5 * (far_side + far_tall)) / 8.0;
    }
    out.map(|v| v.clamp(0.0, 1.0))
}

/// The numbers of the sensor, `each` for a pixel, row by row. `None` when they are packed in a way that is not known here.
fn samples(
    t: &Tiff<'_>,
    f: &Folder<'_>,
    (wide, high): (usize, usize),
    each: usize,
) -> Result<Option<Vec<u16>>, EngineError> {
    let bits = f.n(BITS).unwrap_or(16);
    let packing = f.n(PACKING).unwrap_or(1);
    if !matches!(packing, 1 | 7) || !matches!(bits, 8..=16) {
        return Ok(None);
    }
    let tiled = f.has(TILES);
    let (part_wide, part_high, ats, sizes) = if tiled {
        (f.n(TILE_WIDE).unwrap_or(0), f.n(TILE_HIGH).unwrap_or(0), f.all(TILES), f.all(TILE_BYTES))
    } else {
        (wide, f.n(ROWS).unwrap_or(high).min(high), f.all(STRIPS), f.all(STRIP_BYTES))
    };
    if part_wide == 0 || part_high == 0 || part_wide > 1 << 17 || part_high > 1 << 17 {
        return Err(broken("its parts have no size"));
    }
    let across = wide.div_ceil(part_wide);
    if ats.len() < across * high.div_ceil(part_high) || sizes.len() < ats.len() {
        return Err(broken("parts are missing"));
    }
    let row = part_wide * each;
    // One part, unpacked.
    let read = |i: usize| -> Result<Option<Vec<u16>>, EngineError> {
        let (at, n) = (ats[i] as usize, sizes[i] as usize);
        let b = t.b.get(at..at.saturating_add(n)).ok_or_else(|| broken("it ends too soon"))?;
        let rows = if tiled { part_high } else { part_high.min(high - i * part_high) };
        if packing == 7 {
            return match ljpeg::unpack(b, row * rows) {
                Ok(v) => Ok(Some(v)),
                // The other kinds of JPEG in a DNG lose detail and need their own way.
                Err(ljpeg::Wrong::Other) => Ok(None),
                Err(ljpeg::Wrong::Broken) => Err(broken("a part of it is damaged")),
            };
        }
        let line = (row * bits).div_ceil(8);
        if b.len() < line * rows {
            return Err(broken("it ends too soon"));
        }
        let mut out = Vec::with_capacity(row * rows);
        for r in b.chunks_exact(line).take(rows) {
            match bits {
                8 => out.extend(r.iter().map(|v| u16::from(*v))),
                16 => out.extend(
                    r.as_chunks::<2>()
                        .0
                        .iter()
                        .map(|v| if t.little { u16::from_le_bytes(*v) } else { u16::from_be_bytes(*v) }),
                ),
                _ => {
                    let (mut hold, mut have) = (0u32, 0);
                    let mut bytes = r.iter();
                    for _ in 0..row {
                        while have < bits {
                            hold = hold << 8 | u32::from(bytes.next().copied().unwrap_or(0));
                            have += 8;
                        }
                        have -= bits;
                        out.push((hold >> have) as u16 & ((1u32 << bits) - 1) as u16);
                    }
                }
            }
        }
        Ok(Some(out))
    };
    let mut all = vec![0u16; wide * high * each];
    let mut outcome = Ok(true);
    // Each thread takes whole rows of parts.
    let threads = std::thread::available_parallelism().map_or(2, |n| n.get()).min(8);
    let band = wide * each * part_high;
    std::thread::scope(|s| {
        let mut queue: Vec<Vec<(usize, &mut [u16])>> = (0..threads).map(|_| Vec::new()).collect();
        for (i, rows) in all.chunks_mut(band).enumerate() {
            queue[i % threads].push((i, rows));
        }
        let working: Vec<_> = (queue.into_iter())
            .map(|mine| {
                let read = &read;
                s.spawn(move || -> Result<bool, EngineError> {
                    for (i, rows) in mine {
                        for a in 0..across {
                            let Some(part) = read(i * across + a)? else { return Ok(false) };
                            let from = a * row;
                            let n = row.min(wide * each - from);
                            for (to, src) in rows.chunks_mut(wide * each).zip(part.chunks(row)) {
                                to[from..from + n].copy_from_slice(&src[..n]);
                            }
                        }
                    }
                    Ok(true)
                })
            })
            .collect();
        for w in working {
            let one = w.join().unwrap_or_else(|_| Err(broken("it makes no sense")));
            if !matches!(one, Ok(true)) && matches!(outcome, Ok(true)) {
                outcome = one;
            }
        }
    });
    Ok(outcome?.then_some(all))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Picture, Pixels, jpeg};

    /// Writes a small TIFF: a list of tags with their numbers, and data that `STRIPS` or `JPEG_AT` point to.
    #[derive(Default)]
    struct Pen(Vec<(u16, u16, Vec<u8>, usize)>);
    impl Pen {
        fn short(mut self, tag: u16, v: &[u16]) -> Self {
            self.0.push((tag, 3, v.iter().flat_map(|v| v.to_le_bytes()).collect(), v.len()));
            self
        }
        fn long(mut self, tag: u16, v: &[u32]) -> Self {
            self.0.push((tag, 4, v.iter().flat_map(|v| v.to_le_bytes()).collect(), v.len()));
            self
        }
        fn bytes(mut self, tag: u16, v: &[u8]) -> Self {
            self.0.push((tag, 1, v.to_vec(), v.len()));
            self
        }
        fn ratio(mut self, tag: u16, v: &[f64]) -> Self {
            let b = |v: &f64| [((v * 10_000.0).round() as i32).to_le_bytes(), 10_000i32.to_le_bytes()].concat();
            self.0.push((tag, 10, v.iter().flat_map(b).collect(), v.len()));
            self
        }
        /// `points` names the tag that says where `data` starts.
        fn write(mut self, points: u16, data: &[u8]) -> Vec<u8> {
            self = self.long(points, &[0]);
            self.0.sort_by_key(|e| e.0);
            let far: usize = self.0.iter().map(|e| if e.2.len() > 4 { e.2.len() } else { 0 }).sum();
            let start = 8 + 2 + self.0.len() * 12 + 4 + far;
            let mut out = b"II*\0\x08\0\0\0".to_vec();
            out.extend((self.0.len() as u16).to_le_bytes());
            let (mut at, mut more) = (start - far, Vec::new());
            for (tag, ty, mut b, n) in self.0 {
                if tag == points {
                    b = (start as u32).to_le_bytes().to_vec();
                }
                out.extend(tag.to_le_bytes());
                out.extend(ty.to_le_bytes());
                out.extend((n as u32).to_le_bytes());
                if b.len() > 4 {
                    out.extend((at as u32).to_le_bytes());
                    at += b.len();
                    more.extend(b);
                } else {
                    b.resize(4, 0);
                    out.extend(b);
                }
            }
            out.extend([0; 4]);
            [out, more, data.to_vec()].concat()
        }
    }

    /// A sensor that sees the colours of the screen, but less of red and blue, as real ones do.
    fn screen_sensor() -> Vec<f64> {
        times(&slope(NEUTRALS), &TO_SCREEN).concat()
    }

    const SIZE: (u16, u16) = (64, 48);
    fn base(bits: u16, packing: u16) -> Pen {
        Pen::default()
            .long(KIND, &[0])
            .short(WIDE, &[SIZE.0])
            .short(HIGH, &[SIZE.1])
            .short(BITS, &[bits])
            .short(PACKING, &[packing])
            .short(PHOTOMETRIC, &[MOSAIC as u16])
            .short(SAMPLES, &[1])
            .short(ROWS, &[SIZE.1])
            .short(PATTERN_SIZE, &[2, 2])
            .bytes(PATTERN, &[0, 1, 1, 2])
            .bytes(DNG_VERSION, &[1, 4, 0, 0])
            .short(LAMP_1, &[21])
            .ratio(COLOUR_1, &screen_sensor())
    }

    /// What the sensor says of a scene, 14 bits with black at 512. Its red and blue see less, as in a real one.
    const NEUTRALS: [f64; 3] = [0.5, 1.0, 0.7];
    fn mosaic(scene: impl Fn(usize, usize) -> [f64; 3]) -> Vec<u16> {
        let (w, h) = (usize::from(SIZE.0), usize::from(SIZE.1));
        (0..w * h)
            .map(|i| {
                let (x, y) = (i % w, i / w);
                let c = [[0, 1], [1, 2]][y % 2][x % 2];
                (512.0 + scene(x, y)[c] * NEUTRALS[c] * (16_383.0 - 512.0)).round() as u16
            })
            .collect()
    }
    fn dng(data: &[u8], packing: u16) -> Vec<u8> {
        base(16, packing)
            .short(BLACK, &[512])
            .short(WHITE, &[16_383])
            .ratio(NEUTRAL, &NEUTRALS)
            .short(0x112, &[6])
            .long(STRIP_BYTES, &[data.len() as u32])
            .write(STRIPS, data)
    }
    fn plain(v: &[u16]) -> Vec<u8> {
        v.iter().flat_map(|v| v.to_le_bytes()).collect()
    }
    fn at(r: &Raw, x: u32, y: u32) -> [f32; 3] {
        let Raw::Light { wide, light, .. } = r else { panic!("light was expected") };
        let i = (y * wide + x) as usize * 4;
        std::array::from_fn(|c| light[i + c].to_f32())
    }
    fn near(a: [f32; 3], b: [f32; 3], by: f32) {
        assert!(a.iter().zip(b).all(|(a, b)| (a - b).abs() < by), "{a:?} is not {b:?}");
    }

    #[test]
    fn a_dng_comes_back_as_the_light_of_its_scene() {
        // Two halves: a grey wall and an orange one.
        let scene = |x: usize, _: usize| if x < 32 { [0.18; 3] } else { [0.6, 0.3, 0.1] };
        let r = open_raw(&dng(&plain(&mosaic(scene)), 1), 0).unwrap().unwrap();
        let Raw::Light { wide, high, exif, .. } = &r else { panic!() };
        assert_eq!((*wide, *high, exif.orientation), (64, 48, Some(6)));
        near(at(&r, 10, 20), [0.18; 3], 0.002);
        near(at(&r, 50, 21), [0.6, 0.3, 0.1], 0.004);
        near(at(&r, 0, 0), [0.18; 3], 0.002);
        near(at(&r, 63, 47), [0.6, 0.3, 0.1], 0.004);
    }

    #[test]
    fn packed_without_loss_is_the_same() {
        let numbers = mosaic(|x, y| [x as f64 / 80.0, y as f64 / 60.0, (x + y) as f64 / 150.0]);
        let one = open_raw(&dng(&plain(&numbers), 1), 0).unwrap().unwrap();
        let two = open_raw(&dng(&ljpeg::tests::pack(&numbers, 32, 48, 2, 1), 7), 0).unwrap().unwrap();
        for (x, y) in [(0, 0), (13, 7), (63, 47), (32, 24)] {
            assert_eq!(at(&one, x, y), at(&two, x, y));
        }
    }

    #[test]
    fn a_small_one_is_half_as_large_and_as_bright() {
        let data = dng(&plain(&mosaic(|_, _| [0.4, 0.2, 0.3])), 1);
        let r = open_raw(&data, 32).unwrap().unwrap();
        let Raw::Light { wide, high, .. } = &r else { panic!() };
        assert_eq!((*wide, *high), (32, 24));
        near(at(&r, 5, 5), [0.4, 0.2, 0.3], 0.003);
    }

    #[test]
    fn white_that_is_too_bright_stays_white() {
        // The green of a lamp is full, red and blue are not.
        let (w, h) = (usize::from(SIZE.0), usize::from(SIZE.1));
        let r = open_raw(&dng(&plain(&vec![16_383; w * h]), 1), 0).unwrap().unwrap();
        near(at(&r, 20, 20), [1.0; 3], 0.002);
    }

    #[test]
    fn twelve_bits_lie_close_together() {
        let numbers: Vec<u16> =
            (0..64 * 48).map(|i| [800, 1600, 1600, 1120][(i / 64 % 2 * 2 + i % 2) as usize]).collect();
        let packed: Vec<u8> = (numbers.as_chunks::<2>().0.iter())
            .flat_map(|[a, b]| [(a >> 4) as u8, (a << 4 | b >> 8) as u8, *b as u8])
            .collect();
        let file =
            base(12, 1).ratio(NEUTRAL, &NEUTRALS).long(STRIP_BYTES, &[packed.len() as u32]).write(STRIPS, &packed);
        let r = open_raw(&file, 0).unwrap().unwrap();
        near(at(&r, 9, 9), [1600.0 / 4095.0; 3], 0.002);
    }

    #[test]
    fn another_kind_of_raw_gives_the_picture_of_the_camera() {
        let p = Picture { wide: 32, high: 24, pixels: Pixels::Eight([200, 90, 40, 255].repeat(32 * 24)) };
        let inside = jpeg(&p, 95, &Exif::default()).unwrap();
        let file = Pen::default().short(0x112, &[8]).long(JPEG_BYTES, &[inside.len() as u32]).write(JPEG_AT, &inside);
        let Some(Raw::Finished(o)) = open_raw(&file, 0).unwrap() else { panic!("a picture was expected") };
        assert_eq!((o.wide, o.high, o.exif.orientation), (32, 24, Some(8)));
        assert!(o.rgba[0].abs_diff(200) < 6 && o.rgba[2].abs_diff(40) < 6);
    }

    #[test]
    fn broken_files_are_errors_and_not_crashes() {
        let whole = dng(&ljpeg::tests::pack(&mosaic(|_, _| [0.3; 3]), 64, 48, 1, 4), 7);
        for n in (0..whole.len()).step_by(37) {
            let _ = open_raw(&whole[..n], 0);
        }
        for i in 8..whole.len().min(700) {
            let mut wild = whole.clone();
            wild[i] ^= 0xFF;
            let _ = open_raw(&wild, 0);
        }
        assert!(open_raw(b"a letter to somebody", 0).unwrap().is_none());
        assert!(open_raw(b"II*\0", 0).unwrap().is_none());
    }
}
