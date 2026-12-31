//! Films on Windows: the source reader of Media Foundation.
use std::{path::Path, sync::OnceLock};

use windows::{
    Win32::{
        Media::MediaFoundation::{
            IMFMediaType, IMFSample, IMFSourceReader, MF_MT_AUDIO_NUM_CHANNELS, MF_MT_AUDIO_SAMPLES_PER_SECOND,
            MF_MT_DEFAULT_STRIDE, MF_MT_FRAME_RATE, MF_MT_FRAME_SIZE, MF_MT_MAJOR_TYPE, MF_MT_SUBTYPE,
            MF_MT_VIDEO_NOMINAL_RANGE, MF_MT_VIDEO_ROTATION, MF_MT_YUV_MATRIX, MF_PD_DURATION,
            MF_SOURCE_READER_ALL_STREAMS, MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING,
            MF_SOURCE_READER_FIRST_AUDIO_STREAM, MF_SOURCE_READER_FIRST_VIDEO_STREAM, MF_SOURCE_READER_MEDIASOURCE,
            MF_SOURCE_READERF_ENDOFSTREAM, MF_SOURCE_READERF_ERROR, MF_VERSION, MFAudioFormat_Float,
            MFCreateAttributes, MFCreateMediaType, MFCreateSourceReaderFromURL, MFMediaType_Audio, MFMediaType_Video,
            MFSTARTUP_LITE, MFStartup, MFVideoFormat_NV12,
        },
        System::Com::{CoIncrementMTAUsage, StructuredStorage::PROPVARIANT},
    },
    core::{GUID, HSTRING},
};
use yfcm_engine::{Matrix, Mix, cutting::Samples};

use super::{
    read::{FilmFacts, FilmFrame, FilmPixels, Frames},
    system::{STRANGE, Stream, stream},
};

const PICTURES: u32 = MF_SOURCE_READER_FIRST_VIDEO_STREAM.0 as u32;
const SOUND: u32 = MF_SOURCE_READER_FIRST_AUDIO_STREAM.0 as u32;
/// Steps of time in a second.
const STEPS: f64 = 1e7;

/// Media Foundation is started once and stays.
fn ready() -> bool {
    static READY: OnceLock<bool> = OnceLock::new();
    // SAFETY: both may be called from any thread, and are called once.
    *READY.get_or_init(|| unsafe { CoIncrementMTAUsage().is_ok() && MFStartup(MF_VERSION, MFSTARTUP_LITE).is_ok() })
}

/// A reader of one stream that gives plain pictures or plain sound.
struct Reader {
    raw: IMFSourceReader,
    stream: u32,
    gives: IMFMediaType,
    over: bool,
}
// SAFETY: a source reader may be used from any thread of the free apartment, and everything here needs `&mut`.
unsafe impl Send for Reader {}

impl Reader {
    fn open(path: &Path, stream: u32, processed: bool) -> windows::core::Result<Self> {
        let (major, minor) = if stream == PICTURES {
            (MFMediaType_Video, MFVideoFormat_NV12)
        } else {
            (MFMediaType_Audio, MFAudioFormat_Float)
        };
        // SAFETY: Media Foundation runs, and every object is held as long as it is used.
        unsafe {
            let mut attributes = None;
            MFCreateAttributes(&mut attributes, 1)?;
            if let (true, Some(a)) = (processed, &attributes) {
                a.SetUINT32(&MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING, 1)?;
            }
            let raw = MFCreateSourceReaderFromURL(&HSTRING::from(path), attributes.as_ref())?;
            raw.SetStreamSelection(MF_SOURCE_READER_ALL_STREAMS.0 as u32, false)?;
            raw.SetStreamSelection(stream, true)?;
            let want = MFCreateMediaType()?;
            want.SetGUID(&MF_MT_MAJOR_TYPE, &major)?;
            want.SetGUID(&MF_MT_SUBTYPE, &minor)?;
            raw.SetCurrentMediaType(stream, None, &want)?;
            let gives = raw.GetCurrentMediaType(stream)?;
            Ok(Self { raw, stream, gives, over: false })
        }
    }

    fn seconds(&self) -> f64 {
        // SAFETY: a question.
        unsafe { self.raw.GetPresentationAttribute(MF_SOURCE_READER_MEDIASOURCE.0 as u32, &MF_PD_DURATION) }
            .ok()
            .and_then(|v| u64::try_from(&v).ok())
            .map_or(0.0, |v| v as f64 / STEPS)
    }

    fn seek(&mut self, to: f64) -> Result<(), String> {
        self.over = false;
        let to = PROPVARIANT::from((to.max(0.0) * STEPS) as i64);
        // SAFETY: an empty name of a time format stands for steps of 100 nanoseconds.
        unsafe { self.raw.SetCurrentPosition(&GUID::zeroed(), &to) }.map_err(|e| e.message())
    }

    /// The next part and its time in seconds. Nothing at the end.
    fn next(&mut self) -> Result<Option<(IMFSample, f64)>, String> {
        while !self.over {
            let (mut flags, mut time, mut sample) = (0u32, 0i64, None);
            // SAFETY: each place has room for its answer.
            unsafe { self.raw.ReadSample(self.stream, 0, None, Some(&mut flags), Some(&mut time), Some(&mut sample)) }
                .map_err(|e| e.message())?;
            if flags & MF_SOURCE_READERF_ERROR.0 as u32 != 0 {
                return Err("the film broke off".into());
            }
            self.over = flags & MF_SOURCE_READERF_ENDOFSTREAM.0 as u32 != 0;
            // Another size or rate in the middle of a file.
            if flags & 0x30 != 0
                // SAFETY: a question.
                && let Ok(t) = unsafe { self.raw.GetCurrentMediaType(self.stream) }
            {
                self.gives = t;
            }
            if let Some(s) = sample {
                return Ok(Some((s, time as f64 / STEPS)));
            }
        }
        Ok(None)
    }

    fn number(&self, name: &GUID) -> Option<u32> {
        // SAFETY: a question.
        unsafe { self.gives.GetUINT32(name) }.ok()
    }
}

/// Two numbers that are kept in one.
fn pair(t: &IMFMediaType, name: &GUID) -> (u32, u32) {
    // SAFETY: a question.
    let v = unsafe { t.GetUINT64(name) }.unwrap_or(0);
    ((v >> 32) as u32, v as u32)
}

/// Hands out the bytes of a sample, all in one piece.
fn bytes<T>(s: &IMFSample, take: impl FnOnce(&[u8]) -> T) -> Option<T> {
    // SAFETY: the buffer is locked while its bytes are read, and says how many there are.
    unsafe {
        let b = s.ConvertToContiguousBuffer().ok()?;
        let (mut at, mut n) = (std::ptr::null_mut(), 0);
        b.Lock(&mut at, None, Some(&mut n)).ok()?;
        let out = (!at.is_null()).then(|| take(std::slice::from_raw_parts(at, n as usize)));
        let _ = b.Unlock();
        out
    }
}

struct WindowsFilm {
    path: std::path::PathBuf,
    processed: bool,
    reader: Reader,
    /// Another one for quick looks, so that they do not disturb the film that plays.
    quick: Option<Reader>,
    facts: FilmFacts,
}

pub fn film(path: &Path) -> Result<Box<dyn Frames>, String> {
    if !ready() {
        return Err(STRANGE.into());
    }
    let first = Reader::open(path, PICTURES, false).map(|r| (r, false));
    // Films with 10 bits need a step more to become usual ones.
    let (reader, processed) =
        first.or_else(|_| Reader::open(path, PICTURES, true).map(|r| (r, true))).map_err(|_| STRANGE.to_owned())?;
    // SAFETY: a question.
    let native = unsafe { reader.raw.GetNativeMediaType(PICTURES, 0) }.map_err(|_| STRANGE.to_owned())?;
    let ((wide, high), (up, down)) = (pair(&native, &MF_MT_FRAME_SIZE), pair(&native, &MF_MT_FRAME_RATE));
    // SAFETY: a question. The film lies turned to the left by this, so it is turned to the right.
    let turned = unsafe { native.GetUINT32(&MF_MT_VIDEO_ROTATION) }.unwrap_or(0) / 90;
    let out = pair(&reader.gives, &MF_MT_FRAME_SIZE);
    // The step more may have turned it already.
    let done = processed && turned % 2 == 1 && (out.0 > out.1) != (wide > high);
    let (wide, high) = if done { (high, wide) } else { (wide, high) };
    // SAFETY: a question.
    let codec = unsafe { native.GetGUID(&MF_MT_SUBTYPE) }.map(|g| g.data1.to_le_bytes()).unwrap_or_default();
    let facts = FilmFacts {
        wide,
        high,
        quarters: if done { 0 } else { (turned % 4) as u8 },
        fps: if up > 0 && down > 0 { f64::from(up) / f64::from(down) } else { 30.0 },
        seconds: reader.seconds(),
        sound: Reader::open(path, SOUND, false).is_ok(),
        codec: codec.iter().map(|b| char::from(*b)).collect(),
    };
    if wide == 0 || high == 0 {
        return Err(STRANGE.into());
    }
    Ok(Box::new(WindowsFilm { path: path.to_owned(), processed, reader, quick: None, facts }))
}

fn picture(r: &Reader, s: &IMFSample, time: f64, facts: &FilmFacts) -> Option<FilmFrame> {
    let (out_wide, out_high) = pair(&r.gives, &MF_MT_FRAME_SIZE);
    // A codec works in blocks, so its picture may be larger than the one of the film.
    let (wide, high) = (out_wide.min(facts.wide), out_high.min(facts.high));
    let line = r.number(&MF_MT_DEFAULT_STRIDE).filter(|l| *l >= out_wide && *l < 1 << 20).unwrap_or(out_wide);
    let matrix = match r.number(&MF_MT_YUV_MATRIX) {
        Some(2) => Matrix::Bt601,
        Some(4 | 5) => Matrix::Bt2020,
        None | Some(0) if high.min(wide) < 700 => Matrix::Bt601,
        _ => Matrix::Bt709,
    };
    let mix = Mix { matrix, full: r.number(&MF_MT_VIDEO_NOMINAL_RANGE) == Some(1), log: false };
    bytes(s, |data| {
        let (line_, rows) = (line as usize, out_high as usize);
        let half = (wide.div_ceil(2) as usize * 2, high.div_ceil(2) as usize);
        let y = data.get(..line_ * (high as usize - 1) + wide as usize)?.to_vec();
        let c = data.get(line_ * rows..)?.get(..line_ * (half.1 - 1) + half.0)?.to_vec();
        let pixels = FilmPixels::Feed { y, y_line: line, c, c_line: line, mix, deep: false };
        Some(FilmFrame { time, wide, high, pixels })
    })?
}

impl Frames for WindowsFilm {
    fn facts(&self) -> &FilmFacts {
        &self.facts
    }

    fn seek(&mut self, time: f64) -> Result<(), String> {
        self.reader.seek(time)
    }

    fn next(&mut self) -> Result<Option<FilmFrame>, String> {
        let Some((s, time)) = self.reader.next()? else { return Ok(None) };
        picture(&self.reader, &s, time, &self.facts).map(Some).ok_or_else(|| "a picture without planes".into())
    }

    fn near(&mut self, time: f64, _longest: u32) -> Option<FilmFrame> {
        if self.quick.is_none() {
            self.quick = Reader::open(&self.path, PICTURES, self.processed).ok();
        }
        let quick = self.quick.as_mut()?;
        // It begins at the picture before that stands alone.
        quick.seek(time).ok()?;
        let (s, time) = quick.next().ok()??;
        picture(quick, &s, time, &self.facts)
    }
}

// ---- sound ----

struct WindowsSound {
    reader: Reader,
    rate: u32,
    channels: usize,
    long: u64,
    pairs: Vec<f32>,
    at: i64,
}

pub fn sound(path: &Path) -> Option<Box<dyn Samples>> {
    if !ready() {
        return None;
    }
    let reader = Reader::open(path, SOUND, false).ok()?;
    let rate = reader.number(&MF_MT_AUDIO_SAMPLES_PER_SECOND).filter(|r| *r > 0)?;
    let channels = reader.number(&MF_MT_AUDIO_NUM_CHANNELS).filter(|c| *c > 0)? as usize;
    let long = (reader.seconds() * f64::from(rate)) as u64;
    Some(Box::new(WindowsSound { reader, rate, channels, long, pairs: Vec::new(), at: 0 }))
}

impl Stream for WindowsSound {
    fn long(&self) -> u64 {
        self.long
    }
    fn held(&mut self) -> (&mut Vec<f32>, &mut i64) {
        (&mut self.pairs, &mut self.at)
    }
    fn over(&self) -> bool {
        self.reader.over
    }
    fn more(&mut self) {
        let Ok(Some((s, time))) = self.reader.next() else {
            self.reader.over = true;
            return;
        };
        let n = self.channels;
        let some = bytes(&s, |b| {
            let all: Vec<f32> = b.as_chunks::<4>().0.iter().map(|b| f32::from_le_bytes(*b)).collect();
            all.chunks_exact(n).flat_map(|c| [c[0], c[usize::from(n > 1)]]).collect::<Vec<f32>>()
        });
        if self.pairs.is_empty() {
            self.at = (time * f64::from(self.rate)).round() as i64;
        }
        self.pairs.extend(some.unwrap_or_default());
    }
    fn jump(&mut self, to: i64) {
        self.pairs.clear();
        if self.reader.seek(to as f64 / f64::from(self.rate) - 0.12).is_err() {
            self.reader.over = true;
        }
    }
}

impl Samples for WindowsSound {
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
