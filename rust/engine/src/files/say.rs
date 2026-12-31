//! Changes what a JPEG says about itself without touching the picture: not one pixel is packed anew.
use yfcm_core::{Exif, read_exif, write_exif};

use super::jpeg_size;

/// The same JPEG with another place, or without any data. `place` in world degrees goes in when it is given. Without
/// `data` only how the picture lies and its colours stay. `None` when it is no JPEG.
pub fn say(jpeg: &[u8], data: bool, place: Option<[f64; 2]>) -> Option<Vec<u8>> {
    let size = jpeg_size(jpeg)?;
    // Each with whether it may say a place too.
    let mut parts: Vec<(&[u8], bool)> = Vec::new();
    let mut exif = Exif::default();
    let mut at = 2;
    // Segments stand one after the other until the picture itself begins.
    let rest = loop {
        let head = jpeg.get(at..at + 4)?;
        if head[0] != 0xFF {
            return None;
        }
        let kind = head[1];
        // Filling between two segments.
        if kind == 0xFF {
            at += 1;
            continue;
        }
        if kind == 0xDA || !(0xC0..=0xFE).contains(&kind) {
            break jpeg.get(at..)?;
        }
        let end = at + 2 + usize::from(u16::from_be_bytes([head[2], head[3]]));
        let part = jpeg.get(at..end)?;
        let body = &part[4..];
        match kind {
            0xE1 if body.starts_with(b"Exif\0\0") => exif = read_exif(body).unwrap_or_default(),
            0xE1 | 0xE3..=0xED | 0xEF | 0xFE => parts.push((part, true)),
            // JFIF, colours, Adobe, tables and sizes.
            _ => parts.push((part, false)),
        }
        at = end;
    };
    // XMP and the like stay only when everything may stay and no place has changed.
    let says_place = |p: &[u8]| p.windows(3).any(|w| w.eq_ignore_ascii_case(b"gps"));
    let more = data && place.is_none() && exif.place.is_none();
    let parts: Vec<&[u8]> = parts.into_iter().filter(|(p, m)| !m || (more && !says_place(p))).map(|p| p.0).collect();
    let exif = if data {
        Exif { place, height: exif.height.filter(|_| place.is_some() && place == exif.place), ..exif }
    } else {
        Exif { place, orientation: exif.orientation, ..Exif::default() }
    };
    let block = write_exif(&exif, size);
    let long = u16::try_from(block.len() + 2).ok()?;
    let mut out = Vec::with_capacity(jpeg.len() + block.len());
    out.extend([0xFF, 0xD8]);
    // JFIF comes first when it is there.
    let first = usize::from(parts.first().is_some_and(|p| p[1] == 0xE0));
    parts[..first].iter().for_each(|p| out.extend(*p));
    out.extend([0xFF, 0xE1]);
    out.extend(long.to_be_bytes());
    out.extend(block);
    parts[first..].iter().for_each(|p| out.extend(*p));
    out.extend(rest);
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Picture, Pixels, Space, files::jpeg_in, open_photo};

    fn photo(place: Option<[f64; 2]>) -> Vec<u8> {
        let p = Picture {
            wide: 48,
            high: 32,
            pixels: Pixels::Eight((0..48u32 * 32).flat_map(|i| [i as u8, (i / 48 * 7) as u8, 90, 255]).collect()),
        };
        let exif = Exif {
            orientation: Some(6),
            taken: Some("2026:12:30 20:15:00".into()),
            model: Some("ruby".into()),
            iso: Some(400),
            place,
            height: place.map(|_| 550.0),
            ..Exif::default()
        };
        jpeg_in(&p, 90, Some(&exif), Space::DisplayP3).unwrap()
    }

    #[test]
    fn a_place_goes_in_and_out_and_the_picture_stays() {
        let first = photo(None);
        let there = say(&first, true, Some([22.7196, 75.8577])).unwrap();
        let (a, b) = (open_photo(&first).unwrap().unwrap(), open_photo(&there).unwrap().unwrap());
        assert_eq!(a.rgba, b.rgba);
        let at = b.exif.place.unwrap();
        assert!((at[0] - 22.7196).abs() < 1e-5 && (at[1] - 75.8577).abs() < 1e-5);
        assert_eq!((b.exif.iso, b.exif.orientation, b.exif.model.as_deref()), (Some(400), Some(6), Some("ruby")));
        // The colours of the screen stay with it.
        assert!(there.windows(11).any(|w| w == b"ICC_PROFILE"));
        let gone = open_photo(&say(&there, true, None).unwrap()).unwrap().unwrap();
        assert_eq!((gone.exif.place, gone.exif.height, gone.exif.iso), (None, None, Some(400)));
    }

    #[test]
    fn without_data_only_how_it_lies_is_left() {
        let bare = say(&photo(Some([1.0, 2.0])), false, None).unwrap();
        let back = open_photo(&bare).unwrap().unwrap();
        assert_eq!(back.exif, Exif { orientation: Some(6), ..Exif::default() });
        for word in [&b"ruby"[..], b"2026:12:30", b"GPS"] {
            assert!(!bare.windows(word.len()).any(|w| w == word));
        }
    }

    #[test]
    fn what_another_program_wrote_goes_with_the_place() {
        let mut one = photo(Some([1.0, 2.0]));
        let xmp = b"\xFF\xE1\0\x2Ehttp://ns.adobe.com/xap/1.0/\0<x lat='1,0N'/>";
        one.splice(2..2, xmp.iter().copied());
        assert!(!say(&one, true, None).unwrap().windows(3).any(|w| w == b"lat"));
    }

    #[test]
    fn what_is_no_jpeg_is_left_alone() {
        assert!(say(b"\x89PNG and more", true, None).is_none());
        let whole = photo(None);
        assert!(say(&whole[..30], true, None).is_none());
    }
}
