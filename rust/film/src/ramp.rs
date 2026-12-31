//! Slow motion that is chosen after the film was made: the film holds many pictures of a second, and a part of it is shown
//! slowly. Nothing is packed anew for it, the pictures only get other times.
use std::path::Path;

use serde::{Deserialize, Serialize};

use crate::{
    Film, FilmError, Spec, Written,
    mp4::{Mp4, PICTURES, Sample, Track, TrackKind},
};

/// The part of a film between two of its seconds that is shown so many times slower. The way there and back is soft.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct Ramp {
    pub from: f64,
    pub to: f64,
    pub times: f64,
}

/// Seconds of the film that go by while the speed changes.
const SOFT: f64 = 0.12;
/// Steps in a second in which time is laid out.
const STEP: f64 = 0.002;

impl Ramp {
    /// How quickly the film runs at one of its seconds. 1 is as it was.
    pub fn speed(&self, at: f64) -> f64 {
        let slow = 1.0 / self.times.clamp(1.0, 64.0);
        if self.to <= self.from {
            return 1.0;
        }
        let soft = SOFT.min((self.to - self.from) / 2.0);
        // How far inside the part, from 0 at its edge to 1.
        let inside = ((at - self.from).min(self.to - at) / soft).clamp(0.0, 1.0);
        // In steps of the same factor, because that is what looks even.
        slow.powf(inside * inside * (3.0 - 2.0 * inside))
    }
}

/// Which second of the film is shown when.
#[derive(Clone, Debug)]
pub struct Times {
    /// For each step of the film the second in which it is shown.
    shown: Vec<f64>,
    long: f64,
}
impl Times {
    pub fn new(seconds: f64, ramp: Option<Ramp>) -> Self {
        let mut shown = Vec::new();
        if let Some(r) = ramp.filter(|r| r.times > 1.0 && r.to > r.from) {
            let n = (seconds.max(0.0) / STEP).ceil() as usize;
            let mut at = 0.0;
            shown.push(0.0);
            for i in 0..n {
                at += STEP / r.speed((i as f64 + 0.5) * STEP);
                shown.push(at);
            }
        }
        let mut me = Self { shown, long: 0.0 };
        me.long = me.shown(seconds);
        me
    }
    /// How long it takes to look at all of it.
    pub fn seconds(&self) -> f64 {
        self.long
    }
    /// When a second of the film is shown.
    pub fn shown(&self, film: f64) -> f64 {
        let Some(last) = self.shown.last() else { return film };
        let x = film.max(0.0) / STEP;
        let i = x as usize;
        match (self.shown.get(i), self.shown.get(i + 1)) {
            (Some(a), Some(b)) => a + (b - a) * x.fract(),
            _ => last + (film - (self.shown.len() - 1) as f64 * STEP).max(0.0),
        }
    }
    /// Which second of the film is shown now.
    pub fn film(&self, shown: f64) -> f64 {
        let Some(last) = self.shown.last() else { return shown };
        if shown >= *last {
            return (self.shown.len() - 1) as f64 * STEP + shown - last;
        }
        let i = self.shown.partition_point(|s| *s <= shown.max(0.0)).saturating_sub(1);
        let (a, b) = (self.shown[i], self.shown.get(i + 1).copied().unwrap_or(*last));
        (i as f64 + if b > a { (shown - a) / (b - a) } else { 0.0 }) * STEP
    }
}

/// Sound of a film in the time in which it is shown, `count` moments from moment `from` on. Slower sound is deeper.
pub fn stretched(film: &mut Film, times: &Times, from: u64, count: u32) -> Result<Vec<f32>, FilmError> {
    let Some(s) = film.sound.as_ref().and_then(|t| t.sound) else { return Ok(Vec::new()) };
    let (rate, wide) = (f64::from(s.rate), usize::from(s.channels.max(1)));
    let place = |i: u64| times.film(i as f64 / rate) * rate;
    let first = place(from).floor() as u64;
    let last = place(from + u64::from(count)).ceil() as u64 + 2;
    let x = film.samples(first, (last - first) as u32)?;
    let there = x.len() / wide;
    let mut out = Vec::with_capacity(count as usize * wide);
    for i in 0..u64::from(count) {
        let at = place(from + i) - first as f64;
        let (a, part) = (at as usize, at.fract() as f32);
        if a >= there {
            break;
        }
        let b = (a + 1).min(there - 1);
        out.extend((0..wide).map(|c| x[a * wide + c] * (1.0 - part) + x[b * wide + c] * part));
    }
    Ok(out)
}

/// Writes the film `from` anew as `to` with a part of it slow. The pictures are copied as they are packed. Sound that is
/// packed cannot be stretched, and then the new film has none.
pub fn slowed(from: &Path, to: &Path, spec: &Spec, ramp: Ramp) -> Result<Written, FilmError> {
    let mut film = Film::open(from)?;
    let setup = film.pictures.setup.clone();
    let kind = match film.pictures.codec.as_str() {
        "jpeg" => TrackKind::Jpeg,
        "avc1" | "avc3" => TrackKind::Avc(setup),
        "hvc1" | "hev1" => TrackKind::Hevc(setup),
        _ => return Err(FilmError::Unknown("this film cannot be made slower without packing it anew".into())),
    };
    let times = Times::new(film.pictures.seconds(), Some(ramp));
    let sound = film.sound.as_ref().filter(|t| t.codec == "sowt" || t.codec == "twos").and_then(|t| t.sound);
    let spec = Spec {
        wide: film.pictures.wide,
        high: film.pictures.high,
        quarters: film.pictures.quarters,
        sound: sound.filter(|_| crate::mp4::is_mov(to)),
        live: None,
        ..spec.clone()
    };
    let mut tracks = vec![Track::pictures(kind, spec.fps)];
    if let Some(s) = spec.sound {
        tracks.push(Track::sound(TrackKind::Pcm, s.rate));
    }
    let mut out = Mp4::new(to, &spec, tracks)?;
    let mut heard = 0u64;
    let done = (|| {
        for i in 0..film.pictures.len() {
            let time = times.shown(film.pictures.time(i));
            let data = film.picture(i)?;
            let key = film.pictures.is_key(i);
            out.add(0, Sample { data: &data, time: (time * f64::from(PICTURES)).round() as u64, key })?;
            let Some(s) = spec.sound else { continue };
            let end =
                if i + 1 < film.pictures.len() { times.shown(film.pictures.time(i + 1)) } else { times.seconds() };
            let want = ((end * f64::from(s.rate)) as u64).saturating_sub(heard);
            let x = stretched(&mut film, &times, heard, want as u32)?;
            heard += want;
            let data: Vec<u8> =
                x.iter().flat_map(|v| ((v.clamp(-1.0, 1.0) * 32767.0).round() as i16).to_le_bytes()).collect();
            if !data.is_empty() {
                out.add(1, Sample { data: &data, time: 0, key: true })?;
            }
        }
        Ok(())
    })();
    match done {
        Ok(()) => out.end(),
        Err(e) => {
            drop(out);
            let _ = std::fs::remove_file(crate::part(to));
            Err(e)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{FilmWriter as _, Jpegs, Mix, Sound, from_rgba};

    #[test]
    fn time_goes_there_and_back() {
        let t = Times::new(4.0, Some(Ramp { from: 1.0, to: 2.0, times: 4.0 }));
        assert!((t.shown(0.9) - 0.9).abs() < 0.01, "before the part it runs as ever");
        assert!((4.5..7.0).contains(&t.seconds()), "{}", t.seconds());
        // In the middle of the part one second of the film takes four.
        assert!(((t.shown(1.6) - t.shown(1.4)) - 0.8).abs() < 0.01);
        assert!(((t.shown(3.5) - t.shown(3.0)) - 0.5).abs() < 0.01);
        for i in 0..80 {
            let at = f64::from(i) * 0.05;
            assert!((t.film(t.shown(at)) - at).abs() < 0.003, "{at}");
        }
        let plain = Times::new(4.0, None);
        assert_eq!((plain.shown(2.0), plain.film(2.0), plain.seconds()), (2.0, 2.0, 4.0));
        // A part without length does nothing.
        assert_eq!(Times::new(4.0, Some(Ramp { from: 2.0, to: 2.0, times: 8.0 })).seconds(), 4.0);
    }

    #[test]
    fn a_film_is_slowed_without_packing_it_anew() {
        let at = |n: &str| std::env::temp_dir().join(format!("yfcm-ramp-{}-{n}", std::process::id()));
        let (one, two) = (at("a.mov"), at("b.mov"));
        let spec = Spec {
            wide: 64,
            high: 48,
            fps: 120.0,
            kind: crate::Kind::Jpeg,
            sound: Some(Sound { rate: 48_000, channels: 2 }),
            ..Spec::default()
        };
        let mut w = Box::new(Jpegs::new(&one, &spec).unwrap());
        for i in 0..240u32 {
            let grey = (i % 200) as u8;
            let rgba = [grey, grey, grey, 255].repeat(64 * 48);
            w.frame(&from_rgba(&rgba, 64, 48, Mix::Photo).planes(), f64::from(i) / 120.0).unwrap();
            let tone = |n: u32| ((i * 400 + n) as f32 * 0.05).sin() * 0.5;
            w.sound(&(0..400).flat_map(|n| [tone(n); 2]).collect::<Vec<_>>()).unwrap();
        }
        w.end().unwrap();
        let made = slowed(&one, &two, &spec, Ramp { from: 0.5, to: 1.5, times: 4.0 }).unwrap();
        assert_eq!(made.frames, 240);
        let (mut a, mut b) = (Film::open(&one).unwrap(), Film::open(&two).unwrap());
        assert!((3.9..5.0).contains(&b.pictures.seconds()), "{}", b.pictures.seconds());
        assert_eq!(a.picture(100).unwrap(), b.picture(100).unwrap());
        let sound = b.sound.as_ref().unwrap().seconds();
        assert!((sound - b.pictures.seconds()).abs() < 0.05, "{sound}");
        let times = Times::new(a.pictures.seconds(), Some(Ramp { from: 0.5, to: 1.5, times: 4.0 }));
        let mid = (times.shown(1.0) * 48_000.0) as u64;
        // The tone is four times as deep in the middle.
        let turns =
            |x: &[f32]| x.chunks(2).map(|p| p[0] > 0.0).collect::<Vec<_>>().windows(2).filter(|w| w[0] != w[1]).count();
        let (fast, slow) = (turns(&a.samples(0, 8000).unwrap()), turns(&b.samples(mid, 8000).unwrap()));
        assert!((3.3..4.8).contains(&(fast as f32 / slow as f32)), "{fast} {slow}");
        for f in [one, two] {
            let _ = std::fs::remove_file(f);
        }
    }
}
