//! What a person changed on a shot, as numbers for `edit.wgsl`, and which passes it needs.
use std::{path::Path, sync::Arc};

use yfcm_core::parts::{
    Edit,
    edit::{Colour, Dab, HUES, Light, Local, One, Where},
};

use crate::{gpu::Pass, plan::Shot};

pub(crate) const LOCALS: usize = 12;
pub(crate) const SPOTS: usize = 40;
/// Drawn places fit into two textures of four channels.
pub(crate) const DRAWN: usize = 8;
/// Longest side of the small negative that the guide is made of.
pub(crate) const GUIDE: u32 = 512;
pub(crate) const CURVE: usize = 1024;

/// `struct Local` of the shader file.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, bytemuck::Pod, bytemuck::Zeroable)]
pub(crate) struct LocalNumbers {
    kind: [f32; 4],
    at: [f32; 4],
    turn: [f32; 4],
    change: [[f32; 4]; 4],
}

/// `struct Edit` of the shader file. All zero does nothing.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, bytemuck::Pod, bytemuck::Zeroable)]
pub(crate) struct EditNumbers {
    cut: [[f32; 4]; 3],
    up: [f32; 4],
    up_by: [f32; 4],
    lens: [f32; 4],
    count: [f32; 4],
    lamp: [f32; 4],
    lamp2: [f32; 4],
    change: [[f32; 4]; 4],
    detail: [f32; 4],
    wheels: [[f32; 4]; 3],
    split: [f32; 4],
    print: [f32; 4],
    colours: [[f32; 4]; 8],
    locals: [LocalNumbers; LOCALS],
    spots: [[f32; 4]; SPOTS * 2],
}

/// Which passes an edit needs.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(crate) struct EditNeeds {
    /// The negative is changed while its light is read.
    pub scene: bool,
    /// The large even parts of the picture have to be known.
    pub guide: bool,
    /// Something is made clearer or calmer.
    pub detail: bool,
    pub texture: bool,
    pub noise: f32,
    pub colour_noise: f32,
    pub sharp: bool,
    /// Curves and tones of the print.
    pub print: bool,
}
impl EditNeeds {
    pub fn any(&self) -> bool {
        self.scene || self.detail || self.print
    }

    pub fn passes(&self) -> Vec<Pass> {
        [
            (self.scene, Pass::SceneEdit),
            (self.guide, Pass::Glimpse),
            (self.guide, Pass::Air),
            (self.guide, Pass::GuideIn),
            (self.guide, Pass::GuideOut),
            (self.detail, Pass::Root),
            (self.noise > 0.0 || self.colour_noise > 0.0, Pass::Calm),
            (self.detail, Pass::Crisp),
            (self.print, Pass::Print),
        ]
        .into_iter()
        .filter_map(|(on, p)| on.then_some(p))
        .collect()
    }
}

/// An edit ready to use.
#[derive(Clone, Debug)]
pub(crate) struct Edited {
    pub edit: Edit,
    pub needs: EditNeeds,
    base: EditNumbers,
    /// The locals that are drawn, in the order of their channels.
    pub drawn: Vec<Local>,
    /// Grey pictures that the recipe names, for each of `drawn`, and the depth.
    pub files: Vec<Option<Grey>>,
    pub depth: Option<Grey>,
}

/// One number for each pixel.
#[derive(Clone, Debug, PartialEq)]
pub struct Grey {
    pub wide: u32,
    pub high: u32,
    pub cells: Vec<u8>,
}
impl Grey {
    pub fn read(path: &Path) -> Option<Self> {
        let o = crate::open_photo(&std::fs::read(path).ok()?).ok()??;
        Some(Self { wide: o.wide, high: o.high, cells: o.rgba.iter().step_by(4).copied().collect() })
    }

    /// As a grey PNG, which [`Self::read`] reads again.
    pub fn png(&self) -> Result<Vec<u8>, crate::EngineError> {
        let wrong = |e: png::EncodingError| crate::EngineError::Size(e.to_string());
        let mut out = Vec::new();
        let mut e = png::Encoder::new(&mut out, self.wide, self.high);
        e.set_color(png::ColorType::Grayscale);
        let mut w = e.write_header().map_err(wrong)?;
        w.write_image_data(&self.cells).map_err(wrong)?;
        w.finish().map_err(wrong)?;
        Ok(out)
    }

    /// Between the four nearest cells, for a place from 0 to 1.
    pub fn at(&self, x: f32, y: f32) -> f32 {
        let (w, h) = (self.wide as usize, self.high as usize);
        let p = |v: f32, n: usize| (v * n as f32 - 0.5).clamp(0.0, n as f32 - 1.0);
        let (x, y) = (p(x, w), p(y, h));
        let (i, j) = (x as usize, y as usize);
        let c = |i: usize, j: usize| f32::from(self.cells[j.min(h - 1) * w + i.min(w - 1)]);
        let (a, b) = (x - i as f32, y - j as f32);
        (c(i, j) * (1.0 - a) + c(i + 1, j) * a) * (1.0 - b) + (c(i, j + 1) * (1.0 - a) + c(i + 1, j + 1) * a) * b
    }
}

fn even(v: f32) -> f32 {
    if v.is_finite() { v.clamp(-1.0, 1.0) } else { 0.0 }
}
fn part(v: f32) -> f32 {
    even(v).max(0.0)
}

fn change(l: &Light, c: &Colour, clarity: f32, haze: f32) -> [[f32; 4]; 4] {
    let ev = if l.ev.is_finite() { l.ev.clamp(-6.0, 6.0) } else { 0.0 };
    [
        [ev, even(l.contrast), even(l.highlights), even(l.shadows)],
        [even(l.white), even(l.black), even(l.brilliance), even(clarity)],
        [even(c.warmth), even(c.tint), even(c.saturation), even(c.vibrance)],
        [even(haze), 0.0, 0.0, 0.0],
    ]
}

/// Whether the large even parts are needed.
fn needs_guide(c: &[[f32; 4]; 4]) -> bool {
    [c[0][2], c[0][3], c[1][2], c[1][3], c[3][0]].iter().any(|v| *v != 0.0)
}

fn wheel(w: One, strong: f32) -> [f32; 4] {
    let hue = if w[0].is_finite() { w[0].to_radians() } else { 0.0 };
    let much = part(w[1]) * strong;
    [hue.cos() * much, hue.sin() * much, even(w[2]), 0.0]
}

impl Edited {
    /// `None` when it does nothing that a shader has to know. The cut alone needs none.
    pub fn of(e: &Edit) -> Option<Self> {
        let e = e.clone();
        let mut x: EditNumbers = bytemuck::Zeroable::zeroed();
        let mut n = EditNeeds::default();
        let d = e.detail;
        x.change = change(&e.light, &e.colour, d.clarity, d.haze);
        n.scene |= x.change.iter().flatten().any(|v| *v != 0.0);
        n.guide |= needs_guide(&x.change);

        let eight = e.colours.all();
        for (to, (one, hue)) in x.colours.iter_mut().zip(eight.iter().zip(HUES)) {
            *to = [even(one[0]) * 0.55, even(one[1]), even(one[2]), hue.to_radians()];
        }
        let coloured = eight.iter().flatten().any(|v| *v != 0.0);
        n.scene |= coloured;

        x.lens = [even(e.lens.bend), even(e.lens.red), even(e.lens.blue), even(e.lens.corners)];
        n.scene |= x.lens.iter().any(|v| *v != 0.0);

        let mut drawn = Vec::new();
        let mut count = 0;
        for l in e.local.iter().filter(|l| l.changes()) {
            if count == LOCALS || (l.is_drawn() && drawn.len() == DRAWN) {
                continue;
            }
            let (s, c) = l.angle.to_radians().sin_cos();
            let kind = match l.kind {
                Where::Circle => 1.0,
                Where::Line => 2.0,
                _ => 3.0,
            };
            let change = change(&l.light, &l.colour, l.clarity, l.haze);
            n.guide |= needs_guide(&change);
            x.locals[count] = LocalNumbers {
                kind: [kind, drawn.len() as f32, part(l.much), part(l.soft)],
                at: [l.x, l.y, l.wide.clamp(0.002, 4.0), l.high.clamp(0.002, 4.0)],
                turn: [c, s, f32::from(u8::from(l.invert)), 0.0],
                change,
            };
            if l.is_drawn() {
                drawn.push(l.clone());
            }
            count += 1;
        }
        n.scene |= count > 0;

        let spots =
            e.heal.iter().filter(|s| s.size > 0.0 && [s.x, s.y, s.from[0], s.from[1]].iter().all(|v| v.is_finite()));
        let mut healed = 0;
        for s in spots.take(SPOTS) {
            x.spots[healed * 2] = [s.x, s.y, s.from[0], s.from[1]];
            x.spots[healed * 2 + 1] = [s.size.min(0.2), 0.0, 0.0, 0.0];
            healed += 1;
        }
        n.scene |= healed > 0;
        x.count = [count as f32, healed as f32, 0.0, f32::from(u8::from(n.guide))];

        if let Some(l) = e.lamp.as_ref().filter(|l| l.much > 0.0 && l.depth.is_some()) {
            x.lamp = [l.x, l.y, part(l.near), part(l.much)];
            x.lamp2 = [even(l.warmth), 0.0, 0.0, 0.0];
        }

        x.detail = [part(d.sharp), even(d.texture), part(d.skin), f32::from(u8::from(coloured))];
        n.sharp = x.detail[0] > 0.0;
        n.texture = x.detail[1] != 0.0 || x.detail[2] > 0.0;
        (n.noise, n.colour_noise) = (part(d.noise), part(d.colour_noise));
        n.detail = n.sharp || n.texture || n.noise > 0.0 || n.colour_noise > 0.0;

        let w = e.wheels;
        x.wheels = [wheel(w.shadows, 0.13), wheel(w.middle, 0.13), wheel(w.lights, 0.13)];
        let [a, b, ..] = wheel([w.split_shadows[0], w.split_shadows[1], 0.0], 0.10);
        let [c, d, ..] = wheel([w.split_lights[0], w.split_lights[1], 0.0], 0.10);
        x.split = [a, b, c, d];
        let toned = x.split.iter().chain(x.wheels.iter().flatten()).any(|v| *v != 0.0);
        let bright =
            !yfcm_core::parts::edit::Curves { bright: e.curves.bright.clone(), ..Default::default() }.is_flat();
        let curved = !e.curves.is_flat();
        let on = |v: bool| f32::from(u8::from(v));
        x.print = [even(w.balance), on(curved), on(bright), on(toned)];
        n.print = curved || toned;

        (n.any() || x.lamp[3] > 0.0).then(|| {
            let files = vec![None; drawn.len()];
            Self { edit: e, needs: n, base: x, drawn, files, depth: None }
        })
    }

    /// Reads the files that the recipe names, inside of `home`. A place whose file is gone changes nothing.
    pub fn load(&mut self, home: &Path) {
        self.files = self.drawn.iter().map(|l| Grey::read(&home.join(l.file.as_ref()?))).collect();
        self.depth = self.edit.lamp.as_ref().and_then(|l| Grey::read(&home.join(l.depth.as_ref()?)));
        if self.base.lamp[3] > 0.0 && self.depth.is_some() {
            self.base.count[2] = 1.0;
            self.needs.scene = true;
        }
    }

    /// The numbers for one shot.
    pub fn numbers(&self, shot: &Shot) -> EditNumbers {
        placed(self.base, shot)
    }

    /// Draws the places that are no circle or line, four of them in each picture, for a negative of the shape `size`.
    pub fn places(&self, (wide, high): (u32, u32)) -> [Vec<u8>; 2] {
        let n = wide as usize * high as usize;
        let count = self.drawn.len();
        let mut out = [vec![0u8; if count > 0 { n * 4 } else { 0 }], vec![0u8; if count > 4 { n * 4 } else { 0 }]];
        let planes: Vec<Vec<u8>> = std::thread::scope(|s| {
            let jobs: Vec<_> = self
                .drawn
                .iter()
                .zip(&self.files)
                .map(|(l, f)| {
                    s.spawn(move || match f {
                        Some(f) => (0..n)
                            .map(|i| {
                                let (x, y) = (i % wide as usize, i / wide as usize);
                                let part = |v: usize, of: u32| (v as f32 + 0.5) / of as f32;
                                (f.at(part(x, wide), part(y, high)) + 0.5) as u8
                            })
                            .collect(),
                        None => brushed(&l.strokes, (wide, high)),
                    })
                })
                .collect();
            jobs.into_iter().map(|j| j.join().unwrap_or_else(|_| vec![0; n])).collect()
        });
        for (i, plane) in planes.iter().enumerate() {
            let to = &mut out[i / 4];
            for (to, v) in to.iter_mut().skip(i % 4).step_by(4).zip(plane) {
                *to = *v;
            }
        }
        out
    }
}

/// The numbers of an edit that does nothing but lean.
pub(crate) fn bare(shot: &Shot) -> EditNumbers {
    placed(bytemuck::Zeroable::zeroed(), shot)
}

/// Puts all places where they are for a negative of this shape.
fn placed(mut x: EditNumbers, shot: &Shot) -> EditNumbers {
    let n = &shot.negative;
    let long = n.size.0.max(n.size.1);
    let size = [n.size.0 / long, n.size.1 / long];
    for (to, row) in x.cut.iter_mut().zip(n.cut(&shot.view)) {
        *to = [row[0], row[1], row[2], 0.0];
    }
    x.up = n.upright.turn;
    x.up_by = [n.upright.move_by[0], n.upright.move_by[1], size[0], size[1]];
    for l in &mut x.locals {
        (l.at[0], l.at[1]) = (l.at[0] * size[0], l.at[1] * size[1]);
    }
    for s in x.spots.as_chunks_mut::<2>().0 {
        s[0] = [s[0][0] * size[0], s[0][1] * size[1], s[0][2] * size[0], s[0][3] * size[1]];
    }
    (x.lamp[0], x.lamp[1]) = (x.lamp[0] * size[0], x.lamp[1] * size[1]);
    x
}

/// Lines of a brush as one grey picture.
fn brushed(strokes: &[Dab], (wide, high): (u32, u32)) -> Vec<u8> {
    let long = wide.max(high) as f32;
    let mut all = vec![0f32; (wide * high) as usize];
    let mut one = vec![0f32; (wide * high) as usize];
    for s in strokes {
        let r = (s.size.clamp(0.001, 1.0) * long).max(0.75);
        // A hard brush still has an edge of about a pixel.
        let hard = r * (1.0 - part(s.soft)).min(1.0 - 1.0 / r.max(1.5));
        let p: Vec<[f32; 2]> = s
            .points
            .as_chunks::<2>()
            .0
            .iter()
            .map(|p| [p[0] * wide as f32, p[1] * high as f32])
            .filter(|p| p[0].is_finite() && p[1].is_finite())
            .collect();
        if p.is_empty() {
            continue;
        }
        let bounds = |i: usize, most: u32| {
            let low = p.iter().map(|p| p[i]).fold(f32::MAX, f32::min) - r;
            let top = p.iter().map(|p| p[i]).fold(f32::MIN, f32::max) + r + 1.0;
            (low.clamp(0.0, most as f32) as usize, top.clamp(0.0, most as f32) as usize)
        };
        let ((x0, x1), (y0, y1)) = (bounds(0, wide), bounds(1, high));
        for i in 0..p.len() {
            let (a, b) = (p[i.saturating_sub(1)], p[i]);
            let d = [b[0] - a[0], b[1] - a[1]];
            let along = (d[0] * d[0] + d[1] * d[1]).max(1e-9);
            let from = |i: usize, least: usize| ((a[i].min(b[i]) - r).max(least as f32)) as usize;
            let to = |i: usize, most: usize| ((a[i].max(b[i]) + r + 1.0).max(0.0) as usize).min(most);
            for y in from(1, y0)..to(1, y1) {
                for x in from(0, x0)..to(0, x1) {
                    let q = [x as f32 + 0.5 - a[0], y as f32 + 0.5 - a[1]];
                    let t = ((q[0] * d[0] + q[1] * d[1]) / along).clamp(0.0, 1.0);
                    let far = (q[0] - d[0] * t).hypot(q[1] - d[1] * t);
                    if far < r {
                        let e = ((far - hard) / (r - hard)).clamp(0.0, 1.0);
                        let v = 1.0 - e * e * (3.0 - 2.0 * e);
                        let at = &mut one[y * wide as usize + x];
                        *at = at.max(v);
                    }
                }
            }
        }
        let much = part(s.much);
        for y in y0..y1 {
            for x in x0..x1 {
                let i = y * wide as usize + x;
                let v = std::mem::take(&mut one[i]) * much;
                all[i] = if s.wipe { all[i] * (1.0 - v) } else { 1.0 - (1.0 - all[i]) * (1.0 - v) };
            }
        }
    }
    all.iter().map(|v| (v * 255.0 + 0.5) as u8).collect()
}

/// What stands in a recipe, ready, or nothing.
pub(crate) fn edited(e: Option<&Edit>) -> Option<Arc<Edited>> {
    Edited::of(e?).map(Arc::new)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn read(json: &str) -> Option<Edited> {
        Edited::of(&serde_json::from_str(json).unwrap())
    }

    #[test]
    fn what_changes_nothing_costs_nothing() {
        for nothing in [
            "{}",
            r#"{"light":{"ev":0},"curves":{"all":[[0,0],[1,1]]},"wheels":{"shadows":[200,0,0]}}"#,
            r#"{"crop":{"wide":0.5}}"#,
            r#"{"local":[{"light":{}},{"kind":"brush","light":{"ev":1}},{"kind":"sky","light":{"ev":1}}]}"#,
            r#"{"lamp":{"much":1}}"#,
        ] {
            assert!(read(nothing).is_none(), "{nothing}");
        }
    }

    #[test]
    fn each_part_asks_only_for_its_own_passes() {
        let passes = |j: &str| read(j).unwrap().needs.passes();
        assert_eq!(passes(r#"{"light":{"ev":1}}"#), [Pass::SceneEdit]);
        assert_eq!(passes(r#"{"colours":{"blue":[0,0,-1]}}"#), [Pass::SceneEdit]);
        assert!(passes(r#"{"light":{"shadows":1}}"#).contains(&Pass::GuideOut));
        assert_eq!(passes(r#"{"detail":{"sharp":1}}"#), [Pass::Root, Pass::Crisp]);
        assert_eq!(passes(r#"{"curves":{"red":[[0,0.2],[1,1]]}}"#), [Pass::Print]);
    }

    #[test]
    fn a_brush_leaves_its_line_and_can_take_it_away() {
        let line = Dab { points: vec![0.2, 0.5, 0.8, 0.5], size: 0.1, soft: 0.0, ..Dab::default() };
        let v = brushed(std::slice::from_ref(&line), (100, 50));
        let at = |v: &[u8], x: usize, y: usize| v[y * 100 + x];
        assert_eq!((at(&v, 50, 25), at(&v, 50, 5), at(&v, 5, 25)), (255, 0, 0));
        assert_eq!(at(&v, 12, 25), 255, "its ends are round and as wide as it is");
        let wiped = brushed(&[line.clone(), Dab { points: vec![0.5, 0.5], wipe: true, ..line.clone() }], (100, 50));
        assert_eq!((at(&wiped, 50, 25), at(&wiped, 25, 25)), (0, 255));
        // Half as strong twice is three quarters, and one stroke over itself stays even.
        let half = Dab { much: 0.5, points: vec![0.2, 0.5, 0.8, 0.5, 0.2, 0.5], ..line };
        assert_eq!(at(&brushed(std::slice::from_ref(&half), (100, 50)), 50, 25), 128);
        assert_eq!(at(&brushed(&[half.clone(), half], (100, 50)), 50, 25), 191);
    }

    #[test]
    fn numbers_from_nowhere_do_no_harm() {
        let mut e = Edit::default();
        e.light.ev = f32::NAN;
        e.light.shadows = f32::INFINITY;
        e.colours.red = [f32::NAN, 9.0, 0.0];
        e.local = vec![Local { light: Light { ev: 1.0, ..Light::default() }, ..Local::default() }; 40];
        let x = Edited::of(&e).unwrap();
        assert_eq!(x.base.count[0], LOCALS as f32);
        assert!(bytemuck::cast_slice::<_, f32>(&[x.base]).iter().all(|v| v.is_finite()));
    }
}
