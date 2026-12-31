//! Writes a cut film as a file. It goes on by itself, says how far it is, and can be stopped.
use std::{
    path::{Path, PathBuf},
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, Ordering},
        mpsc,
    },
};

use yfcm_core::{Recipe, cut::Cutting};
use yfcm_engine::{FileMix, Files, Frame, Grab, Picture, Pixels, cutting::RATE, wgpu};
use yfcm_film::{FilmError, Kind, Mix, Planes, Sound, Spec};

use super::stage::{Stage, mixer};
use crate::{film::open_writer, rooms::hold};

/// What a film of pictures and sound is made of, whoever makes it.
pub trait Show: Send {
    fn long(&self) -> f64;
    fn draw(&mut self, t: f64, size: (u32, u32)) -> Result<wgpu::Texture, String>;
    fn read(&mut self, texture: &wgpu::Texture, into: &mut Frame) -> Result<(), String>;
    /// Fills pairs of sound, beginning at the pair `from`. False when all of it is silent.
    fn sound(&mut self, from: i64, into: &mut [f32]);
    fn is_silent(&self) -> bool;
}

/// A cut film.
pub struct Cut {
    stage: Stage,
    mixer: yfcm_engine::cutting::Mixer,
}
impl Cut {
    pub fn new(folder: &Path, cut: Cutting, base: Recipe) -> Result<Self, String> {
        let mixer = mixer(folder, &cut, &base);
        Ok(Self { stage: Stage::new(folder, cut, base)?, mixer })
    }
    pub fn stage(&mut self) -> &mut Stage {
        &mut self.stage
    }
}
impl Show for Cut {
    fn long(&self) -> f64 {
        self.stage.long()
    }
    fn draw(&mut self, t: f64, size: (u32, u32)) -> Result<wgpu::Texture, String> {
        // The system may take the codec away for a moment, when another app is opened. Then it is asked once more.
        self.stage.draw(t, size).or_else(|_| {
            let cut = self.stage.cut().clone();
            self.stage.change(cut);
            self.stage.forget();
            self.stage.draw(t, size)
        })
    }
    fn read(&mut self, texture: &wgpu::Texture, into: &mut Frame) -> Result<(), String> {
        self.stage.composer().read(texture, into).map_err(|e| e.to_string())
    }
    fn sound(&mut self, from: i64, into: &mut [f32]) {
        self.mixer.mix(from, into);
    }
    fn is_silent(&self) -> bool {
        self.mixer.is_silent()
    }
}

#[derive(Clone, Debug, Default)]
pub struct Progress {
    /// 0 to 1.
    pub done: f64,
    pub over: bool,
    /// `full`, `stopped`, `strange`, or the words of a system.
    pub trouble: Option<String>,
    pub bytes: u64,
    pub seconds: f64,
    pub wide: u32,
    pub high: u32,
}

pub struct Export {
    now: Arc<Mutex<Progress>>,
    stop: Arc<AtomicBool>,
}

/// How the file is packed.
pub enum Pack {
    Film {
        kind: Kind,
        mbit: f32,
        camera: String,
        taken: String,
        place: Option<(f64, f64)>,
        live: Option<yfcm_film::LiveMark>,
    },
    Gif,
}

impl Export {
    /// Begins it. `make` runs on the thread of the export, because opening films takes a moment.
    pub fn start(
        make: impl FnOnce() -> Result<(Box<dyn Show>, (u32, u32), f64), String> + Send + 'static,
        to: PathBuf,
        pack: Pack,
    ) -> Result<Self, String> {
        let (now, stop) = (Arc::new(Mutex::new(Progress::default())), Arc::new(AtomicBool::new(false)));
        let (n, s) = (now.clone(), stop.clone());
        std::thread::Builder::new()
            .name("film export".into())
            .spawn(move || {
                let done = make().and_then(|(show, size, pace)| {
                    {
                        let mut n = hold(&n);
                        (n.wide, n.high) = size;
                    }
                    match pack {
                        Pack::Gif => gif(show, size, pace, &to, &n, &s),
                        pack => film(show, size, pace, &to, pack, &n, &s),
                    }
                });
                let mut n = hold(&n);
                n.trouble = done.err();
                if n.trouble.is_none() {
                    n.done = 1.0;
                }
                n.over = true;
            })
            .map_err(|e| e.to_string())?;
        Ok(Self { now, stop })
    }

    pub fn now(&self) -> Progress {
        hold(&self.now).clone()
    }

    pub fn stop(&self) {
        self.stop.store(true, Ordering::Relaxed);
    }
}
impl Drop for Export {
    fn drop(&mut self) {
        self.stop();
    }
}

fn said(e: FilmError) -> String {
    match e {
        FilmError::Full => "full".into(),
        e => e.to_string(),
    }
}

const STOPPED: &str = "stopped";

/// One piece of work for the thread that packs.
type Part = (Grab, f64, Vec<f32>);

fn film(
    mut show: Box<dyn Show>,
    size: (u32, u32),
    pace: f64,
    to: &Path,
    pack: Pack,
    now: &Mutex<Progress>,
    stop: &AtomicBool,
) -> Result<(), String> {
    let Pack::Film { kind, mbit, camera, taken, place, live } = pack else { return Err("not a film".into()) };
    let sound = (!show.is_silent()).then_some(Sound { rate: RATE, channels: 2 });
    let spec = Spec {
        wide: size.0,
        high: size.1,
        fps: pace,
        kind,
        mbit,
        sound,
        camera,
        taken,
        place,
        live,
        ..Spec::default()
    };
    let mut writer = open_writer(to, &spec).map_err(said)?;
    let mix = writer.mix();
    let how = match mix {
        Mix::Photo => FileMix::Photo,
        Mix::Film => FileMix::Film,
    };
    // The card mixes the colours for the file, which is much quicker than doing it here.
    let mut files = Files::new(&crate::rooms::gpu().map_err(|e| e.to_string())?);
    let count = (show.long() * pace).round().max(1.0) as u64;
    // Drawing and packing go on side by side, and memory for two pictures is enough between them.
    let (give, take) = mpsc::sync_channel::<Part>(2);
    let (back, empty) = mpsc::channel::<Grab>();
    let done = std::thread::scope(|s| {
        let packing = s.spawn(move || {
            for (frame, time, sound) in take {
                let picture = Planes {
                    wide: frame.wide,
                    high: frame.high,
                    y: &frame.y,
                    y_line: frame.wide as usize,
                    c: &frame.c,
                    c_line: frame.wide.div_ceil(2) as usize * 2,
                    mix,
                };
                writer.frame(&picture, time).map_err(said)?;
                if !sound.is_empty() {
                    writer.sound(&sound).map_err(said)?;
                }
                let _ = back.send(frame);
            }
            Ok::<_, String>(writer)
        });
        let mut draw = || -> Result<(), String> {
            let mut heard = 0i64;
            for i in 0..count {
                if stop.load(Ordering::Relaxed) {
                    return Err(STOPPED.into());
                }
                let t = i as f64 / pace;
                let texture = show.draw(t, size)?;
                let mut frame = empty.try_recv().unwrap_or_default();
                let view = texture.create_view(&Default::default());
                files.grab(&view, size, how, &mut frame).map_err(|e| e.to_string())?;
                let mut some = Vec::new();
                if sound.is_some() {
                    let end = ((i + 1) as f64 / pace * f64::from(RATE)).round() as i64;
                    some.resize((end - heard) as usize * 2, 0.0);
                    show.sound(heard, &mut some);
                    heard = end;
                }
                if give.send((frame, t, some)).is_err() {
                    // The packing broke off and says why below.
                    return Ok(());
                }
                hold(now).done = (i + 1) as f64 / count as f64 * 0.99;
            }
            Ok(())
        };
        let drawn = draw();
        // Without this the packing would wait for more.
        drop(give);
        let writer = packing.join().unwrap_or_else(|_| Err("the packing broke off".into()));
        match (drawn, writer) {
            (Err(e), _) | (_, Err(e)) => Err(e),
            (Ok(()), Ok(w)) => Ok(w),
        }
    });
    let made = done.and_then(|w| w.end().map_err(said));
    match made {
        Ok(w) => {
            let mut n = hold(now);
            (n.bytes, n.seconds) = (w.bytes, w.seconds);
            Ok(())
        }
        Err(e) => {
            // Half of a film is of no use here, the cut can make it again.
            let _ = std::fs::remove_file(yfcm_film::part(to));
            Err(e)
        }
    }
}

/// Pictures that a GIF may have. More would fill the memory and be larger than a film.
pub const GIF_MOST: u64 = 360;

fn gif(
    mut show: Box<dyn Show>,
    size: (u32, u32),
    pace: f64,
    to: &Path,
    now: &Mutex<Progress>,
    stop: &AtomicBool,
) -> Result<(), String> {
    let pace = pace.min(25.0);
    let count = ((show.long() * pace).round() as u64).clamp(1, GIF_MOST);
    let mut frames = Vec::with_capacity(count as usize);
    let mut frame = Frame::default();
    for i in 0..count {
        if stop.load(Ordering::Relaxed) {
            return Err(STOPPED.into());
        }
        let texture = show.draw(i as f64 / pace, size)?;
        show.read(&texture, &mut frame)?;
        frames.push(Picture { wide: size.0, high: size.1, pixels: Pixels::Eight(std::mem::take(&mut frame.rgba)) });
        hold(now).done = (i + 1) as f64 / count as f64 * 0.7;
    }
    // Hundredths of a second, with what is rounded away carried on.
    let time = |i: u64| (i as f64 * 100.0 / pace).round() as u64;
    let order: Vec<(usize, u16)> = (0..count).map(|i| (i as usize, (time(i + 1) - time(i)).max(2) as u16)).collect();
    let data = yfcm_engine::gif(&frames, &order).map_err(|e| e.to_string())?;
    yfcm_engine::save(to, &data)
        .map_err(|e| if e.kind() == std::io::ErrorKind::StorageFull { "full".into() } else { e.to_string() })?;
    let mut n = hold(now);
    (n.bytes, n.seconds) = (data.len() as u64, count as f64 / pace);
    Ok(())
}
