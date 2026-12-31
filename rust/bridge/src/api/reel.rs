//! Filming with the live picture: the stage, a film, the last seconds, the microphone.
use std::{path::PathBuf, sync::mpsc, time::Duration};

use yfcm_core::{Recipe, parts::When};
use yfcm_engine::{FileMix, Grab, Inset, Screen, StageSettings};
use yfcm_film::{Hearing, Mix, Sound, Spec, Voice};

use crate::{
    api::film::{FilmMade, FilmPlan},
    reel::{Order, Plan, Recorder, Ring, RingPlan, Save, mic},
    rooms::{self, Room, hold},
};

/// The picture of a film as it is looked at, and how the device is held.
#[derive(Clone, Copy)]
pub struct FilmStage {
    pub wide: u32,
    pub high: u32,
    /// Quarters clockwise that things on the screen turn to stand upright.
    pub turned: u8,
    /// The camera looks at the person.
    pub front: bool,
}

fn room(id: u32) -> Result<std::sync::Arc<Room>, String> {
    rooms::room(id).ok_or_else(|| "the live picture is closed".into())
}

/// Makes the live picture in the size of a film from now on, with what moves in the film camera of `recipe`. Without a
/// stage it is the live picture of a photo again.
pub fn reel_stage(id: u32, stage: Option<FilmStage>, recipe: String) -> Result<(), String> {
    let r = room(id)?;
    let settings = match stage {
        None => None,
        Some(s) => {
            let recipe = Recipe::read(&recipe).map_err(|e| e.to_string())?;
            Some(StageSettings {
                size: (s.wide.max(2) / 2 * 2, s.high.max(2) / 2 * 2),
                turned: s.turned % 4,
                front: s.front,
                reel: recipe.reel.unwrap_or_default(),
            })
        }
    };
    hold(&r.live).set_stage(settings);
    Ok(())
}

/// The words of a recorder on the film: date, counter and battery. The counter runs by itself.
#[flutter_rust_bridge::frb(sync)]
pub fn reel_words(id: u32, date: Option<String>, battery: Option<u8>) {
    if let Some(r) = rooms::room(id) {
        *hold(&r.words) = battery.map(|battery| Screen {
            date: date.and_then(|d| When::try_from(d).ok()),
            counter: String::new(),
            battery,
            records: false,
        });
    }
}

/// Lays the live picture `other` on this one: left, top, wide and high from 0 to 1, small with round corners or as a half of
/// its own. Without `place` it is taken away.
pub fn reel_inset(id: u32, other: u32, place: Option<Vec<f32>>, half: bool) -> Result<(), String> {
    let r = room(id)?;
    let inset = match place.as_deref() {
        Some(&[x, y, w, h]) => {
            let seen = hold(&room(other)?.live).staged().ok_or("the second camera shows nothing yet")?;
            Some((seen, if half { Inset::Half([x, y, w, h]) } else { Inset::Small([x, y, w, h]) }))
        }
        _ => None,
    };
    hold(&r.live).set_inset(inset);
    Ok(())
}

/// Where a film goes and what it is. An empty path is no such film.
pub struct ReelOrder {
    /// With the look on it.
    pub looked: String,
    /// As the camera saw it, for another look later.
    pub plain: String,
    pub plan: FilmPlan,
    /// Longer side of the plain film.
    pub plain_longest: u32,
    /// How much quicker it is shown than it was, from 1 to 1000.
    pub lapse: f64,
    /// Seconds over which each picture of a time lapse gathers light. 0 is a picture as it came.
    pub long: f64,
    /// A name of `rust/film/src/voice.rs`.
    pub voice: String,
    pub hold: f32,
}

fn orders(o: ReelOrder) -> (Plan, Spec) {
    let mut spec = Spec::from(o.plan);
    // The microphone gives all films the same.
    spec.sound = spec.sound.map(|_| Sound { rate: mic::RATE, channels: mic::CHANNELS });
    let some = |p: String, spec: Spec| (!p.is_empty()).then(|| Order { path: PathBuf::from(p), spec });
    let plan = Plan {
        fps: spec.fps,
        lapse: o.lapse.max(1.0),
        long: o.long,
        voice: Voice::of(&o.voice),
        claw: (spec.fps as f32, o.hold),
        looked: some(o.looked, spec.clone()),
        plain: some(o.plain, Spec { camera: String::new(), ..spec.clone() }).map(|p| (p, o.plain_longest)),
    };
    (plan, spec)
}

/// The size that the plain film gets, out of the size of the feed. It has the shape of the feed.
fn plain_size(r: &Room, longest: u32) -> Option<(u32, u32)> {
    hold(&r.live).plain_size(longest)
}

/// Begins a film. The next picture is its first.
pub fn reel_begin(id: u32, order: ReelOrder) -> Result<(), String> {
    let r = room(id)?;
    // Looked at first, because opening the files would empty those of a film that is on its way.
    if hold(&r.film).is_some() {
        return Err("a film is on its way".into());
    }
    let (mut plan, _) = orders(order);
    if let Some(o) = &mut plan.looked {
        let size = hold(&r.live).stage().map(|s| s.size).ok_or("nothing is staged")?;
        (o.spec.wide, o.spec.high) = size;
        o.spec.quarters = 0;
    }
    if let Some((o, longest)) = &mut plan.plain {
        (o.spec.wide, o.spec.high) = plain_size(&r, *longest).ok_or("no picture came yet")?;
        o.spec.quarters = 0;
    }
    let seed = hold(&r.live).settings.seed;
    let film = Recorder::new(&plan, seed).map_err(|e| e.to_string())?;
    let now = r.since();
    hold(&r.live).film_begins(Some(now));
    *hold(&r.film) = Some(film.from(now));
    Ok(())
}

/// Stops for a while, or goes on in the same film.
#[flutter_rust_bridge::frb(sync)]
pub fn reel_pause(id: u32, on: bool) {
    if let Some(r) = rooms::room(id) {
        let now = r.since();
        if let Some(f) = hold(&r.film).as_mut() {
            f.pause(on, now);
        }
    }
}

/// How a film is getting on.
pub struct ReelNow {
    pub seconds: f64,
    pub frames: u32,
    /// Pictures that the device was too slow for.
    pub lost: u32,
    pub paused: bool,
    pub bytes: u64,
    /// `full` when the disk is full. Then it should be ended.
    pub trouble: Option<String>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn reel_now(id: u32) -> Option<ReelNow> {
    let r = rooms::room(id)?;
    let now = hold(&r.film).as_mut().map(Recorder::now)?;
    Some(ReelNow {
        seconds: now.seconds,
        frames: now.frames,
        lost: now.lost,
        paused: now.paused,
        bytes: now.bytes,
        trouble: now.trouble,
    })
}

/// What came out of filming.
pub struct ReelMade {
    pub looked: Option<FilmMade>,
    pub plain: Option<FilmMade>,
    pub lost: u32,
    pub trouble: Option<String>,
}

/// The end of a film. Both files are whole when this is done.
pub fn reel_end(id: u32) -> Result<ReelMade, String> {
    let r = room(id)?;
    let film = hold(&r.film).take().ok_or("no film is on its way")?;
    let done = {
        let mut live = hold(&r.live);
        let done = film.end(Some(&mut live));
        live.film_begins(None);
        done
    };
    Ok(ReelMade {
        looked: done.looked.map(FilmMade::from),
        plain: done.plain.map(FilmMade::from),
        lost: done.lost,
        trouble: done.trouble,
    })
}

/// Keeps the last seconds in memory from now on, or no longer.
pub fn reel_ring(id: u32, seconds: f32, fps: f64, plain_longest: u32) -> Result<(), String> {
    let r = room(id)?;
    let plan = RingPlan { seconds: seconds.clamp(0.0, 40.0), fps: fps.clamp(1.0, 60.0), plain: plain_longest };
    let mut ring = hold(&r.ring);
    if seconds <= 0.0 {
        let old = ring.take();
        drop(ring);
        drop(old);
    } else if ring.as_ref().is_none_or(|k| k.plan != plan) {
        *ring = Some(Ring::new(plan));
    }
    Ok(())
}

/// How many seconds are kept now.
#[flutter_rust_bridge::frb(sync)]
pub fn reel_kept(id: u32) -> f64 {
    rooms::room(id).and_then(|r| hold(&r.ring).as_ref().map(Ring::seconds)).unwrap_or(0.0)
}

/// What came out of the ring.
pub struct RingMade {
    pub looked: Option<FilmMade>,
    pub plain: Option<FilmMade>,
    /// The second of the film in which it was asked for.
    pub moment: f64,
}

/// Makes a film out of the seconds before now and `after` seconds more. It waits for those.
pub fn reel_save(id: u32, order: ReelOrder, before: f64, after: f64) -> Result<RingMade, String> {
    let r = room(id)?;
    let (plan, _) = orders(order);
    let (done, told) = mpsc::channel();
    let save = Save {
        at: r.since(),
        before,
        after,
        looked: plan.looked,
        plain: plan.plain.map(|p| p.0),
        voice: plan.voice,
        claw: plan.claw,
        done,
    };
    hold(&r.ring).as_mut().ok_or("nothing is kept")?.save(save);
    drop(r);
    let wait = Duration::from_secs_f64(after + 60.0);
    let made = told.recv_timeout(wait).map_err(|_| "the camera went away")?.map_err(|e| e.to_string())?;
    Ok(RingMade { looked: made.looked.map(FilmMade::from), plain: made.plain.map(FilmMade::from), moment: made.moment })
}

/// Writes the picture that is on the stage now as a JPEG, and the same one without its look. An empty path is not wanted.
/// Waits for the next picture of the camera.
pub fn reel_picture(id: u32, looked: String, plain: String, longest: u32) -> Result<(), String> {
    let r = room(id)?;
    let (tell, told) = mpsc::channel();
    *hold(&r.snap) = Some((longest, !plain.is_empty(), tell));
    let (a, b) =
        told.recv_timeout(Duration::from_secs(3)).map_err(|_| "no picture came")?.map_err(|e| e.to_string())?;
    let write = |g: &Grab, to: &str| {
        let p = yfcm_film::Planes {
            wide: g.wide,
            high: g.high,
            y: &g.y,
            y_line: g.wide as usize,
            c: &g.c,
            c_line: g.wide.div_ceil(2) as usize * 2,
            mix: Mix::Photo,
        };
        let data = yfcm_film::frame_jpeg(&p, 95).map_err(|e| e.to_string())?;
        yfcm_engine::save(std::path::Path::new(to), &data).map_err(|e| format!("the picture cannot be saved: {e}"))
    };
    if !looked.is_empty() {
        write(&a, &looked)?;
    }
    if let Some(b) = b {
        write(&b, &plain)?;
    }
    Ok(())
}

// ---- the microphone ----

/// Decibels on top, and whether the rumble of wind is taken away.
#[flutter_rust_bridge::frb(sync)]
pub fn ears_set(gain: f32, wind: bool) {
    mic::set(Hearing { gain, wind });
}

/// Loudness from 0 to 1 for the left and the right side.
pub struct EarsNow {
    pub peak_left: f32,
    pub peak_right: f32,
    pub mean_left: f32,
    pub mean_right: f32,
    pub clipped: bool,
}

/// Nothing while no microphone runs.
#[flutter_rust_bridge::frb(sync)]
pub fn ears_now() -> Option<EarsNow> {
    let l = mic::levels()?;
    Some(EarsNow {
        peak_left: l.peak[0],
        peak_right: l.peak[1],
        mean_left: l.mean[0],
        mean_right: l.mean[1],
        clipped: l.clipped,
    })
}

pub(crate) const SNAP_MIX: FileMix = FileMix::Photo;
