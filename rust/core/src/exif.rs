//! What a camera writes about a photo. Only what yfcm needs is read, and only plain data is written.
use serde::{Deserialize, Serialize};

/// The data of a photo. What is not known is left out.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Exif {
    /// 1 to 8, as in the format: how the picture lies.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub orientation: Option<u16>,
    /// `2026:12:30 20:15:00`, in local time.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub taken: Option<String>,
    /// `+05:30`
    #[serde(skip_serializing_if = "Option::is_none")]
    pub offset: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub make: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub model: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub lens: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub software: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub artist: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub copyright: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
    /// Seconds.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub shutter: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub aperture: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub iso: Option<u32>,
    /// Millimetres, and the same on 35 mm film.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub focal: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub focal35: Option<u16>,
    /// Degrees north and east, and metres.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub place: Option<[f64; 2]>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub height: Option<f64>,
}

const TEXT: u16 = 2;
const SHORT: u16 = 3;
const LONG: u16 = 4;
const RATIO: u16 = 5;

struct Reader<'a> {
    b: &'a [u8],
    little: bool,
}
impl Reader<'_> {
    fn n(&self, at: usize, len: usize) -> Option<u32> {
        let s = self.b.get(at..at.checked_add(len)?)?;
        let add = |n: u32, v: &u8| n << 8 | u32::from(*v);
        Some(if self.little { s.iter().rev().fold(0, add) } else { s.iter().fold(0, add) })
    }
    /// Tag, type, count, and where the value is.
    fn entries(&self, at: usize) -> Vec<(u16, u16, usize, usize)> {
        let count = self.n(at, 2).unwrap_or(0).min(512) as usize;
        (0..count)
            .filter_map(|i| {
                let e = at + 2 + i * 12;
                let (tag, ty, n) = (self.n(e, 2)? as u16, self.n(e + 2, 2)? as u16, self.n(e + 4, 4)? as usize);
                let each = match ty {
                    3 | 8 => 2,
                    4 | 9 | 13 => 4,
                    5 | 10 => 8,
                    _ => 1,
                };
                let at = if n.checked_mul(each)? > 4 { self.n(e + 8, 4)? as usize } else { e + 8 };
                Some((tag, ty, n, at))
            })
            .collect()
    }
    fn text(&self, at: usize, n: usize) -> Option<String> {
        let s = String::from_utf8_lossy(self.b.get(at..at.checked_add(n)?)?).into_owned();
        let s = s.trim_end_matches('\0').trim().to_owned();
        (!s.is_empty()).then_some(s)
    }
    fn ratio(&self, at: usize) -> Option<f64> {
        let (a, b) = (self.n(at, 4)?, self.n(at + 4, 4)?);
        (b != 0).then(|| f64::from(a) / f64::from(b))
    }
    fn whole(&self, ty: u16, at: usize) -> Option<u32> {
        self.n(at, if ty == SHORT { 2 } else { 4 })
    }
}

/// Reads the block that starts with `II` or `MM`. A JPEG has `Exif\0\0` before it, which may be there too.
impl Exif {
    /// Lens, light and time in one line, as people write them under a photo. Empty when nothing is known.
    pub fn light(&self) -> String {
        let mut said = Vec::new();
        if let Some(f) = self.focal35.filter(|f| *f > 0) {
            said.push(format!("{f} mm"));
        }
        if let Some(a) = self.aperture.filter(|a| *a > 0.0) {
            said.push(format!("f{}", (a * 10.0).round() / 10.0));
        }
        if let Some(s) = self.shutter.filter(|s| *s > 0.0) {
            said.push(if s < 0.3 { format!("1/{:.0}", 1.0 / s) } else { format!("{} s", (s * 10.0).round() / 10.0) });
        }
        if let Some(i) = self.iso {
            said.push(format!("ISO {i}"));
        }
        said.join("  ")
    }
}

pub fn read_exif(block: &[u8]) -> Option<Exif> {
    let b = block.strip_prefix(b"Exif\0\0").unwrap_or(block);
    let r = Reader { b, little: b.get(..2)? == b"II" };
    if r.n(2, 2)? != 42 {
        return None;
    }
    let mut x = Exif::default();
    let (mut more, mut gps) = (None, None);
    let mut signs = [1.0; 3];
    let mut place = [None; 2];
    let first = r.entries(r.n(4, 4)? as usize);
    for &(tag, ty, n, at) in &first {
        match tag {
            0x0112 => x.orientation = r.n(at, 2).map(|v| v as u16).filter(|v| (1..=8).contains(v)),
            0x010E => x.note = r.text(at, n),
            0x010F => x.make = r.text(at, n),
            0x0110 => x.model = r.text(at, n),
            0x0131 => x.software = r.text(at, n),
            0x0132 if x.taken.is_none() => x.taken = r.text(at, n),
            0x013B => x.artist = r.text(at, n),
            0x8298 => x.copyright = r.text(at, n),
            0x8769 => more = r.whole(ty, at),
            0x8825 => gps = r.whole(ty, at),
            _ => {}
        }
    }
    for (tag, ty, n, at) in more.map(|a| r.entries(a as usize)).unwrap_or_default() {
        match tag {
            0x829A => x.shutter = r.ratio(at),
            0x829D => x.aperture = r.ratio(at),
            0x8827 => x.iso = r.whole(ty, at),
            0x9003 => x.taken = r.text(at, n).or(x.taken.take()),
            0x9011 => x.offset = r.text(at, n),
            0x920A => x.focal = r.ratio(at),
            0xA405 => x.focal35 = r.n(at, 2).map(|v| v as u16),
            0xA434 => x.lens = r.text(at, n),
            _ => {}
        }
    }
    for (tag, _, n, at) in gps.map(|a| r.entries(a as usize)).unwrap_or_default() {
        let degrees = || Some(r.ratio(at)? + r.ratio(at + 8)? / 60.0 + r.ratio(at + 16)? / 3600.0);
        match tag {
            1 if r.text(at, n).as_deref() == Some("S") => signs[0] = -1.0,
            2 => place[0] = degrees(),
            3 if r.text(at, n).as_deref() == Some("W") => signs[1] = -1.0,
            4 => place[1] = degrees(),
            5 if b.get(at) == Some(&1) => signs[2] = -1.0,
            6 => x.height = r.ratio(at),
            _ => {}
        }
    }
    if let [Some(n), Some(e)] = place {
        x.place = Some([n * signs[0], e * signs[1]]);
    }
    x.height = x.height.map(|h| h * signs[2]);
    Some(x)
}

#[derive(Default)]
struct Folder(Vec<(u16, u16, u32, Vec<u8>)>);
impl Folder {
    fn text(&mut self, tag: u16, v: &Option<String>) {
        if let Some(v) = v {
            let mut b: Vec<u8> = v.bytes().filter(|b| *b != 0).collect();
            b.push(0);
            self.0.push((tag, TEXT, b.len() as u32, b));
        }
    }
    fn short(&mut self, tag: u16, v: u16) {
        self.0.push((tag, SHORT, 1, v.to_le_bytes().to_vec()));
    }
    fn ratios(&mut self, tag: u16, v: &[(u32, u32)]) {
        let b = v.iter().flat_map(|(a, b)| [a.to_le_bytes(), b.to_le_bytes()].concat()).collect();
        self.0.push((tag, RATIO, v.len() as u32, b));
    }
    fn size(&self) -> usize {
        2 + self.0.len() * 12
            + 4
            + self.0.iter().map(|e| if e.3.len() > 4 { e.3.len().next_multiple_of(2) } else { 0 }).sum::<usize>()
    }
    fn write(mut self, out: &mut Vec<u8>) {
        self.0.sort_by_key(|e| e.0);
        let mut far = out.len() + 2 + self.0.len() * 12 + 4;
        let mut data = Vec::new();
        out.extend((self.0.len() as u16).to_le_bytes());
        for (tag, ty, n, mut b) in self.0 {
            out.extend(tag.to_le_bytes());
            out.extend(ty.to_le_bytes());
            out.extend(n.to_le_bytes());
            if b.len() > 4 {
                b.resize(b.len().next_multiple_of(2), 0);
                out.extend((far as u32).to_le_bytes());
                far += b.len();
                data.extend(b);
            } else {
                b.resize(4, 0);
                out.extend(b);
            }
        }
        out.extend([0; 4]);
        out.extend(data);
    }
}

fn ratio(v: f64) -> (u32, u32) {
    if v > 0.0 && v < 0.5 {
        // Shutter times are read as one part of a second.
        let part = (1.0 / v).round();
        if ((1.0 / part) / v - 1.0).abs() < 0.01 {
            return (1, part as u32);
        }
    }
    ((v * 10_000.0).round().clamp(0.0, f64::from(u32::MAX)) as u32, 10_000)
}

/// Writes the block for a file of `size`, with `Exif\0\0` before it.
pub fn write_exif(x: &Exif, size: (u32, u32)) -> Vec<u8> {
    let (mut first, mut more, mut gps) = (Folder::default(), Folder::default(), Folder::default());
    first.short(0x0112, x.orientation.unwrap_or(1));
    for (tag, v) in [
        (0x010E, &x.note),
        (0x010F, &x.make),
        (0x0110, &x.model),
        (0x0131, &x.software),
        (0x0132, &x.taken),
        (0x013B, &x.artist),
        (0x8298, &x.copyright),
    ] {
        first.text(tag, v);
    }
    more.0.push((0x9000, 7, 4, b"0232".to_vec()));
    more.short(0xA001, 1);
    more.0.push((0xA002, LONG, 1, size.0.to_le_bytes().to_vec()));
    more.0.push((0xA003, LONG, 1, size.1.to_le_bytes().to_vec()));
    more.text(0x9003, &x.taken);
    more.text(0x9010, &x.offset);
    more.text(0x9011, &x.offset);
    more.text(0xA434, &x.lens);
    for (tag, v) in [(0x829A, x.shutter), (0x829D, x.aperture), (0x920A, x.focal)] {
        if let Some(v) = v {
            more.ratios(tag, &[ratio(v)]);
        }
    }
    if let Some(iso) = x.iso {
        more.short(0x8827, iso.min(65_535) as u16);
    }
    if let Some(f) = x.focal35 {
        more.short(0xA405, f);
    }
    if let Some([n, e]) = x.place {
        gps.0.push((0, 1, 4, vec![2, 3, 0, 0]));
        for (tag, v, signs) in [(1, n, ["N", "S"]), (3, e, ["E", "W"])] {
            gps.text(tag, &Some(signs[usize::from(v < 0.0)].to_owned()));
            let v = v.abs();
            let (d, m) = (v.floor(), (v.fract() * 60.0).floor());
            let s = ((v - d) * 60.0 - m) * 60.0;
            gps.ratios(tag + 1, &[(d as u32, 1), (m as u32, 1), ((s * 10_000.0).round().max(0.0) as u32, 10_000)]);
        }
        if let Some(h) = x.height {
            gps.0.push((5, 1, 1, vec![u8::from(h < 0.0)]));
            gps.ratios(6, &[((h.abs() * 100.0).round() as u32, 100)]);
        }
    }
    let mut out = b"II*\0\x08\0\0\0".to_vec();
    let pointers = 1 + usize::from(!gps.0.is_empty());
    let after_first = 8 + first.size() + pointers * 12;
    first.0.push((0x8769, LONG, 1, (after_first as u32).to_le_bytes().to_vec()));
    if !gps.0.is_empty() {
        first.0.push((0x8825, LONG, 1, ((after_first + more.size()) as u32).to_le_bytes().to_vec()));
    }
    first.write(&mut out);
    more.write(&mut out);
    if !gps.0.is_empty() {
        gps.write(&mut out);
    }
    [b"Exif\0\0".to_vec(), out].concat()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn data_comes_back_the_same() {
        let x = Exif {
            orientation: Some(6),
            taken: Some("2026:12:30 20:15:00".into()),
            offset: Some("+05:30".into()),
            make: Some("yfcm".into()),
            model: Some("ruby".into()),
            lens: Some("1x, 24 mm".into()),
            copyright: Some("me".into()),
            shutter: Some(1.0 / 125.0),
            aperture: Some(1.78),
            iso: Some(640),
            focal: Some(6.86),
            focal35: Some(24),
            place: Some([-22.7196, 75.8577]),
            height: Some(553.0),
            ..Exif::default()
        };
        let back = read_exif(&write_exif(&x, (4032, 3024))).unwrap();
        let near = |a: Option<f64>, b: Option<f64>| (a.unwrap() - b.unwrap()).abs() < 1e-3;
        assert!(near(back.shutter, x.shutter) && near(back.aperture, x.aperture) && near(back.focal, x.focal));
        let (p, q) = (back.place.unwrap(), x.place.unwrap());
        assert!((p[0] - q[0]).abs() < 1e-6 && (p[1] - q[1]).abs() < 1e-6);
        let rest = |x: &Exif| Exif { shutter: None, aperture: None, focal: None, place: None, ..x.clone() };
        assert_eq!(rest(&back), rest(&x));
    }

    #[test]
    fn a_shutter_time_is_one_part_of_a_second() {
        assert_eq!(ratio(1.0 / 125.0), (1, 125));
        assert_eq!(ratio(2.5), (25_000, 10_000));
    }

    #[test]
    fn broken_data_is_nothing_and_not_a_crash() {
        let whole = write_exif(&Exif { taken: Some("2026:12:30 20:15:00".into()), ..Exif::default() }, (1, 1));
        for n in 0..whole.len() {
            let _ = read_exif(&whole[..n]);
        }
        let mut wild = whole;
        for i in 10..wild.len() {
            wild[i] = 0xFF;
            let _ = read_exif(&wild);
        }
        assert_eq!(read_exif(b"nothing at all"), None);
    }
}
