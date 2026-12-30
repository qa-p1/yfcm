//! Files for more than the screen: PNG and TIFF with 16 bits, and the colours of a wider screen.
use yfcm_core::Exif;

use crate::{EngineError, Picture, Pixels};

/// The colours that the numbers of a file mean.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Space {
    #[default]
    Srgb,
    /// The wider screen of phones. A picture holds the same colours in it, only in other numbers.
    DisplayP3,
}

fn fixed(v: f64) -> [u8; 4] {
    ((v * 65_536.0).round() as i32).to_be_bytes()
}

impl Space {
    /// A profile of version 4, made here from the published numbers of the two spaces.
    pub fn profile(self) -> Vec<u8> {
        // Red, green and blue seen under the light of a printing room, as profiles want it.
        let (name, primaries) = match self {
            Self::Srgb => (
                "sRGB of yfcm",
                [
                    [0.436_066, 0.222_488, 0.013_916],
                    [0.385_147, 0.716_873, 0.097_076],
                    [0.143_066, 0.060_608, 0.714_096],
                ],
            ),
            Self::DisplayP3 => (
                "Display P3 of yfcm",
                [
                    [0.515_102, 0.241_182, -0.001_050],
                    [0.291_965, 0.692_236, 0.041_882],
                    [0.157_153, 0.066_582, 0.784_378],
                ],
            ),
        };
        let text = |s: &str| {
            let two: Vec<u8> = s.encode_utf16().flat_map(u16::to_be_bytes).collect();
            [
                b"mluc\0\0\0\0\0\0\0\x01\0\0\0\x0cenUS".as_slice(),
                &(two.len() as u32).to_be_bytes(),
                &28u32.to_be_bytes(),
                &two,
            ]
            .concat()
        };
        let place = |v: [f64; 3]| [b"XYZ \0\0\0\0".as_slice(), &v.map(fixed).concat()].concat();
        // The curve of both screens, as five numbers.
        let curve = [
            b"para\0\0\0\0\0\x03\0\0".as_slice(),
            &[2.4, 1.0 / 1.055, 0.055 / 1.055, 1.0 / 12.92, 0.04045].map(fixed).concat(),
        ]
        .concat();
        // From the light of day to the light of a printing room.
        let adapt =
            [1.047_882, 0.022_919, -0.050_216, 0.029_587, 0.990_479, -0.017_059, -0.009_232, 0.015_076, 0.751_678];
        let parts: Vec<(&[u8; 4], Vec<u8>)> = vec![
            (b"desc", text(name)),
            (b"cprt", text("No rights reserved")),
            (b"wtpt", place([0.964_202, 1.0, 0.824_905])),
            (b"rXYZ", place(primaries[0])),
            (b"gXYZ", place(primaries[1])),
            (b"bXYZ", place(primaries[2])),
            (b"rTRC", curve.clone()),
            (b"gTRC", curve.clone()),
            (b"bTRC", curve),
            (b"chad", [b"sf32\0\0\0\0".as_slice(), &adapt.map(fixed).concat()].concat()),
        ];
        let mut list = (parts.len() as u32).to_be_bytes().to_vec();
        let mut body: Vec<u8> = Vec::new();
        let start = 128 + 4 + parts.len() * 12;
        for (name, data) in &parts {
            list.extend(*name);
            list.extend(((start + body.len()) as u32).to_be_bytes());
            list.extend((data.len() as u32).to_be_bytes());
            body.extend(data);
            body.resize(body.len().next_multiple_of(4), 0);
        }
        let mut head = vec![0u8; 128];
        head[..4].copy_from_slice(&((start + body.len()) as u32).to_be_bytes());
        head[8..12].copy_from_slice(&[4, 0x30, 0, 0]);
        head[12..24].copy_from_slice(b"mntrRGB XYZ ");
        head[24..36].copy_from_slice(&[7, 0xEA, 0, 12, 0, 30, 0, 0, 0, 0, 0, 0]);
        head[36..40].copy_from_slice(b"acsp");
        head[68..80].copy_from_slice(&[0.964_202, 1.0, 0.824_905].map(fixed).concat());
        [head, list, body].concat()
    }
}

/// The same colours in the numbers of another space.
pub fn in_space(mut p: Picture, space: Space) -> Picture {
    if space == Space::Srgb {
        return p;
    }
    const TO_P3: [[f32; 3]; 3] =
        [[0.822_462, 0.177_538, 0.0], [0.033_194, 0.966_806, 0.0], [0.017_083, 0.072_397, 0.910_520]];
    let turn = |c: [f32; 3]| {
        let l = c.map(yfcm_core::colour::to_linear);
        TO_P3.map(|r| yfcm_core::colour::to_srgb(r[0] * l[0] + r[1] * l[1] + r[2] * l[2]).clamp(0.0, 1.0))
    };
    match &mut p.pixels {
        Pixels::Eight(v) => {
            // 33 steps for each colour are enough between which to mix, and many times quicker.
            let table = yfcm_core::Table::of(65, turn);
            v.as_chunks_mut::<4>().0.iter_mut().for_each(|c| {
                let to = table.at([0, 1, 2].map(|i| f32::from(c[i]) / 255.0));
                (0..3).for_each(|i| c[i] = (to[i] * 255.0 + 0.5) as u8);
            });
        }
        Pixels::Deep(v) => v.as_chunks_mut::<4>().0.iter_mut().for_each(|c| {
            let to = turn([0, 1, 2].map(|i| c[i].to_f32()));
            (0..3).for_each(|i| c[i] = half::f16::from_f32(to[i]));
        }),
    }
    p
}

fn sixteen(p: &Picture) -> impl Iterator<Item = u16> + '_ {
    (0..p.high).flat_map(move |y| {
        (0..p.wide).flat_map(move |x| p.at(x, y).map(|v| (v.clamp(0.0, 1.0) * 65_535.0 + 0.5) as u16))
    })
}

/// A PNG, with 16 bits when the picture has more than 8.
pub fn png(p: &Picture, space: Space, exif: Option<&Exif>) -> Result<Vec<u8>, EngineError> {
    let wrong = |e: png::EncodingError| EngineError::Size(e.to_string());
    let mut info = png::Info::with_size(p.wide, p.high);
    info.icc_profile = Some(space.profile().into());
    if let Some(x) = exif {
        // The block of a JPEG begins with a word that a PNG does not want.
        let block = yfcm_core::write_exif(x, (p.wide, p.high));
        info.exif_metadata = Some(block.strip_prefix(b"Exif\0\0").unwrap_or(&block).to_vec().into());
    }
    let (depth, data) = match &p.pixels {
        Pixels::Eight(v) => {
            (png::BitDepth::Eight, v.as_chunks::<4>().0.iter().flat_map(|c| [c[0], c[1], c[2]]).collect())
        }
        Pixels::Deep(_) => (png::BitDepth::Sixteen, sixteen(p).flat_map(u16::to_be_bytes).collect::<Vec<u8>>()),
    };
    info.color_type = png::ColorType::Rgb;
    info.bit_depth = depth;
    let mut out = Vec::new();
    let mut w = png::Encoder::with_info(&mut out, info).map_err(wrong)?.write_header().map_err(wrong)?;
    w.write_image_data(&data).map_err(wrong)?;
    w.finish().map_err(wrong)?;
    Ok(out)
}

/// A TIFF with 16 bits, one strip, nothing packed: every program opens it.
pub fn tiff(p: &Picture, space: Space, exif: Option<&Exif>) -> Vec<u8> {
    const SHORT: u16 = 3;
    const LONG: u16 = 4;
    let icc = space.profile();
    let data = p.wide as usize * p.high as usize * 6;
    let mut out = Vec::with_capacity(data + 2048);
    let entries: u32 = 13 + 5 * u32::from(exif.is_some());
    let after = 8 + 2 + entries * 12 + 4;
    let mut more: Vec<u8> = Vec::new();
    let mut list: Vec<(u16, u16, u32, [u8; 4])> = Vec::new();
    {
        let mut apart = |tag, kind, count: u32, bytes: &[u8]| {
            let at = after + more.len() as u32;
            more.extend(bytes);
            more.resize(more.len().next_multiple_of(2), 0);
            list.push((tag, kind, count, at.to_le_bytes()));
        };
        apart(258, SHORT, 3, &[16, 0, 16, 0, 16, 0]);
        apart(282, 5, 1, &[72, 0, 0, 0, 1, 0, 0, 0]);
        apart(283, 5, 1, &[72, 0, 0, 0, 1, 0, 0, 0]);
        apart(34_675, 7, icc.len() as u32, &icc);
        if let Some(x) = exif {
            let text = |v: &Option<String>| format!("{}\0", v.as_deref().unwrap_or_default().replace('\0', " "));
            for (tag, v) in [(270, &x.note), (271, &x.make), (272, &x.model), (305, &x.software), (306, &x.taken)] {
                let mut t = text(v).into_bytes();
                // Up to four letters stand in the list itself, so shorter ones are filled up.
                t.resize(t.len().max(5), 0);
                apart(tag, 2, t.len() as u32, &t);
            }
        }
    }
    let start = after + more.len() as u32;
    let short = |v: u16| [v.to_le_bytes(), [0, 0]].concat().try_into().unwrap_or_default();
    list.extend([
        (256, LONG, 1, p.wide.to_le_bytes()),
        (257, LONG, 1, p.high.to_le_bytes()),
        (259, SHORT, 1, short(1)),
        (262, SHORT, 1, short(2)),
        (273, LONG, 1, start.to_le_bytes()),
        (274, SHORT, 1, short(1)),
        (277, SHORT, 1, short(3)),
        (278, LONG, 1, p.high.to_le_bytes()),
        (279, LONG, 1, (data as u32).to_le_bytes()),
    ]);
    list.sort_by_key(|e| e.0);
    debug_assert_eq!(list.len() as u32, entries);
    out.extend(b"II*\0\x08\0\0\0");
    out.extend((list.len() as u16).to_le_bytes());
    for (tag, kind, count, value) in list {
        out.extend(tag.to_le_bytes());
        out.extend(kind.to_le_bytes());
        out.extend(count.to_le_bytes());
        out.extend(value);
    }
    out.extend([0; 4]);
    out.extend(more);
    out.extend(sixteen(p).flat_map(u16::to_le_bytes));
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn deep() -> Picture {
        let v = (0..40 * 30).flat_map(|i| [i as f32 / 1200.0, 0.5, 0.123, 1.0].map(half::f16::from_f32)).collect();
        Picture { wide: 40, high: 30, pixels: Pixels::Deep(v) }
    }

    #[test]
    fn profiles_have_their_size_and_their_parts() {
        for s in [Space::Srgb, Space::DisplayP3] {
            let p = s.profile();
            assert_eq!(u32::from_be_bytes([p[0], p[1], p[2], p[3]]) as usize, p.len());
            assert_eq!(&p[36..40], b"acsp");
            for i in 0..10 {
                let e = &p[132 + i * 12..144 + i * 12];
                let n = |i: usize| u32::from_be_bytes([e[i], e[i + 1], e[i + 2], e[i + 3]]) as usize;
                assert!(n(4) + n(8) <= p.len() && n(4) % 4 == 0);
            }
            // Red, green and blue together are white.
            let white: Vec<f64> = (0..3)
                .map(|k| {
                    [3, 4, 5]
                        .iter()
                        .map(|i| {
                            let at = 132 + i * 12;
                            let o =
                                u32::from_be_bytes([p[at + 4], p[at + 5], p[at + 6], p[at + 7]]) as usize + 8 + k * 4;
                            f64::from(i32::from_be_bytes([p[o], p[o + 1], p[o + 2], p[o + 3]])) / 65_536.0
                        })
                        .sum()
                })
                .collect();
            assert!(
                (white[0] - 0.9642).abs() < 0.001
                    && (white[1] - 1.0).abs() < 0.001
                    && (white[2] - 0.8249).abs() < 0.001,
                "{white:?}"
            );
        }
    }

    #[test]
    fn a_png_with_sixteen_bits_comes_back() {
        let p = deep();
        let x = Exif { note: Some("ruby".into()), iso: Some(100), ..Exif::default() };
        let data = png(&p, Space::DisplayP3, Some(&x)).unwrap();
        let mut r = png::Decoder::new(std::io::Cursor::new(&data)).read_info().unwrap();
        let mut raw = vec![0; r.output_buffer_size().unwrap()];
        let info = r.next_frame(&mut raw).unwrap();
        assert_eq!((info.width, info.height, info.bit_depth), (40, 30, png::BitDepth::Sixteen));
        let at = |i: usize| f32::from(u16::from_be_bytes([raw[i * 2], raw[i * 2 + 1]])) / 65_535.0;
        assert!((at(600 * 3) - 0.5).abs() < 0.001 && (at(2) - 0.123).abs() < 0.001);
        assert_eq!(r.info().icc_profile.as_ref().unwrap().as_ref(), Space::DisplayP3.profile());
        assert!(r.info().exif_metadata.is_some());
    }

    #[test]
    fn a_tiff_says_where_its_rows_are() {
        let p = deep();
        let x = Exif { model: Some("yf".into()), ..Exif::default() };
        for exif in [None, Some(&x)] {
            let t = tiff(&p, Space::Srgb, exif);
            assert_eq!(t.len() % 2, 0);
            let at = t.len() - 40 * 30 * 6;
            assert_eq!(u16::from_le_bytes([t[at + 2], t[at + 3]]), 32_768);
            let count = u16::from_le_bytes([t[8], t[9]]) as usize;
            let tag = |i: usize| u16::from_le_bytes([t[10 + i * 12], t[11 + i * 12]]);
            assert!((1..count).all(|i| tag(i) > tag(i - 1)));
            let rows = (0..count).find(|i| tag(*i) == 273).unwrap();
            assert_eq!(u32::from_le_bytes(t[18 + rows * 12..22 + rows * 12].try_into().unwrap()) as usize, at);
        }
    }

    #[test]
    fn a_wider_screen_shows_the_same_colours_with_other_numbers() {
        let one = |c: [f32; 3]| Picture {
            wide: 1,
            high: 1,
            pixels: Pixels::Deep([c[0], c[1], c[2], 1.0].map(half::f16::from_f32).to_vec()),
        };
        let red = in_space(one([1.0, 0.0, 0.0]), Space::DisplayP3).at(0, 0);
        assert!(
            (red[0] - 0.9175).abs() < 0.002 && (red[1] - 0.2003).abs() < 0.002 && (red[2] - 0.1387).abs() < 0.002,
            "{red:?}"
        );
        let grey = in_space(one([0.4; 3]), Space::DisplayP3).at(0, 0);
        assert!(grey.iter().all(|v| (v - 0.4).abs() < 0.001));
        assert_eq!(in_space(one([1.0, 0.0, 0.0]), Space::Srgb), one([1.0, 0.0, 0.0]));
    }
}
