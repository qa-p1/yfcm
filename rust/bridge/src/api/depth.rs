//! How far away things are: what Dart asks of it.
use std::path::Path;

use yfcm_core::{Exif, parts::Marks};
use yfcm_engine::{
    Grey, Look, Picture, Pixels, Source,
    deep::{Map, by_hand, corrected, sketch},
    save,
};

use crate::{
    api::{
        easel,
        photo::{Develop, Made},
    },
    cut::cut,
    develop::{Ready, engine, photo_of, picture_of, ready, write_gif},
    rooms::{self, hold},
};

fn marks_of(json: &str) -> Result<Marks, String> {
    serde_json::from_str(json).map_err(|e| e.to_string())
}

fn write(g: &Grey, to: &str) -> Result<(), String> {
    save(Path::new(to), &g.png().map_err(|e| e.to_string())?).map_err(|e| e.to_string())
}

/// For cameras that know nothing of depth: what a person marked counts for the live picture. An empty text takes it away.
pub fn live_marks(live: u32, marks: String) -> Result<(), String> {
    let room = rooms::room(live).ok_or("no live picture")?;
    let grey = if marks.is_empty() { None } else { Some(sketch(&marks_of(&marks)?)) };
    room.deep(grey, false);
    Ok(())
}

/// A picture of depth as the camera wrote it, turned and mirrored as the person saw the photo.
pub fn depth_turned(from: String, to: String, quarters: u8, mirror: bool) -> Result<(), String> {
    let g = Grey::read(Path::new(&from)).ok_or("no picture of depth")?;
    write(&g.turned(quarters, mirror), &to)
}

fn drawn(photo: &Picture, base: Option<&str>, marks: &Marks, focus: [f32; 2]) -> Grey {
    match base.and_then(|b| Grey::read(Path::new(b))) {
        Some(b) => {
            let sharp = b.about(focus[0], focus[1]);
            corrected(&b, marks, sharp)
        }
        None => by_hand(photo, marks),
    }
}

/// Depth out of what a person marked on a photo, or out of what the camera knew (`base`) and their marks. `x` and `y` are
/// what is in focus.
pub fn depth_by_hand(
    photo: String,
    mirror: bool,
    base: Option<String>,
    marks: String,
    x: f32,
    y: f32,
    to: String,
) -> Result<(), String> {
    let marks = marks_of(&marks)?;
    let p = photo_of(Path::new(&photo), 1200)?.0.turned(0, mirror);
    let rgba = p.as_screen();
    let p = Picture { wide: p.wide, high: p.high, pixels: Pixels::Eight(rgba) };
    write(&drawn(&p, base.as_deref(), &marks, [x, y]), &to)
}

/// The same for a photo that lies open.
pub fn easel_depth(id: u32, base: Option<String>, marks: String, x: f32, y: f32, to: String) -> Result<(), String> {
    write(&drawn(&*easel::bare_of(id)?, base.as_deref(), &marks_of(&marks)?, [x, y]), &to)
}

/// How the camera goes. `side` is from left to right and back, `round` a small circle, `up` up and down.
fn way(kind: &str, part: f32) -> [f32; 2] {
    let (s, c) = (part * std::f32::consts::TAU).sin_cos();
    match kind {
        "round" => [s, c * 0.6],
        "up" => [0.0, s],
        _ => [s, 0.0],
    }
}

/// `count` views of a photo with depth, from places that lie a little beside each other. They end where they began.
fn views(d: &Develop, kind: &str, much: f32, count: u32) -> Result<Vec<Picture>, String> {
    let (one, mut recipe) = ready(d)?;
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let part = recipe.depth.clone().ok_or("nothing is known of depth here")?;
    let file = part.file.as_ref().ok_or("nothing is known of depth here")?;
    let grey = Grey::read(&rooms::home().join(file)).ok_or("the picture of depth is gone")?;
    let map = Map::new(&gpu, grey, false);
    let look = Look::at_home(&gpu, &recipe, &rooms::home());
    let shot = cut(&one.from, &recipe, one.lies, one.source.size, look.stretch()).shot;
    // Blur belongs to the depth of the first view, so it is made before anything moves.
    let soft = engine(|e| e.deepened(&one.source, &look, &shot))?;
    recipe.depth = None;
    let source: &Source = soft.as_ref().unwrap_or(&one.source);
    let much = much.clamp(0.0, 1.0) * 0.030;
    let count = count.clamp(2, 240);
    let (mut out, half) = (Vec::new(), kind != "round");
    for i in 0..count {
        // There and back are the same views.
        if half && i > 0 && i < count && i > count / 4 && i <= count / 2 && count.is_multiple_of(4) {
            let p: &Picture = &out[(count / 2 - i) as usize];
            out.push(p.clone());
            continue;
        }
        if half && count.is_multiple_of(4) && i > count * 3 / 4 {
            let p: &Picture = &out[(count / 2 + count - i) as usize];
            out.push(p.clone());
            continue;
        }
        let by = way(kind, i as f32 / count as f32).map(|v| v * much);
        let moved = engine(|e| {
            e.aside(source, &map, shot.negative.upright, d.longest.max(320) * 2, ([part.x, part.y], by, much * 1.7))
        })?;
        let r = Ready { source: moved, exif: one.exif.clone(), lies: one.lies, from: one.from.clone() };
        out.push(picture_of(&r, &recipe, d.longest, None, false)?);
    }
    Ok(out)
}

/// A slight move of the camera out of one photo, as a GIF. `kind` is `side`, `up` or `round`, `much` from 0 to 1.
pub fn depth_moving(d: Develop, kind: String, much: f32, to: String) -> Result<Made, String> {
    let v = views(&d, &kind, much, 28)?;
    write_gif(&v, &(0..v.len()).map(|i| (i, 8)).collect::<Vec<_>>(), &to)
}

/// The same as JPEG files in `folder`, for a film. They are shown one after the other, and begin anew without a jump.
pub fn depth_frames(d: Develop, kind: String, much: f32, count: u32, folder: String) -> Result<Vec<String>, String> {
    std::fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
    let mut names = Vec::new();
    for (i, p) in views(&d, &kind, much, count)?.iter().enumerate() {
        let to = Path::new(&folder).join(format!("move-{i:03}.jpg"));
        let data = yfcm_engine::jpeg(p, 95, &Exif::default()).map_err(|e| e.to_string())?;
        save(&to, &data).map_err(|e| e.to_string())?;
        names.push(to.to_string_lossy().into_owned());
    }
    Ok(names)
}

/// Whether anything is known of depth in the frames of the camera now.
#[flutter_rust_bridge::frb(sync)]
pub fn live_knows_depth(live: u32) -> bool {
    rooms::room(live).is_some_and(|r| hold(&r.live).knows_depth())
}
