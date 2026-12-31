//! Shots of several originals: taking them out of the feed, joining them, and the pictures that move.
use std::path::Path;

use yfcm_core::{Exif, Recipe, parts::Join};
use yfcm_engine::{
    Picture, Pixels, Shot, Source,
    join::{Photo, hold_still, order, still},
    save, show,
};

use crate::{
    api::photo::{Develop, Made, Small},
    develop::{Ready, engine, file_of, mixed, photo_of, picture_of, ready, write_gif},
    rooms::{self, hold},
    watch::{Watch, Watcher},
};

/// Shows the feed on top of exposures that were taken already, or alone. `d` is the shot so far, mirrored as the live
/// picture is.
pub fn live_under(id: u32, d: Option<Develop>) -> Result<(), String> {
    let room = rooms::room(id).ok_or("no live picture")?;
    let under = match d {
        None => None,
        Some(d) => {
            let recipe = Recipe::read(&d.recipe).map_err(|e| e.to_string())?;
            let l = recipe.layers.unwrap_or_default();
            let gpu = rooms::gpu().map_err(|e| e.to_string())?;
            let first = photo_of(Path::new(&d.from), d.longest)?.0.turned(0, d.mirror);
            let mut m = mixed(&first, &d, &l);
            for h in l.held() {
                if let Some((p, _)) = file_of(&d.from, &h.file).and_then(|f| photo_of(&f, d.longest).ok()) {
                    // Files of the same camera are mirrored in the same way as the first.
                    m.add(&p.turned(0, h.mirror), &h.place, h.cut);
                }
            }
            Some(m.under(&gpu).map_err(|e| e.to_string())?)
        }
    };
    hold(&room.live).set_under(under);
    Ok(())
}

// ---- frames out of the feed

/// What frames are taken for. `kind`: `wide`, `up`, `views`, `slit` and `line` (a slit that stands still, and one that runs
/// over the picture), the same with `down`, and `row`.
pub struct Watching {
    pub kind: String,
    pub count: u32,
    /// Of a slit for all of it, of a row between two frames.
    pub seconds: f32,
}

/// How it goes.
pub struct Watched {
    pub kept: u32,
    /// 0 to 1.
    pub done: f32,
    pub over: bool,
    /// Parts of a picture along the way of the camera, and off the line that it should follow.
    pub along: f32,
    pub across: f32,
    pub fast: bool,
    pub lost: bool,
    /// A new one means that the picture changed.
    pub turn: u32,
}

/// A frame that was written beside the shot, and where the camera was.
pub struct WatchedFrame {
    pub file: String,
    pub along: f32,
    pub across: f32,
}

/// Begins to take frames out of the feed into `folder`.
pub fn watch_start(live: u32, what: Watching, folder: String) -> Result<(), String> {
    let room = rooms::room(live).ok_or("no live picture")?;
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let slit = |runs, down| Watch::Slit { runs, down, seconds: what.seconds };
    let watch = match what.kind.as_str() {
        "wide" => Watch::Wide { upright: false },
        "up" => Watch::Wide { upright: true },
        "views" => Watch::Views { count: what.count },
        "slit" => slit(false, false),
        "line" => slit(true, false),
        "slit down" => slit(false, true),
        "line down" => slit(true, true),
        "row" => Watch::Row { count: what.count, every: what.seconds },
        other => return Err(format!("nobody knows how to watch {other}")),
    };
    std::fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
    let watcher = Watcher::new(watch, Path::new(&folder), gpu);
    // The one before, if there was any, is given up.
    let _old = hold(&room.watch).replace(watcher);
    Ok(())
}

pub fn watch_now(live: u32) -> Option<Watched> {
    let room = rooms::room(live)?;
    let w = hold(&room.watch);
    let w = w.as_ref()?;
    let s = w.swept();
    Some(Watched {
        kept: w.kept.len() as u32,
        done: w.done,
        over: w.over,
        along: s.along,
        across: s.across,
        fast: s.fast,
        lost: s.lost,
        turn: w.turn,
    })
}

/// The long or the slit picture as it is now, with the look of the live picture. `longest` pixels are enough.
pub fn watch_picture(live: u32, longest: u32) -> Option<Small> {
    let room = rooms::room(live)?;
    let (wide, high, px) = hold(&room.watch).as_ref()?.so_far()?;
    let look = hold(&room.live).look().clone();
    let gpu = rooms::gpu().ok()?;
    let source = Source::screen(&gpu, wide, high, &px).ok()?;
    let k = (longest as f32 / wide.max(high) as f32).min(1.0);
    let size = (((wide as f32 * k) as u32).max(1), ((high as f32 * k) as u32).max(1));
    let p = engine(|e| e.develop(&source, &look, &Shot::new(size.0, size.1, 1))).ok()?;
    let Pixels::Eight(mut rgba) = p.pixels else { return None };
    // What is not there yet stays open.
    for (i, o) in rgba.as_chunks_mut::<4>().0.iter_mut().enumerate() {
        let (x, y) = (i as u32 % size.0 * wide / size.0, i as u32 / size.0 * high / size.1);
        if px[((y * wide + x) * 4 + 3) as usize] == 0 {
            *o = [0; 4];
        }
    }
    Some(Small { wide: size.0, high: size.1, rgba })
}

/// Ends it. Returns the frames when all of them are on the disk. The picture of a slit is `original.jpg`.
pub fn watch_end(live: u32) -> Result<Vec<WatchedFrame>, String> {
    let room = rooms::room(live).ok_or("no live picture")?;
    let watcher = hold(&room.watch).take().ok_or("nothing was watched")?;
    let kept = watcher.finish()?;
    Ok(kept.into_iter().map(|k| WatchedFrame { file: k.file, along: k.along, across: k.across }).collect())
}

/// Ends it, and nothing is needed.
#[flutter_rust_bridge::frb(sync)]
pub fn watch_drop(live: u32) {
    if let Some(r) = rooms::room(live) {
        hold(&r.watch).take();
    }
}

// ---- pictures that move

/// The finished pictures of a shot whose views move, in the order they lie in, and in which they are shown.
fn views(d: &Develop) -> Result<(Vec<Picture>, Vec<usize>, f32), String> {
    let mut recipe = Recipe::read(&d.recipe).map_err(|e| e.to_string())?;
    let l = recipe.layers.clone().filter(|l| l.kind == Join::Wiggle).ok_or("this shot does not move")?;
    let mut exif = None;
    let mut all = Vec::new();
    // More pixels than are needed would only take time.
    let small = |p: Photo| {
        let long = p.wide.max(p.high) as f32;
        let k = if d.longest > 0 { d.longest as f32 * 1.6 / long } else { 1.0 };
        if k < 0.9 { p.small((p.wide as f32 * k) as u32) } else { p }
    };
    let (first, e) = photo_of(Path::new(&d.from), d.longest)?;
    exif.get_or_insert(e);
    all.push(small(first.turned(0, d.mirror)));
    for h in l.held().iter().take(11) {
        if let Some((p, _)) = file_of(&d.from, &h.file).and_then(|f| photo_of(&f, d.longest).ok()) {
            all.push(small(p.turned(0, h.mirror)));
        }
    }
    let places = hold_still(&all, l.at.unwrap_or([0.5, 0.5]));
    let views = still(&all, &places, d.longest);
    drop(all);
    recipe.layers = None;
    let exif = exif.unwrap_or_default();
    recipe.told(&exif);
    let seed = recipe.seed;
    let mut out = Vec::new();
    for (i, v) in views.iter().enumerate() {
        // Each was on its own piece of film.
        recipe.seed = seed.wrapping_add(i as u32);
        out.push(picture_of(&Ready::light(v, exif.clone())?, &recipe, d.longest, None, false)?);
    }
    let order = order(out.len(), l.round);
    Ok((out, order, if l.pace > 0.0 { l.pace } else { 8.0 }))
}

/// Writes a shot whose views move as a GIF.
pub fn moving(d: Develop, to: String) -> Result<Made, String> {
    let (frames, order, pace) = views(&d)?;
    let time = (100.0 / pace.clamp(1.0, 50.0)).round() as u16;
    write_gif(&frames, &order.iter().map(|i| (*i, time)).collect::<Vec<_>>(), &to)
}

/// Writes the same as JPEG files into `folder`, for a film. Returns them in the order they are shown.
pub fn moving_frames(d: Develop, folder: String) -> Result<Vec<String>, String> {
    let (frames, order, _) = views(&d)?;
    std::fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
    let mut names = Vec::new();
    for (i, f) in frames.iter().enumerate() {
        let to = Path::new(&folder).join(format!("view-{i:02}.jpg"));
        let data = yfcm_engine::jpeg(f, 95, &Exif::default()).map_err(|e| e.to_string())?;
        save(&to, &data).map_err(|e| e.to_string())?;
        names.push(to.to_string_lossy().into_owned());
    }
    Ok(order.iter().map(|i| names[*i].clone()).collect())
}

/// The photo as it was without a look, and with it.
pub(crate) fn both(d: &Develop) -> Result<(Picture, Picture), String> {
    let (ready, recipe) = ready(d)?;
    let with = picture_of(&ready, &recipe, d.longest, None, false)?;
    let without = picture_of(&ready, &show::bare(&recipe), d.longest, None, false)?;
    Ok((without, with))
}

/// A line runs over the photo: on one side it is as it was, on the other as it became.
pub fn before_after(d: Develop, to: String) -> Result<Made, String> {
    let (a, b) = both(&d)?;
    let (frames, times) = show::slide(&a, &b).ok_or("the two do not fit")?;
    write_gif(&frames, &times, &to)
}

/// The photo after each step of its look.
pub(crate) fn grown(d: &Develop) -> Result<Vec<Picture>, String> {
    let (ready, recipe) = ready(d)?;
    show::steps(&recipe).iter().map(|r| picture_of(&ready, r, d.longest, None, false)).collect()
}

/// The look goes onto the photo step by step.
pub fn making_of(d: Develop, to: String) -> Result<Made, String> {
    let steps = grown(&d)?;
    let (frames, times) = show::grow(&steps).ok_or("there is nothing to show")?;
    write_gif(&frames, &times, &to)
}
