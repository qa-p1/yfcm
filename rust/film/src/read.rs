//! Opens films in MP4 and MOV: what is in them and where each picture lies. What is inside a picture is up to a codec; our
//! own films need none.
use std::{
    fs::{File, OpenOptions},
    io::{Read as _, Seek as _, SeekFrom},
    path::Path,
};

use crate::{
    FilmError, Sound, Written,
    mp4::{Head, SIGN, Table, close, is_mov},
    part,
};

#[derive(Clone, Debug, Default, PartialEq)]
struct Place {
    at: u64,
    size: u32,
    /// Steps since the start, in the order of the file.
    time: u64,
    length: u32,
    key: bool,
}

/// One track of an opened film.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct FilmTrack {
    /// Four letters: `jpeg`, `avc1`, `sowt`.
    pub codec: String,
    pub sound: Option<Sound>,
    pub wide: u32,
    pub high: u32,
    pub quarters: u8,
    pub scale: u32,
    /// `avcC` and its relatives, or nothing.
    pub setup: Vec<u8>,
    is_picture: bool,
    id: u32,
    places: Vec<Place>,
    /// Sound without packing lies in long rows: place, first number, numbers.
    rows: Vec<(u64, u64, u32)>,
    /// Bytes of one moment of sound.
    each: u32,
    /// Runs that were read before the places are worked out.
    stts: Vec<(u32, u32)>,
    stsc: Vec<(u32, u32)>,
    stsz: Vec<u32>,
    count: u32,
    stco: Vec<u64>,
    stss: Option<Vec<u32>>,
    /// Length, size and flags that hold when a piece says nothing else.
    usual: [u32; 3],
}
impl FilmTrack {
    pub fn len(&self) -> usize {
        self.places.len()
    }
    pub fn is_empty(&self) -> bool {
        self.places.is_empty()
    }
    /// Seconds from the start to picture `i`.
    pub fn time(&self, i: usize) -> f64 {
        self.places.get(i).map_or(0.0, |p| p.time as f64 / f64::from(self.scale.max(1)))
    }
    pub fn seconds(&self) -> f64 {
        let end = match self.rows.last() {
            Some((_, from, n)) => from + u64::from(*n),
            None => self.places.last().map_or(0, |p| p.time + u64::from(p.length)),
        };
        end as f64 / f64::from(self.scale.max(1))
    }
    /// The picture that is shown at a second.
    pub fn at(&self, seconds: f64) -> usize {
        let step = (seconds.max(0.0) * f64::from(self.scale) + 0.5) as u64;
        self.places.partition_point(|p| p.time <= step).saturating_sub(1)
    }
    pub fn is_key(&self, i: usize) -> bool {
        self.places.get(i).is_some_and(|p| p.key)
    }
    /// Pictures in a second, taken over all of it.
    pub fn fps(&self) -> f64 {
        if self.places.is_empty() { 0.0 } else { self.places.len() as f64 / self.seconds().max(1e-6) }
    }
}

/// A film on the disk.
#[derive(Debug)]
pub struct Film {
    file: File,
    pub pictures: FilmTrack,
    pub sound: Option<FilmTrack>,
    /// Where the last whole piece ends.
    whole: u64,
    head: Option<Vec<u8>>,
}

fn unknown(w: &str) -> FilmError {
    FilmError::Unknown(w.into())
}

/// Reads numbers out of a box. What is missing is 0, and a box that is too short says little and breaks nothing.
struct In<'a>(&'a [u8]);
impl<'a> In<'a> {
    fn n(&self, at: usize, bytes: usize) -> u64 {
        self.0.get(at..at + bytes).map_or(0, |b| b.iter().fold(0, |n, b| n << 8 | u64::from(*b)))
    }
    fn u32(&self, at: usize) -> u32 {
        self.n(at, 4) as u32
    }
    /// The boxes inside.
    fn boxes(&self, from: usize) -> Vec<([u8; 4], &'a [u8])> {
        let (mut at, mut out) = (from, Vec::new());
        while let Some(head) = self.0.get(at..at + 8) {
            let mut size = u64::from(u32::from_be_bytes([head[0], head[1], head[2], head[3]])) as usize;
            let mut skip = 8;
            if size == 1 {
                size = self.n(at + 8, 8) as usize;
                skip = 16;
            } else if size == 0 {
                size = self.0.len() - at;
            }
            let Some(inside) = at.checked_add(size).and_then(|end| self.0.get(at + skip..end)) else { break };
            out.push(([head[4], head[5], head[6], head[7]], inside));
            at += size;
        }
        out
    }
    /// A list of numbers of 4 bytes, `wide` beside each other.
    fn list(&self, at: usize, count: u32, wide: usize) -> impl Iterator<Item = &'a [u8]> {
        let most = self.0.len().saturating_sub(at) / wide;
        self.0.get(at..).unwrap_or_default().chunks_exact(wide).take((count as usize).min(most))
    }
}
fn u32_at(b: &[u8], at: usize) -> u32 {
    In(b).u32(at)
}

impl Film {
    pub fn open(path: &Path) -> Result<Self, FilmError> {
        let mut file = File::open(path)?;
        let long = file.metadata()?.len();
        let (mut at, mut tracks, mut head, mut whole) = (0u64, Vec::<FilmTrack>::new(), None, 0);
        while at + 8 <= long {
            let mut top = [0; 16];
            file.seek(SeekFrom::Start(at))?;
            let n = file.read(&mut top)?;
            let (name, mut size, mut skip) = ([top[4], top[5], top[6], top[7]], u64::from(u32_at(&top[..n], 0)), 8);
            if size == 1 {
                size = In(&top[..n]).n(8, 8);
                skip = 16;
            } else if size == 0 {
                size = long - at;
            }
            if size < skip || at.checked_add(size).is_none_or(|end| end > long) {
                break;
            }
            if matches!(&name, b"moov" | b"moof" | b"free") && size < 256 << 20 {
                let mut b = vec![0; (size - skip) as usize];
                file.seek(SeekFrom::Start(at + skip))?;
                file.read_exact(&mut b)?;
                match &name {
                    b"moov" => tracks = moov(&b),
                    b"moof" => {
                        // What it speaks of has to be there too.
                        let mut next = [0; 8];
                        let there = file.read_exact(&mut next).is_ok()
                            && &next[4..] == b"mdat"
                            && at + size + u64::from(u32_at(&next, 0)) <= long;
                        if !there {
                            break;
                        }
                        moof(&b, at, &mut tracks);
                    }
                    _ => {
                        if let Some(h) = b.strip_prefix(SIGN) {
                            head = Some(h.to_vec());
                        }
                    }
                }
            }
            at += size;
            whole = at;
        }
        for t in &mut tracks {
            t.places(long);
        }
        let first = |picture: bool| {
            tracks.iter().position(|t| {
                if picture { t.is_picture && !t.places.is_empty() } else { t.sound.is_some() && t.seconds() > 0.0 }
            })
        };
        let sound = first(false).map(|i| tracks[i].clone());
        let pictures = first(true).map(|i| tracks[i].clone()).ok_or_else(|| unknown("no pictures in this file"))?;
        Ok(Self { file, pictures, sound, whole, head })
    }

    /// The packed picture `i`.
    pub fn picture(&mut self, i: usize) -> Result<Vec<u8>, FilmError> {
        let p = self.pictures.places.get(i).ok_or_else(|| unknown("no such picture"))?;
        let mut out = vec![0; p.size as usize];
        self.file.seek(SeekFrom::Start(p.at))?;
        self.file.read_exact(&mut out)?;
        Ok(out)
    }

    /// Sound without packing from moment `from` on, channels beside each other, at most `count` moments. Empty at the end.
    pub fn samples(&mut self, from: u64, count: u32) -> Result<Vec<f32>, FilmError> {
        let Some(t) = &self.sound else { return Ok(Vec::new()) };
        if !matches!(t.codec.as_str(), "sowt" | "twos") {
            return Err(unknown("this sound is packed"));
        }
        let small_first = t.codec == "sowt";
        let mut out = Vec::new();
        let (mut at, end) = (from, from + u64::from(count));
        for (place, first, n) in &t.rows {
            if at >= end {
                break;
            }
            let last = first + u64::from(*n);
            if at < *first || at >= last {
                continue;
            }
            let take = last.min(end) - at;
            let mut b = vec![0; take as usize * t.each as usize];
            self.file.seek(SeekFrom::Start(place + (at - first) * u64::from(t.each)))?;
            self.file.read_exact(&mut b)?;
            out.extend(b.as_chunks::<2>().0.iter().map(|b| {
                f32::from(if small_first { i16::from_le_bytes(*b) } else { i16::from_be_bytes(*b) }) / 32768.0
            }));
            at += take;
        }
        Ok(out)
    }
}

fn moov(b: &[u8]) -> Vec<FilmTrack> {
    let all = In(b).boxes(0);
    let mut out: Vec<FilmTrack> = all.iter().filter(|x| &x.0 == b"trak").map(|x| trak(x.1)).collect();
    for (_, x) in all.iter().filter(|x| &x.0 == b"mvex") {
        for (_, t) in In(x).boxes(0).iter().filter(|x| &x.0 == b"trex") {
            let id = u32_at(t, 4);
            if let Some(o) = out.iter_mut().find(|o| o.id == id) {
                o.usual = [u32_at(t, 12), u32_at(t, 16), u32_at(t, 20)];
            }
        }
    }
    out
}

fn trak(b: &[u8]) -> FilmTrack {
    let mut t = FilmTrack::default();
    inside(b, &mut t);
    t
}

fn inside(b: &[u8], t: &mut FilmTrack) {
    for (name, b) in In(b).boxes(0) {
        let i = In(b);
        let count = i.u32(4);
        match &name {
            b"mdia" | b"minf" | b"stbl" => inside(b, t),
            b"tkhd" => {
                let v1 = b.first() == Some(&1);
                t.id = i.u32(if v1 { 20 } else { 12 });
                let m = if v1 { 52 } else { 40 };
                let n = |at: usize| (i.u32(m + at) as i32).signum();
                t.quarters = match (n(0), n(4), n(12), n(16)) {
                    (0, 1, -1, 0) => 1,
                    (-1, 0, 0, -1) => 2,
                    (0, -1, 1, 0) => 3,
                    _ => 0,
                };
            }
            b"mdhd" => t.scale = i.u32(if b.first() == Some(&1) { 20 } else { 12 }),
            // Films from elsewhere have a second one that speaks of the file and not of the track.
            b"hdlr" => t.is_picture |= b.get(8..12) == Some(b"vide"),
            b"stsd" => {
                if let Some((name, e)) = In(b).boxes(8).into_iter().next() {
                    t.codec = name.iter().map(|c| *c as char).collect();
                    entry(e, t);
                }
            }
            b"stts" => t.stts = i.list(8, count, 8).map(|r| (u32_at(r, 0), u32_at(r, 4))).collect(),
            b"stsc" => t.stsc = i.list(8, count, 12).map(|r| (u32_at(r, 0), u32_at(r, 4))).collect(),
            b"stsz" => {
                t.count = i.u32(8);
                t.each = i.u32(4);
                if t.each == 0 {
                    t.stsz = i.list(12, t.count, 4).map(|r| u32_at(r, 0)).collect();
                }
            }
            b"stco" => t.stco = i.list(8, count, 4).map(|r| u32_at(r, 0).into()).collect(),
            b"co64" => t.stco = i.list(8, count, 8).map(|r| In(r).n(0, 8)).collect(),
            b"stss" => t.stss = Some(i.list(8, count, 4).map(|r| u32_at(r, 0)).collect()),
            _ => {}
        }
    }
}

fn entry(e: &[u8], t: &mut FilmTrack) {
    let i = In(e);
    if t.is_picture {
        (t.wide, t.high) = (i.n(24, 2) as u32, i.n(26, 2) as u32);
        if let Some((_, b)) = i.boxes(78).into_iter().find(|b| matches!(&b.0, b"avcC" | b"hvcC" | b"av1C")) {
            t.setup = b.to_vec();
        }
    } else {
        let channels = i.n(16, 2) as u16;
        t.sound = (channels > 0).then_some(Sound { rate: i.u32(24) >> 16, channels });
    }
}

/// One piece of a film that comes in pieces.
fn moof(b: &[u8], from: u64, tracks: &mut [FilmTrack]) {
    for (_, traf) in In(b).boxes(0).into_iter().filter(|x| &x.0 == b"traf") {
        let all = In(traf).boxes(0);
        let find = |name: &[u8; 4]| all.iter().find(|x| &x.0 == name).map(|x| In(x.1));
        let Some(head) = find(b"tfhd") else { continue };
        let id = head.u32(4);
        let Some(t) = tracks.iter_mut().find(|t| t.id == id) else { continue };
        let flags = head.u32(0) & 0xFF_FFFF;
        let mut at = 8;
        let mut next = |on: bool, bytes: usize| {
            on.then(|| {
                at += bytes;
                head.n(at - bytes, bytes)
            })
        };
        let base = next(flags & 1 != 0, 8).unwrap_or(from);
        next(flags & 2 != 0, 4);
        let mut usual = t.usual;
        for (u, bit) in usual.iter_mut().zip([8, 0x10, 0x20]) {
            *u = next(flags & bit != 0, 4).map_or(*u, |v| v as u32);
        }
        let mut time = find(b"tfdt").map_or(0, |d| if d.n(0, 1) == 1 { d.n(4, 8) } else { d.n(4, 4) });
        let mut place = base;
        for (_, run) in all.iter().filter(|x| &x.0 == b"trun") {
            let r = In(run);
            let (flags, count) = (r.u32(0) & 0xFF_FFFF, r.u32(4));
            let mut at = 8;
            let mut next = |on: bool| {
                on.then(|| {
                    at += 4;
                    r.u32(at - 4)
                })
            };
            if let Some(off) = next(flags & 1 != 0) {
                place = base.wrapping_add_signed(i64::from(off as i32));
            }
            let first = next(flags & 4 != 0);
            if t.sound.is_some() && flags & 0x700 == 0 {
                t.rows.push((place, time, count));
                t.each = usual[1];
                time += u64::from(count) * u64::from(usual[0].max(1));
                place += u64::from(count) * u64::from(usual[1]);
                continue;
            }
            let each = 4 * (flags >> 8 & 0xF).count_ones() as usize;
            // A damaged file must not make us count for hours.
            let count = count.min(run.len().checked_div(each).unwrap_or(1 << 22) as u32);
            for n in 0..count {
                let length = next(flags & 0x100 != 0).unwrap_or(usual[0]);
                let size = next(flags & 0x200 != 0).unwrap_or(usual[1]);
                let how = next(flags & 0x400 != 0).unwrap_or(if n == 0 { first.unwrap_or(usual[2]) } else { usual[2] });
                next(flags & 0x800 != 0);
                t.places.push(Place { at: place, size, time, length, key: how & 0x1_0000 == 0 });
                place += u64::from(size);
                time += u64::from(length);
            }
        }
    }
}

impl FilmTrack {
    /// Works out where each sample is from the runs of the table.
    fn places(&mut self, long: u64) {
        // What does not lie in the file is not there, whatever a damaged table says.
        let fits = |at: u64, size: u32| at.checked_add(size.into()).is_some_and(|end| end <= long);
        self.places.retain(|p| fits(p.at, p.size));
        if self.stco.is_empty() {
            return;
        }
        self.count = if self.each == 0 {
            self.count.min(self.stsz.len() as u32)
        } else {
            self.count.min((long / u64::from(self.each)) as u32)
        };
        let mut lengths = self.stts.iter().flat_map(|(n, l)| std::iter::repeat_n(*l, *n as usize));
        let (mut i, mut time, mut run) = (0u32, 0u64, 0);
        for (c, at) in self.stco.iter().enumerate() {
            while self.stsc.get(run + 1).is_some_and(|r| r.0 as usize <= c + 1) {
                run += 1;
            }
            let n = self.stsc.get(run).map_or(1, |r| r.1).min(self.count.saturating_sub(i));
            if self.sound.is_some() && self.each > 0 {
                // Older files say 1 here for sound with several bytes.
                let bytes = self.sound.map_or(2, |s| 2 * u32::from(s.channels));
                self.each = self.each.max(bytes);
                self.rows.push((*at, i.into(), n));
                i += n;
                continue;
            }
            let mut place = *at;
            for _ in 0..n {
                let size = if self.each > 0 { self.each } else { self.stsz.get(i as usize).copied().unwrap_or(0) };
                let length = lengths.next().unwrap_or(0);
                let key = self.stss.as_ref().is_none_or(|k| k.binary_search(&(i + 1)).is_ok());
                if fits(place, size) {
                    self.places.push(Place { at: place, size, time, length, key });
                }
                place += u64::from(size);
                time += u64::from(length);
                i += 1;
            }
        }
    }

    fn table(&self) -> Table {
        let mut out = Table::default();
        for (at, _, n) in &self.rows {
            out.chunks.push((*at, *n));
            out.count += n;
        }
        for p in &self.places {
            let end = out.chunks.last().zip(out.sizes.last()).map(|_| ());
            // Pictures that lie one behind the other are one row.
            let beside = end.is_some()
                && self.places.get(out.count as usize - 1).is_some_and(|l| l.at + u64::from(l.size) == p.at);
            match out.chunks.last_mut() {
                Some(c) if beside => c.1 += 1,
                _ => out.chunks.push((p.at, 1)),
            }
            out.count += 1;
            out.sizes.push(p.size);
            out.lengths.push(p.length);
            if p.key {
                out.keys.push(out.count);
            }
        }
        out
    }
}

/// Makes a whole film of one that was interrupted: `path` is its right name, and the file still has the other one.
/// What came after the last whole piece is lost, at most about a second.
pub fn settle(path: &Path) -> Result<Written, FilmError> {
    let from = part(path);
    let film = Film::open(&from)?;
    let bytes = std::fs::metadata(&from)?.len();
    let mut written = Written { frames: film.pictures.len() as u32, seconds: film.pictures.seconds(), bytes };
    // Films of the system are good as they are.
    if let Some(head) = film.head.as_ref().and_then(|h| serde_json::from_slice::<Head>(h).ok()) {
        let empty = FilmTrack::default();
        let tables: Vec<Table> = (head.tracks.iter())
            .map(|t| if t.kind.is_sound() { film.sound.as_ref().unwrap_or(&empty) } else { &film.pictures }.table())
            .collect();
        let at = film.whole;
        drop(film);
        let mut file = OpenOptions::new().read(true).write(true).open(&from)?;
        file.set_len(at)?;
        close(&mut file, at, &head.spec, &head.tracks, &tables, is_mov(path))?;
        written.bytes = file.metadata()?.len();
    }
    std::fs::rename(from, path)?;
    Ok(written)
}
