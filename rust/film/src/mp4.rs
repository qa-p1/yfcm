//! Films in the box of MP4 and MOV. While it grows, the file is made of pieces of about a second that each say what is in
//! them, so it can be cut anywhere. At the end all pieces go behind one lid and a plain table is written after them, because
//! more programs know that. Nothing is copied for it.
use std::{
    fs::File,
    io::{Seek as _, SeekFrom, Write as _},
    path::{Path, PathBuf},
};

use serde::{Deserialize, Serialize};

use crate::{FilmError, Spec, Written, part};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum TrackKind {
    Jpeg,
    /// With its `avcC`.
    Avc(Vec<u8>),
    /// With its `hvcC`.
    Hevc(Vec<u8>),
    /// With its `AudioSpecificConfig`.
    Aac(Vec<u8>),
    /// 16 bits, the small half first.
    Pcm,
}
impl TrackKind {
    pub fn is_sound(&self) -> bool {
        matches!(self, Self::Aac(_) | Self::Pcm)
    }
}

/// One of the two things in a film.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Track {
    pub kind: TrackKind,
    /// Steps of time in a second.
    pub scale: u32,
    /// How long the last piece is, in steps, because nothing comes after it that would say so.
    pub each: u32,
}
/// Steps in a second for pictures. All usual speeds are whole numbers of them.
pub(crate) const PICTURES: u32 = 90_000;
impl Track {
    pub fn pictures(kind: TrackKind, fps: f64) -> Self {
        Self { kind, scale: PICTURES, each: (f64::from(PICTURES) / fps.clamp(0.5, 1000.0)).round() as u32 }
    }
    pub fn sound(kind: TrackKind, rate: u32) -> Self {
        // AAC packs 1024 numbers together.
        let each = if kind == TrackKind::Pcm { 1 } else { 1024 };
        Self { kind, scale: rate, each }
    }
}

/// A packed picture or piece of sound.
#[derive(Clone, Copy, Debug)]
pub struct Sample<'a> {
    pub data: &'a [u8],
    /// Steps since the start of the film.
    pub time: u64,
    /// It can be opened without the ones before.
    pub key: bool,
}

/// Where the samples of a track are.
#[derive(Clone, Debug, Default, PartialEq)]
pub(crate) struct Table {
    /// Place in the file and number of samples.
    pub chunks: Vec<(u64, u32)>,
    pub sizes: Vec<u32>,
    pub lengths: Vec<u32>,
    /// Counted from 1.
    pub keys: Vec<u32>,
    pub count: u32,
}
impl Table {
    fn length(&self, track: &Track) -> u64 {
        match track.kind {
            TrackKind::Pcm => u64::from(self.count),
            _ => self.lengths.iter().map(|l| u64::from(*l)).sum(),
        }
    }
}

#[derive(Default)]
struct Waiting {
    data: Vec<u8>,
    /// Size, time and whether it stands alone.
    samples: Vec<(u32, u64, bool)>,
}

/// What a file says about itself at its start, so that a broken one can be made whole.
#[derive(Serialize, Deserialize)]
pub(crate) struct Head {
    pub spec: Spec,
    pub tracks: Vec<Track>,
}
pub(crate) const SIGN: &[u8] = b"yfcm film ";

/// A film that is being written.
pub struct Mp4 {
    file: File,
    path: PathBuf,
    spec: Spec,
    tracks: Vec<Track>,
    tables: Vec<Table>,
    waiting: Vec<Waiting>,
    at: u64,
    pieces: u32,
    failed: Option<FilmError>,
}

/// Seconds in one piece. What is lost when the light goes out.
const PIECE: f64 = 1.0;

impl Mp4 {
    /// `path` ends in `.mov` or `.mp4`. Sound without packing is only known in `.mov`.
    pub fn new(path: &Path, spec: &Spec, tracks: Vec<Track>) -> Result<Self, FilmError> {
        let mut file = File::create(part(path))?;
        let mov = is_mov(path);
        let head = serde_json::to_vec(&Head { spec: spec.clone(), tracks: tracks.clone() })
            .map_err(|e| FilmError::Failed(e.to_string()))?;
        let mut b = Out::default();
        b.of(b"ftyp", |b| b.put(brands(mov)));
        // This becomes the lid.
        b.of(b"free", |b| b.zeros(8));
        b.of(b"free", |b| b.put(SIGN).put(&head));
        let tables: Vec<Table> = tracks.iter().map(|_| Table::default()).collect();
        lid(&mut b, spec, &tracks, &tables, None, mov);
        file.write_all(&b.0)?;
        Ok(Self {
            file,
            path: path.to_owned(),
            spec: spec.clone(),
            waiting: tracks.iter().map(|_| Waiting::default()).collect(),
            tracks,
            tables,
            at: b.0.len() as u64,
            pieces: 0,
            failed: None,
        })
    }

    pub fn tracks(&self) -> &[Track] {
        &self.tracks
    }

    /// Adds a sample. For sound without packing any number of them at once, and its time is not looked at.
    pub fn add(&mut self, track: usize, s: Sample<'_>) -> Result<(), FilmError> {
        if let Some(e) = &self.failed {
            return Err(e.clone());
        }
        let Some(w) = self.waiting.get_mut(track) else { return Err(FilmError::Failed("no such track".into())) };
        // Two at one time are one too many.
        if self.tracks[track].kind != TrackKind::Pcm && w.samples.last().is_some_and(|l| l.1 >= s.time) {
            return Ok(());
        }
        w.data.extend_from_slice(s.data);
        w.samples.push((s.data.len() as u32, s.time, s.key));
        if track == 0 && self.is_long() { self.piece(false) } else { Ok(()) }
    }

    fn is_long(&self) -> bool {
        let s = &self.waiting[0].samples;
        // 48 megabytes are enough to hold in memory.
        s.len() > 1
            && (self.waiting[0].data.len() > 48_000_000
                || (s[s.len() - 1].1 - s[0].1) as f64 >= PIECE * f64::from(self.tracks[0].scale))
    }

    /// Writes what waits as one piece. The last picture stays back until the next one says how long it was.
    fn piece(&mut self, last: bool) -> Result<(), FilmError> {
        let done = self.write_piece(last);
        if let Err(e) = &done {
            self.failed = Some(e.clone());
            // What is half written goes, so that the file ends with a whole piece.
            let _ = self.file.set_len(self.at);
        }
        done
    }

    fn write_piece(&mut self, last: bool) -> Result<(), FilmError> {
        struct Run {
            track: usize,
            data: Vec<u8>,
            from: u64,
            /// Size, length, whether it stands alone. For sound without packing one entry with their number as its length.
            samples: Vec<(u32, u32, bool)>,
        }
        let mut runs = Vec::new();
        for (track, w) in self.waiting.iter_mut().enumerate() {
            let t = &self.tracks[track];
            if t.kind == TrackKind::Pcm {
                if w.data.is_empty() {
                    continue;
                }
                let each = 2 * u32::from(self.spec.sound.map_or(1, |s| s.channels));
                let count = w.data.len() as u32 / each;
                w.samples.clear();
                let from = u64::from(self.tables[track].count);
                runs.push(Run { track, data: std::mem::take(&mut w.data), from, samples: vec![(each, count, true)] });
                continue;
            }
            let n = if last { w.samples.len() } else { w.samples.len().saturating_sub(1) };
            if n == 0 {
                continue;
            }
            let samples: Vec<(u32, u32, bool)> = (0..n)
                .map(|i| {
                    let (size, time, key) = w.samples[i];
                    (size, w.samples.get(i + 1).map_or(t.each, |next| (next.1 - time) as u32), key)
                })
                .collect();
            let from = w.samples[0].1;
            let bytes = samples.iter().map(|s| s.0 as usize).sum();
            let rest = w.data.split_off(bytes);
            let data = std::mem::replace(&mut w.data, rest);
            w.samples.drain(..n);
            runs.push(Run { track, data, from, samples });
        }
        if runs.is_empty() {
            return Ok(());
        }
        self.pieces += 1;
        // The head of a piece says how far behind its own start the data are, so it is written twice: once to know its size.
        let head = |size: u32| {
            let mut b = Out::default();
            b.of(b"moof", |b| {
                b.full(b"mfhd", 0, 0, |b| b.u32(self.pieces));
                let mut at = size + 8;
                for r in &runs {
                    let pcm = self.tracks[r.track].kind == TrackKind::Pcm;
                    b.of(b"traf", |b| {
                        // Places are counted from the start of this piece.
                        b.full(b"tfhd", 0, 0x02_0000 | if pcm { 0x38 } else { 0 }, |b| {
                            b.u32(r.track as u32 + 1);
                            if pcm {
                                b.u32(1).u32(r.samples[0].0).u32(0x0200_0000);
                            }
                            b
                        });
                        b.full(b"tfdt", 1, 0, |b| b.u64(r.from));
                        if pcm {
                            b.full(b"trun", 0, 1, |b| b.u32(r.samples[0].1).u32(at));
                        } else {
                            b.full(b"trun", 0, 0x701, |b| {
                                b.u32(r.samples.len() as u32).u32(at);
                                for (size, length, key) in &r.samples {
                                    b.u32(*length).u32(*size).u32(if *key { 0x0200_0000 } else { 0x0101_0000 });
                                }
                                b
                            });
                        }
                        b
                    });
                    at += r.data.len() as u32;
                }
                b
            });
            b.0
        };
        let size = head(0).len() as u32;
        let head = head(size);
        let bytes: u64 = runs.iter().map(|r| r.data.len() as u64).sum();
        self.file.write_all(&head)?;
        self.file.write_all(&(bytes as u32 + 8).to_be_bytes())?;
        self.file.write_all(b"mdat")?;
        let mut at = self.at + u64::from(size) + 8;
        for r in &runs {
            self.file.write_all(&r.data)?;
        }
        self.file.sync_data()?;
        for r in runs {
            let table = &mut self.tables[r.track];
            if self.tracks[r.track].kind == TrackKind::Pcm {
                table.chunks.push((at, r.samples[0].1));
                table.count += r.samples[0].1;
            } else {
                table.chunks.push((at, r.samples.len() as u32));
                for (size, length, key) in r.samples {
                    table.count += 1;
                    table.sizes.push(size);
                    table.lengths.push(length);
                    if key {
                        table.keys.push(table.count);
                    }
                }
            }
            at += r.data.len() as u64;
        }
        self.at = at;
        Ok(())
    }

    /// How much is on the disk.
    pub fn bytes(&self) -> u64 {
        self.at
    }

    /// Writes the rest and the table, and gives the film its name. After a full disk what was written before is kept.
    pub fn end(mut self) -> Result<Written, FilmError> {
        let was = self.failed.take();
        if was.is_none() {
            // Without room for the last piece the ones before are still a film.
            let _ = self.piece(true);
        }
        close(&mut self.file, self.at, &self.spec, &self.tracks, &self.tables, is_mov(&self.path))?;
        let pictures = &self.tables[0];
        let written = Written {
            frames: pictures.count,
            seconds: pictures.length(&self.tracks[0]) as f64 / f64::from(self.tracks[0].scale),
            bytes: self.file.metadata()?.len(),
        };
        drop(self.file);
        if pictures.count == 0 {
            let _ = std::fs::remove_file(part(&self.path));
            return Err(was.or(self.failed).unwrap_or_else(|| FilmError::Failed("a film without pictures".into())));
        }
        std::fs::rename(part(&self.path), &self.path)?;
        Ok(written)
    }
}

pub(crate) fn is_mov(path: &Path) -> bool {
    let name = path.to_string_lossy();
    name.trim_end_matches(".part").ends_with(".mov")
}

/// Puts the lid on everything up to `at` and writes the plain table behind it.
pub(crate) fn close(
    file: &mut File,
    at: u64,
    spec: &Spec,
    tracks: &[Track],
    tables: &[Table],
    mov: bool,
) -> Result<(), FilmError> {
    let mut b = Out::default();
    let code = spec.timecode.map(|t| {
        b.u32(t);
        at
    });
    let end = at + b.0.len() as u64;
    lid(&mut b, spec, tracks, tables, code, mov);
    file.seek(SeekFrom::Start(at))?;
    let wrote = file.write_all(&b.0).and_then(|()| file.sync_data());
    if let Err(e) = wrote {
        // It stays the film of pieces that it was.
        let _ = file.set_len(at);
        return Err(e.into());
    }
    let from = brands(mov).len() as u64 + 8;
    let mut top = Out::default();
    top.u32(1).put(b"mdat").u64(end - from);
    file.seek(SeekFrom::Start(from))?;
    file.write_all(&top.0)?;
    file.sync_all()?;
    Ok(())
}

fn brands(mov: bool) -> &'static [u8] {
    if mov { b"qt  \0\0\x02\0qt  " } else { b"isom\0\0\x02\0isomiso6mp42" }
}

/// Bytes with the large end first, and boxes that know their size.
#[derive(Default)]
struct Out(Vec<u8>);
impl Out {
    fn put(&mut self, b: &[u8]) -> &mut Self {
        self.0.extend_from_slice(b);
        self
    }
    fn zeros(&mut self, n: usize) -> &mut Self {
        self.0.resize(self.0.len() + n, 0);
        self
    }
    fn u8(&mut self, v: u8) -> &mut Self {
        self.put(&[v])
    }
    fn u16(&mut self, v: u16) -> &mut Self {
        self.put(&v.to_be_bytes())
    }
    fn u32(&mut self, v: u32) -> &mut Self {
        self.put(&v.to_be_bytes())
    }
    fn u64(&mut self, v: u64) -> &mut Self {
        self.put(&v.to_be_bytes())
    }
    fn of(&mut self, name: &[u8; 4], what: impl FnOnce(&mut Self) -> &mut Self) -> &mut Self {
        let at = self.0.len();
        self.u32(0).put(name);
        what(self);
        let size = (self.0.len() - at) as u32;
        self.0[at..at + 4].copy_from_slice(&size.to_be_bytes());
        self
    }
    fn full(
        &mut self,
        name: &[u8; 4],
        version: u8,
        flags: u32,
        what: impl FnOnce(&mut Self) -> &mut Self,
    ) -> &mut Self {
        self.of(name, |b| what(b.u32(u32::from(version) << 24 | flags)))
    }
}

/// Seconds since 1904, as these boxes count, from `2026-12-30T20:15:00+05:30`.
fn since_1904(taken: &str) -> u32 {
    let n = |a: usize, b: usize| taken.get(a..b).and_then(|t| t.parse::<i64>().ok());
    let (Some(y), Some(m), Some(d), Some(h), Some(min), Some(s)) =
        (n(0, 4), n(5, 7), n(8, 10), n(11, 13), n(14, 16), n(17, 19))
    else {
        return 0;
    };
    // Days since a March 1st, so that the day that is there only sometimes comes last.
    let (y2, m2) = if m > 2 { (y, m - 3) } else { (y - 1, m + 9) };
    let days = y2 * 365 + y2.div_euclid(4) - y2.div_euclid(100) + y2.div_euclid(400) + (m2 * 153 + 2) / 5 + d - 1;
    let zone = taken.get(19..).filter(|z| z.starts_with(['+', '-'])).map_or(0, |z| {
        let part = |a: usize, b: usize| z.get(a..b).and_then(|t| t.parse::<i64>().ok()).unwrap_or(0);
        (part(1, 3) * 3600 + part(4, 6) * 60) * if z.starts_with('-') { -1 } else { 1 }
    });
    // 1904-01-01 counted the same way.
    let first = 1903 * 365 + 475 - 19 + 4 + (10 * 153 + 2) / 5;
    u32::try_from((days - first) * 86400 + h * 3600 + min * 60 + s - zone).unwrap_or(0)
}

/// The table: what is in the film and where. With empty tables it is the start of a film that comes in pieces.
fn lid(b: &mut Out, spec: &Spec, tracks: &[Track], tables: &[Table], code: Option<u64>, mov: bool) {
    const MOVIE: u64 = 1000;
    let when = since_1904(&spec.taken);
    let growing = tables.iter().all(|t| t.count == 0);
    let long = |i: usize| tables[i].length(&tracks[i]) * MOVIE / u64::from(tracks[i].scale);
    let all = (0..tracks.len()).map(long).max().unwrap_or(0) as u32;
    b.of(b"moov", |b| {
        b.full(b"mvhd", 0, 0, |b| {
            b.u32(when).u32(when).u32(MOVIE as u32).u32(all).u32(0x1_0000).u16(0x100).zeros(10);
            matrix(b, 0, spec).zeros(24).u32(tracks.len() as u32 + 1 + u32::from(code.is_some()))
        });
        for (i, (t, table)) in tracks.iter().zip(tables).enumerate() {
            let sound = t.kind.is_sound();
            b.of(b"trak", |b| {
                b.full(b"tkhd", 0, 3, |b| {
                    b.u32(when).u32(when).u32(i as u32 + 1).u32(0).u32(long(i) as u32).zeros(8);
                    b.u16(0).u16(0).u16(if sound { 0x100 } else { 0 }).u16(0);
                    matrix(b, if sound { 0 } else { spec.quarters }, spec);
                    if sound { b.zeros(8) } else { b.u32(spec.wide << 16).u32(spec.high << 16) }
                });
                if let (false, Some(_)) = (sound, code) {
                    b.of(b"tref", |b| b.of(b"tmcd", |b| b.u32(tracks.len() as u32 + 1)));
                }
                b.of(b"mdia", |b| {
                    let kind: (&[u8; 4], &str) = if sound { (b"soun", "Sound") } else { (b"vide", "Pictures") };
                    media(b, when, t.scale, table.length(t), kind);
                    b.of(b"minf", |b| {
                        if sound {
                            b.full(b"smhd", 0, 0, |b| b.zeros(4));
                        } else {
                            b.full(b"vmhd", 0, 1, |b| b.zeros(8));
                        }
                        here(b);
                        b.of(b"stbl", |b| {
                            b.full(b"stsd", 0, 0, |b| entry(b.u32(1), spec, t, mov));
                            places(b, table, t, spec)
                        })
                    })
                })
            });
        }
        if let Some(at) = code {
            timecode(b, spec, &tracks[0], &tables[0], tracks.len() as u32 + 1, at, when, all);
        }
        if growing {
            b.of(b"mvex", |b| {
                for i in 0..tracks.len() {
                    b.full(b"trex", 0, 0, |b| b.u32(i as u32 + 1).u32(1).zeros(12));
                }
                b
            });
        }
        said(b, spec, mov)
    });
}

/// How the picture stands on the screen.
fn matrix<'a>(b: &'a mut Out, quarters: u8, spec: &Spec) -> &'a mut Out {
    const ONE: u32 = 0x1_0000;
    let minus = (-(ONE as i32)) as u32;
    let (w, h) = (spec.wide << 16, spec.high << 16);
    let [a, b_, c, d, x, y] = match quarters % 4 {
        1 => [0, ONE, minus, 0, h, 0],
        2 => [minus, 0, 0, minus, w, h],
        3 => [0, minus, ONE, 0, 0, w],
        _ => [ONE, 0, 0, ONE, 0, 0],
    };
    b.u32(a).u32(b_).u32(0).u32(c).u32(d).u32(0).u32(x).u32(y).u32(0x4000_0000)
}

fn media(b: &mut Out, when: u32, scale: u32, length: u64, (kind, name): (&[u8; 4], &str)) {
    match u32::try_from(length) {
        Ok(short) => b.full(b"mdhd", 0, 0, |b| b.u32(when).u32(when).u32(scale).u32(short).u16(0x55C4).u16(0)),
        Err(_) => {
            b.full(b"mdhd", 1, 0, |b| b.u64(when.into()).u64(when.into()).u32(scale).u64(length).u16(0x55C4).u16(0))
        }
    };
    b.full(b"hdlr", 0, 0, |b| b.u32(0).put(kind).zeros(12).put(name.as_bytes()).u8(0));
}

/// Everything lies in this file.
fn here(b: &mut Out) {
    b.of(b"dinf", |b| b.full(b"dref", 0, 0, |b| b.u32(1).full(b"url ", 0, 1, |b| b)));
}

fn entry<'a>(b: &'a mut Out, spec: &Spec, t: &Track, mov: bool) -> &'a mut Out {
    let picture = |b: &mut Out, name: &[u8; 4], words: &str, more: Option<(&[u8; 4], &[u8])>| {
        b.of(name, |b| {
            b.zeros(6).u16(1).zeros(16).u16(spec.wide as u16).u16(spec.high as u16);
            b.u32(0x48_0000).u32(0x48_0000).u32(0).u16(1);
            let mut n = [0; 32];
            let len = words.len().min(31);
            n[0] = len as u8;
            n[1..=len].copy_from_slice(&words.as_bytes()[..len]);
            b.put(&n).u16(24).u16(0xFFFF);
            if let Some((name, data)) = more {
                b.of(name, |b| b.put(data));
                // BT.709, as television has it.
                if mov {
                    b.of(b"colr", |b| b.put(b"nclc").u16(1).u16(1).u16(1));
                } else {
                    b.of(b"colr", |b| b.put(b"nclx").u16(1).u16(1).u16(1).u8(0));
                }
            }
            b
        });
    };
    let channels = spec.sound.map_or(1, |s| s.channels);
    match &t.kind {
        TrackKind::Jpeg => picture(b, b"jpeg", "Photo - JPEG", None),
        TrackKind::Avc(c) => picture(b, b"avc1", "", Some((b"avcC", c))),
        TrackKind::Hevc(c) => picture(b, b"hvc1", "", Some((b"hvcC", c))),
        TrackKind::Pcm => {
            b.of(b"sowt", |b| b.zeros(6).u16(1).zeros(8).u16(channels).u16(16).zeros(4).u32(t.scale.min(65535) << 16));
        }
        TrackKind::Aac(c) => {
            b.of(b"mp4a", |b| {
                b.zeros(6).u16(1).zeros(8).u16(channels).u16(16).zeros(4).u32(t.scale.min(65535) << 16);
                b.full(b"esds", 0, 0, |b| {
                    let n = c.len() as u8;
                    b.put(&[3, 23 + n, 0, 0, 0, 4, 15 + n, 0x40, 0x15, 0, 0x18, 0]).u32(0).u32(0);
                    b.put(&[5, n]).put(c).put(&[6, 1, 2])
                })
            });
        }
    }
    b
}

/// Where the samples are and how long each is.
fn places<'a>(b: &'a mut Out, table: &Table, t: &Track, spec: &Spec) -> &'a mut Out {
    let runs = |all: &mut dyn Iterator<Item = u32>| {
        let mut out: Vec<(u32, u32)> = Vec::new();
        for v in all {
            match out.last_mut() {
                Some(l) if l.1 == v => l.0 += 1,
                _ => out.push((1, v)),
            }
        }
        out
    };
    let pcm = t.kind == TrackKind::Pcm;
    let lengths = match pcm {
        true if table.count > 0 => vec![(table.count, 1)],
        _ => runs(&mut table.lengths.iter().copied()),
    };
    b.full(b"stts", 0, 0, |b| {
        b.u32(lengths.len() as u32);
        for (n, l) in &lengths {
            b.u32(*n).u32(*l);
        }
        b
    });
    if !pcm && table.keys.len() != table.count as usize {
        b.full(b"stss", 0, 0, |b| {
            b.u32(table.keys.len() as u32);
            for k in &table.keys {
                b.u32(*k);
            }
            b
        });
    }
    b.full(b"stsc", 0, 0, |b| {
        let mut first = Vec::new();
        for (i, (_, n)) in table.chunks.iter().enumerate() {
            if first.last().is_none_or(|(_, l)| l != n) {
                first.push((i as u32 + 1, *n));
            }
        }
        b.u32(first.len() as u32);
        for (i, n) in first {
            b.u32(i).u32(n).u32(1);
        }
        b
    });
    b.full(b"stsz", 0, 0, |b| {
        if pcm {
            return b.u32(2 * u32::from(spec.sound.map_or(1, |s| s.channels))).u32(table.count);
        }
        b.u32(0).u32(table.count);
        for s in &table.sizes {
            b.u32(*s);
        }
        b
    });
    let far = table.chunks.last().is_some_and(|c| c.0 > u64::from(u32::MAX));
    b.full(if far { b"co64" } else { b"stco" }, 0, 0, |b| {
        b.u32(table.chunks.len() as u32);
        for (at, _) in &table.chunks {
            if far {
                b.u64(*at)
            } else {
                b.u32(*at as u32)
            };
        }
        b
    })
}

/// A clock for people who cut films from several cameras.
#[expect(clippy::too_many_arguments, reason = "all of it is the head of one box")]
fn timecode(b: &mut Out, spec: &Spec, t: &Track, table: &Table, id: u32, at: u64, when: u32, all: u32) {
    let length = table.length(t);
    b.of(b"trak", |b| {
        b.full(b"tkhd", 0, 0, |b| {
            b.u32(when).u32(when).u32(id).u32(0).u32(all).zeros(16);
            matrix(b, 0, spec).zeros(8)
        });
        b.of(b"mdia", |b| {
            media(b, when, t.scale, length, (b"tmcd", "Time code"));
            b.of(b"minf", |b| {
                b.of(b"gmhd", |b| {
                    b.full(b"gmin", 0, 0, |b| b.u16(0x40).u16(0x8000).u16(0x8000).u16(0x8000).zeros(4));
                    b.of(b"tmcd", |b| {
                        b.full(b"tcmi", 0, 0, |b| {
                            b.u16(0).u16(0).u16(12).u16(0).zeros(6).zeros(6).u8(9).put(b"Helvetica")
                        })
                    })
                });
                here(b);
                b.of(b"stbl", |b| {
                    b.full(b"stsd", 0, 0, |b| {
                        b.u32(1).of(b"tmcd", |b| {
                            let fps = (t.scale / t.each.max(1)).clamp(1, 255) as u8;
                            // It begins anew after 24 hours.
                            b.zeros(6).u16(1).u32(0).u32(2).u32(t.scale).u32(t.each).u8(fps).u8(0)
                        })
                    });
                    b.full(b"stts", 0, 0, |b| b.u32(1).u32(1).u32(length as u32));
                    b.full(b"stsc", 0, 0, |b| b.u32(1).u32(1).u32(1).u32(1));
                    b.full(b"stsz", 0, 0, |b| b.u32(4).u32(1));
                    b.full(b"co64", 0, 0, |b| b.u32(1).u64(at))
                })
            })
        })
    });
}

/// What the film says in words: when, where, with what.
fn said<'a>(b: &'a mut Out, spec: &Spec, mov: bool) -> &'a mut Out {
    let place = spec.place.map(|(lat, lon)| format!("{lat:+08.4}{lon:+09.4}/"));
    let all: Vec<(&str, String)> = [
        ("com.apple.quicktime.software", Some("yfcm".to_owned())),
        ("com.apple.quicktime.model", Some(spec.camera.clone()).filter(|c| !c.is_empty())),
        ("com.apple.quicktime.creationdate", Some(spec.taken.clone()).filter(|c| !c.is_empty())),
        ("com.apple.quicktime.location.ISO6709", place.clone()),
        ("com.apple.quicktime.content.identifier", spec.live.as_ref().map(|l| l.id.clone())),
    ]
    .into_iter()
    .filter_map(|(k, v)| Some((k, v?)))
    .collect();
    let inside = |b: &mut Out| {
        b.full(b"hdlr", 0, 0, |b| b.u32(0).put(b"mdta").zeros(12).u8(0));
        b.full(b"keys", 0, 0, |b| {
            b.u32(all.len() as u32);
            for (k, _) in &all {
                b.u32(k.len() as u32 + 8).put(b"mdta").put(k.as_bytes());
            }
            b
        });
        b.of(b"ilst", |b| {
            for (i, (_, v)) in all.iter().enumerate() {
                b.of(&(i as u32 + 1).to_be_bytes(), |b| b.of(b"data", |b| b.u32(1).u32(0).put(v.as_bytes())));
            }
            b
        });
    };
    if mov {
        b.of(b"meta", |b| {
            inside(b);
            b
        });
    } else {
        b.full(b"meta", 0, 0, |b| {
            inside(b);
            b
        });
    }
    if let Some(p) = place {
        // Android and older programs look here.
        b.of(b"udta", |b| b.of(b"\xA9xyz", |b| b.u16(p.len() as u16).u16(0x15C7).put(p.as_bytes())));
    }
    b
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn seconds_since_1904() {
        assert_eq!(since_1904("1904-01-01T00:00:00"), 0);
        assert_eq!(since_1904("1970-01-01T00:00:00+00:00"), 2_082_844_800);
        assert_eq!(since_1904("2026-12-30T20:15:00+05:30"), 2_082_844_800 + 1_798_641_900);
        assert_eq!(since_1904("yesterday"), 0);
    }
}
