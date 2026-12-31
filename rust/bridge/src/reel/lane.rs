//! One file and the thread that writes it.
use std::{
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU32, AtomicU64, Ordering},
        mpsc,
    },
    thread::JoinHandle,
};

use yfcm_engine::Grab;
use yfcm_film::{FilmError, FilmWriter, Mix, Planes, Spec, Written, part};

use crate::{film::open_writer, rooms::hold};

enum Work {
    Frame(Grab, f64),
    Sound(Vec<f32>),
}

struct Shared {
    /// Pictures that wait for the thread.
    waits: AtomicU32,
    bytes: AtomicU64,
    failed: Mutex<Option<FilmError>>,
    /// Memory of pictures that are written.
    free: Mutex<Vec<Grab>>,
}

pub struct Lane {
    work: mpsc::Sender<Work>,
    hand: JoinHandle<Result<Written, FilmError>>,
    shared: Arc<Shared>,
    pub mix: Mix,
    path: std::path::PathBuf,
}

/// Pictures that may wait. More would only hide that the device is too slow, and fill its memory.
const ROOM: u32 = 6;

fn planes(g: &Grab, mix: Mix) -> Planes<'_> {
    Planes {
        wide: g.wide,
        high: g.high,
        y: &g.y,
        y_line: g.wide as usize,
        c: &g.c,
        c_line: g.wide.div_ceil(2) as usize * 2,
        mix,
    }
}

impl Lane {
    pub fn open(path: &Path, spec: &Spec) -> Result<Self, FilmError> {
        let mut film: Box<dyn FilmWriter> = open_writer(path, spec)?;
        let mix = film.mix();
        let (work, take) = mpsc::channel::<Work>();
        let shared = Arc::new(Shared {
            waits: AtomicU32::new(0),
            bytes: AtomicU64::new(0),
            failed: Mutex::default(),
            free: Mutex::default(),
        });
        let (s, growing) = (shared.clone(), part(path));
        let hand = std::thread::spawn(move || {
            let mut n = 0u32;
            for w in take {
                let bad = hold(&s.failed).is_some();
                let done = match w {
                    Work::Frame(g, time) => {
                        let done = if bad { Ok(()) } else { film.frame(&planes(&g, mix), time) };
                        s.waits.fetch_sub(1, Ordering::SeqCst);
                        let mut free = hold(&s.free);
                        if free.len() < 3 {
                            free.push(g);
                        }
                        n += 1;
                        if n.is_multiple_of(20)
                            && let Ok(m) = std::fs::metadata(&growing)
                        {
                            s.bytes.store(m.len(), Ordering::Relaxed);
                        }
                        done
                    }
                    Work::Sound(x) => {
                        if bad {
                            Ok(())
                        } else {
                            film.sound(&x)
                        }
                    }
                };
                if let Err(e) = done {
                    hold(&s.failed).get_or_insert(e);
                }
            }
            film.end()
        });
        Ok(Self { work, hand, shared, mix, path: path.to_owned() })
    }

    pub fn has_room(&self) -> bool {
        self.shared.waits.load(Ordering::SeqCst) < ROOM
    }
    /// Memory for a picture, used before if there is some.
    pub fn free(&self) -> Grab {
        hold(&self.shared.free).pop().unwrap_or_default()
    }
    pub fn frame(&mut self, g: Grab, time: f64) {
        self.shared.waits.fetch_add(1, Ordering::SeqCst);
        let _ = self.work.send(Work::Frame(g, time));
    }
    /// The same when nobody is in a hurry.
    pub fn frame_waiting(&mut self, g: Grab, time: f64) {
        for _ in 0..2000 {
            if self.has_room() {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(2));
        }
        self.frame(g, time);
    }
    pub fn sound(&self, samples: Vec<f32>) {
        let _ = self.work.send(Work::Sound(samples));
    }
    pub fn bytes(&self) -> u64 {
        self.shared.bytes.load(Ordering::Relaxed)
    }
    pub fn failed(&self) -> Option<FilmError> {
        hold(&self.shared.failed).clone()
    }
    pub fn end(self) -> Result<Written, FilmError> {
        drop(self.work);
        self.hand.join().map_err(|_| FilmError::Failed("the film stopped".into()))?
    }
    /// Nothing of it shall stay.
    pub fn drop_file(self) {
        let path = self.path.clone();
        let _ = self.end();
        let _ = std::fs::remove_file(part(&path));
        let _ = std::fs::remove_file(path);
    }
}
