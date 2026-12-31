//! Films that yfcm wrote on systems without a codec: each picture a JPEG, the sound plain. They are read here on every
//! system, so a film from a computer opens on a phone as well.
use std::path::Path;

use yfcm_engine::{Matrix, Mix, cutting::Samples};
use yfcm_film::{Film, jpeg_frame};

use super::read::{FilmFacts, FilmFrame, FilmPixels, Frames};

struct OwnFilm {
    film: Film,
    facts: FilmFacts,
    next: usize,
}

/// Nothing when it is a film of another kind.
pub fn film(path: &Path) -> Option<Result<Box<dyn Frames>, String>> {
    let film = Film::open(path).ok().filter(|f| matches!(f.pictures.codec.as_str(), "jpeg" | "mjpa"))?;
    let p = &film.pictures;
    let facts = FilmFacts {
        wide: p.wide,
        high: p.high,
        quarters: p.quarters,
        fps: p.fps(),
        seconds: p.seconds(),
        sound: film.sound.is_some(),
        codec: p.codec.clone(),
    };
    Some(Ok(Box::new(OwnFilm { film, facts, next: 0 })))
}

impl OwnFilm {
    fn picture(&mut self, i: usize) -> Result<FilmFrame, String> {
        let data = self.film.picture(i).map_err(|e| e.to_string())?;
        let p = jpeg_frame(&data).map_err(|e| e.to_string())?;
        let line = p.wide.div_ceil(2) * 2;
        let mix = Mix { matrix: Matrix::Bt601, full: true, log: false };
        let time = self.film.pictures.time(i);
        let pixels = FilmPixels::Feed { y: p.y, y_line: p.wide, c: p.c, c_line: line, mix, deep: false };
        Ok(FilmFrame { time, wide: p.wide, high: p.high, pixels })
    }
}

impl Frames for OwnFilm {
    fn facts(&self) -> &FilmFacts {
        &self.facts
    }
    fn seek(&mut self, time: f64) -> Result<(), String> {
        self.next = self.film.pictures.at(time);
        Ok(())
    }
    fn next(&mut self) -> Result<Option<FilmFrame>, String> {
        if self.next >= self.film.pictures.len() {
            return Ok(None);
        }
        self.next += 1;
        self.picture(self.next - 1).map(Some)
    }
    fn near(&mut self, time: f64, _longest: u32) -> Option<FilmFrame> {
        self.picture(self.film.pictures.at(time)).ok()
    }
    fn jumps(&self) -> bool {
        true
    }
}

struct OwnSound {
    film: Film,
    rate: u32,
    channels: usize,
    long: u64,
}

pub fn sound(path: &Path) -> Option<Box<dyn Samples>> {
    let mut film = Film::open(path).ok()?;
    let track = film.sound.as_ref()?;
    let (s, long) = (track.sound?, (track.seconds() * f64::from(track.scale)).round() as u64);
    // Packed sound is not ours.
    film.samples(0, 1).ok()?;
    Some(Box::new(OwnSound { film, rate: s.rate, channels: usize::from(s.channels.max(1)), long }))
}

impl Samples for OwnSound {
    fn rate(&self) -> u32 {
        self.rate
    }
    fn long(&self) -> u64 {
        self.long
    }
    fn read(&mut self, from: i64, into: &mut [f32]) {
        into.fill(0.0);
        let first = from.max(0);
        let n = (from + into.len() as i64 / 2).min(self.long as i64) - first;
        if n <= 0 {
            return;
        }
        let some = self.film.samples(first as u64, n as u32).unwrap_or_default();
        let out = &mut into.as_chunks_mut::<2>().0[(first - from) as usize..];
        for (o, c) in out.iter_mut().zip(some.chunks_exact(self.channels)) {
            *o = [c[0], c[usize::from(c.len() > 1)]];
        }
    }
}
