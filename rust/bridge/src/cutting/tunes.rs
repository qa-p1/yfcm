//! Music from files of the person: MP3, M4A, FLAC, WAV, OGG and AIFF, the same on every system.
use std::{fs::File, path::Path};

use symphonia::{
    core::{
        codecs::audio::{AudioDecoder, AudioDecoderOptions},
        errors::Error,
        formats::{FormatOptions, FormatReader, SeekMode, SeekTo, TrackType, probe::Hint},
        io::MediaSourceStream,
        meta::MetadataOptions,
        units::{TimeBase, Timestamp},
    },
    default::{get_codecs, get_probe},
};
use yfcm_engine::cutting::Samples;

struct Tune {
    format: Box<dyn FormatReader>,
    decoder: Box<dyn AudioDecoder>,
    track: u32,
    base: TimeBase,
    rate: u32,
    long: u64,
    /// Pairs that were unpacked and what is their first one.
    pairs: Vec<f32>,
    at: i64,
    /// Nothing comes after `pairs`.
    over: bool,
}

/// Nothing when the file is of another kind.
pub fn open(path: &Path) -> Option<Box<dyn Samples>> {
    let stream = MediaSourceStream::new(Box::new(File::open(path).ok()?), Default::default());
    let mut hint = Hint::new();
    if let Some(e) = path.extension().and_then(|e| e.to_str()) {
        hint.with_extension(e);
    }
    let format = get_probe().probe(&hint, stream, FormatOptions::default(), MetadataOptions::default()).ok()?;
    let track = format.default_track(TrackType::Audio)?;
    let params = track.codec_params.as_ref()?.audio()?;
    let rate = params.sample_rate.filter(|r| (4_000..=400_000).contains(r))?;
    let base = track.time_base.or_else(|| TimeBase::try_from_recip(rate))?;
    let long = track
        .num_frames
        .or_else(|| track.duration.map(|d| (d.get() as f64 * seconds(base) * f64::from(rate)) as u64))
        .unwrap_or(0);
    let decoder = get_codecs().make_audio_decoder(params, &AudioDecoderOptions::default()).ok()?;
    let track = track.id;
    let mut tune = Tune { format, decoder, track, base, rate, long, pairs: Vec::new(), at: 0, over: false };
    // A file that says it is music and cannot be unpacked is none.
    tune.more().then(|| Box::new(tune) as Box<dyn Samples>)
}

fn seconds(b: TimeBase) -> f64 {
    f64::from(b.numer.get()) / f64::from(b.denom.get())
}

impl Tune {
    /// Unpacks the next part. False at the end.
    fn more(&mut self) -> bool {
        while let Ok(Some(packet)) = self.format.next_packet() {
            if packet.track_id != self.track {
                continue;
            }
            let at = (packet.pts.get() as f64 * seconds(self.base) * f64::from(self.rate)).round() as i64;
            let sound = match self.decoder.decode(&packet) {
                Ok(s) => s,
                // A damaged part is silent, the next one may be good.
                Err(Error::DecodeError(_)) => continue,
                Err(_) => break,
            };
            let channels = sound.spec().channels().count().max(1);
            let mut all: Vec<f32> = Vec::new();
            sound.copy_to_vec_interleaved(&mut all);
            let pairs: Vec<f32> = all
                .chunks_exact(channels)
                .flat_map(|c| match c {
                    [one] => [*one, *one],
                    // Middle and back go to both sides, a little lower.
                    [l, r, rest @ ..] => {
                        let more = rest.iter().sum::<f32>() * 0.5 / rest.len().max(1) as f32;
                        [l + more, r + more]
                    }
                    [] => [0.0; 2],
                })
                .collect();
            if pairs.is_empty() {
                continue;
            }
            let end = self.at + self.pairs.len() as i64 / 2;
            if self.pairs.is_empty() || (at - end).abs() > i64::from(self.rate) / 50 {
                self.pairs.clear();
                self.at = at;
            }
            self.pairs.extend(pairs);
            return true;
        }
        self.over = true;
        false
    }

    fn jump(&mut self, to: i64) {
        self.pairs.clear();
        self.over = false;
        // A little before it, because packed sound needs a part to find its feet.
        let to = (to - i64::from(self.rate) / 8).max(0);
        let ts = Timestamp::new((to as f64 / f64::from(self.rate) / seconds(self.base)) as i64);
        if self.format.seek(SeekMode::Accurate, SeekTo::Timestamp { ts, track_id: self.track }).is_err() {
            self.over = true;
        }
        self.decoder.reset();
    }
}

impl Samples for Tune {
    fn rate(&self) -> u32 {
        self.rate
    }
    fn long(&self) -> u64 {
        self.long
    }
    fn read(&mut self, from: i64, into: &mut [f32]) {
        into.fill(0.0);
        let to = from + into.len() as i64 / 2;
        if to <= 0 || (self.long > 0 && from >= self.long as i64) {
            return;
        }
        let end = |s: &Self| s.at + s.pairs.len() as i64 / 2;
        let begin = from.max(0);
        if begin < self.at || begin > end(self) + i64::from(self.rate) {
            self.jump(begin);
        }
        while !self.over && (self.pairs.is_empty() || end(self) < to) {
            self.more();
            // What lies far behind is not needed.
            let old = (begin - self.at).min(self.pairs.len() as i64 / 2);
            if old > i64::from(self.rate) {
                self.pairs.drain(..old as usize * 2);
                self.at += old;
            }
        }
        for (i, o) in (from..).zip(into.as_chunks_mut::<2>().0) {
            let k = i - self.at;
            if k >= 0 && k < self.pairs.len() as i64 / 2 {
                *o = [self.pairs[k as usize * 2], self.pairs[k as usize * 2 + 1]];
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A WAV file whose numbers grow, so that each says where it stands.
    pub fn wav(path: &Path, rate: u32, channels: u16, frames: u32, at: impl Fn(u32, u16) -> f32) {
        let data: Vec<u8> = (0..frames)
            .flat_map(|i| (0..channels).map(move |c| (i, c)))
            .flat_map(|(i, c)| ((at(i, c) * 32767.0) as i16).to_le_bytes())
            .collect();
        let mut b = Vec::new();
        b.extend(b"RIFF");
        b.extend((36 + data.len() as u32).to_le_bytes());
        b.extend(b"WAVEfmt ");
        b.extend(16u32.to_le_bytes());
        b.extend(1u16.to_le_bytes());
        b.extend(channels.to_le_bytes());
        b.extend(rate.to_le_bytes());
        b.extend((rate * u32::from(channels) * 2).to_le_bytes());
        b.extend((channels * 2).to_le_bytes());
        b.extend(16u16.to_le_bytes());
        b.extend(b"data");
        b.extend((data.len() as u32).to_le_bytes());
        b.extend(data);
        std::fs::write(path, b).unwrap();
    }

    #[test]
    fn a_file_is_read_from_any_place() {
        let path = std::env::temp_dir().join(format!("yfcm-tune-{}.wav", std::process::id()));
        wav(&path, 32_000, 1, 64_000, |i, _| i as f32 / 64_000.0);
        let mut t = open(&path).unwrap();
        assert_eq!((t.rate(), t.long()), (32_000, 64_000));
        for from in [40_000i64, 0, 63_990, 12_345, -10, 12_400] {
            let mut v = [0.0; 40];
            t.read(from, &mut v);
            for (i, p) in (from..).zip(v.as_chunks::<2>().0) {
                let want = if (0..64_000).contains(&i) { i as f32 / 64_000.0 } else { 0.0 };
                assert!((p[0] - want).abs() < 2e-4 && p[0] == p[1], "{i}: {} and {want}", p[0]);
            }
        }
        std::fs::remove_file(&path).unwrap();
        assert!(open(Path::new("/nowhere.wav")).is_none());
    }

    /// Files packed by other programs, when one is at hand. Their height has to be the one that went in.
    #[test]
    fn packed_music_sounds_as_it_did() {
        let dir = std::env::temp_dir().join(format!("yfcm-tunes-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let from = dir.join("a.wav");
        wav(&from, 44_100, 2, 44_100 * 3, |i, _| (std::f32::consts::TAU * 440.0 * i as f32 / 44_100.0).sin() * 0.5);
        for name in ["a.mp3", "a.m4a", "a.flac", "a.ogg"] {
            let to = dir.join(name);
            let made = std::process::Command::new("ffmpeg")
                .args(["-y", "-loglevel", "error", "-i"])
                .args([&from, &to])
                .status()
                .is_ok_and(|s| s.success());
            if !made {
                continue;
            }
            let mut t = open(&to).unwrap_or_else(|| panic!("{name}"));
            let mut v = vec![0.0; 44_100 * 2];
            t.read(60_000, &mut v);
            let ups = v.chunks(2).map(|p| p[0]).collect::<Vec<_>>();
            let hz = ups.windows(2).filter(|w| w[0] < 0.0 && w[1] >= 0.0).count();
            assert!(hz.abs_diff(440) <= 1, "{name}: {hz}");
            assert!((t.long() as i64 - 132_300).abs() < 3000, "{name}: {}", t.long());
        }
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
