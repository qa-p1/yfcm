//! Light that yfcm joined by itself, as a file: a DNG with three colours and 16 bits for each. Every program for RAW
//! files opens it, and every camera of yfcm can develop it later.
use yfcm_core::Exif;

use super::raw::TO_SCREEN;
use crate::join::Photo;

const SHORT: u16 = 3;
const LONG: u16 = 4;
const RATIO: u16 = 5;
const SIGNED: u16 = 10;

/// Written into the file, so that the app knows its own light again on systems that read RAW files by themselves.
pub(super) const OURS: &str = "yfcm joined light";

struct List {
    at: u32,
    room: u32,
    rows: Vec<(u16, u16, u32, [u8; 4])>,
    more: Vec<u8>,
}
impl List {
    /// `count` tags that stand at `at`. What does not fit into a tag follows behind the last one.
    fn new(at: u32, count: u32) -> Self {
        Self { at, room: count, rows: Vec::new(), more: Vec::new() }
    }
    fn put(&mut self, tag: u16, kind: u16, count: usize, data: Vec<u8>) {
        let mut own = [0; 4];
        if data.len() <= 4 {
            own[..data.len()].copy_from_slice(&data);
        } else {
            own = (self.at + 2 + self.room * 12 + 4 + self.more.len() as u32).to_le_bytes();
            self.more.extend(data);
            self.more.resize(self.more.len().next_multiple_of(2), 0);
        }
        self.rows.push((tag, kind, count as u32, own));
    }
    fn text(&mut self, tag: u16, v: &str) {
        let v = format!("{}\0", v.replace('\0', " ")).into_bytes();
        self.put(tag, 2, v.len(), v);
    }
    fn short(&mut self, tag: u16, v: &[u16]) {
        self.put(tag, SHORT, v.len(), v.iter().flat_map(|v| v.to_le_bytes()).collect());
    }
    fn long(&mut self, tag: u16, v: u32) {
        self.put(tag, LONG, 1, v.to_le_bytes().into());
    }
    fn ratio(&mut self, tag: u16, kind: u16, v: &[f64], of: i32) {
        let one = |v: &f64| [((v * f64::from(of)).round() as i32).to_le_bytes(), of.to_le_bytes()].concat();
        self.put(tag, kind, v.len(), v.iter().flat_map(one).collect());
    }
    fn len(&self) -> u32 {
        2 + self.room * 12 + 4 + self.more.len() as u32
    }
    fn write(mut self, out: &mut Vec<u8>) {
        debug_assert_eq!(self.rows.len() as u32, self.room);
        self.rows.sort_by_key(|r| r.0);
        out.extend((self.rows.len() as u16).to_le_bytes());
        for (tag, kind, count, own) in self.rows {
            out.extend(tag.to_le_bytes());
            out.extend(kind.to_le_bytes());
            out.extend(count.to_le_bytes());
            out.extend(own);
        }
        out.extend([0; 4]);
        out.extend(self.more);
    }
}

/// `photo` stands upright. The brightest place gets the largest number, so that the dark keeps as many steps as can be.
pub fn light_file(photo: &Photo, exif: &Exif) -> Vec<u8> {
    let light = photo.as_light();
    let cells = light.as_chunks::<4>().0;
    let top = cells.iter().flat_map(|c| &c[..3]).map(|v| v.to_f32()).filter(|v| v.is_finite()).fold(0.0, f32::max);
    // A reader of ours takes five steps to either side.
    let brighter = top.clamp(1.0 / 30.0, 30.0).log2();
    let scale = 65_535.0 / brighter.exp2();

    let own: Vec<(u16, &str)> = [
        (270, exif.note.as_deref()),
        (271, exif.make.as_deref()),
        (272, exif.model.as_deref()),
        (306, exif.taken.as_deref()),
    ]
    .into_iter()
    .filter_map(|(t, v)| Some((t, v?)))
    .collect();
    let mut main = List::new(8, 25 + own.len() as u32);
    for (tag, v) in own {
        main.text(tag, v);
    }
    main.text(305, "yfcm");
    main.long(254, 0);
    main.long(256, photo.wide);
    main.long(257, photo.high);
    main.short(258, &[16; 3]);
    main.short(259, &[1]);
    main.short(262, &[34_892]);
    main.short(274, &[1]);
    main.short(277, &[3]);
    main.long(278, photo.high);
    main.long(279, photo.wide * photo.high * 6);
    main.short(284, &[1]);
    main.ratio(282, RATIO, &[72.0], 1);
    main.ratio(283, RATIO, &[72.0], 1);
    main.put(0xC612, 1, 4, vec![1, 4, 0, 0]);
    main.put(0xC613, 1, 4, vec![1, 1, 0, 0]);
    main.text(0xC614, OURS);
    main.short(0xC61A, &[0; 3]);
    main.short(0xC61D, &[65_535; 3]);
    main.ratio(0xC621, SIGNED, &TO_SCREEN.concat(), 100_000);
    main.ratio(0xC628, RATIO, &[1.0; 3], 1);
    main.ratio(0xC62A, SIGNED, &[f64::from(brighter)], 100_000);
    main.short(0xC65A, &[21]);

    let mut data: Vec<(u16, u16, f64, i32)> = Vec::new();
    let mut add = |tag, kind, v: Option<f64>, of| data.extend(v.map(|v| (tag, kind, v, of)));
    // Thirty minutes and a thousandth of a second both fit.
    add(0x829A, RATIO, exif.shutter, 1_000_000);
    add(0x829D, RATIO, exif.aperture, 100);
    add(0x920A, RATIO, exif.focal, 100);
    add(0x8827, SHORT, exif.iso.map(f64::from), 1);
    add(0xA405, SHORT, exif.focal35.map(f64::from), 1);
    // Both pointers have their size already, so the places behind them are known.
    let taken = exif.taken.is_some();
    main.long(0x8769, 0);
    main.long(273, 0);
    let second = main.at + main.len();
    let mut more = List::new(second, data.len() as u32 + u32::from(taken));
    if let Some(t) = &exif.taken {
        more.text(0x9003, t);
    }
    for (tag, kind, v, of) in data {
        if kind == SHORT {
            more.short(tag, &[v.clamp(0.0, 65_535.0) as u16]);
        } else {
            more.ratio(tag, kind, &[v], of);
        }
    }
    let start = second + more.len();
    for r in &mut main.rows {
        match r.0 {
            0x8769 => r.3 = second.to_le_bytes(),
            273 => r.3 = start.to_le_bytes(),
            _ => {}
        }
    }

    let mut out = Vec::with_capacity(start as usize + cells.len() * 6);
    out.extend(b"II*\0\x08\0\0\0");
    main.write(&mut out);
    more.write(&mut out);
    for c in cells {
        for v in &c[..3] {
            out.extend(((v.to_f32().max(0.0) * scale + 0.5) as u16).to_le_bytes());
        }
    }
    out
}

/// Whether a file is light that yfcm joined.
pub fn is_light_file(data: &[u8]) -> bool {
    data.starts_with(b"II*\0\x08\0\0\0")
        && data[..data.len().min(4096)].windows(OURS.len()).any(|w| w == OURS.as_bytes())
}

#[cfg(test)]
mod tests {
    use half::f16;

    use super::*;
    use crate::{Raw, open_raw};

    #[test]
    fn light_comes_back_with_its_data() {
        let (w, h) = (60u32, 40u32);
        let at = |x: u32, y: u32| [0.0005 * (x + 1) as f32, 0.18, 6.4 * y as f32 / 39.0];
        let light = (0..w * h).flat_map(|i| {
            let [r, g, b] = at(i % w, i / w);
            [r, g, b, 1.0].map(f16::from_f32)
        });
        let p = Photo::light(w, h, light.collect());
        let exif = Exif {
            taken: Some("2026:12:31 20:15:00".into()),
            model: Some("ruby".into()),
            shutter: Some(1800.0),
            iso: Some(64),
            aperture: Some(1.78),
            focal35: Some(24),
            ..Exif::default()
        };
        let file = light_file(&p, &exif);
        assert!(is_light_file(&file) && !is_light_file(b"II*\0\x08\0\0\0"));
        let Some(Raw::Light { wide, high, light, exif: back }) = open_raw(&file, 0).unwrap() else {
            panic!("no light")
        };
        assert_eq!((wide, high), (w, h));
        for (x, y) in [(0, 0), (59, 39), (30, 20), (7, 33)] {
            let c = &light[((y * w + x) * 4) as usize..][..3];
            for (a, b) in c.iter().zip(at(x, y)) {
                assert!((a.to_f32() - b).abs() < 1e-4 + b * 0.002, "{x} {y}: {c:?} not {:?}", at(x, y));
            }
        }
        assert_eq!((back.taken, back.model, back.iso, back.focal35), (exif.taken, exif.model, exif.iso, exif.focal35));
        assert!((back.shutter.unwrap() - 1800.0).abs() < 1e-3 && (back.aperture.unwrap() - 1.78).abs() < 1e-3);
    }
}
