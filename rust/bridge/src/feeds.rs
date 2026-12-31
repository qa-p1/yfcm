//! What a webcam hands over: which of its formats is best, its frames on the way to the live picture, and a frame as an
//! original on the disk. Linux and Windows use it, the code of the system only fetches the frames.
use std::{
    ffi::{CStr, c_char},
    io::ErrorKind,
    path::Path,
};

use yfcm_core::{Exif, write_exif};
use yfcm_engine::{JpegPlane, Matrix, Mix, Picture, Pixels, Plane, jpeg, jpeg_planes, save};

use crate::{
    native::{feed, mix},
    rooms::{hold, room},
};

/// How the numbers of a frame lie in memory.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    /// Brightness, then blue and red beside each other in half size.
    Nv12,
    /// Two pixels in four bytes: Y U Y V.
    Yuyv,
    Jpeg,
    /// U Y V Y
    Uyvy,
}
impl Kind {
    fn of(n: u32) -> Option<Self> {
        [Self::Nv12, Self::Yuyv, Self::Jpeg, Self::Uyvy].get(n as usize).copied()
    }
}

/// One thing that a camera can do. `fps` 0 is not known.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Format {
    pub kind: u32,
    pub wide: u32,
    pub high: u32,
    pub fps: u32,
}

/// The place of the best format, for the live picture or for a photo.
pub fn best(all: &[Format], photo: bool) -> Option<usize> {
    let worth = |f: &Format| {
        let area = u64::from(f.wide) * u64::from(f.high);
        // Without packing the picture is better and costs less. Few cameras have that in large sizes.
        let plain = match Kind::of(f.kind) {
            Some(Kind::Nv12) => 3,
            Some(Kind::Yuyv | Kind::Uyvy) => 2,
            _ => 1,
        };
        if photo {
            return (0, area, plain, f.fps.min(60));
        }
        let fps = if f.fps == 0 { 30 } else { f.fps };
        // First it has to move well, then it should be sharp. More than a screen shows only makes the machine warm.
        let quick = if fps >= 24 { 3 } else { u32::from(fps >= 14) + u32::from(fps >= 9) };
        let fits = f.wide <= 2048 && f.high <= 1536;
        (quick * 2 + u32::from(fits), if fits { area } else { u64::MAX - area }, plain, fps.min(60))
    };
    (all.iter().enumerate())
        .filter(|(_, f)| Kind::of(f.kind).is_some() && f.wide >= 160 && f.high >= 120)
        .max_by_key(|(i, f)| (worth(f), std::cmp::Reverse(*i)))
        .map(|(i, _)| i)
}

/// Brightness and colour as the engine takes them.
#[derive(Debug, Default)]
pub struct Planes2 {
    pub y: Vec<u8>,
    pub c: Vec<u8>,
}

/// Four bytes for two pixels: `y` and `c` say where in them brightness and colour begin.
fn split(data: &[u8], line: usize, (wide, high): (usize, usize), (y, c): (usize, usize), out: &mut Planes2) -> bool {
    let (pairs, row) = (wide / 2, wide / 2 * 4);
    if pairs == 0 || high == 0 || line < row || data.len() < line * (high - 1) + row {
        return false;
    }
    out.y.resize(pairs * 2 * high, 0);
    out.c.resize(pairs * 2 * high.div_ceil(2), 0);
    for (i, to) in out.y.chunks_exact_mut(pairs * 2).enumerate() {
        let from = data[i * line..][..row].as_chunks::<4>().0;
        for (to, from) in to.as_chunks_mut::<2>().0.iter_mut().zip(from) {
            *to = [from[y], from[y + 2]];
        }
    }
    for (i, to) in out.c.chunks_exact_mut(pairs * 2).enumerate() {
        // Colour has all rows here and half of them there: the mean of two.
        let one = data[i * 2 * line..][..row].as_chunks::<4>().0;
        let two = data[(i * 2 + 1).min(high - 1) * line..][..row].as_chunks::<4>().0;
        for ((to, a), b) in to.as_chunks_mut::<2>().0.iter_mut().zip(one).zip(two) {
            let mean = |i: usize| ((u16::from(a[i]) + u16::from(b[i])).div_ceil(2)) as u8;
            *to = [mean(c), mean(c + 2)];
        }
    }
    true
}

/// From the parts of a JPEG to brightness without space, and colour in half size.
fn join(parts: &[JpegPlane], (wide, high): (usize, usize), out: &mut Planes2) -> bool {
    let half = (wide.div_ceil(2), high.div_ceil(2));
    let row = |p: &JpegPlane, y: usize| y.min(p.high - 1) * p.line;
    if parts[0].wide != wide || parts[0].high != high {
        return false;
    }
    out.y.resize(wide * high, 0);
    for (y, to) in out.y.chunks_exact_mut(wide).enumerate() {
        to.copy_from_slice(&parts[0].data[row(&parts[0], y)..][..wide]);
    }
    // A grey picture has no colour.
    out.c.clear();
    out.c.resize(half.0 * 2 * half.1, 128);
    for (i, p) in parts.iter().enumerate().skip(1) {
        // In a file colour may have the full width, the full height, both, or less than half.
        let (dx, dy) = (p.wide as f32 / half.0 as f32, p.high as f32 / half.1 as f32);
        let (full_w, full_h) = (p.wide > half.0, p.high > half.1);
        for (y, to) in out.c.chunks_exact_mut(half.0 * 2).enumerate() {
            let at = if full_h { y * 2 } else { (y as f32 * dy) as usize };
            let one = &p.data[row(p, at)..][..p.wide];
            let two = &p.data[row(p, at + usize::from(full_h))..][..p.wide];
            for (x, to) in to.as_chunks_mut::<2>().0.iter_mut().enumerate() {
                let a = if full_w { x * 2 } else { (x as f32 * dx) as usize }.min(p.wide - 1);
                let b = (a + usize::from(full_w)).min(p.wide - 1);
                let sum = u16::from(one[a]) + u16::from(one[b]) + u16::from(two[a]) + u16::from(two[b]);
                to[i - 1] = ((sum + 2) / 4) as u8;
            }
        }
    }
    true
}

/// A frame in the order of the engine: its size and its planes, or nothing when the frame is damaged.
pub fn ready<'a>(
    kind: Kind,
    (wide, high): (u32, u32),
    data: &'a [u8],
    line: u32,
    kept: &'a mut Planes2,
) -> Option<((u32, u32), [Plane<'a>; 2])> {
    let (w, h) = (wide as usize, high as usize);
    if w < 2 || h < 2 {
        return None;
    }
    let size = match kind {
        Kind::Nv12 => {
            let line = if line == 0 { w } else { line as usize };
            let pairs = w.div_ceil(2) * 2;
            if line < pairs || data.len() < line * (h + h.div_ceil(2) - 1) + pairs {
                return None;
            }
            let line32 = line as u32;
            let (y, c) = data.split_at(line * h);
            return Some(((wide, high), [Plane { data: y, line: line32 }, Plane { data: c, line: line32 }]));
        }
        Kind::Yuyv | Kind::Uyvy => {
            let line = if line == 0 { w * 2 } else { line as usize };
            let order = if kind == Kind::Yuyv { (0, 1) } else { (1, 0) };
            split(data, line, (w, h), order, kept).then_some((wide / 2 * 2, high))?
        }
        Kind::Jpeg => {
            let (wide, high, parts) = jpeg_planes(data)?;
            join(&parts, (wide as usize, high as usize), kept).then_some((wide, high))?
        }
    };
    Some((size, [Plane { data: &kept.y, line: size.0 }, Plane { data: &kept.c, line: size.0.div_ceil(2) * 2 }]))
}

/// Four bytes for each pixel, for files. The colour of neighbours flows into each other, as the card does it.
fn screen((wide, high): (u32, u32), [y, c]: [Plane<'_>; 2], mix: Mix) -> Vec<u8> {
    let (r_v, g_u, g_v, b_u) = match mix.matrix {
        Matrix::Bt601 => (1.402, -0.344_136, -0.714_136, 1.772),
        Matrix::Bt709 => (1.5748, -0.187_324, -0.468_124, 1.8556),
        Matrix::Bt2020 => (1.4746, -0.164_553, -0.571_353, 1.8814),
    };
    let (black, light, colour) = if mix.full { (0.0, 1.0, 1.0) } else { (16.0, 255.0 / 219.0, 255.0 / 224.0) };
    let (w, h) = (wide as usize, high as usize);
    let half = (w.div_ceil(2), h.div_ceil(2));
    let mut out = vec![255; w * h * 4];
    for (row, to) in out.chunks_exact_mut(w * 4).enumerate() {
        let ys = &y.data[row * y.line as usize..][..w];
        // The row of colour that is nearest, and the one on the other side.
        let near = row / 2;
        let other = if row % 2 == 0 { near.saturating_sub(1) } else { (near + 1).min(half.1 - 1) };
        let line = |r: usize| &c.data[r * c.line as usize..][..half.0 * 2];
        let (near, other) = (line(near), line(other));
        for (x, to) in to.as_chunks_mut::<4>().0.iter_mut().enumerate() {
            let at = x / 2;
            // Colour stands on the left pixel of each pair.
            let next = if x % 2 == 0 { at } else { (at + 1).min(half.0 - 1) };
            let mean = |i: usize| {
                let two = |l: &[u8]| f32::from(l[at * 2 + i]) + f32::from(l[next * 2 + i]);
                ((two(near) * 3.0 + two(other)) / 8.0 - 128.0) * colour
            };
            let (l, u, v) = ((f32::from(ys[x]) - black) * light, mean(0), mean(1));
            let byte = |v: f32| (v + 0.5).clamp(0.0, 255.0) as u8;
            *to = [byte(l + r_v * v), byte(l + g_u * u + g_v * v), byte(l + b_u * u), 255];
        }
    }
    out
}

/// The tables that a JPEG may leave out when it is a frame of a film. Files must have them.
const TABLES: &[u8] = &[
    0xFF, 0xC4, 0x01, 0xA2, 0x00, 0x00, 0x01, 0x05, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x01, 0x00, 0x03, 0x01, 0x01,
    0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06,
    0x07, 0x08, 0x09, 0x0A, 0x0B, 0x10, 0x00, 0x02, 0x01, 0x03, 0x03, 0x02, 0x04, 0x03, 0x05, 0x05, 0x04, 0x04, 0x00,
    0x00, 0x01, 0x7D, 0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07,
    0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xA1, 0x08, 0x23, 0x42, 0xB1, 0xC1, 0x15, 0x52, 0xD1, 0xF0, 0x24, 0x33, 0x62,
    0x72, 0x82, 0x09, 0x0A, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x25, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x34, 0x35, 0x36, 0x37,
    0x38, 0x39, 0x3A, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5A,
    0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6A, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7A, 0x83, 0x84, 0x85,
    0x86, 0x87, 0x88, 0x89, 0x8A, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9A, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6,
    0xA7, 0xA8, 0xA9, 0xAA, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7,
    0xC8, 0xC9, 0xCA, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA, 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7,
    0xE8, 0xE9, 0xEA, 0xF1, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8, 0xF9, 0xFA, 0x11, 0x00, 0x02, 0x01, 0x02, 0x04,
    0x04, 0x03, 0x04, 0x07, 0x05, 0x04, 0x04, 0x00, 0x01, 0x02, 0x77, 0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21,
    0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71, 0x13, 0x22, 0x32, 0x81, 0x08, 0x14, 0x42, 0x91, 0xA1, 0xB1, 0xC1,
    0x09, 0x23, 0x33, 0x52, 0xF0, 0x15, 0x62, 0x72, 0xD1, 0x0A, 0x16, 0x24, 0x34, 0xE1, 0x25, 0xF1, 0x17, 0x18, 0x19,
    0x1A, 0x26, 0x27, 0x28, 0x29, 0x2A, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49,
    0x4A, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5A, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6A, 0x73, 0x74,
    0x75, 0x76, 0x77, 0x78, 0x79, 0x7A, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89, 0x8A, 0x92, 0x93, 0x94, 0x95,
    0x96, 0x97, 0x98, 0x99, 0x9A, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xB2, 0xB3, 0xB4, 0xB5, 0xB6,
    0xB7, 0xB8, 0xB9, 0xBA, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9, 0xCA, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7,
    0xD8, 0xD9, 0xDA, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8,
    0xF9, 0xFA,
];

/// The JPEG of a camera as a file: nothing in the picture is packed again, only its data and tables come in front.
/// `None` when it is damaged.
pub fn as_file(frame: &[u8], exif: &Exif) -> Option<Vec<u8>> {
    if !frame.starts_with(&[0xFF, 0xD8]) {
        return None;
    }
    let (mut at, mut size, mut tables, mut old) = (2, None, false, Vec::new());
    loop {
        let (&mark, &word) = (frame.get(at)?, frame.get(at + 1)?);
        if mark != 0xFF {
            return None;
        }
        if word == 0xFF {
            at += 1;
            continue;
        }
        let len = usize::from(*frame.get(at + 2)?) << 8 | usize::from(*frame.get(at + 3)?);
        match word {
            0xC4 => tables = true,
            0xC0..=0xC2 => {
                let n = |i: usize| Some(u32::from(*frame.get(i)?) << 8 | u32::from(*frame.get(i + 1)?));
                size = Some((n(at + 7)?, n(at + 5)?));
            }
            // What the camera says itself would stand beside ours.
            0xE1 => old.push((at, at + 2 + len)),
            0xDA => break,
            _ => {}
        }
        at += 2 + len.max(2);
    }
    let block = write_exif(exif, size?);
    let mut out = Vec::with_capacity(frame.len() + block.len() + TABLES.len() + 8);
    out.extend([0xFF, 0xD8, 0xFF, 0xE1]);
    out.extend((block.len() as u16 + 2).to_be_bytes());
    out.extend(block);
    if !tables {
        out.extend(TABLES);
    }
    let mut from = 2;
    for (a, b) in old {
        out.extend(&frame[from..a]);
        from = b;
    }
    out.extend(frame.get(from..)?);
    // Some cameras fill the frame up with zeros, and some forget the end.
    let end = out.iter().rposition(|b| *b != 0)?;
    out.truncate(end + 1);
    if !out.ends_with(&[0xFF, 0xD9]) {
        out.extend([0xFF, 0xD9]);
    }
    Some(out)
}

#[derive(Debug, PartialEq)]
pub enum NotSaved {
    Damaged,
    Full,
    Failed,
}

/// Writes a frame as an original.
pub fn keep(frame: &Webframe<'_>, path: &Path, exif: &Exif) -> Result<(), NotSaved> {
    let mut kept = Planes2::default();
    let (size, planes) = ready(frame.kind, frame.size, frame.data, frame.line, &mut kept).ok_or(NotSaved::Damaged)?;
    let file = if frame.kind == Kind::Jpeg {
        as_file(frame.data, exif).ok_or(NotSaved::Damaged)?
    } else {
        let picture = Picture { wide: size.0, high: size.1, pixels: Pixels::Eight(screen(size, planes, frame.mix)) };
        jpeg(&picture, 97, exif).map_err(|_| NotSaved::Failed)?
    };
    save(path, &file).map_err(|e| match e.kind() {
        ErrorKind::StorageFull | ErrorKind::QuotaExceeded => NotSaved::Full,
        _ => NotSaved::Failed,
    })
}

/// A frame as the camera gave it.
pub struct Webframe<'a> {
    pub kind: Kind,
    pub size: (u32, u32),
    pub data: &'a [u8],
    /// Bytes from row to row, or 0 when there is no space between them.
    pub line: u32,
    pub mix: Mix,
}

// ---- the C side ----

/// # Safety
/// `all` must point to `n` formats.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_best_format(all: *const Format, n: usize, photo: bool) -> i32 {
    if all.is_null() || n == 0 {
        return -1;
    }
    // SAFETY: the caller gives that many.
    best(unsafe { std::slice::from_raw_parts(all, n) }, photo).map_or(-1, |i| i as i32)
}

/// Draws a frame of a webcam. Returns 1 when it was drawn, 0 when it was left out, -1 when it was damaged.
///
/// # Safety
/// `data` must hold `bytes` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_live_frame(
    live: u32,
    kind: u32,
    wide: u32,
    high: u32,
    data: *const u8,
    bytes: usize,
    line: u32,
    matrix: u8,
    full: bool,
) -> i32 {
    let (Some(r), Some(kind)) = (room(live), Kind::of(kind)) else { return -1 };
    if data.is_null() {
        return -1;
    }
    // SAFETY: the caller gives that many bytes, and they are only read during this call.
    let data = unsafe { std::slice::from_raw_parts(data, bytes) };
    let mut kept = hold(&r.frame);
    let Some((size, planes)) = ready(kind, (wide, high), data, line, &mut kept) else { return -1 };
    feed(&r, size, planes, mix(matrix, full, false))
}

/// Writes a frame of a webcam as the original of a shot. Returns 1 when it is on the disk, -2 when the disk is full, -1 when it
/// did not work.
///
/// # Safety
/// `data` must hold `bytes` bytes. The texts must end with a zero.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_frame_save(
    kind: u32,
    wide: u32,
    high: u32,
    data: *const u8,
    bytes: usize,
    line: u32,
    matrix: u8,
    full: bool,
    path: *const c_char,
    taken: *const c_char,
    model: *const c_char,
) -> i32 {
    let Some(kind) = Kind::of(kind) else { return -1 };
    if data.is_null() || path.is_null() || taken.is_null() || model.is_null() {
        return -1;
    }
    // SAFETY: the caller gives texts that end with a zero.
    let text = |p: *const c_char| unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned();
    // SAFETY: the caller gives that many bytes, and they are only read during this call.
    let data = unsafe { std::slice::from_raw_parts(data, bytes) };
    let exif = Exif { taken: Some(text(taken)), model: Some(text(model)), ..Exif::default() };
    let frame = Webframe { kind, size: (wide, high), data, line, mix: mix(matrix, full, false) };
    match keep(&frame, Path::new(&text(path)), &exif) {
        Ok(()) => 1,
        Err(NotSaved::Full) => -2,
        Err(_) => -1,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use yfcm_engine::open_photo;

    const fn f(kind: u32, wide: u32, high: u32, fps: u32) -> Format {
        Format { kind, wide, high, fps }
    }

    #[test]
    fn a_usual_webcam_runs_in_full_size() {
        // Plain pictures only crawl in large sizes, packed ones run.
        let all =
            [f(1, 640, 480, 30), f(1, 1920, 1080, 5), f(2, 640, 480, 30), f(2, 1280, 720, 30), f(2, 1920, 1080, 30)];
        assert_eq!(best(&all, false), Some(4));
        assert_eq!(best(&all, true), Some(1), "a photo has time and wants no packing");
    }

    #[test]
    fn a_very_sharp_one_is_not_shown_larger_than_a_screen() {
        let all = [f(2, 3840, 2160, 30), f(2, 1920, 1080, 60), f(0, 1920, 1080, 60), f(0, 1280, 720, 60)];
        assert_eq!(best(&all, false), Some(2));
        assert_eq!(best(&all, true), Some(0));
        assert_eq!(best(&all[..1], false), Some(0), "better large than nothing");
    }

    #[test]
    fn slow_and_strange_ones() {
        assert_eq!(best(&[f(1, 640, 480, 15), f(1, 1600, 1200, 5)], false), Some(0));
        assert_eq!(best(&[f(1, 640, 480, 0)], false), Some(0), "nobody said how quick it is");
        assert_eq!(best(&[f(9, 640, 480, 30), f(1, 32, 24, 30)], false), None);
        assert_eq!(best(&[], true), None);
    }

    /// 4 by 2 pixels.
    const YUYV: [u8; 20] = [10, 100, 11, 200, 12, 102, 13, 202, 0, 0, 20, 110, 21, 210, 22, 112, 23, 212, 0, 0];

    #[test]
    fn two_pixels_in_four_bytes_are_taken_apart() {
        let mut kept = Planes2::default();
        let (size, [y, c]) = ready(Kind::Yuyv, (4, 2), &YUYV, 10, &mut kept).unwrap();
        assert_eq!((size, y.line, c.line), ((4, 2), 4, 4));
        assert_eq!(y.data, [10, 11, 12, 13, 20, 21, 22, 23]);
        assert_eq!(c.data, [105, 205, 107, 207]);

        let other: Vec<u8> = YUYV.as_chunks::<2>().0.iter().flat_map(|p| [p[1], p[0]]).collect();
        let mut kept = Planes2::default();
        let (_, [y, c]) = ready(Kind::Uyvy, (4, 2), &other, 10, &mut kept).unwrap();
        assert_eq!((y.data, c.data), (&[10, 11, 12, 13, 20, 21, 22, 23][..], &[105, 205, 107, 207][..]));
    }

    #[test]
    fn frames_that_are_too_short_are_nothing() {
        let mut kept = Planes2::default();
        for n in 0..18 {
            assert!(ready(Kind::Yuyv, (4, 2), &YUYV[..n], 10, &mut kept).is_none());
        }
        assert!(ready(Kind::Yuyv, (4, 2), &YUYV[..18], 10, &mut kept).is_some());
        assert!(ready(Kind::Nv12, (4, 2), &[0; 11], 0, &mut kept).is_none());
        assert!(ready(Kind::Nv12, (4, 2), &[0; 12], 0, &mut kept).is_some());
        assert!(ready(Kind::Jpeg, (4, 2), &[0xFF, 0xD8, 1, 2], 0, &mut kept).is_none());
    }

    fn painted() -> Picture {
        let rgba = (0..64u32 * 48)
            .flat_map(|i| if i % 64 < 32 { [200, 40, 30, 255] } else { [30, 90, (i / 64 * 5) as u8, 255] })
            .collect();
        Picture { wide: 64, high: 48, pixels: Pixels::Eight(rgba) }
    }
    fn near(a: &[u8], b: &[u8], by: u8) -> bool {
        a[..3].iter().zip(b).all(|(a, b)| a.abs_diff(*b) <= by)
    }

    #[test]
    fn a_packed_frame_has_the_colours_of_its_picture() {
        let p = painted();
        let data = jpeg(&p, 95, &Exif::default()).unwrap();
        let mut kept = Planes2::default();
        let (size, planes) = ready(Kind::Jpeg, (32, 24), &data, 0, &mut kept).unwrap_or_else(|| panic!("nothing"));
        assert_eq!(size, (64, 48), "the size is the one in the file");
        let mix = Mix { matrix: Matrix::Bt601, full: true, log: false };
        let back = screen(size, planes, mix);
        assert!(near(&back[(20 * 64 + 10) * 4..], &[200, 40, 30], 5));
        assert!(near(&back[(20 * 64 + 50) * 4..], &[30, 90, 100], 5));
    }

    #[test]
    fn a_frame_without_its_tables_becomes_a_whole_file() {
        let data = jpeg(&painted(), 90, &Exif { note: Some("old".into()), ..Exif::default() }).unwrap();
        // Take the tables out, as cameras do.
        let mut bare = data[..2].to_vec();
        let mut at = 2;
        while data[at + 1] != 0xDA {
            let len = usize::from(data[at + 2]) << 8 | usize::from(data[at + 3]);
            if data[at + 1] != 0xC4 {
                bare.extend(&data[at..at + 2 + len]);
            }
            at += 2 + len;
        }
        bare.extend(&data[at..]);
        bare.extend([0; 500]);
        let exif = Exif { model: Some("webcam".into()), ..Exif::default() };
        let file = as_file(&bare, &exif).unwrap();
        assert!(file.ends_with(&[0xFF, 0xD9]) && file.windows(4).any(|w| w == [0xFF, 0xC4, 0x01, 0xA2]));
        let (a, b) = (open_photo(&data).unwrap().unwrap(), open_photo(&file).unwrap().unwrap());
        assert_eq!(a.rgba, b.rgba);
        assert_eq!((b.exif.model.as_deref(), b.exif.note), (Some("webcam"), None));
        for n in 0..bare.len() {
            let _ = as_file(&bare[..n], &exif);
        }
    }

    #[test]
    fn a_plain_frame_is_kept_with_its_colours() {
        // Red in the small range of films, BT.709.
        let (w, h) = (16u32, 8u32);
        let data = [&[63u8; 16 * 8][..], &[102, 240].repeat(8 * 4)[..]].concat();
        let path = std::env::temp_dir().join(format!("yfcm-frame-{}.jpg", std::process::id()));
        let frame = Webframe {
            kind: Kind::Nv12,
            size: (w, h),
            data: &data,
            line: 0,
            mix: Mix { matrix: Matrix::Bt709, full: false, log: false },
        };
        let exif = Exif { taken: Some("2026:12:30 20:15:00".into()), ..Exif::default() };
        keep(&frame, &path, &exif).unwrap();
        let back = open_photo(&std::fs::read(&path).unwrap()).unwrap().unwrap();
        std::fs::remove_file(&path).unwrap();
        assert_eq!((back.wide, back.high, back.exif.taken), (16, 8, exif.taken));
        assert!(near(&back.rgba, &[255, 0, 0], 4), "{:?}", &back.rgba[..4]);
    }
}
