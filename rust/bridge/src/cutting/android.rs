//! Films on Android: MediaExtractor and MediaCodec, called from here, so that no frame goes through Kotlin.
use std::{
    ffi::{CStr, CString},
    fs::File,
    os::fd::AsRawFd as _,
    path::Path,
    ptr::{NonNull, null_mut},
    time::{Duration, Instant},
};

use ndk_sys::{
    AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM, AMEDIACODEC_INFO_TRY_AGAIN_LATER, AMediaCodec, AMediaCodec_configure,
    AMediaCodec_createDecoderByType, AMediaCodec_delete, AMediaCodec_dequeueInputBuffer,
    AMediaCodec_dequeueOutputBuffer, AMediaCodec_flush, AMediaCodec_getInputBuffer, AMediaCodec_getOutputBuffer,
    AMediaCodec_getOutputFormat, AMediaCodec_queueInputBuffer, AMediaCodec_releaseOutputBuffer, AMediaCodec_start,
    AMediaCodec_stop, AMediaCodecBufferInfo, AMediaExtractor, AMediaExtractor_advance, AMediaExtractor_delete,
    AMediaExtractor_getSampleTime, AMediaExtractor_getTrackCount, AMediaExtractor_getTrackFormat, AMediaExtractor_new,
    AMediaExtractor_readSampleData, AMediaExtractor_seekTo, AMediaExtractor_selectTrack,
    AMediaExtractor_setDataSourceFd, AMediaFormat, AMediaFormat_delete, AMediaFormat_getFloat, AMediaFormat_getInt32,
    AMediaFormat_getInt64, AMediaFormat_getString, AMediaFormat_setInt32, SeekMode, media_status_t,
};
use yfcm_engine::{Matrix, Mix, cutting::Samples};

use super::{
    read::{FilmFacts, FilmFrame, FilmPixels, Frames},
    system::{STRANGE, Stream, stream},
};

const OK: media_status_t = media_status_t::AMEDIA_OK;
/// Longer than any part takes. After it the codec is taken for lost.
const PATIENCE: Duration = Duration::from_secs(4);

// How colour lies in memory, from `MediaCodecInfo.CodecCapabilities`.
const PLANAR: i32 = 19;
const FLEXIBLE: i32 = 0x7F42_0888;
const P010: i32 = 54;

/// A description of the system: what a track is, or what a codec gives.
struct Format(NonNull<AMediaFormat>);
impl Format {
    fn number(&self, name: &CStr) -> Option<i32> {
        let mut n = 0;
        // SAFETY: the format is ours, and `n` has room for the answer.
        unsafe { AMediaFormat_getInt32(self.0.as_ptr(), name.as_ptr(), &mut n) }.then_some(n)
    }
    fn long(&self, name: &CStr) -> Option<i64> {
        let mut n = 0;
        // SAFETY: as above.
        unsafe { AMediaFormat_getInt64(self.0.as_ptr(), name.as_ptr(), &mut n) }.then_some(n)
    }
    fn part(&self, name: &CStr) -> Option<f32> {
        let mut n = 0.0;
        // SAFETY: as above.
        unsafe { AMediaFormat_getFloat(self.0.as_ptr(), name.as_ptr(), &mut n) }.then_some(n)
    }
    fn text(&self, name: &CStr) -> Option<String> {
        let mut t = std::ptr::null();
        // SAFETY: the text belongs to the format and is copied at once.
        unsafe {
            (AMediaFormat_getString(self.0.as_ptr(), name.as_ptr(), &mut t) && !t.is_null())
                .then(|| CStr::from_ptr(t).to_string_lossy().into_owned())
        }
    }
    fn set(&self, name: &CStr, to: i32) {
        // SAFETY: the format is ours.
        unsafe { AMediaFormat_setInt32(self.0.as_ptr(), name.as_ptr(), to) }
    }
}
impl Drop for Format {
    fn drop(&mut self) {
        // SAFETY: it was handed over to us once.
        unsafe { AMediaFormat_delete(self.0.as_ptr()) };
    }
}

struct Extractor {
    raw: NonNull<AMediaExtractor>,
    /// It reads from this file until it is gone.
    _file: File,
}
impl Extractor {
    fn open(path: &Path) -> Option<Self> {
        let file = File::open(path).ok()?;
        let long = file.metadata().ok()?.len() as i64;
        // SAFETY: a new one, handed over to us.
        let raw = NonNull::new(unsafe { AMediaExtractor_new() })?;
        let e = Self { raw, _file: file };
        // SAFETY: the file stays open as long as the extractor lives.
        (unsafe { AMediaExtractor_setDataSourceFd(raw.as_ptr(), e._file.as_raw_fd(), 0, long) } == OK).then_some(e)
    }

    /// The first track of a kind, and chooses it.
    fn choose(&self, kind: &str) -> Option<(Format, String)> {
        // SAFETY: the extractor has its file. Each format is handed over to us.
        unsafe {
            for i in 0..AMediaExtractor_getTrackCount(self.raw.as_ptr()) {
                let format = Format(NonNull::new(AMediaExtractor_getTrackFormat(self.raw.as_ptr(), i))?);
                let Some(mime) = format.text(c"mime").filter(|m| m.starts_with(kind)) else { continue };
                return (AMediaExtractor_selectTrack(self.raw.as_ptr(), i) == OK).then_some((format, mime));
            }
        }
        None
    }

    fn has(&self, kind: &str) -> bool {
        // SAFETY: as above.
        unsafe {
            (0..AMediaExtractor_getTrackCount(self.raw.as_ptr())).any(|i| {
                NonNull::new(AMediaExtractor_getTrackFormat(self.raw.as_ptr(), i))
                    .and_then(|f| Format(f).text(c"mime"))
                    .is_some_and(|m| m.starts_with(kind))
            })
        }
    }
}
impl Drop for Extractor {
    fn drop(&mut self) {
        // SAFETY: it is ours, and nothing uses it any more.
        unsafe { AMediaExtractor_delete(self.raw.as_ptr()) };
    }
}

/// A track that is unpacked part after part.
struct Track {
    from: Extractor,
    codec: NonNull<AMediaCodec>,
    /// What the codec gives. It is known with the first part.
    gives: Option<Format>,
    /// Everything went in.
    fed: bool,
    over: bool,
}
// SAFETY: extractor and codec may be used from any thread, one at a time, and everything here needs `&mut`.
unsafe impl Send for Track {}

impl Drop for Track {
    fn drop(&mut self) {
        // SAFETY: it is ours, and nothing uses it any more.
        unsafe {
            AMediaCodec_stop(self.codec.as_ptr());
            AMediaCodec_delete(self.codec.as_ptr());
        }
    }
}

/// A part that came out: its bytes, its time in millionths of a second.
type Part<'a> = (&'a [u8], i64, &'a Format);

impl Track {
    fn open(path: &Path, kind: &str) -> Option<(Self, Format, String)> {
        let from = Extractor::open(path)?;
        let (format, mime) = from.choose(kind)?;
        if kind == "video/" {
            format.set(c"color-format", FLEXIBLE);
            // From Android 12 on films with more light come as usual ones, where the codec can do that.
            format.set(c"color-transfer-request", 3);
        }
        let name = CString::new(mime.as_str()).ok()?;
        // SAFETY: the name ends with a zero, and the codec is handed over to us.
        let codec = NonNull::new(unsafe { AMediaCodec_createDecoderByType(name.as_ptr()) })?;
        let track = Self { from, codec, gives: None, fed: false, over: false };
        // SAFETY: without a surface the parts come through memory.
        let ready = unsafe {
            AMediaCodec_configure(codec.as_ptr(), format.0.as_ptr(), null_mut(), null_mut(), 0) == OK
                && AMediaCodec_start(codec.as_ptr()) == OK
        };
        ready.then_some((track, format, mime))
    }

    fn seek(&mut self, micros: i64, mode: SeekMode) -> Result<(), String> {
        // SAFETY: both are ours and running.
        let ok = unsafe {
            AMediaExtractor_seekTo(self.from.raw.as_ptr(), micros.max(0), mode) == OK
                && AMediaCodec_flush(self.codec.as_ptr()) == OK
        };
        (self.fed, self.over) = (false, false);
        if ok { Ok(()) } else { Err("the film cannot be read from there".into()) }
    }

    /// Gives the codec as much as it takes without waiting.
    fn feed(&mut self) {
        let (codec, from) = (self.codec.as_ptr(), self.from.raw.as_ptr());
        while !self.fed {
            // SAFETY: the buffer belongs to us between asking for it and giving it back.
            unsafe {
                let Ok(i) = usize::try_from(AMediaCodec_dequeueInputBuffer(codec, 0)) else { return };
                let mut room = 0;
                let to = AMediaCodec_getInputBuffer(codec, i, &mut room);
                let n = if to.is_null() { -1 } else { AMediaExtractor_readSampleData(from, to, room) };
                let end = AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM as u32;
                if let Ok(n) = usize::try_from(n) {
                    let time = AMediaExtractor_getSampleTime(from).max(0) as u64;
                    AMediaCodec_queueInputBuffer(codec, i, 0, n, time, 0);
                    AMediaExtractor_advance(from);
                } else {
                    AMediaCodec_queueInputBuffer(codec, i, 0, 0, 0, end);
                    self.fed = true;
                }
            }
        }
    }

    /// Hands the next part to `take`. Nothing at the end.
    fn next<T>(&mut self, mut take: impl FnMut(Part<'_>) -> T) -> Result<Option<T>, String> {
        let began = Instant::now();
        while !self.over {
            self.feed();
            let mut info = AMediaCodecBufferInfo { offset: 0, size: 0, presentationTimeUs: 0, flags: 0 };
            // SAFETY: the codec runs, and `info` has room for the answer.
            let i = unsafe { AMediaCodec_dequeueOutputBuffer(self.codec.as_ptr(), &mut info, 10_000) };
            let Ok(i) = usize::try_from(i) else {
                if i as i64 != i64::from(AMEDIACODEC_INFO_TRY_AGAIN_LATER) && i >= -3 {
                    // Another format, or other buffers: the next part has them.
                    self.gives = None;
                } else if i < -3 || began.elapsed() > PATIENCE {
                    return Err("the film broke off".into());
                }
                continue;
            };
            self.over = info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM as u32 != 0;
            if self.gives.is_none() {
                // SAFETY: the format is handed over to us.
                self.gives = NonNull::new(unsafe { AMediaCodec_getOutputFormat(self.codec.as_ptr()) }).map(Format);
            }
            let mut room = 0;
            // SAFETY: the buffer belongs to us until it is given back below.
            let at = unsafe { AMediaCodec_getOutputBuffer(self.codec.as_ptr(), i, &mut room) };
            let (off, size) = (info.offset.max(0) as usize, info.size.max(0) as usize);
            let out = match &self.gives {
                Some(gives) if !at.is_null() && size > 0 && off + size <= room => {
                    // SAFETY: the codec wrote `size` bytes behind `off`, and nobody writes there until it has the buffer back.
                    let data = unsafe { std::slice::from_raw_parts(at.add(off), size) };
                    Some(take((data, info.presentationTimeUs, gives)))
                }
                _ => None,
            };
            // SAFETY: it is given back once and not touched afterwards.
            unsafe { AMediaCodec_releaseOutputBuffer(self.codec.as_ptr(), i, false) };
            if out.is_some() {
                return Ok(out);
            }
        }
        Ok(None)
    }
}

struct AndroidFilm {
    path: std::path::PathBuf,
    track: Track,
    /// Another one for quick looks, so that they do not disturb the film that plays.
    quick: Option<Track>,
    facts: FilmFacts,
}

pub fn film(path: &Path) -> Result<Box<dyn Frames>, String> {
    let (track, format, mime) = Track::open(path, "video/").ok_or(STRANGE)?;
    let side = |name| format.number(name).unwrap_or(0).max(0) as u32;
    let fps = format.number(c"frame-rate").map(f64::from).or_else(|| format.part(c"frame-rate").map(f64::from));
    let facts = FilmFacts {
        wide: side(c"width"),
        high: side(c"height"),
        quarters: (format.number(c"rotation-degrees").unwrap_or(0).rem_euclid(360) / 90) as u8,
        fps: fps.filter(|f| *f > 0.0).unwrap_or(30.0),
        seconds: format.long(c"durationUs").unwrap_or(0) as f64 / 1e6,
        sound: track.from.has("audio/"),
        codec: mime.trim_start_matches("video/").into(),
    };
    if facts.wide == 0 || facts.high == 0 {
        return Err(STRANGE.into());
    }
    Ok(Box::new(AndroidFilm { path: path.to_owned(), track, quick: None, facts }))
}

/// Copies a picture out of the memory of the codec.
fn picture((data, micros, f): Part<'_>, facts: &FilmFacts) -> Option<FilmFrame> {
    let n = |name| f.number(name).filter(|v| *v > 0).map(|v| v as usize);
    let (out_wide, out_high) = (n(c"width")?, n(c"height")?);
    let kind = f.number(c"color-format").unwrap_or(FLEXIBLE);
    let deep = kind == P010;
    let each = if deep { 2 } else { 1 };
    let line = n(c"stride").unwrap_or(0).max(out_wide * each);
    let rows = n(c"slice-height").unwrap_or(0).max(out_high);
    // A codec works in blocks, so its picture may be larger than the one of the film.
    let (wide, high) = (out_wide.min(facts.wide as usize), out_high.min(facts.high as usize));
    let half = (wide.div_ceil(2), high.div_ceil(2));
    let y = data.get(..line * (high - 1) + wide * each)?.to_vec();
    let colour = data.get(line * rows..)?;
    let (c, c_line) = if kind == PLANAR {
        // Blue and red lie one after the other and are put beside each other.
        let (step, red) = (line / 2, line / 2 * rows.div_ceil(2));
        let mut c = Vec::with_capacity(half.0 * 2 * half.1);
        for row in 0..half.1 {
            let (b, r) = (colour.get(row * step..)?.get(..half.0)?, colour.get(red + row * step..)?.get(..half.0)?);
            c.extend(b.iter().zip(r).flat_map(|(b, r)| [*b, *r]));
        }
        (c, half.0 * 2)
    } else {
        (colour.get(..line * (half.1 - 1) + half.0 * 2 * each)?.to_vec(), line)
    };
    let matrix = match f.number(c"color-standard") {
        Some(2 | 4) => Matrix::Bt601,
        Some(6) => Matrix::Bt2020,
        // Small films that say nothing are of the old kind.
        None if high.min(wide) < 700 => Matrix::Bt601,
        _ => Matrix::Bt709,
    };
    let mix = Mix { matrix, full: f.number(c"color-range") == Some(1), log: false };
    let pixels = FilmPixels::Feed { y, y_line: line as u32, c, c_line: c_line as u32, mix, deep };
    Some(FilmFrame { time: micros as f64 / 1e6, wide: wide as u32, high: high as u32, pixels })
}

impl Frames for AndroidFilm {
    fn facts(&self) -> &FilmFacts {
        &self.facts
    }

    fn seek(&mut self, time: f64) -> Result<(), String> {
        self.track.seek((time * 1e6) as i64, SeekMode::AMEDIAEXTRACTOR_SEEK_PREVIOUS_SYNC)
    }

    fn next(&mut self) -> Result<Option<FilmFrame>, String> {
        let facts = &self.facts;
        match self.track.next(|p| picture(p, facts))? {
            Some(Some(f)) => Ok(Some(f)),
            Some(None) => Err("a picture without planes".into()),
            None => Ok(None),
        }
    }

    fn near(&mut self, time: f64, _longest: u32) -> Option<FilmFrame> {
        if self.quick.is_none() {
            self.quick = Track::open(&self.path, "video/").map(|t| t.0);
        }
        let quick = self.quick.as_mut()?;
        quick.seek((time * 1e6) as i64, SeekMode::AMEDIAEXTRACTOR_SEEK_CLOSEST_SYNC).ok()?;
        let facts = &self.facts;
        quick.next(|p| picture(p, facts)).ok()??
    }
}

// ---- sound ----

struct AndroidSound {
    track: Track,
    rate: u32,
    long: u64,
    pairs: Vec<f32>,
    at: i64,
}

pub fn sound(path: &Path) -> Option<Box<dyn Samples>> {
    let (track, format, _) = Track::open(path, "audio/")?;
    let rate = format.number(c"sample-rate").filter(|r| *r > 0)? as u32;
    let long = (format.long(c"durationUs").unwrap_or(0) as f64 / 1e6 * f64::from(rate)) as u64;
    let mut s = AndroidSound { track, rate, long, pairs: Vec::new(), at: 0 };
    s.more();
    // Some codecs give twice the rate that the file names. The first part says it.
    if let Some(r) = s.track.gives.as_ref().and_then(|g| g.number(c"sample-rate")).filter(|r| *r > 0) {
        let r = r as u32;
        s.long = s.long * u64::from(r) / u64::from(rate);
        s.rate = r;
    }
    (!s.pairs.is_empty()).then(|| Box::new(s) as Box<dyn Samples>)
}

impl Stream for AndroidSound {
    fn long(&self) -> u64 {
        self.long
    }
    fn held(&mut self) -> (&mut Vec<f32>, &mut i64) {
        (&mut self.pairs, &mut self.at)
    }
    fn over(&self) -> bool {
        self.track.over
    }
    fn more(&mut self) {
        let part = self.track.next(|(data, micros, f)| {
            let channels = f.number(c"channel-count").unwrap_or(2).max(1) as usize;
            // 4 is fractions, everything else whole numbers of 16 bits.
            let all: Vec<f32> = if f.number(c"pcm-encoding") == Some(4) {
                data.as_chunks::<4>().0.iter().map(|b| f32::from_ne_bytes(*b)).collect()
            } else {
                data.as_chunks::<2>().0.iter().map(|b| f32::from(i16::from_ne_bytes(*b)) / 32768.0).collect()
            };
            let two = |c: &[f32]| [c[0], c[usize::from(c.len() > 1)]];
            (all.chunks_exact(channels).flat_map(two).collect::<Vec<f32>>(), micros)
        });
        match part {
            Ok(Some((some, micros))) => {
                if self.pairs.is_empty() {
                    self.at = (micros as f64 / 1e6 * f64::from(self.rate)).round() as i64;
                }
                self.pairs.extend(some);
            }
            Ok(None) => {}
            Err(_) => self.track.over = true,
        }
    }
    fn jump(&mut self, to: i64) {
        self.pairs.clear();
        let from = (to as f64 / f64::from(self.rate) - 0.12).max(0.0);
        if self.track.seek((from * 1e6) as i64, SeekMode::AMEDIAEXTRACTOR_SEEK_PREVIOUS_SYNC).is_err() {
            self.track.over = true;
        }
    }
}

impl Samples for AndroidSound {
    fn rate(&self) -> u32 {
        self.rate
    }
    fn long(&self) -> u64 {
        self.long
    }
    fn read(&mut self, from: i64, into: &mut [f32]) {
        stream(self, from, into);
    }
}
