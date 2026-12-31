//! Small shows of what a camera did to a photo: a line that runs over it, and the look that comes onto it step by step.
use yfcm_core::{
    Flash, Params, Recipe,
    parts::{Flashed, Glass},
};

use crate::{Picture, Pixels};

/// Pictures and how they are shown: which one, and for how many hundredths of a second.
pub type Show = (Vec<Picture>, Vec<(usize, u16)>);

/// The photo as the lens saw it: no look, no date, no dirt. Its shape and its paper stay.
pub fn bare(r: &Recipe) -> Recipe {
    let mut r = r.clone();
    r.p = Params::default();
    r.look = None;
    r.flash = Flashed::Word(Flash::None);
    // What a real front lens pressed together stays pulled apart.
    r.glass = r.glass.map(|g| Glass { unsqueeze: g.unsqueeze, ..Glass::default() });
    r.texture = None;
    r.stamp = None;
    r
}

/// The recipe in steps, from the bare photo to all of it: colour, then glass and light, then what film and time do.
pub fn steps(r: &Recipe) -> Vec<Recipe> {
    let first = bare(r);
    let mut colour = first.clone();
    let p = &r.p;
    colour.look.clone_from(&r.look);
    colour.p = Params {
        ev: p.ev,
        con: p.con,
        sat: p.sat,
        lo: p.lo,
        hi: p.hi,
        gam: p.gam,
        temp: p.temp,
        tint: p.tint,
        red: p.red,
        green: p.green,
        blue: p.blue,
        mono: p.mono,
        mw: p.mw,
        sh: p.sh,
        mid: p.mid,
        hl: p.hl,
        ..Params::default()
    };
    let mut light = colour.clone();
    light.p = Params {
        fish: p.fish,
        ca: p.ca,
        split: p.split,
        soft: p.soft,
        halo: p.halo,
        glow: p.glow,
        mist: p.mist,
        vig: p.vig,
        ..light.p
    };
    light.glass.clone_from(&r.glass);
    light.flash = r.flash.clone();
    vec![first, colour, light, r.clone()]
}

fn eight(p: &Picture) -> Option<&[u8]> {
    match &p.pixels {
        Pixels::Eight(v) => Some(v),
        Pixels::Deep(_) => None,
    }
}

/// Goes slowly at both ends.
fn ease(t: f32) -> f32 {
    t * t * (3.0 - 2.0 * t)
}

/// A line runs from the right end to the left and back: right of it is `b`, left of it still `a`.
pub fn slide(a: &Picture, b: &Picture) -> Option<Show> {
    slide_in(a, b, 14, 5)
}

/// The same for a film with 25 pictures in a second.
pub fn slide_at(a: &Picture, b: &Picture, steps: usize) -> Option<Show> {
    slide_in(a, b, steps.max(2), 4)
}

fn slide_in(a: &Picture, b: &Picture, steps: usize, each: u16) -> Option<Show> {
    let (pa, pb) = (eight(a)?, eight(b)?);
    if (a.wide, a.high) != (b.wide, b.high) || a.wide < 8 {
        return None;
    }
    let (w, h) = (a.wide as usize, a.high as usize);
    let line = (w as f32 / 260.0).max(1.0);
    let grip = (w.min(h) as f32 * 0.035).max(5.0);
    let mut frames = Vec::new();
    for i in 0..=steps {
        // From all of `a` to all of `b`.
        let x0 = (1.0 - ease(i as f32 / steps as f32)) * (w as f32 + 4.0 * grip) - 2.0 * grip;
        let mut out = pa.to_vec();
        for (y, row) in out.chunks_exact_mut(w * 4).enumerate() {
            let cut = (x0.max(0.0) as usize).min(w);
            row[cut * 4..].copy_from_slice(&pb[(y * w + cut) * 4..(y + 1) * w * 4]);
            let from = ((x0 - grip * 1.4).max(0.0)) as usize;
            let to = ((x0 + grip * 1.4).max(0.0) as usize).min(w);
            for x in from..to {
                let d = [x as f32 + 0.5 - x0, y as f32 + 0.5 - h as f32 * 0.5];
                let ring = grip - d[0].hypot(d[1]);
                // A white line with a round grip in the middle, and a thin shade around both.
                let white = (line - d[0].abs() + 0.5).clamp(0.0, 1.0).max((ring + 0.5).clamp(0.0, 1.0));
                let shade = ((line * 3.0 - d[0].abs()) / (line * 2.0)).clamp(0.0, 1.0) * 0.25;
                let shade = shade.max(((ring + grip * 0.3) / (grip * 0.3)).clamp(0.0, 1.0) * 0.25);
                // Two small arrows in the grip.
                let arrow = (d[0].abs() - grip * 0.28).abs() < grip * 0.36
                    && (d[0].abs() - grip * 0.62 + d[1].abs()).abs() < grip * 0.11;
                for c in 0..3 {
                    let o = &mut row[x * 4 + c];
                    let v = f32::from(*o) * (1.0 - shade);
                    let v = v + (252.0 - v) * white;
                    *o = if arrow && ring > 0.0 { 70.0 } else { v } as u8;
                }
            }
        }
        frames.push(Picture { wide: a.wide, high: a.high, pixels: Pixels::Eight(out) });
    }
    let time = |i: usize| if i == 0 || i == steps { 90 } else { each };
    let show = (0..=steps).chain((1..steps).rev()).map(|i| (i, time(i))).collect();
    Some((frames, show))
}

/// Each step runs over the one before with a soft edge, from the upper left. Steps that change nothing are left out.
pub fn grow(steps: &[Picture]) -> Option<Show> {
    grow_in(steps, 7, 6)
}

/// The same for a film with 25 pictures in a second.
pub fn grow_at(steps: &[Picture], soft: usize) -> Option<Show> {
    grow_in(steps, soft.max(1), 4)
}

fn grow_in(steps: &[Picture], soft: usize, each: u16) -> Option<Show> {
    let mut seen: Vec<&Picture> = Vec::new();
    for s in steps {
        let v = eight(s)?;
        let Some(last) = seen.last() else {
            seen.push(s);
            continue;
        };
        if (last.wide, last.high) != (s.wide, s.high) {
            return None;
        }
        let far: u64 = eight(last)?.iter().zip(v).map(|(a, b)| u64::from(a.abs_diff(*b))).sum();
        if far as f32 / v.len() as f32 > 0.8 {
            seen.push(s);
        }
    }
    // The last step is what the photo became, also when the one before was close.
    let last = steps.last()?;
    if let Some(l) = seen.last_mut() {
        *l = last;
    }
    let (w, h) = (last.wide as f32, last.high as f32);
    let mut frames = vec![seen[0].clone()];
    let mut show = vec![(0, 80)];
    for two in seen.windows(2) {
        let (a, b) = (eight(two[0])?, eight(two[1])?);
        for i in 1..=soft {
            let t = ease(i as f32 / soft as f32) * 1.5 - 0.25;
            let mut out = a.to_vec();
            if i == soft {
                out.copy_from_slice(b);
            } else {
                for (k, (o, n)) in out.as_chunks_mut::<4>().0.iter_mut().zip(b.as_chunks::<4>().0).enumerate() {
                    let at = ((k % last.wide as usize) as f32 / w * 0.6) + (k / last.wide as usize) as f32 / h * 0.4;
                    let m = ((t - at) / 0.25 + 0.5).clamp(0.0, 1.0);
                    (0..3).for_each(|c| o[c] = (f32::from(o[c]) * (1.0 - m) + f32::from(n[c]) * m + 0.5) as u8);
                }
            }
            frames.push(Picture { wide: last.wide, high: last.high, pixels: Pixels::Eight(out) });
            show.push((frames.len() - 1, if i == soft { 70 } else { each }));
        }
    }
    show.last_mut()?.1 = 200;
    Some((frames, show))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plain(v: u8) -> Picture {
        Picture { wide: 60, high: 40, pixels: Pixels::Eight([v, v, v, 255].repeat(2400)) }
    }

    #[test]
    fn a_line_begins_with_the_one_and_turns_at_the_other() {
        let (f, show) = slide(&plain(20), &plain(200)).unwrap();
        assert_eq!((&f[0], &f[f.len() - 1]), (&plain(20), &plain(200)));
        assert_eq!((show[0], show[f.len() - 1]), ((0, 90), (f.len() - 1, 90)));
        let middle = &f[f.len() / 2];
        assert!(middle.at(2, 3)[0] < 0.1 && middle.at(57, 3)[0] > 0.7 && middle.at(30, 3)[0] > 0.9);
    }

    #[test]
    fn a_look_grows_and_steps_without_a_change_are_left_out() {
        let (f, show) = grow(&[plain(20), plain(20), plain(90), plain(200)]).unwrap();
        assert_eq!((f.len(), show.len()), (15, 15));
        assert_eq!((&f[0], &f[7], &f[14]), (&plain(20), &plain(90), &plain(200)));
        assert_eq!(show[14], (14, 200));
        assert_eq!(grow(&[plain(9), plain(9)]).unwrap().0.len(), 1);
    }

    #[test]
    fn the_steps_end_with_the_recipe_itself() {
        let r = Recipe::read(
            r#"{"version":3,"camera":"x","seed":3,"p":{"con":30,"grain":40,"glow":9},"stamp":{"date":"2026-12-30T20:14"},"frame":{"kind":"square"}}"#,
        )
        .unwrap();
        let s = steps(&r);
        assert_eq!((s.len(), &s[3]), (4, &r));
        assert_eq!((s[0].p.con, s[1].p.con, s[1].p.glow, s[2].p.glow, s[2].p.grain), (0.0, 30.0, 0.0, 9.0, 0.0));
        assert!(s.iter().all(|s| s.frame == r.frame) && s[2].stamp.is_none());
    }
}
