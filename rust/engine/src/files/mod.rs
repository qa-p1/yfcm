//! Photos on the disk. A file is whole or it is not there: it is written under another name first.
mod deep;
mod gif;
mod light;
mod ljpeg;
mod pdf;
mod raw;
mod say;

use std::{fs, io::Write as _, path::Path};

pub use deep::{Space, in_space, png, tiff};

use yfcm_core::{Exif, read_exif, write_exif};
use zune_jpeg::{
    JpegDecoder,
    zune_core::{bytestream::ZCursor, colorspace::ColorSpace, options::DecoderOptions},
};

pub use gif::gif;
pub use light::{is_light_file, light_file};
pub use pdf::{Paper, Printed, pdf};
pub use raw::{Raw, open_raw};
pub use say::say;

use crate::{EngineError, Picture, Pixels};

/// A photo out of a file, as it lies in it, and its data.
#[derive(Clone, Debug, PartialEq)]
pub struct Opened {
    pub wide: u32,
    pub high: u32,
    /// Four bytes for each pixel.
    pub rgba: Vec<u8>,
    pub exif: Exif,
}

fn broken(e: impl std::fmt::Debug) -> EngineError {
    EngineError::Size(format!("this photo cannot be read: {e:?}"))
}

/// Opens a JPEG or PNG. `None` when it is another kind of file, which the system may know.
pub fn open_photo(data: &[u8]) -> Result<Option<Opened>, EngineError> {
    if data.starts_with(&[0xFF, 0xD8]) {
        let options = DecoderOptions::default()
            .set_max_width(32_768)
            .set_max_height(32_768)
            .jpeg_set_out_colorspace(ColorSpace::RGBA);
        let mut d = JpegDecoder::new_with_options(ZCursor::new(data), options);
        let rgba = d.decode().map_err(broken)?;
        let (wide, high) = d.dimensions().ok_or_else(|| broken("no size"))?;
        let exif = d.exif().and_then(|b| read_exif(b)).unwrap_or_default();
        return Ok(Some(Opened { wide: wide as u32, high: high as u32, rgba, exif }));
    }
    if data.starts_with(b"\x89PNG") {
        let mut d = png::Decoder::new(std::io::Cursor::new(data));
        d.set_transformations(png::Transformations::normalize_to_color8() | png::Transformations::ALPHA);
        let mut r = d.read_info().map_err(broken)?;
        let mut raw = vec![0; r.output_buffer_size().ok_or_else(|| broken("too large"))?];
        let info = r.next_frame(&mut raw).map_err(broken)?;
        raw.truncate(info.buffer_size());
        let rgba = match info.color_type {
            png::ColorType::Rgba => raw,
            png::ColorType::GrayscaleAlpha => {
                raw.as_chunks::<2>().0.iter().flat_map(|p| [p[0], p[0], p[0], p[1]]).collect()
            }
            other => return Err(broken(other)),
        };
        return Ok(Some(Opened { wide: info.width, high: info.height, rgba, exif: Exif::default() }));
    }
    Ok(None)
}

/// Size and data of a JPEG or PNG from its head, without opening the picture.
pub fn photo_size(data: &[u8]) -> Option<((u32, u32), Exif)> {
    if data.starts_with(&[0xFF, 0xD8]) {
        let mut d = JpegDecoder::new(ZCursor::new(data));
        d.decode_headers().ok()?;
        let (wide, high) = d.dimensions()?;
        return Some(((wide as u32, high as u32), d.exif().and_then(|b| read_exif(b)).unwrap_or_default()));
    }
    let n = |at: usize| Some(u32::from_be_bytes(data.get(at..at + 4)?.try_into().ok()?));
    data.starts_with(b"\x89PNG").then(|| Some(((n(16)?, n(20)?), Exif::default())))?
}

/// One part of a JPEG in the size it has in the file. Rows may have space at their end.
pub struct JpegPlane {
    pub wide: usize,
    pub high: usize,
    pub line: usize,
    pub data: Vec<u8>,
}

/// A JPEG as brightness and two colours, for the frames of a webcam. A grey one has only brightness.
pub fn jpeg_planes(data: &[u8]) -> Option<(u32, u32, Vec<JpegPlane>)> {
    let mut d = JpegDecoder::new(ZCursor::new(data));
    d.decode_headers().ok()?;
    let (wide, high) = d.dimensions()?;
    let mut raw = d.raw_output();
    let (n, layout) = (raw.num_components()?, raw.layout()?);
    if n != 1 && n != 3 {
        return None;
    }
    let mut out: Vec<JpegPlane> = (layout[..n].iter())
        .map(|l| JpegPlane { wide: l.width, high: l.height, line: l.stride, data: vec![0; l.byte_size] })
        .collect();
    raw.decode_into_planes(&mut out.iter_mut().map(|p| p.data.as_mut_slice()).collect::<Vec<_>>()).ok()?;
    Some((wide as u32, high as u32, out))
}

/// What is written in a JPEG about how it was taken, without looking at the picture.
pub fn jpeg_exif(data: &[u8]) -> Option<Exif> {
    let mut d = JpegDecoder::new(ZCursor::new(data));
    d.decode_headers().ok()?;
    d.exif().and_then(|b| read_exif(b))
}

/// Its size, without looking at the picture.
pub fn jpeg_size(data: &[u8]) -> Option<(u32, u32)> {
    if !data.starts_with(&[0xFF, 0xD8]) {
        return None;
    }
    let mut d = JpegDecoder::new(ZCursor::new(data));
    d.decode_headers().ok()?;
    d.dimensions().map(|(w, h)| (w as u32, h as u32))
}

/// A JPEG of a finished picture. `quality` goes to 100.
pub fn jpeg(p: &Picture, quality: u8, exif: &Exif) -> Result<Vec<u8>, EngineError> {
    jpeg_in(p, quality, Some(exif), Space::Srgb)
}

/// The same with the colours of a space, or without any data.
pub fn jpeg_in(p: &Picture, quality: u8, exif: Option<&Exif>, space: Space) -> Result<Vec<u8>, EngineError> {
    let Pixels::Eight(rgba) = &p.pixels else { return Err(EngineError::Size("a JPEG has 8 bits".into())) };
    let (Ok(wide), Ok(high)) = (u16::try_from(p.wide), u16::try_from(p.high)) else {
        return Err(EngineError::Size(format!("{} by {} is too large for a JPEG", p.wide, p.high)));
    };
    let mut out = Vec::with_capacity(rgba.len() / 8);
    let mut e = jpeg_encoder::Encoder::new(&mut out, quality.clamp(1, 100));
    if quality >= 90 {
        e.set_sampling_factor(jpeg_encoder::SamplingFactor::F_1_1);
    }
    let wrong = |e| EngineError::Size(format!("{e}"));
    if let Some(x) = exif {
        e.add_app_segment(1, write_exif(x, (p.wide, p.high))).map_err(wrong)?;
    }
    if space != Space::Srgb {
        e.add_icc_profile(&space.profile()).map_err(wrong)?;
    }
    e.encode(rgba, wide, high, jpeg_encoder::ColorType::Rgba).map_err(wrong)?;
    Ok(out)
}

/// Writes a file so that it is either whole or not there, also when the app is killed in the middle.
pub fn save(path: &Path, data: &[u8]) -> std::io::Result<()> {
    let mut part = path.as_os_str().to_owned();
    part.push(".part");
    let done = (|| {
        let mut f = fs::File::create(&part)?;
        f.write_all(data)?;
        f.sync_all()?;
        drop(f);
        fs::rename(&part, path)?;
        // The new name has to reach the disk too. Not every system lets a folder be opened.
        if let Some(Ok(folder)) = path.parent().map(fs::File::open) {
            let _ = folder.sync_all();
        }
        Ok(())
    })();
    if done.is_err() {
        let _ = fs::remove_file(&part);
    }
    done
}

#[cfg(test)]
mod tests {
    use super::*;

    fn picture() -> Picture {
        let rgba = (0..64u32 * 40).flat_map(|i| [(i % 64 * 4) as u8, (i / 64 * 6) as u8, 90, 255]).collect();
        Picture { wide: 64, high: 40, pixels: Pixels::Eight(rgba) }
    }

    #[test]
    fn a_jpeg_comes_back_with_its_data() {
        let p = picture();
        let exif = Exif { iso: Some(200), model: Some("ruby".into()), ..Exif::default() };
        let back = open_photo(&jpeg(&p, 95, &exif).unwrap()).unwrap().unwrap();
        assert_eq!((back.wide, back.high), (64, 40));
        assert_eq!((back.exif.iso, back.exif.model), (Some(200), Some("ruby".into())));
        let back = Picture { wide: 64, high: 40, pixels: Pixels::Eight(back.rgba) };
        for (x, y) in [(3, 3), (60, 5), (30, 38)] {
            assert!((0..3).all(|c| (p.at(x, y)[c] - back.at(x, y)[c]).abs() < 0.03));
        }
    }

    #[test]
    fn broken_and_strange_files_are_told_apart() {
        let whole = jpeg(&picture(), 80, &Exif::default()).unwrap();
        assert!(open_photo(&whole[..40]).is_err());
        assert!(open_photo(b"\x89PNG and nothing more").is_err());
        assert_eq!(open_photo(b"a letter to somebody").unwrap(), None);
    }

    #[test]
    fn a_file_is_whole_or_not_there() {
        let folder = std::env::temp_dir().join(format!("yfcm-{}", std::process::id()));
        fs::create_dir_all(&folder).unwrap();
        let path = folder.join("a.jpg");
        save(&path, b"one").unwrap();
        save(&path, b"two").unwrap();
        assert_eq!(fs::read(&path).unwrap(), b"two");
        assert!(save(&folder.join("no/such/folder.jpg"), b"x").is_err());
        assert_eq!(fs::read_dir(&folder).unwrap().count(), 1, "nothing half written stays");
        fs::remove_dir_all(&folder).unwrap();
    }
}
