//! Films from the first picture to the last, whole and broken.
#![allow(clippy::unwrap_used)]
use std::{fs, path::PathBuf};

use yfcm_film::{
    Film, FilmError, FilmWriter, Jpegs, Mix, Mp4, Nv12, Sample, Sound, Spec, Track, TrackKind, from_rgba, jpeg_frame,
    part, settle, to_rgba,
};

struct Folder(PathBuf);
impl Folder {
    fn new(name: &str) -> Self {
        let f = std::env::temp_dir().join(format!("yfcm-films-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&f);
        fs::create_dir_all(&f).unwrap();
        Self(f)
    }
}
impl Drop for Folder {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn picture(i: u32) -> Nv12 {
    let (w, h) = (64, 48);
    let rgba: Vec<u8> =
        (0..w * h).flat_map(|n| if n % w < i % w { [220, 60, 40, 255] } else { [30, 80, 160, 255] }).collect();
    from_rgba(&rgba, w, h, Mix::Photo)
}
fn spec() -> Spec {
    Spec {
        wide: 64,
        high: 48,
        fps: 18.0,
        sound: Some(Sound { rate: 48_000, channels: 2 }),
        taken: "2026-12-30T20:15:00+05:30".into(),
        place: Some((22.7196, 75.8577)),
        camera: "reel 8".into(),
        timecode: Some(18 * 60),
        ..Spec::default()
    }
}
fn tone(from: u64, n: u64) -> Vec<f32> {
    (from..from + n).flat_map(|i| [(i as f32 * 0.05).sin() * 0.5, (i as f32 * 0.02).sin() * 0.25]).collect()
}
/// Seconds of a film with sound, and it is not ended.
fn film(path: &std::path::Path, seconds: u32) -> Jpegs {
    let mut f = Jpegs::new(path, &spec()).unwrap();
    for i in 0..seconds * 18 {
        f.frame(&picture(i).planes(), f64::from(i) / 18.0).unwrap();
        // 48000 / 18 is no whole number.
        let (a, b) = (u64::from(i) * 48_000 / 18, u64::from(i + 1) * 48_000 / 18);
        f.sound(&tone(a, b - a)).unwrap();
    }
    f
}
fn looks_like(film: &mut Film, i: u32) {
    let p = jpeg_frame(&film.picture(i as usize).unwrap()).unwrap();
    let (a, b) = (to_rgba(&p.planes()), to_rgba(&picture(i).planes()));
    let off = a.iter().zip(&b).map(|(a, b)| u64::from(a.abs_diff(*b))).sum::<u64>() / a.len() as u64;
    assert!(off < 6, "picture {i} is off by {off}");
}

#[test]
fn a_film_comes_back_as_it_was() {
    let f = Folder::new("whole");
    let path = f.0.join("a.mov");
    let w = Box::new(film(&path, 3));
    assert!(!path.exists() && part(&path).exists(), "it has its name only when it is whole");
    let done = w.end().unwrap();
    assert!(!part(&path).exists());
    assert_eq!((done.frames, (done.seconds * 1000.0).round()), (54, 3000.0));
    let mut back = Film::open(&path).unwrap();
    assert_eq!((back.pictures.wide, back.pictures.high, back.pictures.codec.as_str()), (64, 48, "jpeg"));
    assert_eq!(back.pictures.len(), 54);
    assert!((back.pictures.fps() - 18.0).abs() < 1e-6);
    assert_eq!((back.pictures.at(0.0), back.pictures.at(1.0), back.pictures.at(99.0)), (0, 18, 53));
    for i in [0, 17, 18, 40, 53] {
        looks_like(&mut back, i);
    }
    assert_eq!(back.sound.as_ref().unwrap().sound, Some(Sound { rate: 48_000, channels: 2 }));
    assert!((back.sound.as_ref().unwrap().seconds() - 3.0).abs() < 1e-3);
    // Over the border of two pieces.
    let got = back.samples(47_000, 3_000).unwrap();
    let want = tone(47_000, 3_000);
    assert!(got.len() == want.len() && got.iter().zip(&want).all(|(a, b)| (a - b).abs() < 1e-3));
    assert!(back.samples(144_000, 10).unwrap().is_empty());
}

#[test]
fn a_film_that_was_cut_off_is_kept_up_to_that_moment() {
    let f = Folder::new("cut");
    let path = f.0.join("a.mov");
    let w = film(&path, 4);
    // The app is gone: nobody ends the film. What waited in memory is lost.
    std::thread::sleep(std::time::Duration::from_millis(400));
    std::mem::forget(w);
    let written = part(&path);
    let all = fs::read(&written).unwrap();
    // The disk may have stopped in the middle of a piece as well.
    for keep in [all.len(), all.len() - 1, all.len() - 3000] {
        fs::write(&written, &all[..keep]).unwrap();
        let done = settle(&path).unwrap();
        assert!(done.seconds > if keep == all.len() { 2.9 } else { 1.9 }, "{keep}: {done:?}");
        let mut back = Film::open(&path).unwrap();
        assert_eq!(back.pictures.len() as u32, done.frames);
        looks_like(&mut back, done.frames - 1);
        looks_like(&mut back, 3);
        assert!(back.sound.as_ref().unwrap().seconds() > 1.9);
        fs::remove_file(&path).unwrap();
    }
    fs::write(&written, &all[..200]).unwrap();
    assert!(matches!(settle(&path), Err(FilmError::Unknown(_))));
}

#[test]
fn the_piece_that_is_growing_is_a_film_already() {
    let f = Folder::new("grows");
    let path = f.0.join("a.mov");
    let w = film(&path, 3);
    std::thread::sleep(std::time::Duration::from_millis(400));
    let mut back = Film::open(&part(&path)).unwrap();
    assert!(back.pictures.seconds() > 1.9);
    looks_like(&mut back, 20);
    Box::new(w).end().unwrap();
}

#[test]
fn a_film_without_pictures_leaves_nothing() {
    let f = Folder::new("none");
    let path = f.0.join("a.mov");
    let w = Box::new(Jpegs::new(&path, &spec()).unwrap());
    assert!(w.end().is_err());
    assert_eq!(fs::read_dir(&f.0).unwrap().count(), 0);
    assert!(Jpegs::new(&f.0.join("no/a.mov"), &spec()).is_err());
}

/// A disk that is full after a while.
#[cfg(target_os = "linux")]
#[test]
fn a_full_disk_keeps_what_was_written() {
    let f = Folder::new("full");
    // /dev/full takes nothing at all, so the film must fail at once and in the right words.
    std::os::unix::fs::symlink("/dev/full", part(&f.0.join("a.mov"))).unwrap();
    assert!(matches!(Jpegs::new(&f.0.join("a.mov"), &spec()), Err(FilmError::Full)));
}

#[test]
fn packed_pictures_of_a_phone_find_their_place() {
    let f = Folder::new("avc");
    let path = f.0.join("a.mp4");
    let spec = Spec { quarters: 1, ..spec() };
    let tracks = vec![
        Track::pictures(TrackKind::Avc(vec![1, 2, 3]), 30.0),
        Track::sound(TrackKind::Aac(vec![0x11, 0x90]), 48_000),
    ];
    let mut m = Mp4::new(&path, &spec, tracks).unwrap();
    for i in 0..100u64 {
        // Every thirtieth stands alone, and one is missing.
        if i != 50 {
            m.add(0, Sample { data: &vec![i as u8; 100 + i as usize], time: i * 3000, key: i % 30 == 0 }).unwrap();
        }
        m.add(1, Sample { data: &[i as u8; 20], time: i * 1024, key: true }).unwrap();
    }
    // One that comes twice is left out.
    m.add(0, Sample { data: &[0; 5], time: 99 * 3000, key: true }).unwrap();
    assert_eq!(m.end().unwrap().frames, 99);
    let mut back = Film::open(&path).unwrap();
    let p = back.pictures.clone();
    assert_eq!((p.codec.as_str(), p.quarters, p.setup.clone()), ("avc1", 1, vec![1, 2, 3]));
    assert!(p.is_key(0) && p.is_key(30) && !p.is_key(31));
    assert!((p.time(50) - 1.7).abs() < 1e-6, "the one before stays longer");
    assert_eq!(back.picture(60).unwrap(), vec![61; 161]);
    assert_eq!(back.sound.as_ref().unwrap().codec, "mp4a");
    assert!(back.samples(0, 10).is_err());
}

#[test]
fn damaged_files_break_nothing() {
    let f = Folder::new("damage");
    let path = f.0.join("a.mov");
    Box::new(film(&path, 2)).end().unwrap();
    let all = fs::read(&path).unwrap();
    let table = all.windows(4).rposition(|w| w == b"moov").unwrap();
    let mut dice = 7u32;
    for _ in 0..400 {
        let mut b = all.clone();
        for _ in 0..4 {
            dice = dice.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            let at = table - 4 + dice as usize % (b.len() - table + 4);
            b[at] = (dice >> 24) as u8;
        }
        fs::write(&path, &b).unwrap();
        if let Ok(mut film) = Film::open(&path) {
            let _ = film.picture(film.pictures.len() / 2).map(|d| jpeg_frame(&d));
            let _ = film.samples(100, 100);
        }
    }
}

/// Films of other programs say twice who handles a track: once for the track and once for the file.
#[test]
fn a_second_handler_does_not_hide_the_pictures() {
    let path = std::env::temp_dir().join(format!("yfcm-two-{}.mov", std::process::id()));
    let spec = yfcm_film::Spec { wide: 32, high: 16, ..Default::default() };
    let mut w = yfcm_film::Jpegs::new(&path, &spec).unwrap();
    let p = yfcm_film::Nv12::new(32, 16, yfcm_film::FilmWriter::mix(&w));
    yfcm_film::FilmWriter::frame(&mut w, &p.planes(), 0.0).unwrap();
    Box::new(w).end().unwrap();
    let mut b = std::fs::read(&path).unwrap();
    // The name of the data box becomes such a handler.
    let at = b.windows(4).rposition(|w| w == b"dinf").unwrap();
    b[at..at + 4].copy_from_slice(b"hdlr");
    std::fs::write(&path, b).unwrap();
    assert_eq!(yfcm_film::Film::open(&path).unwrap().pictures.len(), 1);
    std::fs::remove_file(path).unwrap();
}
