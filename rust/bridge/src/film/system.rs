//! The codec of iOS, macOS and Windows, behind five calls that the code of the system gives us (`native/yfcm_film.h`).
use std::{
    ffi::{CStr, CString, c_char, c_void},
    path::{Path, PathBuf},
    sync::Mutex,
};

use yfcm_film::{FilmError, FilmWriter, Kind, Mix, Planes, Spec, Written, part};

use crate::rooms::hold;

type Begin = extern "C" fn(*const c_char, *const c_char) -> *mut c_void;
type Frame = extern "C" fn(*mut c_void, f64, *const u8, u32, *const u8, u32) -> i32;
type SoundCall = extern "C" fn(*mut c_void, *const f32, u32) -> i32;
type End = extern "C" fn(*mut c_void, f64) -> i32;

/// What the system can do with films. `kinds` are the names of [`Kind`] with commas between them, the best one first.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct YfcmFilms {
    pub kinds: *const c_char,
    pub begin: Option<Begin>,
    pub frame: Option<Frame>,
    pub sound: Option<SoundCall>,
    pub end: Option<End>,
}

struct Calls {
    kinds: Vec<Kind>,
    begin: Begin,
    frame: Frame,
    sound: SoundCall,
    end: End,
}
static CALLS: Mutex<Option<Calls>> = Mutex::new(None);

/// Tells Rust how the system writes films. Called once at the start.
///
/// # Safety
/// `films` must point to a `YfcmFilms` whose text ends with a zero. The calls must work from any thread, one film on one
/// thread at a time.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_set_films(films: *const YfcmFilms) {
    // SAFETY: the caller gives one or null.
    let Some(f) = (unsafe { films.as_ref() }) else { return };
    let (Some(begin), Some(frame), Some(sound), Some(end)) = (f.begin, f.frame, f.sound, f.end) else { return };
    if f.kinds.is_null() {
        return;
    }
    // SAFETY: the caller gives a text that ends with a zero.
    let kinds = unsafe { CStr::from_ptr(f.kinds) }.to_string_lossy();
    let kinds = kinds.split(',').map(Kind::of).filter(|k| *k != Kind::Usual).collect();
    *hold(&CALLS) = Some(Calls { kinds, begin, frame, sound, end });
}

pub fn kinds() -> Vec<Kind> {
    hold(&CALLS).as_ref().map(|c| c.kinds.clone()).unwrap_or_default()
}

struct SystemFilm {
    film: *mut c_void,
    frame: Frame,
    sound: SoundCall,
    end: End,
    path: PathBuf,
    /// Size of each picture, how long the last one is, and what came until now.
    size: (u32, u32),
    each: f64,
    frames: u32,
    last: f64,
}
// SAFETY: the caller of `yfcm_set_films` promises that a film may move from thread to thread.
unsafe impl Send for SystemFilm {}

fn said(code: i32) -> Result<(), FilmError> {
    match code {
        1 => Ok(()),
        -2 => Err(FilmError::Full),
        n => Err(FilmError::Failed(format!("the codec of the system said {n}"))),
    }
}

pub fn open(path: &Path, spec: &Spec) -> Result<Box<dyn FilmWriter>, FilmError> {
    let failed = |w: &str| FilmError::Failed(w.to_owned());
    let calls = hold(&CALLS);
    let calls = calls.as_ref().ok_or_else(|| failed("no codec"))?;
    if spec.wide < 2 || spec.high < 2 || spec.wide % 2 + spec.high % 2 > 0 {
        return Err(failed("sizes of a film are even"));
    }
    let to = CString::new(part(path).to_string_lossy().as_bytes()).map_err(|_| failed("a strange name"))?;
    let spec_ = Spec { mbit: spec.mbit(), ..spec.clone() };
    let json =
        serde_json::to_vec(&spec_).ok().and_then(|j| CString::new(j).ok()).ok_or_else(|| failed("a strange film"))?;
    let film = (calls.begin)(to.as_ptr(), json.as_ptr());
    if film.is_null() {
        return Err(failed("the system did not open the film"));
    }
    Ok(Box::new(SystemFilm {
        film,
        frame: calls.frame,
        sound: calls.sound,
        end: calls.end,
        path: path.to_owned(),
        size: (spec.wide, spec.high),
        each: 1.0 / spec.fps.max(0.5),
        frames: 0,
        last: 0.0,
    }))
}

impl FilmWriter for SystemFilm {
    fn mix(&self) -> Mix {
        Mix::Film
    }

    fn frame(&mut self, p: &Planes<'_>, time: f64) -> Result<(), FilmError> {
        if (p.wide, p.high) != self.size || !p.is_whole() || p.mix != Mix::Film {
            return Err(FilmError::Failed("a picture that does not fit this film".into()));
        }
        if self.frames > 0 && time <= self.last {
            return Ok(());
        }
        said((self.frame)(self.film, time, p.y.as_ptr(), p.y_line as u32, p.c.as_ptr(), p.c_line as u32))?;
        self.frames += 1;
        self.last = time;
        Ok(())
    }

    fn sound(&mut self, samples: &[f32]) -> Result<(), FilmError> {
        if samples.is_empty() {
            return Ok(());
        }
        said((self.sound)(self.film, samples.as_ptr(), samples.len() as u32))
    }

    fn end(mut self: Box<Self>) -> Result<Written, FilmError> {
        let seconds = if self.frames == 0 { 0.0 } else { self.last + self.each };
        let film = std::mem::replace(&mut self.film, std::ptr::null_mut());
        let done = said((self.end)(film, seconds));
        let from = part(&self.path);
        if self.frames == 0 {
            let _ = std::fs::remove_file(&from);
            return Err(FilmError::Failed("a film without pictures".into()));
        }
        done?;
        let bytes = std::fs::metadata(&from)?.len();
        std::fs::rename(from, &self.path)?;
        Ok(Written { frames: self.frames, seconds, bytes })
    }
}

impl Drop for SystemFilm {
    fn drop(&mut self) {
        // Nobody ended it. The system closes what it holds, and the file keeps its other name.
        if !self.film.is_null() {
            (self.end)(self.film, self.last + self.each);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use yfcm_film::{Nv12, Sound};

    static HEARD: Mutex<Vec<String>> = Mutex::new(Vec::new());
    fn note(s: String) {
        hold(&HEARD).push(s);
    }
    extern "C" fn begin(path: *const c_char, spec: *const c_char) -> *mut c_void {
        // SAFETY: both are texts of the caller.
        let (path, spec) = unsafe { (CStr::from_ptr(path), CStr::from_ptr(spec)) };
        let spec: Spec = serde_json::from_slice(spec.to_bytes()).unwrap();
        std::fs::write(path.to_str().unwrap(), "film").unwrap();
        note(format!("begin {} {} {}", spec.kind.name(), spec.quarters, spec.mbit >= 1.0));
        std::ptr::dangling_mut()
    }
    extern "C" fn frame(_: *mut c_void, time: f64, y: *const u8, line: u32, _: *const u8, _: u32) -> i32 {
        // SAFETY: the caller gives a picture.
        note(format!("frame {time:.2} {} {line}", unsafe { *y }));
        if time > 5.0 { -2 } else { 1 }
    }
    extern "C" fn sound(_: *mut c_void, _: *const f32, n: u32) -> i32 {
        note(format!("sound {n}"));
        1
    }
    extern "C" fn end(_: *mut c_void, seconds: f64) -> i32 {
        note(format!("end {seconds:.2}"));
        1
    }

    #[test]
    fn a_film_goes_through_the_calls_of_the_system() {
        let films = YfcmFilms {
            kinds: c"hevc,avc,strange".as_ptr(),
            begin: Some(begin),
            frame: Some(frame),
            sound: Some(sound),
            end: Some(end),
        };
        // SAFETY: everything in it stays.
        unsafe { yfcm_set_films(&films) };
        assert_eq!(super::super::kinds(), [Kind::Hevc, Kind::Avc, Kind::Jpeg]);
        let path = std::env::temp_dir().join(format!("yfcm-system-{}.mov", std::process::id()));
        let spec = Spec {
            wide: 64,
            high: 32,
            fps: 25.0,
            quarters: 1,
            sound: Some(Sound { rate: 48_000, channels: 1 }),
            ..Spec::default()
        };
        let mut f = super::super::open_writer(&path, &spec).unwrap();
        let mut p = Nv12::new(64, 32, f.mix());
        p.y[0] = 77;
        f.frame(&p.planes(), 0.0).unwrap();
        f.sound(&[0.0; 10]).unwrap();
        f.frame(&p.planes(), 0.04).unwrap();
        f.frame(&p.planes(), 0.04).unwrap();
        assert!(f.frame(&Nv12::new(32, 32, Mix::Film).planes(), 1.0).is_err());
        assert_eq!(f.frame(&p.planes(), 6.0), Err(FilmError::Full));
        let done = f.end().unwrap();
        assert_eq!((done.frames, done.bytes), (2, 4));
        assert_eq!(std::fs::read(&path).unwrap(), b"film");
        std::fs::remove_file(&path).unwrap();
        let heard = std::mem::take(&mut *hold(&HEARD));
        assert_eq!(
            heard,
            ["begin avc 1 true", "frame 0.00 77 64", "sound 10", "frame 0.04 77 64", "frame 6.00 77 64", "end 0.08"]
        );
        *hold(&CALLS) = None;
    }
}
