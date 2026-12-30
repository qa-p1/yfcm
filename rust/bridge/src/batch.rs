//! Many photos at once, the same for the app and for the command line: which files are photos, what a photo says before it
//! is opened, and how finished ones are called.
use std::{
    fs, io,
    path::{Path, PathBuf},
    time::SystemTime,
};

use yfcm_engine::{open_raw, photo_size};

use crate::native::{Seen, open_by_system};

pub const USUAL_NAME: &str = "{name}-{camera}";

/// Endings of photos. Whether one can be opened depends on the system too.
pub const PHOTOS: &[&str] = &[
    "jpg", "jpeg", "jpe", "png", "heic", "heif", "hif", "avif", "webp", "tif", "tiff", //
    "dng", "arw", "cr2", "cr3", "nef", "nrw", "orf", "pef", "raf", "rw2", "srw",
];

fn ending(p: &Path) -> String {
    p.extension().map(|e| e.to_string_lossy().to_lowercase()).unwrap_or_default()
}
pub fn is_photo(p: &Path) -> bool {
    let hidden = p.file_name().is_some_and(|n| n.to_string_lossy().starts_with('.'));
    !hidden && PHOTOS.contains(&ending(p).as_str())
}
pub fn is_jpeg(p: &Path) -> bool {
    matches!(ending(p).as_str(), "jpg" | "jpeg")
}

/// The photos of a folder by name, with 2 before 10.
pub fn photos_in(folder: &Path, deep: bool) -> io::Result<Vec<PathBuf>> {
    let (mut out, mut open) = (Vec::new(), vec![folder.to_path_buf()]);
    while let Some(f) = open.pop() {
        for e in fs::read_dir(f)? {
            let e = e?;
            let (path, kind) = (e.path(), e.file_type()?);
            if kind.is_dir() {
                if deep && !e.file_name().to_string_lossy().starts_with('.') {
                    open.push(path);
                }
            } else if is_photo(&path) {
                out.push(path);
            }
        }
    }
    out.sort_by_cached_key(|p| by_number(&p.to_string_lossy()));
    Ok(out)
}

/// A text cut into words and numbers, so that numbers are compared as numbers.
fn by_number(s: &str) -> Vec<(u64, String)> {
    let mut out = vec![(0u64, String::new())];
    let mut digits = false;
    for c in s.to_lowercase().chars() {
        if let Some(d) = c.to_digit(10) {
            if !digits {
                out.push((0, String::new()));
            }
            if let Some(last) = out.last_mut() {
                last.0 = last.0.saturating_mul(10).saturating_add(u64::from(d));
            }
        } else {
            if digits {
                out.push((0, String::new()));
            }
            if let Some(last) = out.last_mut() {
                last.1.push(c);
            }
        }
        digits = c.is_ascii_digit();
    }
    out
}

/// What is known of a photo before it is developed: how large it is when it stands upright, and when it was taken.
#[derive(Clone, Debug, PartialEq)]
pub struct Known {
    pub wide: u32,
    pub high: u32,
    /// `2026-12-30T20:15`
    pub taken: String,
}

/// Looks only at the head of a file where that is enough.
pub fn look_at(path: &Path) -> Result<Known, String> {
    let strange = || "this kind of file is not known here".to_owned();
    let text = path.to_string_lossy();
    let data = fs::read(path).map_err(|e| format!("it cannot be read: {e}"))?;
    let (size, exif) = if let Some(found) = photo_size(&data) {
        found
    } else {
        // Small is enough to know the shape.
        match open_by_system(&text, 256) {
            Some(Seen::Finished(o)) => ((o.wide, o.high), o.exif),
            Some(Seen::Light((w, h, _), exif)) => ((w, h), exif),
            None => match open_raw(&data, 256).map_err(|e| e.to_string())?.ok_or_else(strange)? {
                yfcm_engine::Raw::Light { wide, high, exif, .. } => ((wide, high), exif),
                yfcm_engine::Raw::Finished(o) => ((o.wide, o.high), o.exif),
            },
        }
    };
    let (wide, high) = if exif.orientation.unwrap_or(1) > 4 { (size.1, size.0) } else { size };
    let taken = (exif.taken.as_deref().and_then(plain_time)).unwrap_or_else(|| {
        let at = fs::metadata(path).and_then(|m| m.modified()).unwrap_or(SystemTime::UNIX_EPOCH);
        crate::api::desk::local_time(at)
    });
    Ok(Known { wide, high, taken })
}

/// `2026:12:30 20:15:00` as `2026-12-30T20:15`. Cameras without a clock write zeros or spaces.
fn plain_time(exif: &str) -> Option<String> {
    let b = exif.as_bytes();
    if b.len() < 16 || !exif.is_ascii() {
        return None;
    }
    let digits = |r: std::ops::Range<usize>| b[r].iter().all(u8::is_ascii_digit);
    let known = digits(0..4) && digits(5..7) && digits(8..10) && digits(11..13) && digits(14..16);
    (known && &exif[..4] != "0000" && &exif[5..7] != "00")
        .then(|| format!("{}-{}-{}T{}:{}", &exif[..4], &exif[5..7], &exif[8..10], &exif[11..13], &exif[14..16]))
}

/// The same photo gets the same grain and dust each time, and another one gets others.
pub fn seed_of(path: &Path) -> u32 {
    let name = path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    name.bytes().fold(0x811C_9DC5, |h, b| (h ^ u32::from(b)).wrapping_mul(0x0100_0193)) & 0x7FFF_FFFF
}

/// What can stand in the name of a finished photo.
#[derive(Clone, Debug)]
pub struct NameParts {
    pub name: String,
    pub camera: String,
    pub number: u32,
    /// `2026-12-30T20:15`
    pub taken: String,
}
impl NameParts {
    pub fn of(photo: &Path, camera: &str, number: u32, taken: &str) -> Self {
        let name = photo.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
        Self { name, camera: camera.into(), number, taken: taken.into() }
    }
}

/// A name after a pattern, without its ending. What no system allows in a name becomes a line.
pub fn name(pattern: &str, p: &NameParts) -> String {
    let (date, time) = p.taken.split_once('T').unwrap_or((&p.taken, ""));
    let filled = pattern
        .replace("{camera}", &p.camera)
        .replace("{number}", &p.number.to_string())
        .replace("{date}", date)
        .replace("{time}", &time.replace(':', "-"))
        .replace("{name}", &p.name);
    let clean: String =
        (filled.chars())
            .map(|c| {
                if c.is_control() || matches!(c, '/' | '\\' | ':' | '*' | '?' | '"' | '<' | '>' | '|') {
                    '-'
                } else {
                    c
                }
            })
            .collect();
    // A name cannot be longer than 255 bytes, and Windows takes no dot or space at its end.
    let mut clean = clean.trim().trim_end_matches('.').trim_start_matches('.').to_owned();
    while clean.len() > 200 {
        clean.pop();
    }
    if clean.is_empty() { p.name.clone() } else { clean }
}

/// The same name with a number behind it when there is a file already.
pub fn free(to: &Path) -> PathBuf {
    if !to.exists() {
        return to.to_path_buf();
    }
    let stem = to.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
    let end = to.extension().map(|e| format!(".{}", e.to_string_lossy())).unwrap_or_default();
    (2u32..).map(|n| to.with_file_name(format!("{stem}-{n}{end}"))).find(|p| !p.exists()).unwrap_or_else(|| to.into())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parts() -> NameParts {
        NameParts::of(Path::new("/x/IMG 7.dng"), "ruby", 12, "2026-12-30T20:15")
    }

    #[test]
    fn names_follow_their_pattern() {
        assert_eq!(name(USUAL_NAME, &parts()), "IMG 7-ruby");
        assert_eq!(name("{date} {time} {number}", &parts()), "2026-12-30 20-15 12");
        assert_eq!(name("a/b:c?.", &parts()), "a-b-c-");
        assert_eq!(name("  ", &parts()), "IMG 7", "an empty pattern keeps the name");
        assert_eq!(name("../x", &parts()), "-x");
        assert!(name(&"\u{e4}".repeat(300), &parts()).len() <= 200);
    }

    #[test]
    fn numbers_are_in_their_order() {
        let mut v = ["b10.jpg", "b2.jpg", "a.jpg", "B1.jpg"];
        v.sort_by_cached_key(|s| by_number(s));
        assert_eq!(v, ["a.jpg", "B1.jpg", "b2.jpg", "b10.jpg"]);
    }

    #[test]
    fn photos_are_known_by_their_ending() {
        for yes in ["a.JPG", "b.heic", "c.dng", "d.x.png"] {
            assert!(is_photo(Path::new(yes)), "{yes}");
        }
        for no in ["a.txt", ".hidden.jpg", "jpg", "film.mov"] {
            assert!(!is_photo(Path::new(no)), "{no}");
        }
    }

    #[test]
    fn a_clock_that_was_never_set_says_nothing() {
        assert_eq!(plain_time("2026:12:30 20:15:44").as_deref(), Some("2026-12-30T20:15"));
        assert_eq!(plain_time("0000:00:00 00:00:00"), None);
        assert_eq!(plain_time("    :  :     :  :  "), None);
    }

    #[test]
    fn a_seed_belongs_to_a_photo() {
        assert_eq!(seed_of(Path::new("/a/x.jpg")), seed_of(Path::new("/b/x.jpg")));
        assert_ne!(seed_of(Path::new("x.jpg")), seed_of(Path::new("y.jpg")));
    }
}
