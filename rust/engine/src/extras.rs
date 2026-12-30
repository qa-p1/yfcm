//! What a recipe adds to its camera, as numbers for `extras.wgsl`, and which passes it needs.
use yfcm_core::{
    Flash, Recipe,
    parts::{Glass, LeakColour, LeakPlace, MistKind, PrismKind, Texture, TiltKind},
};

use crate::gpu::Pass;

/// `struct Extra` of the shader file. All zero does nothing.
#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, bytemuck::Pod, bytemuck::Zeroable)]
pub(crate) struct ExtraNumbers {
    fish: [f32; 4],
    mirrors: [f32; 4],
    prism: [f32; 4],
    some: [f32; 4],
    tilt: [f32; 4],
    tilt2: [f32; 4],
    tint: [f32; 4],
    graded: [f32; 4],
    graded2: [f32; 4],
    flash: [f32; 4],
    flash2: [f32; 4],
    old: [f32; 4],
    lights: [f32; 4],
    streak: [f32; 4],
    rays: [f32; 4],
    ray_long: [f32; 4],
    film: [f32; 4],
    digital: [f32; 4],
    tape: [f32; 4],
    grain: [f32; 4],
    leaks: [f32; 4],
    leak_rim: [f32; 4],
    leak_hot: [f32; 4],
    worn: [f32; 4],
    more: [f32; 4],
    palette: [[f32; 4]; 16],
}

/// Which of the extra passes a look needs.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(crate) struct Needs {
    /// Glass that bends or colours light, or a flash.
    pub glass: bool,
    /// It bends the picture, so more places have to be looked at.
    pub bends: bool,
    /// Parts of the picture are blurred.
    pub blur: bool,
    /// Light is added around lamps or everywhere.
    pub veil: bool,
    /// Soft pictures that the veil is made of.
    pub near: bool,
    pub soft: bool,
    pub mist: bool,
    pub star: bool,
    pub glitter: bool,
    pub ovals: bool,
    pub smear: bool,
    pub faults: bool,
    /// Rows above and below that faults reach for, in a picture 1000 px wide.
    pub reach: f32,
    pub worn: bool,
}

impl Needs {
    /// The passes behind the camera's own ones.
    pub fn passes(&self) -> Vec<Pass> {
        let rays = self.star || self.glitter;
        [
            (self.glass, Pass::SceneGlass),
            (self.blur, Pass::BlurredFar),
            (rays, Pass::Sparks),
            (rays, Pass::RaysNear),
            (rays, Pass::RaysFar),
            (self.ovals, Pass::Ovals),
            (self.smear, Pass::Column),
            (self.veil, Pass::Veil),
            (self.veil || self.blur, Pass::GlassOver),
            (self.faults, Pass::Faults),
            (self.worn, Pass::Worn),
        ]
        .into_iter()
        .filter_map(|(on, pass)| on.then_some(pass))
        .collect()
    }

    pub fn any(&self) -> bool {
        !self.passes().is_empty()
    }
}

fn part(v: f32) -> f32 {
    if v.is_finite() { v.clamp(0.0, 1.0) } else { 0.0 }
}
fn with(c: [f32; 3], w: f32) -> [f32; 4] {
    [c[0], c[1], c[2], w]
}

/// The numbers for a recipe.
pub(crate) fn extras(r: &Recipe) -> (ExtraNumbers, Needs) {
    let mut x = ExtraNumbers::default();
    let mut n = Needs::default();
    if let Some(g) = &r.glass {
        glass(g, &mut x, &mut n);
    }
    if let Some(f) = r.flash.light() {
        let kind = match f.kind {
            Flash::None => 0.0,
            Flash::Hard | Flash::Colour => 1.0,
            Flash::Soft => 2.0,
            Flash::Screen => 3.0,
            Flash::Lamp => 4.0,
        };
        x.flash = with(f.colour.light(), part(f.much));
        x.flash2 = with(f.second.unwrap_or(f.colour).light(), kind);
        n.glass |= x.flash[3] > 0.0;
    }
    if let Some(t) = &r.texture {
        texture(t, &mut x, &mut n);
    }
    n.near |= n.star || n.glitter || n.ovals || n.smear;
    n.veil |= n.star || n.glitter || n.ovals || n.smear;
    (x, n)
}

fn glass(g: &Glass, x: &mut ExtraNumbers, n: &mut Needs) {
    if let Some(f) = g.fish.filter(|f| f.much > 0.0 || f.round) {
        x.fish = [part(f.much).max(0.02), f32::from(u8::from(f.round)), 0.0, 0.0];
        (n.glass, n.bends) = (true, true);
    }
    if let Some(m) = g.mirrors {
        x.mirrors = [f32::from(m.count.clamp(3, 12)), part(m.x), part(m.y), m.angle.to_radians()];
        (n.glass, n.bends) = (true, true);
    }
    if let Some(p) = g.prism.filter(|p| p.much > 0.0) {
        let kind = match p.kind {
            PrismKind::Double => 1.0,
            PrismKind::Rainbow => 2.0,
            PrismKind::Split => 3.0,
            PrismKind::Facets => 4.0,
        };
        x.prism = [kind, part(p.x), part(p.y), p.angle.to_radians()];
        x.some[0] = part(p.much);
        n.glass = true;
    }
    if g.polar > 0.0 {
        x.some[1] = part(g.polar);
        n.glass = true;
    }
    if let Some(t) = g.tilt.filter(|t| t.much > 0.0) {
        x.tilt = [if t.kind == TiltKind::Line { 1.0 } else { 2.0 }, part(t.x), part(t.y), t.wide.clamp(0.0, 1.0)];
        let (s, c) = t.angle.to_radians().sin_cos();
        // The line lies flat at 0 degrees, so what counts is the way down.
        x.tilt2 = [-s, c, part(t.much), 0.0];
        n.blur = true;
    }
    if let Some(t) = g.colour.filter(|t| t.much > 0.0) {
        x.tint = with(t.light(), 1.0);
        n.glass = true;
    }
    if let Some(t) = g.graded.filter(|t| t.much > 0.0) {
        let c = t.colour.light().map(|v| 1.0 + (v.max(0.02) - 1.0) * part(t.much));
        let (s, co) = t.angle.to_radians().sin_cos();
        x.graded = with(c, 1.0);
        x.graded2 = [part(t.at), t.edge.clamp(0.02, 2.0), -s, co];
        n.glass = true;
    }
    if g.swirl > 0.0 || g.bubbles > 0.0 {
        (x.old[0], x.old[1]) = (part(g.swirl), part(g.bubbles));
        n.blur = true;
    }
    if g.portrait > 0.0 {
        x.old[2] = part(g.portrait);
        (n.veil, n.near, n.soft) = (true, true, true);
    }
    if g.dream > 0.0 {
        x.old[3] = part(g.dream);
        (n.veil, n.near, n.soft, n.mist) = (true, true, true, true);
    }
    if let Some(c) = g.cine {
        x.lights[0] = part(c.ovals);
        x.lights[1] = part(c.streaks);
        x.streak = with(c.colour.light(), 0.0);
        n.ovals = c.ovals > 0.0;
        n.glitter |= c.streaks > 0.0;
    }
    if g.sparkle > 0.0 {
        x.lights[2] = part(g.sparkle);
        (n.glitter, n.soft) = (true, true);
    }
    if let Some(s) = g.star.filter(|s| s.much > 0.0) {
        x.lights[3] = part(s.much);
        let lines = usize::from(s.rays.clamp(2, 8) / 2);
        let long = 40.0 + part(s.long) * 330.0;
        for i in 0..lines {
            x.rays[i] = s.angle.to_radians() + std::f32::consts::PI * i as f32 / lines as f32;
            // Every second line of a star with eight rays is shorter.
            x.ray_long[i] = if lines == 4 && i % 2 == 1 { long * 0.55 } else { long };
        }
        n.star = true;
    }
}

fn texture(t: &Texture, x: &mut ExtraNumbers, n: &mut Needs) {
    if t.halation > 0.0 || t.bloom > 0.0 {
        (x.film[0], x.film[1]) = (part(t.halation), part(t.bloom));
        (n.veil, n.near) = (true, true);
    }
    if let Some(m) = t.mist.filter(|m| m.step > 0.0) {
        x.film[2] = part(m.step);
        x.film[3] = match m.kind {
            MistKind::Black => 0.0,
            MistKind::White => 1.0,
            MistKind::Glow => 2.0,
        };
        (n.veil, n.near, n.mist) = (true, true, true);
    }
    if let Some(e) = t.edges.filter(|e| e.much != 0.0) {
        x.some[2] = e.much.clamp(-1.0, 1.0);
        x.some[3] = part(e.round);
        n.glass = true;
    }
    if let Some(d) = t.digital {
        x.digital = [part(d.blocks), part(d.lines), part(d.dead), part(d.smear)];
        n.smear = d.smear > 0.0;
        n.faults |= d.blocks > 0.0 || d.lines > 0.0 || d.dead > 0.0;
        if d.blocks > 0.0 {
            n.reach = 48.0;
        }
    }
    if let Some(t) = t.tape {
        (x.tape[0], x.tape[1], x.tape[2]) = (part(t.tracking), part(t.dropouts), part(t.head));
        n.faults |= t.tracking > 0.0 || t.dropouts > 0.0 || t.head > 0.0;
    }
    if let Some(p) = t.pixels.as_ref().filter(|p| p.palette.len() > 1) {
        for (to, from) in x.palette.iter_mut().zip(&p.palette) {
            *to = with(from.part(), 1.0);
        }
        x.tape[3] = p.palette.len().min(16) as f32;
        x.more[0] = f32::from(u8::from(p.dots));
        n.faults = true;
    }
    if let Some(g) = t.grain() {
        x.grain = [g.much.min(1.6), g.size.clamp(0.0, 1.5), part(g.colour), 0.0];
        n.worn = true;
    }
    if t.years > 0.0 {
        x.grain[3] = (t.years / 40.0).clamp(0.0, 1.0);
        n.worn = true;
    }
    if let Some(l) = t.leaks.filter(|l| l.much > 0.0) {
        let place = match l.place {
            LeakPlace::Any => 0.0,
            LeakPlace::Left => 1.0,
            LeakPlace::Right => 2.0,
            LeakPlace::Top => 3.0,
            LeakPlace::Bottom => 4.0,
            LeakPlace::Corner => 5.0,
            LeakPlace::Across => 6.0,
        };
        x.leaks = [part(l.much), place, f32::from(u8::from(l.colour == LeakColour::Rainbow)), 0.0];
        let [rim, hot] = l.colour.light();
        (x.leak_rim, x.leak_hot) = (with(rim, 0.0), with(hot, 0.0));
        n.worn = true;
    }
    x.leaks[3] = part(t.paper);
    x.worn = [part(t.dust), part(t.hair), part(t.scratches), part(t.folds)];
    n.worn |= x.leaks[3] > 0.0 || x.worn.iter().any(|v| *v > 0.0);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn read(more: &str) -> (ExtraNumbers, Needs) {
        extras(&Recipe::read(&format!(r#"{{"version":2,"camera":"a","seed":1{more}}}"#)).unwrap())
    }

    #[test]
    fn a_plain_recipe_needs_no_pass() {
        for plain in [
            "",
            r#","flash":"hard""#,
            r#","glass":{},"texture":{}"#,
            r#","glass":{"sparkle":0},"texture":{"fade":0.5}"#,
        ] {
            let (x, n) = read(plain);
            assert!(!n.any(), "{plain}: {n:?}");
            assert_eq!(x, ExtraNumbers::default());
        }
    }

    #[test]
    fn each_part_asks_only_for_its_own_passes() {
        assert_eq!(read(r#","glass":{"fish":{"much":0.5}}"#).1.passes(), [Pass::SceneGlass]);
        assert_eq!(read(r#","glass":{"tilt":{}}"#).1.passes(), [Pass::BlurredFar, Pass::GlassOver]);
        assert_eq!(read(r#","texture":{"dust":0.5}"#).1.passes(), [Pass::Worn]);
        assert_eq!(read(r#","texture":{"tape":{"head":1}}"#).1.passes(), [Pass::Faults]);
        assert_eq!(read(r#","flash":{"kind":"soft"}"#).1.passes(), [Pass::SceneGlass]);
        assert_eq!(read(r#","texture":{"halation":0.5}"#).1.passes(), [Pass::Veil, Pass::GlassOver]);
    }

    #[test]
    fn numbers_from_nowhere_do_no_harm() {
        let (x, _) = read(r#","glass":{"star":{"rays":200,"long":9e9,"much":7},"swirl":1e30,"mirrors":{"count":255}}"#);
        assert!(x.lights[3] == 1.0 && x.old[0] == 1.0 && x.mirrors[0] == 12.0 && x.ray_long[0] < 400.0);
    }
}
