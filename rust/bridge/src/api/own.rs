//! Looks that people take from photos, tables that they bring along, and cameras that travel.
use std::path::Path;

use yfcm_core::{
    Recipe, Table, Traits, colour, look, measure_by,
    own::{code, link, pack, read_codes, read_link, unpack},
    read_cube, write_cube,
    zip::unzip,
};

use crate::{
    api::photo::Develop,
    native::{Seen, open_by_system},
};

/// What was taken from photos.
pub struct Stolen {
    /// Colours and tone, as they stand in a recipe.
    pub look: String,
    /// `grain`, `gs`, `glow`, `halo` and `vig`, as numbers of a camera.
    pub traits: String,
    /// The main colours of the photos, three bytes each.
    pub colours: Vec<u8>,
    /// How strong its contrast is, and how warm it is, from -1 to 1. Said to people, not used.
    pub contrast: f64,
    pub warmth: f64,
    pub strength: f64,
    pub ms: u32,
}

struct Photo {
    wide: usize,
    high: usize,
    rgba: Vec<u8>,
}

fn opened(path: &str) -> Option<Photo> {
    let data = std::fs::read(path).ok()?;
    if let Ok(Some(o)) = yfcm_engine::open_photo(&data) {
        return Some(Photo { wide: o.wide as usize, high: o.high as usize, rgba: o.rgba });
    }
    if let Some(Seen::Finished(o)) = open_by_system(path, 0) {
        return Some(Photo { wide: o.wide as usize, high: o.high as usize, rgba: o.rgba });
    }
    // Light has no look yet, but a RAW file can still be asked.
    let d = Develop { from: path.into(), recipe: PLAIN.into(), longest: 1600, ..Default::default() };
    let s = crate::api::photo::develop_small(d).ok()?;
    Some(Photo { wide: s.wide as usize, high: s.high as usize, rgba: s.rgba })
}
const PLAIN: &str = r#"{"version":3,"camera":"none","strength":0,"seed":1}"#;

impl Photo {
    fn at(&self, i: usize) -> [f32; 3] {
        [0, 1, 2].map(|k| f32::from(self.rgba[i * 4 + k]) / 255.0)
    }

    /// 200 pixels large, without the black bars of a cinema.
    fn small(&self) -> Vec<[f32; 3]> {
        let dark = |y: usize| {
            (0..self.wide)
                .step_by((self.wide / 64).max(1))
                .all(|x| self.at(y * self.wide + x).iter().all(|v| *v < 0.03))
        };
        let most = self.high * 3 / 10;
        let top = (0..most).take_while(|y| dark(*y)).count();
        let low = (0..most).take_while(|y| dark(self.high - 1 - y)).count();
        // One dark side alone is a night and no bar.
        let (top, low) = if top.min(low) * 50 > self.high { (top, low) } else { (0, 0) };
        let high = self.high - top - low;
        let k = (self.wide.max(high) as f32 / 200.0).max(1.0);
        let (nw, nh) = ((self.wide as f32 / k) as usize, (high as f32 / k) as usize);
        let looks = (k as usize).clamp(1, 6);
        (0..nw * nh)
            .map(|i| {
                let mut sum = [0.0; 3];
                for j in 0..looks * looks {
                    let at = |n: usize, m: usize| ((n as f32 + (m as f32 + 0.5) / looks as f32) * k) as usize;
                    let (x, y) = (at(i % nw, j % looks), at(i / nw, j / looks));
                    let c = self.at((top + y.min(high - 1)) * self.wide + x.min(self.wide - 1));
                    (0..3).for_each(|k| sum[k] += c[k] / (looks * looks) as f32);
                }
                sum
            })
            .collect()
    }
}

/// Six colours that stand for a picture: groups of pixels that lie near each other.
fn main_colours(all: &[[f32; 3]]) -> Vec<u8> {
    let lab: Vec<[f32; 3]> = all.iter().step_by((all.len() / 6000).max(1)).map(|c| colour::to_lab(*c)).collect();
    if lab.is_empty() {
        return Vec::new();
    }
    let far = |a: &[f32; 3], b: &[f32; 3]| {
        (0..3).map(|k| (a[k] - b[k]).powi(2) * if k == 0 { 0.5 } else { 3.0 }).sum::<f32>()
    };
    let mut sorted = lab.clone();
    sorted.sort_by(|a, b| a[0].total_cmp(&b[0]));
    let mut mids = vec![sorted[sorted.len() / 2]];
    // The next one is always the pixel farthest from those that are there, but not a single odd one.
    while mids.len() < 6 {
        let mut d: Vec<(f32, [f32; 3])> =
            lab.iter().map(|c| (mids.iter().map(|m| far(m, c)).fold(f32::MAX, f32::min), *c)).collect();
        d.sort_by(|a, b| a.0.total_cmp(&b.0));
        mids.push(d[(d.len() * 985 / 1000).min(d.len() - 1)].1);
    }
    let mut count = [0usize; 6];
    for _ in 0..8 {
        let (mut sum, mut n) = ([[0.0f32; 3]; 6], [0usize; 6]);
        for c in &lab {
            let i = (0..6).min_by(|a, b| far(&mids[*a], c).total_cmp(&far(&mids[*b], c))).unwrap_or(0);
            (0..3).for_each(|k| sum[i][k] += c[k]);
            n[i] += 1;
        }
        for i in 0..6 {
            if n[i] > 0 {
                mids[i] = sum[i].map(|v| v / n[i] as f32);
            }
        }
        count = n;
    }
    let mut order: Vec<usize> = (0..6).filter(|i| count[*i] > 0).collect();
    order.sort_by(|a, b| mids[*a][0].total_cmp(&mids[*b][0]));
    order.into_iter().flat_map(|i| colour::to_rgb(mids[i]).map(|v| (v * 255.0 + 0.5) as u8)).collect()
}

/// Takes the look of one to six photos.
pub fn steal_look(paths: Vec<String>) -> Result<Stolen, String> {
    let began = std::time::Instant::now();
    // Six photos of 48 million pixels at once would be more memory than a phone gives, so large files go in pairs.
    let large = |p: &String| std::fs::metadata(p).is_ok_and(|m| m.len() > 4 << 20);
    let paths = &paths[..paths.len().min(6)];
    let together = if paths.iter().any(large) { 2 } else { 6 };
    let each: Vec<Option<(Vec<[f32; 3]>, Traits)>> = paths
        .chunks(together)
        .flat_map(|some| {
            std::thread::scope(|s| {
                let one = |p: &String| {
                    let p = opened(p)?;
                    Some((p.small(), measure_by(p.wide, p.high, |i| p.at(i))))
                };
                let jobs: Vec<_> = some.iter().map(|p| s.spawn(move || one(p))).collect();
                jobs.into_iter().map(|j| j.join().unwrap_or(None)).collect::<Vec<_>>()
            })
        })
        .collect();
    let (mut pixels, mut traits) = (Vec::new(), Vec::new());
    for (p, t) in each.into_iter().flatten() {
        pixels.extend(p);
        traits.push(t);
    }
    let look = look::steal(&pixels).ok_or("none of these could be opened")?;
    let lab: Vec<_> = pixels.iter().map(|c| colour::to_lab(*c)).collect();
    let mean = |k: usize| lab.iter().map(|c| c[k]).sum::<f32>() / lab.len() as f32;
    let light = mean(0);
    let spread = (lab.iter().map(|c| (c[0] - light).powi(2)).sum::<f32>() / lab.len() as f32).sqrt();
    let strong = lab.iter().map(|c| c[1].hypot(c[2])).sum::<f32>() / lab.len() as f32;
    // Grey tells how warm a look is. A yellow house does not.
    let cast = look.parts[1].d[1] * 0.8 + look.parts[1].d[0] * 0.3;
    Ok(Stolen {
        look: serde_json::to_string(&look).map_err(|e| e.to_string())?,
        traits: serde_json::to_string(&Traits::of(&traits)).map_err(|e| e.to_string())?,
        colours: main_colours(&pixels),
        contrast: f64::from(((spread - 0.19) / 0.12).clamp(-1.0, 1.0)),
        warmth: f64::from((cast / 0.06).clamp(-1.0, 1.0)),
        strength: f64::from(((strong - 0.06) / 0.06).clamp(-1.0, 1.0)),
        ms: began.elapsed().as_millis() as u32,
    })
}

// ---- cameras that travel ----

/// An own camera as a small file.
pub fn own_pack(json: String) -> Result<Vec<u8>, String> {
    pack(&json).map_err(|e| e.to_string())
}

/// The camera in a file, a link or any text with a link in it.
pub fn own_unpack(data: Vec<u8>) -> Result<String, String> {
    if let Some(inner) = std::str::from_utf8(&data).ok().and_then(read_link) {
        return unpack(&inner).map_err(|e| e.to_string());
    }
    unpack(&data).map_err(|e| e.to_string())
}

pub fn own_link(json: String) -> Result<String, String> {
    pack(&json).map(|b| link(&b)).map_err(|e| e.to_string())
}

/// A QR code: how many modules a side has, and 1 for each dark one.
pub struct Code {
    pub side: u32,
    pub dark: Vec<u8>,
}
pub fn own_code(json: String) -> Option<Code> {
    let (side, dark) = code(&link(&pack(&json).ok()?))?;
    Some(Code { side: side as u32, dark: dark.into_iter().map(u8::from).collect() })
}

/// The camera in a code on a photo. `None` when there is no code of ours.
pub fn own_from_photo(path: String) -> Option<String> {
    let p = opened(&path)?;
    // Codes are read best when they are neither very large nor very small.
    for longest in [1100, 1900, 600] {
        let k = (p.wide.max(p.high) as f32 / longest as f32).max(1.0);
        let (w, h) = ((p.wide as f32 / k) as usize, (p.high as f32 / k) as usize);
        let looks = (k.ceil() as usize).min(4);
        let grey: Vec<u8> = (0..w * h)
            .map(|i| {
                let mut sum = 0.0;
                for j in 0..looks * looks {
                    let at = |n: usize, m: usize| ((n as f32 + (m as f32 + 0.5) / looks as f32) * k) as usize;
                    let (x, y) = (at(i % w, j % looks).min(p.wide - 1), at(i / w, j / looks).min(p.high - 1));
                    let c = p.at(y * p.wide + x);
                    sum += c[0] * 0.3 + c[1] * 0.59 + c[2] * 0.11;
                }
                (sum / (looks * looks) as f32 * 255.0) as u8
            })
            .collect();
        for text in read_codes(w, &grey) {
            if let Some(json) = read_link(&text).and_then(|b| unpack(&b).ok()) {
                return Some(json);
            }
        }
    }
    None
}

// ---- tables ----

/// A colour table that was brought along.
pub struct CubeFile {
    /// What it is called, from inside of it or from its file.
    pub name: String,
    /// Its place inside of the folder of yfcm, as a recipe names it.
    pub file: String,
    pub size: u32,
}

/// Brings `.cube` files into the folder of yfcm: single ones, those of a folder with all folders in it, or those of a ZIP.
/// What cannot be read is left out; the second number says how many that were.
pub fn cubes_in(paths: Vec<String>) -> Result<(Vec<CubeFile>, u32), String> {
    let mut found: Vec<(String, Vec<u8>)> = Vec::new();
    let mut wrong = 0;
    let is_cube = |n: &str| n.to_lowercase().ends_with(".cube");
    let mut folders = Vec::new();
    let mut files: Vec<std::path::PathBuf> = Vec::new();
    for p in paths.iter().map(Path::new) {
        if p.is_dir() { folders.push(p.to_owned()) } else { files.push(p.to_owned()) }
    }
    while let Some(f) = folders.pop() {
        for e in std::fs::read_dir(&f).into_iter().flatten().flatten() {
            let p = e.path();
            let hidden = e.file_name().to_string_lossy().starts_with('.');
            if hidden || files.len() > 2000 {
                continue;
            }
            // A folder that is only a sign to another one could lead in circles.
            if e.file_type().is_ok_and(|t| t.is_dir()) {
                folders.push(p);
            } else if is_cube(&p.to_string_lossy()) {
                files.push(p);
            }
        }
    }
    files.sort();
    for p in &files {
        let Ok(data) = std::fs::read(p) else {
            wrong += 1;
            continue;
        };
        let name = p.file_name().unwrap_or_default().to_string_lossy().into_owned();
        if data.starts_with(b"PK") {
            match unzip(&data, is_cube) {
                Some(tables) => found.extend(tables),
                None => wrong += 1,
            }
        } else {
            found.push((name, data));
        }
    }
    let home = crate::rooms::home();
    let mut out = Vec::new();
    for (name, data) in found {
        let Ok((title, table)) = read_cube(&String::from_utf8_lossy(&data)) else {
            wrong += 1;
            continue;
        };
        // The same table twice is one file: its name comes from what is in it.
        let h = data.iter().fold(0xcbf2_9ce4_8422_2325u64, |h, b| (h ^ u64::from(*b)).wrapping_mul(0x100_0000_01b3));
        let file = format!("tables/{h:016x}.cube");
        let to = home.join(&file);
        if !to.exists() {
            std::fs::create_dir_all(home.join("tables")).map_err(|e| e.to_string())?;
            yfcm_engine::save(&to, &data).map_err(|e| e.to_string())?;
        }
        let stem = name.rsplit(['/', '\\']).next().unwrap_or(&name);
        let stem = stem.get(..stem.len().saturating_sub(5)).unwrap_or(stem).replace('_', " ");
        // Many programs write their own name or nothing into every table.
        let title = title
            .filter(|t| t.len() > 2 && !t.to_lowercase().contains("untitled") && !t.to_lowercase().contains("lut"));
        out.push(CubeFile { name: title.unwrap_or(stem), file, size: table.size() as u32 });
    }
    Ok((out, wrong))
}

/// Writes the colours of a recipe as a `.cube` file with 17, 33 or 65 steps.
pub fn cube_out(recipe: String, title: String, size: u32, to: String) -> Result<(), String> {
    let r = Recipe::read(&recipe).map_err(|e| e.to_string())?;
    let own = match &r.table {
        Some(t) => {
            let data = std::fs::read(crate::rooms::home().join(t)).map_err(|e| e.to_string())?;
            Some(read_cube(&String::from_utf8_lossy(&data)).map_err(|e| e.to_string())?.1)
        }
        None => None,
    };
    let table = Table::of(size.clamp(2, 65) as usize, |c| {
        let to = match (&own, &r.look) {
            (Some(t), _) => t.at(c),
            (None, Some(l)) => l.at(c),
            (None, None) => colour::look(c, &r.p),
        };
        [0, 1, 2].map(|i| c[i] + (to[i] - c[i]) * r.strength.clamp(0.0, 1.0))
    });
    yfcm_engine::save(Path::new(&to), write_cube(&title, &table).as_bytes()).map_err(|e| e.to_string())
}
