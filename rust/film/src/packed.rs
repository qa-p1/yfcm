//! Films whose pictures a codec packed for us, as phones do it: units behind marks, and the setup in a piece of its own.
use std::path::{Path, PathBuf};

use crate::{
    FilmError, Kind, Spec, Written, avcc, hvcc, lengths,
    mp4::{Mp4, PICTURES, Sample, Track, TrackKind},
};

/// Takes packed pictures and sound in any order. It waits with the file until it knows how both are packed.
pub struct Packed {
    path: PathBuf,
    spec: Spec,
    film: Option<Mp4>,
    setups: [Option<Vec<u8>>; 2],
    early: Vec<(bool, Vec<u8>, u64, bool)>,
    units: Vec<u8>,
}

impl Packed {
    /// `spec.kind` is [`Kind::Avc`] or one of the two of HEVC. Sound is AAC.
    pub fn new(path: &Path, spec: &Spec) -> Self {
        Self {
            path: path.to_owned(),
            spec: spec.clone(),
            film: None,
            setups: [None, None],
            early: Vec::new(),
            units: Vec::new(),
        }
    }

    fn hevc(&self) -> bool {
        self.spec.kind != Kind::Avc
    }

    /// How the codec packs pictures or sound, as it says it before the first piece.
    pub fn setup(&mut self, sound: bool, data: &[u8]) -> Result<(), FilmError> {
        let bad = || FilmError::Failed("the codec did not say how it packs".into());
        self.setups[usize::from(sound)] = Some(match (sound, self.hevc()) {
            (true, _) => data.to_vec(),
            (false, false) => avcc(data).ok_or_else(bad)?,
            (false, true) => hvcc(data).ok_or_else(bad)?,
        });
        if self.setups[0].is_some() && (self.spec.sound.is_none() || self.setups[1].is_some()) {
            self.begin()
        } else {
            Ok(())
        }
    }

    fn begin(&mut self) -> Result<(), FilmError> {
        if self.film.is_some() {
            return Ok(());
        }
        let Some(pictures) = self.setups[0].clone() else {
            return Err(FilmError::Failed("a film without pictures".into()));
        };
        let kind = if self.hevc() { TrackKind::Hevc(pictures) } else { TrackKind::Avc(pictures) };
        let mut tracks = vec![Track::pictures(kind, self.spec.fps)];
        if let (Some(s), Some(setup)) = (self.spec.sound, &self.setups[1]) {
            tracks.push(Track::sound(TrackKind::Aac(setup.clone()), s.rate));
        }
        self.film = Some(Mp4::new(&self.path, &self.spec, tracks)?);
        for (sound, data, micros, key) in std::mem::take(&mut self.early) {
            self.add(sound, &data, micros, key)?;
        }
        Ok(())
    }

    /// A packed picture or piece of sound at a time in millionths of a second.
    pub fn add(&mut self, sound: bool, data: &[u8], micros: u64, key: bool) -> Result<(), FilmError> {
        let hevc = self.hevc();
        let Some(film) = &mut self.film else {
            // A codec that never says how it packs must not fill the memory.
            if self.early.len() > 600 {
                return Err(FilmError::Failed("the codec did not say how it packs".into()));
            }
            self.early.push((sound, data.to_vec(), micros, key));
            return Ok(());
        };
        if sound {
            if film.tracks().len() < 2 {
                return Ok(());
            }
            let rate = u64::from(film.tracks()[1].scale);
            return film.add(1, Sample { data, time: (micros * rate + 500_000) / 1_000_000, key: true });
        }
        lengths(data, hevc, &mut self.units);
        let time = (micros * u64::from(PICTURES) + 500_000) / 1_000_000;
        film.add(0, Sample { data: &self.units, time, key })
    }

    pub fn end(mut self) -> Result<Written, FilmError> {
        // The sound may never have come.
        if self.film.is_none() {
            self.begin()?;
        }
        match self.film {
            Some(f) => f.end(),
            None => Err(FilmError::Failed("a film without pictures".into())),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Film, Sound};

    #[test]
    fn a_film_waits_until_it_knows_how_everything_is_packed() {
        let path = std::env::temp_dir().join(format!("yfcm-packed-{}.mp4", std::process::id()));
        let spec = Spec {
            wide: 64,
            high: 48,
            kind: Kind::Avc,
            fps: 18.0,
            sound: Some(Sound { rate: 48_000, channels: 1 }),
            ..Spec::default()
        };
        let mut p = Packed::new(&path, &spec);
        p.setup(false, &[0, 0, 0, 1, 0x67, 66, 0, 30, 0, 0, 0, 1, 0x68, 5]).unwrap();
        p.add(false, &[0, 0, 0, 1, 0x65, 1, 2], 0, true).unwrap();
        p.add(false, &[0, 0, 0, 1, 0x41, 3], 55_555, false).unwrap();
        assert!(!crate::part(&path).exists());
        p.setup(true, &[0x11, 0x88]).unwrap();
        p.add(true, &[9; 30], 0, true).unwrap();
        p.add(true, &[8; 30], 21_333, true).unwrap();
        p.add(false, &[0, 0, 0, 1, 0x41, 4], 111_111, false).unwrap();
        assert_eq!(p.end().unwrap().frames, 3);
        let mut f = Film::open(&path).unwrap();
        assert_eq!(f.picture(1).unwrap(), [0, 0, 0, 2, 0x41, 3]);
        assert!((f.pictures.time(2) - 2.0 / 18.0).abs() < 1e-5);
        assert_eq!(f.sound.as_ref().map(|s| s.len()), Some(2));
        std::fs::remove_file(&path).unwrap();
        let mut p = Packed::new(&path, &spec);
        assert!(p.setup(false, b"nothing").is_err());
        assert!(p.end().is_err());
    }
}
