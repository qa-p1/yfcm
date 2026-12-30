//! Takes pictures out of the feed while the camera is pulled to a side, or while time runs. The frames never go through
//! Dart: they are looked at here, and those that are needed are written beside the shot.
use std::{
    path::{Path, PathBuf},
    sync::mpsc,
    time::Duration,
};

use yfcm_core::{Exif, Params, Table};
use yfcm_engine::{
    Engine, EngineError, LiveSettings, Look, Picture, Pixels, Shot, Source, View,
    join::{Grey, Slit, Sweep, Swept},
    jpeg, save,
};

/// What the frames are for.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Watch {
    /// A long picture, to the right or upwards.
    Wide { upright: bool },
    /// Views from side to side.
    Views { count: u32 },
    /// A slit in front of the film, for so many seconds.
    Slit { runs: bool, down: bool, seconds: f32 },
    /// Frames one after the other, so many seconds apart.
    Row { count: u32, every: f32 },
}

/// A frame that was written, and where the camera was.
#[derive(Clone, Debug, PartialEq)]
pub struct Kept {
    pub file: String,
    pub along: f32,
    pub across: f32,
}

/// The growing picture on the screen.
struct Strip {
    wide: u32,
    high: u32,
    rgba: Vec<u8>,
    /// What is filled of it, along the way of the camera.
    from: u32,
    to: u32,
}

pub struct Watcher {
    what: Watch,
    folder: PathBuf,
    engine: Engine,
    plain: Look,
    sweep: Sweep,
    slit: Option<Slit>,
    strip: Strip,
    pub kept: Vec<Kept>,
    began: Option<Duration>,
    /// 0 to 1.
    pub done: f32,
    pub over: bool,
    /// Counts up when the strip changed.
    pub turn: u32,
    writer: mpsc::Sender<(PathBuf, Picture)>,
    written: Option<std::thread::JoinHandle<Result<(), String>>>,
}

/// Long side of the small copies that are followed, and of the strip across its way.
const SMALL: u32 = 192;
/// Parts of a picture that a long picture may have.
const LONGEST: f32 = 7.0;
/// Part of a picture between two that are kept.
const STEP: f32 = 0.14;
/// How far to the side the views go together, in parts of a picture. A hand's breadth, for somebody two steps away.
const ASIDE: f32 = 0.09;

impl Watcher {
    pub fn new(what: Watch, folder: &Path, gpu: std::sync::Arc<yfcm_engine::Gpu>) -> Self {
        let (writer, waiting) = mpsc::channel::<(PathBuf, Picture)>();
        let written = std::thread::spawn(move || {
            let mut said = Ok(());
            for (to, p) in waiting {
                let done = jpeg(&p, 94, &Exif::default())
                    .map_err(|e| e.to_string())
                    .and_then(|d| save(&to, &d).map_err(|e| format!("a frame cannot be saved: {e}")));
                if said.is_ok() {
                    said = done;
                }
            }
            said
        });
        let (upright, step) = match what {
            Watch::Wide { upright } => (upright, STEP),
            Watch::Views { count } => (false, ASIDE / (count.clamp(2, 6) - 1) as f32),
            _ => (false, 0.5),
        };
        let plain = Look::with(&gpu, &Params::default(), &Table::plain(2), 0.0);
        Self {
            what,
            folder: folder.to_owned(),
            engine: Engine::with(gpu),
            plain,
            sweep: Sweep::new(upright, step),
            slit: None,
            strip: Strip { wide: 0, high: 0, rgba: Vec::new(), from: 0, to: 0 },
            kept: Vec::new(),
            began: None,
            done: 0.0,
            over: false,
            turn: 0,
            writer,
            written: Some(written),
        }
    }

    pub fn what(&self) -> Watch {
        self.what
    }

    /// Seconds since the first frame.
    pub fn time(&self, now: Duration) -> f32 {
        self.began.map_or(0.0, |b| now.saturating_sub(b).as_secs_f32())
    }

    pub fn swept(&self) -> Swept {
        self.sweep.now()
    }

    /// The whole frame upright: how it is turned, and its shape. Long pictures and views take all that the lens sees, the
    /// others what is on the screen. Never mirrored, because the files are what the lens saw.
    fn upright(&self, source: &Source, s: &LiveSettings) -> (View, (f32, f32)) {
        let (w, h) = (source.size.0 as f32, source.size.1 as f32);
        let (w, h) = if s.quarters % 2 == 1 { (h, w) } else { (w, h) };
        let turned = View::turned(s.quarters, false);
        let zoom = s.zoom.max(1.0);
        let off = 0.5 - 0.5 / zoom;
        let part = View::part(off, off, 1.0 / zoom, 1.0 / zoom);
        if matches!(self.what, Watch::Wide { .. }) {
            return (turned.of(part), (w / zoom, h / zoom));
        }
        let shape = s.size.0 as f32 / s.size.1 as f32;
        let wide = if w / h > shape { h * shape } else { w };
        (turned.of(View::middle((w, h), shape)).of(part), (wide / zoom, wide / shape / zoom))
    }

    fn take(&mut self, source: &Source, size: (u32, u32), view: View) -> Result<Picture, EngineError> {
        let shot = Shot { view, ..Shot::new(size.0.max(1), size.1.max(1), 0) };
        self.engine.develop(source, &self.plain, &shot)
    }

    fn keep(&mut self, source: &Source, view: View, (w, h): (f32, f32), at: Swept) -> Result<(), EngineError> {
        // Not more than a photo of 12 megapixels has.
        let k = (4032.0 / w.max(h)).min(1.0);
        let p = self.take(source, ((w * k).round() as u32, (h * k).round() as u32), view)?;
        let file = format!("frame-{:03}.jpg", self.kept.len() + 1);
        let _ = self.writer.send((self.folder.join(&file), p));
        self.kept.push(Kept { file, along: at.along, across: at.across });
        Ok(())
    }

    /// The next frame of the feed.
    pub fn see(&mut self, source: &Source, now: Duration, settings: &LiveSettings) -> Result<(), EngineError> {
        if self.over {
            return Ok(());
        }
        let time = (now - *self.began.get_or_insert(now)).as_secs_f32();
        let (view, (w, h)) = self.upright(source, settings);
        match self.what {
            Watch::Wide { .. } | Watch::Views { .. } => {
                let k = SMALL as f32 / w.max(h);
                let small = ((w * k).round() as u32, (h * k).round() as u32);
                let p = self.take(source, small, view)?;
                let now = self.sweep.see(grey(&p), time);
                if let Watch::Views { count } = self.what {
                    self.done = (now.along.abs() / ASIDE).min(1.0);
                    if now.keep {
                        self.keep(source, view, (w, h), now)?;
                    }
                    self.over = self.kept.len() as u32 >= count;
                    if self.over {
                        self.done = 1.0;
                    }
                } else {
                    self.done = (now.along.abs() / (LONGEST - 1.0)).min(1.0);
                    if now.keep {
                        self.keep(source, view, (w, h), now)?;
                    }
                    self.over = self.done >= 1.0;
                    if !now.lost {
                        self.grow(&p, now);
                    }
                }
            }
            Watch::Slit { runs, down, seconds } => {
                let slit = self.slit.get_or_insert_with(|| {
                    let k = (1920.0 / w.max(h)).min(1.0);
                    Slit::new((w * k) as u32, (h * k) as u32, runs, down)
                });
                self.done = (time / seconds.max(0.5)).min(1.0);
                if let Some((n, [x, y, pw, ph])) = slit.due(self.done) {
                    let size = if down { (slit.wide, n) } else { (n, slit.high) };
                    let shot = Shot { view: view.of(View::part(x, y, pw, ph)), ..Shot::new(size.0, size.1, 0) };
                    let p = self.engine.develop(source, &self.plain, &shot)?;
                    if let Pixels::Eight(px) = &p.pixels {
                        slit.put(px, n);
                    }
                    self.turn += 1;
                }
                self.over = slit.is_full();
            }
            Watch::Row { count, every } => {
                if time >= self.kept.len() as f32 * every {
                    self.keep(source, view, (w, h), Swept::default())?;
                }
                self.done = self.kept.len() as f32 / count.max(1) as f32;
                self.over = self.kept.len() as u32 >= count;
            }
        }
        Ok(())
    }

    /// Lays the newest frame onto the strip, from its middle on, so that what is done stays as it is.
    fn grow(&mut self, p: &Picture, now: Swept) {
        let Watch::Wide { upright } = self.what else { return };
        let Pixels::Eight(px) = &p.pixels else { return };
        let s = &mut self.strip;
        let (w, h) = (p.wide, p.high);
        if s.rgba.is_empty() {
            // It may go to either side from the middle.
            let long = |v: u32| (v as f32 * LONGEST) as u32 * 2;
            (s.wide, s.high) = if upright { (w, long(h)) } else { (long(w), h) };
            s.rgba = vec![0; (s.wide * s.high * 4) as usize];
            s.from = u32::MAX;
        }
        let (n, room) = if upright { (h, s.high) } else { (w, s.wide) };
        let at = (room / 2) as i32 - (n / 2) as i32 + (now.along * n as f32).round() as i32;
        let aside = (now.across * if upright { w } else { h } as f32).round() as i32;
        let first = s.to == 0;
        for y in 0..h as i32 {
            for x in 0..w as i32 {
                // Along the way, counted from the start: to the right, or upwards.
                let along = if upright { h as i32 - 1 - y } else { x };
                if !first && (along * 2 < n as i32) == (now.along >= 0.0) {
                    continue;
                }
                let to = at + along;
                let (ox, oy) = if upright { (x + aside, s.high as i32 - 1 - to) } else { (to, y - aside) };
                if ox < 0 || oy < 0 || ox >= s.wide as i32 || oy >= s.high as i32 {
                    continue;
                }
                let (i, o) = (((y * w as i32 + x) * 4) as usize, ((oy * s.wide as i32 + ox) * 4) as usize);
                s.rgba[o..o + 3].copy_from_slice(&px[i..i + 3]);
                s.rgba[o + 3] = 255;
            }
        }
        s.from = s.from.min(at.clamp(0, room as i32) as u32);
        s.to = s.to.max((at + n as i32).clamp(1, room as i32) as u32);
        self.turn += 1;
    }

    /// What there is so far, without a look: wide, high, pixels. Of a slit all of it, of a strip what is filled.
    pub fn so_far(&self) -> Option<(u32, u32, Vec<u8>)> {
        if let Some(s) = &self.slit {
            return Some((s.wide, s.high, s.picture().to_vec()));
        }
        let s = &self.strip;
        if s.to <= s.from {
            return None;
        }
        let line = s.wide as usize * 4;
        if matches!(self.what, Watch::Wide { upright: true }) {
            // Upwards is towards the first rows.
            let (top, end) = ((s.high - s.to) as usize * line, (s.high - s.from) as usize * line);
            return Some((s.wide, s.to - s.from, s.rgba[top..end].to_vec()));
        }
        let (l, r) = (s.from as usize * 4, s.to as usize * 4);
        Some((s.to - s.from, s.high, s.rgba.chunks_exact(line).flat_map(|row| &row[l..r]).copied().collect()))
    }

    /// The end. Waits until everything is on the disk, and writes the picture of a slit.
    pub fn finish(mut self) -> Result<Vec<Kept>, String> {
        let slit = self.slit.take();
        let Self { writer, written, folder, mut kept, .. } = self;
        drop(writer);
        if let Some(w) = written {
            w.join().map_err(|_| "the writer stopped".to_owned())??;
        }
        if let Some(s) = slit {
            let (wide, high, px) = s.cut();
            let p = Picture { wide, high, pixels: Pixels::Eight(px) };
            let data = jpeg(&p, 95, &Exif::default()).map_err(|e| e.to_string())?;
            save(&folder.join("original.jpg"), &data).map_err(|e| format!("the picture cannot be saved: {e}"))?;
            kept.push(Kept { file: "original.jpg".into(), along: 0.0, across: 0.0 });
        }
        Ok(kept)
    }
}

/// Half as large, as brightness.
fn grey(p: &Picture) -> Grey {
    let Pixels::Eight(px) = &p.pixels else { return Grey::new(0, 0, Vec::new()) };
    let (w, h) = (p.wide as usize / 2, p.high as usize / 2);
    let line = p.wide as usize;
    let one = |i: usize| (f32::from(px[i]) * 0.3 + f32::from(px[i + 1]) * 0.6 + f32::from(px[i + 2]) * 0.1) / 255.0;
    let v = (0..w * h)
        .map(|i| {
            let k = (i / w * 2 * line + i % w * 2) * 4;
            (one(k) + one(k + 4) + one(k + line * 4) + one(k + line * 4 + 4)) / 4.0
        })
        .collect();
    Grey::new(w, h, v)
}
