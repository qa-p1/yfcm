//! For computers: many photos at once, and everything in one file.
use std::{
    path::Path,
    sync::atomic::{AtomicBool, Ordering},
    time::SystemTime,
};

use crate::{
    backup::{self, Back, Step, Trouble},
    batch::{self, NameParts},
    frb_generated::StreamSink,
};

/// What a photo says before it is developed. It stands upright.
pub struct PhotoHead {
    pub wide: u32,
    pub high: u32,
    /// `2026-12-30T20:15`
    pub taken: String,
}

pub fn photo_head(path: String) -> Result<PhotoHead, String> {
    batch::look_at(Path::new(&path)).map(|k| PhotoHead { wide: k.wide, high: k.high, taken: k.taken })
}

/// The photos of a folder, in the order of their names.
pub fn photos_in(folder: String, deep: bool) -> Result<Vec<String>, String> {
    let found = batch::photos_in(Path::new(&folder), deep).map_err(|e| e.to_string())?;
    Ok(found.iter().map(|p| p.to_string_lossy().into_owned()).collect())
}

/// Whether a file is a photo by its ending.
#[flutter_rust_bridge::frb(sync)]
pub fn is_photo(path: String) -> bool {
    batch::is_photo(Path::new(&path))
}

/// The name of a finished photo without its ending, after a pattern like `{name}-{camera}`.
#[flutter_rust_bridge::frb(sync)]
pub fn finished_name(pattern: String, photo: String, camera: String, number: u32, taken: String) -> String {
    batch::name(&pattern, &NameParts::of(Path::new(&photo), &camera, number, &taken))
}

/// The number for grain and dust that belongs to a photo.
#[flutter_rust_bridge::frb(sync)]
pub fn seed_of(photo: String) -> u32 {
    batch::seed_of(Path::new(&photo))
}

/// What a camera puts on a photo by itself, as the command line does it.
pub fn usual_recipe(camera: String, seed: u32, taken: Option<String>) -> Option<String> {
    let camera = serde_json::from_str(&camera).ok()?;
    Some(yfcm_core::Recipe::usual(&camera, seed, taken.as_deref()).write())
}

/// A moment as a clock on the wall here shows it: `2026-12-30T20:15`.
pub(crate) fn local_time(at: SystemTime) -> String {
    use std::ffi::{c_int, c_long};
    #[repr(C)]
    struct Tm {
        /// Seconds, minutes, hours, day, month from 0, years since 1900, and what is not needed.
        parts: [c_int; 9],
        more: [u64; 8],
    }
    let mut t = Tm { parts: [0; 9], more: [0; 8] };
    let s = at.duration_since(SystemTime::UNIX_EPOCH).map_or(0, |d| d.as_secs());
    #[cfg(unix)]
    {
        unsafe extern "C" {
            fn localtime_r(time: *const c_long, out: *mut Tm) -> *mut Tm;
        }
        let s = s as c_long;
        // SAFETY: both places are ours, and the second has more room than any system needs.
        unsafe { localtime_r(&s, &mut t) };
    }
    #[cfg(windows)]
    {
        let _: Option<c_long> = None;
        unsafe extern "C" {
            fn _localtime64_s(out: *mut Tm, time: *const i64) -> c_int;
        }
        let s = s as i64;
        // SAFETY: both places are ours, and the first has more room than the system needs.
        unsafe { _localtime64_s(&mut t, &s) };
    }
    let [_, minute, hour, day, month, year, ..] = t.parts;
    format!("{:04}-{:02}-{:02}T{hour:02}:{minute:02}", year + 1900, month + 1, day.max(1))
}

// ---- everything in one file ----

static STOP: AtomicBool = AtomicBool::new(false);

/// Where a backup is. The last one has `over` set, and either `trouble` or the numbers of what was brought back.
pub struct BackupStep {
    pub done: u64,
    pub all: u64,
    pub files: u32,
    pub checking: bool,
    pub over: bool,
    /// `stopped`, `full`, `damaged` or `failed`.
    pub trouble: Option<String>,
    /// What exactly, for the log.
    pub why: Option<String>,
    pub new: u32,
    pub same: u32,
    pub kept: u32,
}
impl BackupStep {
    fn at(s: &Step) -> Self {
        Self {
            done: s.done,
            all: s.all,
            files: s.files,
            checking: s.checking,
            over: false,
            trouble: None,
            why: None,
            new: 0,
            same: 0,
            kept: 0,
        }
    }
    fn end(last: &Step, outcome: Result<Back, Trouble>) -> Self {
        let s = Self { over: true, ..Self::at(last) };
        match outcome {
            Ok(b) => Self { new: b.new, same: b.same, kept: b.kept, ..s },
            Err(t) => {
                let (word, why) = match t {
                    Trouble::Stopped => ("stopped", String::new()),
                    Trouble::Damaged(why) => ("damaged", why),
                    Trouble::File(e) if e.kind() == std::io::ErrorKind::StorageFull => ("full", e.to_string()),
                    Trouble::File(e) => ("failed", e.to_string()),
                };
                Self { trouble: Some(word.into()), why: Some(why), ..s }
            }
        }
    }
}

fn working(sink: &StreamSink<BackupStep>, work: impl FnOnce(backup::Watch<'_>) -> Result<Back, Trouble>) {
    STOP.store(false, Ordering::Relaxed);
    let mut last = Step::default();
    let mut told = std::time::Instant::now();
    let outcome = work(&mut |s| {
        last = s.clone();
        // The screen needs a few in a second, not thousands.
        if told.elapsed().as_millis() > 60 || s.done == 0 {
            told = std::time::Instant::now();
            let _ = sink.add(BackupStep::at(s));
        }
        !STOP.load(Ordering::Relaxed)
    });
    let _ = sink.add(BackupStep::end(&last, outcome));
}

/// Writes everything in `home` into one file.
pub fn backup_write(home: String, to: String, sink: StreamSink<BackupStep>) {
    working(&sink, |w| backup::write(Path::new(&home), Path::new(&to), w).map(|_| Back::default()));
}

/// Brings back what is missing in `home`.
pub fn backup_read(from: String, home: String, sink: StreamSink<BackupStep>) {
    working(&sink, |w| backup::read(Path::new(&from), Path::new(&home), w));
}

/// Breaks off the backup that runs. It can go on later.
#[flutter_rust_bridge::frb(sync)]
pub fn backup_stop() {
    STOP.store(true, Ordering::Relaxed);
}

/// The settings in a backup, as they are in `settings.json`.
pub fn backup_settings(from: String) -> Option<String> {
    backup::settings(Path::new(&from)).ok().flatten()
}
