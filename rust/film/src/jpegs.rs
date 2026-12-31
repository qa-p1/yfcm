//! Our own films: each picture a JPEG, the sound as plain numbers, in a MOV. Every program knows that since the nineties, it
//! needs no licence, and it can be cut anywhere. It takes much room.
use std::{
    collections::BTreeMap,
    path::Path,
    sync::{Arc, Mutex, mpsc},
    thread::JoinHandle,
};

use jpeg_encoder::{Encoder, ImageBuffer, JpegColorType, SamplingFactor};
use zune_jpeg::{JpegDecoder, zune_core::bytestream::ZCursor};

use crate::{
    FilmError, FilmWriter, Mix, Nv12, Planes, Spec, Written,
    mp4::{Mp4, PICTURES, Sample, Track, TrackKind},
};

/// Rows of brightness and colour for the encoder.
struct Rows<'a>(&'a Planes<'a>);
impl ImageBuffer for Rows<'_> {
    fn get_jpeg_color_type(&self) -> JpegColorType {
        JpegColorType::Ycbcr
    }
    fn width(&self) -> u16 {
        self.0.wide as u16
    }
    fn height(&self) -> u16 {
        self.0.high as u16
    }
    fn fill_buffers(&self, row: u16, buffers: &mut [Vec<u8>; 4]) {
        let (w, p) = (self.0.wide as usize, self.0);
        buffers[0].extend_from_slice(&p.y[row as usize * p.y_line..][..w]);
        let c = &p.c[row as usize / 2 * p.c_line..][..w.div_ceil(2) * 2];
        for (i, b) in buffers[1..3].iter_mut().enumerate() {
            b.extend(c.as_chunks::<2>().0.iter().flat_map(|c| [c[i]; 2]).take(w));
        }
    }
}

/// Packs one picture. Its colours have to be mixed as in a photo ([`Mix::Photo`]).
pub fn frame_jpeg(p: &Planes<'_>, quality: u8) -> Result<Vec<u8>, FilmError> {
    if !p.is_whole() || p.wide.max(p.high) > 65_535 {
        return Err(FilmError::Failed("a picture that is not whole".into()));
    }
    let mut out = Vec::with_capacity(p.y.len() / 6);
    let mut e = Encoder::new(&mut out, quality.clamp(1, 100));
    e.set_sampling_factor(SamplingFactor::F_2_2);
    e.encode_image(Rows(p)).map_err(|e| FilmError::Failed(e.to_string()))?;
    Ok(out)
}

/// Opens a packed picture as brightness and colour in half size, whatever halves the file has.
pub fn jpeg_frame(data: &[u8]) -> Result<Nv12, FilmError> {
    let bad = |e: &str| FilmError::Unknown(format!("a picture of this film is damaged: {e}"));
    let mut d = JpegDecoder::new(ZCursor::new(data));
    d.decode_headers().map_err(|e| bad(&format!("{e:?}")))?;
    let (wide, high) = d.dimensions().ok_or_else(|| bad("no size"))?;
    let mut raw = d.raw_output();
    let n = raw.num_components().ok_or_else(|| bad("no parts"))?;
    let layout = raw.layout().ok_or_else(|| bad("no layout"))?;
    if n != 1 && n != 3 {
        return Err(bad("strange colours"));
    }
    let layout: Vec<_> = layout[..n].iter().map(|l| (l.width, l.height, l.stride, l.byte_size)).collect();
    let mut parts: Vec<Vec<u8>> = layout.iter().map(|l| vec![0; l.3]).collect();
    raw.decode_into_planes(&mut parts.iter_mut().map(Vec::as_mut_slice).collect::<Vec<_>>())
        .map_err(|e| bad(&format!("{e:?}")))?;
    let mut out = Nv12::new(wide as u32, high as u32, Mix::Photo);
    for (to, from) in out.y.chunks_exact_mut(wide).zip(parts[0].chunks(layout[0].2)) {
        to.copy_from_slice(&from[..wide]);
    }
    let half = (wide.div_ceil(2), high.div_ceil(2));
    for i in 1..n {
        let (w, h, line, _) = layout[i];
        let (dx, dy) = (usize::from(w > half.0) + 1, usize::from(h > half.1) + 1);
        for (y, to) in out.c.chunks_exact_mut(half.0 * 2).enumerate() {
            let from = &parts[i][(y * dy).min(h - 1) * line..][..w];
            for (x, to) in to.as_chunks_mut::<2>().0.iter_mut().enumerate() {
                to[i - 1] = from[(x * dx).min(w - 1)];
            }
        }
    }
    Ok(out)
}

struct Shared {
    film: Mp4,
    /// Pictures that were packed before the ones in front of them.
    early: BTreeMap<u64, (u64, Vec<u8>)>,
    next: u64,
    failed: Option<FilmError>,
}

/// Writes films without a codec of the system. Pictures are packed on several threads and stay in their order.
pub struct Jpegs {
    shared: Arc<Mutex<Shared>>,
    work: Option<mpsc::SyncSender<(u64, u64, Nv12)>>,
    hands: Vec<JoinHandle<()>>,
    count: u64,
}

impl Jpegs {
    pub fn new(path: &Path, spec: &Spec) -> Result<Self, FilmError> {
        if spec.wide < 2 || spec.high < 2 || spec.wide.max(spec.high) > 16_384 {
            return Err(FilmError::Failed(format!("a film of {} by {}", spec.wide, spec.high)));
        }
        let mut tracks = vec![Track::pictures(TrackKind::Jpeg, spec.fps)];
        if let Some(s) = spec.sound {
            tracks.push(Track::sound(TrackKind::Pcm, s.rate));
        }
        let film = Mp4::new(path, spec, tracks)?;
        let shared = Arc::new(Mutex::new(Shared { film, early: BTreeMap::new(), next: 0, failed: None }));
        let quality = quality(spec);
        let hands = std::thread::available_parallelism().map_or(2, |n| n.get().clamp(2, 5) - 1);
        // Two pictures for each hand may wait. After that the giver waits, and it counts what it could not give.
        let (work, take) = mpsc::sync_channel::<(u64, u64, Nv12)>(hands);
        let take = Arc::new(Mutex::new(take));
        let hands = (0..hands)
            .map(|_| {
                let (take, shared) = (take.clone(), shared.clone());
                std::thread::spawn(move || {
                    loop {
                        let next = lock(&take).recv();
                        let Ok((i, time, p)) = next else { return };
                        let packed = frame_jpeg(&p.planes(), quality);
                        lock(&shared).put(i, time, packed);
                    }
                })
            })
            .collect();
        Ok(Self { shared, work: Some(work), hands, count: 0 })
    }
}

/// How well each picture is packed, out of the bits that somebody wants.
fn quality(spec: &Spec) -> u8 {
    if spec.mbit <= 0.0 {
        return 88;
    }
    let bits = f64::from(spec.mbit) * 1e6 / (f64::from(spec.wide) * f64::from(spec.high) * spec.fps.max(1.0));
    // Bits for each pixel of usual scenes, measured with this encoder.
    let steps = [(0.45, 40), (0.7, 60), (0.95, 72), (1.3, 82), (1.9, 88), (2.6, 92), (4.2, 96)];
    steps.iter().rev().find(|(b, _)| bits >= *b).map_or(30, |(_, q)| *q)
}

fn lock<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
}

impl Shared {
    fn put(&mut self, i: u64, time: u64, packed: Result<Vec<u8>, FilmError>) {
        match packed {
            Ok(data) => {
                self.early.insert(i, (time, data));
            }
            Err(e) => {
                self.failed.get_or_insert(e);
                self.early.insert(i, (time, Vec::new()));
            }
        }
        while let Some((time, data)) = self.early.remove(&self.next) {
            self.next += 1;
            if data.is_empty() {
                continue;
            }
            if let Err(e) = self.film.add(0, Sample { data: &data, time, key: true }) {
                self.failed.get_or_insert(e);
            }
        }
    }
}

impl FilmWriter for Jpegs {
    fn mix(&self) -> Mix {
        Mix::Photo
    }

    fn frame(&mut self, picture: &Planes<'_>, time: f64) -> Result<(), FilmError> {
        if let Some(e) = &lock(&self.shared).failed {
            return Err(e.clone());
        }
        let gone = || FilmError::Failed("the film is over".into());
        let step = (time.max(0.0) * f64::from(PICTURES)).round() as u64;
        let work = self.work.as_ref().ok_or_else(gone)?;
        work.send((self.count, step, Nv12::copy(picture))).map_err(|_| gone())?;
        self.count += 1;
        Ok(())
    }

    fn sound(&mut self, samples: &[f32]) -> Result<(), FilmError> {
        let mut s = lock(&self.shared);
        if s.film.tracks().len() < 2 {
            return Ok(());
        }
        let data: Vec<u8> =
            samples.iter().flat_map(|v| ((v.clamp(-1.0, 1.0) * 32767.0).round() as i16).to_le_bytes()).collect();
        s.film.add(1, Sample { data: &data, time: 0, key: true })
    }

    fn end(mut self: Box<Self>) -> Result<Written, FilmError> {
        self.work = None;
        for h in self.hands.drain(..) {
            let _ = h.join();
        }
        let shared = Arc::into_inner(self.shared).ok_or_else(|| FilmError::Failed("still at work".into()))?;
        shared.into_inner().unwrap_or_else(std::sync::PoisonError::into_inner).film.end()
    }
}
