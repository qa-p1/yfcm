//! Films on their way to the disk, with the codec of the system or with our own one. Everything that writes a film goes
//! through [`open_writer`]: the camera, cutting, wiggles, slide shows.
#[cfg(target_os = "android")]
pub mod droid;
#[cfg_attr(target_os = "android", allow(dead_code))]
pub mod system;

use std::path::Path;

use yfcm_engine::{Picture, Pixels};
use yfcm_film::{FilmError, FilmWriter, Jpegs, Kind, Spec, from_rgba};

/// Opens a film with the best way to pack that this system has for what is wanted. `path` must end in what [`ending`] says.
pub fn open_writer(path: &Path, spec: &Spec) -> Result<Box<dyn FilmWriter>, FilmError> {
    let kinds = kinds();
    let mut spec = spec.clone();
    if spec.kind == Kind::Usual || !kinds.contains(&spec.kind) {
        spec.kind = usual(&kinds, &spec);
    }
    if spec.kind == Kind::Jpeg {
        return Ok(Box::new(Jpegs::new(path, &spec)?));
    }
    #[cfg(target_os = "android")]
    return droid::open(path, &spec);
    #[cfg(not(target_os = "android"))]
    system::open(path, &spec)
}

/// H.264 is read everywhere. Above its usual limits HEVC takes over.
fn usual(kinds: &[Kind], spec: &Spec) -> Kind {
    let large = u64::from(spec.wide) * u64::from(spec.high) > 1920 * 1088 || spec.fps > 60.0;
    let order = if large { [Kind::Hevc, Kind::Avc] } else { [Kind::Avc, Kind::Hevc] };
    order.into_iter().find(|k| kinds.contains(k)).unwrap_or(Kind::Jpeg)
}

/// What this system can write, the usual one first.
pub fn kinds() -> Vec<Kind> {
    #[cfg(target_os = "android")]
    let mut out = droid::kinds();
    #[cfg(not(target_os = "android"))]
    let mut out = system::kinds();
    out.push(Kind::Jpeg);
    out
}

/// The end of the name of a film of this kind, without its dot.
pub fn ending(kind: Kind) -> &'static str {
    let mut kind = kind;
    let kinds = kinds();
    if kind == Kind::Usual || !kinds.contains(&kind) {
        kind = kinds[0];
    }
    match kind {
        Kind::Jpeg | Kind::ProRes => "mov",
        _ if cfg!(target_vendor = "apple") => "mov",
        _ => "mp4",
    }
}

/// Adds a finished picture. It is cut to the size of the film from its middle, never pulled.
pub fn put_picture(film: &mut dyn FilmWriter, spec: &Spec, p: &Picture, time: f64) -> Result<(), FilmError> {
    let Pixels::Eight(rgba) = &p.pixels else { return Err(FilmError::Failed("a film wants 8 bits".into())) };
    if (p.wide, p.high) == (spec.wide, spec.high) {
        return film.frame(&from_rgba(rgba, p.wide, p.high, film.mix()).planes(), time);
    }
    if p.wide < spec.wide || p.high < spec.high {
        return Err(FilmError::Failed(format!(
            "a picture of {} by {} in a film of {} by {}",
            p.wide, p.high, spec.wide, spec.high
        )));
    }
    let (x, y) = ((p.wide - spec.wide) / 2, (p.high - spec.high) / 2);
    let cut: Vec<u8> = (y..y + spec.high)
        .flat_map(|y| {
            let at = ((y * p.wide + x) * 4) as usize;
            rgba[at..at + spec.wide as usize * 4].iter().copied()
        })
        .collect();
    film.frame(&from_rgba(&cut, spec.wide, spec.high, film.mix()).planes(), time)
}
