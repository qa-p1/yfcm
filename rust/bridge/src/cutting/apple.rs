//! Films on iPhone and Mac: AVAssetReader for picture after picture, AVAssetImageGenerator for a quick look.
use std::{path::Path, ptr::NonNull};

use objc2::{
    AnyThread as _,
    rc::{Retained, autoreleasepool},
    runtime::AnyObject,
};
use objc2_av_foundation::{
    AVAssetImageGenerator, AVAssetReader, AVAssetReaderOutput, AVAssetReaderStatus, AVAssetReaderTrackOutput,
    AVAssetTrack, AVMediaCharacteristicContainsHDRVideo, AVMediaTypeAudio, AVMediaTypeVideo, AVURLAsset,
    AVVideoColorPrimaries_ITU_R_709_2, AVVideoColorPrimariesKey, AVVideoColorPropertiesKey,
    AVVideoTransferFunction_ITU_R_709_2, AVVideoTransferFunctionKey, AVVideoYCbCrMatrix_ITU_R_709_2,
    AVVideoYCbCrMatrixKey,
};
use objc2_avf_audio::{
    AVFormatIDKey, AVLinearPCMBitDepthKey, AVLinearPCMIsBigEndianKey, AVLinearPCMIsFloatKey,
    AVLinearPCMIsNonInterleaved, AVNumberOfChannelsKey, AVSampleRateKey,
};
use objc2_core_foundation::{CFString, CGPoint, CGRect, CGSize};
use objc2_core_graphics::{
    CGBitmapContextCreate, CGColorSpace, CGContext, CGImage, CGImageAlphaInfo, kCGColorSpaceSRGB,
};
use objc2_core_media::{CMFormatDescription, CMSampleBuffer, CMTime, CMTimeRange, kCMTimePositiveInfinity};
use objc2_core_video::{
    CVBuffer, CVPixelBuffer, CVPixelBufferGetBaseAddressOfPlane, CVPixelBufferGetBytesPerRowOfPlane,
    CVPixelBufferGetHeight, CVPixelBufferGetPixelFormatType, CVPixelBufferGetPlaneCount, CVPixelBufferGetWidth,
    CVPixelBufferLockBaseAddress, CVPixelBufferLockFlags, CVPixelBufferUnlockBaseAddress, kCVImageBufferYCbCrMatrixKey,
    kCVPixelBufferPixelFormatTypeKey, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
    kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
};
use objc2_foundation::{NSDictionary, NSNumber, NSString, NSURL};
use yfcm_engine::{
    Matrix, Mix,
    cutting::{RATE, Samples},
};

use super::{
    read::{FilmFacts, FilmFrame, FilmPixels, Frames},
    system::STRANGE,
};

/// `lpcm`
const PLAIN_SOUND: u32 = 0x6C70_636D;
/// Steps in a second for times that are made here.
const STEPS: i32 = 90_000;

type Settings = Retained<NSDictionary<NSString, AnyObject>>;

fn settings(pairs: &[(&NSString, &AnyObject)]) -> Settings {
    let (keys, values): (Vec<&NSString>, Vec<&AnyObject>) = pairs.iter().copied().unzip();
    NSDictionary::from_slices(&keys, &values)
}

fn time(seconds: f64) -> CMTime {
    // SAFETY: plain numbers go in.
    unsafe { CMTime::with_seconds(seconds.max(0.0), STEPS) }
}

fn asset(path: &Path) -> Option<Retained<AVURLAsset>> {
    let url = NSURL::fileURLWithPath(&NSString::from_str(path.to_str()?));
    // SAFETY: no options are given.
    Some(unsafe { AVURLAsset::URLAssetWithURL_options(&url, None) })
}

/// The first track with pictures, or with sound.
fn track(asset: &AVURLAsset, pictures: bool) -> Option<Retained<AVAssetTrack>> {
    // SAFETY: both are constants of the system.
    let kind = unsafe { if pictures { AVMediaTypeVideo } else { AVMediaTypeAudio } }?;
    // SAFETY: the file lies on the disk, so this only reads it. It is never called on the main thread.
    #[allow(deprecated)]
    unsafe { asset.tracksWithMediaType(kind) }.firstObject()
}

/// Starts to read `track` at `from` seconds.
fn start(
    asset: &AVURLAsset,
    track: &AVAssetTrack,
    how: &NSDictionary<NSString, AnyObject>,
    from: f64,
) -> Result<(Retained<AVAssetReader>, Retained<AVAssetReaderTrackOutput>), String> {
    // SAFETY: the settings ask for plain pictures or plain sound, and the track belongs to the asset.
    unsafe {
        let reader = AVAssetReader::assetReaderWithAsset_error(asset).map_err(|e| e.to_string())?;
        let out = AVAssetReaderTrackOutput::assetReaderTrackOutputWithTrack_outputSettings(track, Some(how));
        out.setAlwaysCopiesSampleData(false);
        let as_output: &AVAssetReaderOutput = &out;
        if !reader.canAddOutput(as_output) {
            return Err(STRANGE.into());
        }
        reader.addOutput(as_output);
        reader.setTimeRange(CMTimeRange { start: time(from), duration: kCMTimePositiveInfinity });
        if !reader.startReading() {
            return Err(reader.error().map_or_else(|| STRANGE.into(), |e| e.to_string()));
        }
        Ok((reader, out))
    }
}

struct AppleFilm {
    asset: Retained<AVURLAsset>,
    track: Retained<AVAssetTrack>,
    how: Settings,
    reading: Option<(Retained<AVAssetReader>, Retained<AVAssetReaderTrackOutput>)>,
    looking: Option<Retained<AVAssetImageGenerator>>,
    facts: FilmFacts,
    log: bool,
}
// SAFETY: these objects may be used from any thread, one at a time, and the reader is behind `&mut`.
unsafe impl Send for AppleFilm {}

pub fn film(path: &Path) -> Result<Box<dyn Frames>, String> {
    autoreleasepool(|_| {
        let asset = asset(path).ok_or(STRANGE)?;
        let track = track(&asset, true).ok_or(STRANGE)?;
        // SAFETY: only questions about a file on the disk.
        #[allow(deprecated)]
        let (size, turn, fps, long, hdr, sound, formats) = unsafe {
            (
                track.naturalSize(),
                track.preferredTransform(),
                f64::from(track.nominalFrameRate()),
                asset.duration().seconds(),
                AVMediaCharacteristicContainsHDRVideo.is_some_and(|c| track.hasMediaCharacteristic(c)),
                !asset.tracksWithMediaType(AVMediaTypeAudio.ok_or(STRANGE)?).is_empty(),
                track.formatDescriptions(),
            )
        };
        let (mut codec, mut log) = (String::new(), false);
        if let Some(f) = formats.firstObject() {
            // SAFETY: the system says that this list holds descriptions of formats, and nothing else.
            let f: &CMFormatDescription = unsafe { &*Retained::as_ptr(&f).cast::<CMFormatDescription>() };
            // SAFETY: only questions.
            let (kind, more) = unsafe { (f.media_sub_type(), f.extensions()) };
            codec = kind.to_be_bytes().iter().map(|b| char::from(*b)).collect();
            // The name of this word is newer than the oldest system, so the text is looked through.
            log = more.is_some_and(|m| format!("{m:?}").contains("LogTransferFunction"));
        }
        // The signs of the first two rows say how it is turned.
        let sign = |v: f64| {
            if v > 0.5 {
                1
            } else if v < -0.5 {
                -1
            } else {
                0
            }
        };
        let quarters = match (sign(turn.a), sign(turn.b), sign(turn.c), sign(turn.d)) {
            (0, 1, -1, 0) => 1,
            (-1, 0, 0, -1) => 2,
            (0, -1, 1, 0) => 3,
            _ => 0,
        };
        let format = if log {
            kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        } else {
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        };
        let format = NSNumber::new_u32(format);
        // SAFETY: a constant of the system, and a `CFString` is an `NSString`.
        let format_key: &NSString =
            unsafe { &*std::ptr::from_ref::<CFString>(kCVPixelBufferPixelFormatTypeKey).cast() };
        let mut pairs: Vec<(&NSString, &AnyObject)> = vec![(format_key, &format)];
        // Films with more light than the screen of a picture come as usual ones.
        // SAFETY: constants of the system.
        let usual = unsafe {
            match (
                (AVVideoColorPrimariesKey, AVVideoColorPrimaries_ITU_R_709_2),
                (AVVideoTransferFunctionKey, AVVideoTransferFunction_ITU_R_709_2),
                (AVVideoYCbCrMatrixKey, AVVideoYCbCrMatrix_ITU_R_709_2),
            ) {
                ((Some(a), Some(x)), (Some(b), Some(y)), (Some(c), Some(z))) => {
                    Some(settings(&[(a, x), (b, y), (c, z)]))
                }
                _ => None,
            }
        };
        // SAFETY: a constant of the system.
        if let (true, Some(usual), Some(key)) = (hdr && !log, &usual, unsafe { AVVideoColorPropertiesKey }) {
            pairs.push((key, usual));
        }
        let facts = FilmFacts {
            wide: size.width.abs().round() as u32,
            high: size.height.abs().round() as u32,
            quarters,
            fps: if fps > 0.0 { fps } else { 30.0 },
            seconds: if long.is_finite() { long } else { 0.0 },
            sound,
            codec,
        };
        let how = settings(&pairs);
        let mut film = AppleFilm { asset, track, how, reading: None, looking: None, facts, log };
        film.seek(0.0)?;
        Ok(Box::new(film) as Box<dyn Frames>)
    })
}

/// Copies the planes of a picture.
fn copied(b: &CVPixelBuffer, time: f64, log: bool) -> Option<FilmFrame> {
    let format = CVPixelBufferGetPixelFormatType(b);
    let deep = format == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange;
    let full = format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange;
    if CVPixelBufferGetPlaneCount(b) != 2 {
        return None;
    }
    // SAFETY: a key of the system, and nobody writes the answer.
    let named = unsafe { CVBuffer::attachment(b, kCVImageBufferYCbCrMatrixKey, std::ptr::null_mut()) };
    let named = named.map(|n| format!("{n:?}")).unwrap_or_default();
    let matrix = match () {
        () if named.contains("2020") => Matrix::Bt2020,
        () if named.contains("601") => Matrix::Bt601,
        () => Matrix::Bt709,
    };
    let (wide, high) = (CVPixelBufferGetWidth(b), CVPixelBufferGetHeight(b));
    // SAFETY: it is unlocked below, and only read in between.
    if unsafe { CVPixelBufferLockBaseAddress(b, CVPixelBufferLockFlags::ReadOnly) } != 0 {
        return None;
    }
    let plane = |n: usize, rows: usize, row: usize| {
        let (at, line) = (CVPixelBufferGetBaseAddressOfPlane(b, n), CVPixelBufferGetBytesPerRowOfPlane(b, n));
        if at.is_null() || line < row || rows == 0 {
            return None;
        }
        // SAFETY: the plane is locked, and has `rows` rows of `line` bytes, of which the last may end early.
        Some((unsafe { std::slice::from_raw_parts(at.cast::<u8>(), line * (rows - 1) + row) }.to_vec(), line as u32))
    };
    let each = if deep { 2 } else { 1 };
    let y = plane(0, high, wide * each);
    let c = plane(1, high.div_ceil(2), wide.div_ceil(2) * 2 * each);
    // SAFETY: it was locked above.
    unsafe { CVPixelBufferUnlockBaseAddress(b, CVPixelBufferLockFlags::ReadOnly) };
    let ((y, y_line), (c, c_line)) = (y?, c?);
    let mix = Mix { matrix, full, log };
    let pixels = FilmPixels::Feed { y, y_line, c, c_line, mix, deep };
    Some(FilmFrame { time, wide: wide as u32, high: high as u32, pixels })
}

impl Frames for AppleFilm {
    fn facts(&self) -> &FilmFacts {
        &self.facts
    }

    fn seek(&mut self, to: f64) -> Result<(), String> {
        autoreleasepool(|_| {
            if let Some((old, _)) = self.reading.take() {
                // SAFETY: it was started.
                unsafe { old.cancelReading() };
            }
            // Two pictures earlier, so that the one that is seen at `to` is surely among them.
            let from = to - 2.0 / self.facts.fps.max(1.0);
            self.reading = Some(start(&self.asset, &self.track, &self.how, from)?);
            Ok(())
        })
    }

    fn next(&mut self) -> Result<Option<FilmFrame>, String> {
        autoreleasepool(|_| {
            let Some((reader, out)) = &self.reading else { return Ok(None) };
            loop {
                // SAFETY: the reader was started and is used by one thread at a time.
                let Some(sample) = (unsafe { out.copyNextSampleBuffer() }) else {
                    // SAFETY: only questions.
                    return match unsafe { reader.status() } {
                        AVAssetReaderStatus::Failed => {
                            // SAFETY: as above.
                            Err(unsafe { reader.error() }
                                .map_or_else(|| "the film broke off".into(), |e| e.to_string()))
                        }
                        _ => Ok(None),
                    };
                };
                // SAFETY: only questions. An image buffer of a reader for pictures is a pixel buffer.
                let (image, at) = unsafe { (sample.image_buffer(), sample.presentation_time_stamp().seconds()) };
                // Some samples only say that a stretch begins or ends.
                let Some(image) = image else { continue };
                return copied(&image, at, self.log).map(Some).ok_or_else(|| "a picture without planes".into());
            }
        })
    }

    fn near(&mut self, at: f64, longest: u32) -> Option<FilmFrame> {
        autoreleasepool(|_| {
            let looking = self.looking.get_or_insert_with(|| {
                // SAFETY: the asset is open. A picture half a second beside is near enough.
                unsafe {
                    let g = AVAssetImageGenerator::initWithAsset(AVAssetImageGenerator::alloc(), &self.asset);
                    g.setRequestedTimeToleranceBefore(time(0.5));
                    g.setRequestedTimeToleranceAfter(time(0.5));
                    g
                }
            });
            let side = f64::from(longest.max(16));
            // SAFETY: nobody waits for the time that it became.
            #[allow(deprecated)]
            let image = unsafe {
                looking.setMaximumSize(CGSize { width: side, height: side });
                looking.copyCGImageAtTime_actualTime_error(time(at), std::ptr::null_mut())
            }
            .ok()?;
            drawn(&image, at)
        })
    }
}

/// A picture of the system as plain bytes.
fn drawn(image: &CGImage, at: f64) -> Option<FilmFrame> {
    let (wide, high) = (CGImage::width(Some(image)), CGImage::height(Some(image)));
    if wide == 0 || high == 0 {
        return None;
    }
    let mut px = vec![0u8; wide * high * 4];
    // SAFETY: a name of the system.
    let space = CGColorSpace::with_name(Some(unsafe { kCGColorSpaceSRGB }))?;
    // SAFETY: the memory has `high` rows of `wide` pixels with four bytes and outlives the canvas.
    let canvas = unsafe {
        CGBitmapContextCreate(
            px.as_mut_ptr().cast(),
            wide,
            high,
            8,
            wide * 4,
            Some(&space),
            CGImageAlphaInfo::NoneSkipLast.0,
        )
    }?;
    let all = CGRect { origin: CGPoint { x: 0.0, y: 0.0 }, size: CGSize { width: wide as f64, height: high as f64 } };
    CGContext::draw_image(Some(&canvas), all, Some(image));
    drop(canvas);
    Some(FilmFrame { time: at, wide: wide as u32, high: high as u32, pixels: FilmPixels::Screen(px) })
}

// ---- sound ----

struct AppleSound {
    asset: Retained<AVURLAsset>,
    track: Retained<AVAssetTrack>,
    how: Settings,
    reading: Option<(Retained<AVAssetReader>, Retained<AVAssetReaderTrackOutput>)>,
    long: u64,
    pairs: Vec<f32>,
    at: i64,
    over: bool,
}
// SAFETY: as for the film.
unsafe impl Send for AppleSound {}

pub fn sound(path: &Path) -> Option<Box<dyn Samples>> {
    autoreleasepool(|_| {
        let asset = asset(path)?;
        let track = track(&asset, false)?;
        // SAFETY: a question about a file on the disk.
        let long = unsafe { asset.duration().seconds() };
        let numbers = [
            NSNumber::new_u32(PLAIN_SOUND),
            NSNumber::new_f64(f64::from(RATE)),
            NSNumber::new_u32(2),
            NSNumber::new_u32(32),
            NSNumber::new_bool(true),
            NSNumber::new_bool(false),
            NSNumber::new_bool(false),
        ];
        // SAFETY: constants of the system.
        let keys = unsafe {
            [
                AVFormatIDKey?,
                AVSampleRateKey?,
                AVNumberOfChannelsKey?,
                AVLinearPCMBitDepthKey?,
                AVLinearPCMIsFloatKey?,
                AVLinearPCMIsBigEndianKey?,
                AVLinearPCMIsNonInterleaved?,
            ]
        };
        let pairs: Vec<(&NSString, &AnyObject)> =
            keys.iter().zip(&numbers).map(|(k, n)| (*k, &***n as &AnyObject)).collect();
        let how = settings(&pairs);
        let long = if long.is_finite() { (long * f64::from(RATE)) as u64 } else { 0 };
        let mut s = AppleSound { asset, track, how, reading: None, long, pairs: Vec::new(), at: 0, over: false };
        s.jump(0);
        s.more().then(|| Box::new(s) as Box<dyn Samples>)
    })
}

impl AppleSound {
    fn jump(&mut self, to: i64) {
        if let Some((old, _)) = self.reading.take() {
            // SAFETY: it was started.
            unsafe { old.cancelReading() };
        }
        self.pairs.clear();
        // Packed sound needs a part before it finds its feet.
        let from = (to as f64 / f64::from(RATE) - 0.12).max(0.0);
        self.at = (from * f64::from(RATE)) as i64;
        self.reading = start(&self.asset, &self.track, &self.how, from).ok();
        self.over = self.reading.is_none();
    }

    fn more(&mut self) -> bool {
        autoreleasepool(|_| {
            let sample: Option<Retained<CMSampleBuffer>> =
                // SAFETY: the reader was started and is used by one thread at a time.
                self.reading.as_ref().and_then(|(_, out)| unsafe { out.copyNextSampleBuffer() });
            let Some(sample) = sample else {
                self.over = true;
                return false;
            };
            // SAFETY: only questions.
            let (data, time) = unsafe { (sample.data_buffer(), sample.presentation_time_stamp().seconds()) };
            let Some(data) = data else { return true };
            // SAFETY: a question.
            let n = unsafe { data.data_length() } / 4;
            let mut some = vec![0.0f32; n];
            let Some(to) = NonNull::new(some.as_mut_ptr()) else { return true };
            // SAFETY: there is room for `n` numbers of four bytes, and they are copied whole.
            if n == 0 || unsafe { data.copy_data_bytes(0, n * 4, to.cast()) } != 0 {
                return true;
            }
            let at = (time * f64::from(RATE)).round() as i64;
            if self.pairs.is_empty() && time.is_finite() {
                self.at = at;
            }
            self.pairs.extend(some);
            true
        })
    }
}

impl Samples for AppleSound {
    fn rate(&self) -> u32 {
        RATE
    }
    fn long(&self) -> u64 {
        self.long
    }
    fn read(&mut self, from: i64, into: &mut [f32]) {
        super::system::stream(self, from, into);
    }
}

impl super::system::Stream for AppleSound {
    fn long(&self) -> u64 {
        self.long
    }
    fn held(&mut self) -> (&mut Vec<f32>, &mut i64) {
        (&mut self.pairs, &mut self.at)
    }
    fn over(&self) -> bool {
        self.over
    }
    fn more(&mut self) {
        Self::more(self);
    }
    fn jump(&mut self, to: i64) {
        Self::jump(self, to);
    }
}
