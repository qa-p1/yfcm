//! A row of pictures with the lens at another distance in each becomes one that is sharp from near to far.
use half::f16;

use super::{
    Photo,
    bracket::boxed,
    rows,
    track::{Grey, Similar, fit, shift},
};
use crate::source::film;

const SMALL: u32 = 480;
/// More would not fit into the memory of a phone.
const MOST: f32 = 16e6;

/// How `b` lies on `a`. A lens that focuses nearer also shows a little less or more, so the size is found too.
fn lies(a: &Grey, b: &Grey) -> Option<Similar> {
    let (x, y, sure) = shift(a, b);
    let start = if sure > 0.3 { Similar { x, y, ..Similar::SAME } } else { Similar::SAME };
    let (to, off, _) = fit(a, b, start, true)?;
    (off < 1.8 && (to.size - 1.0).abs() < 0.2 && to.turn.abs() < 0.1).then_some(to)
}

/// Joins `count` pictures. The first one says where things stand.
pub fn focus(count: usize, load: &mut dyn FnMut(usize) -> Option<Photo>) -> Option<Photo> {
    let less = |p: Photo| {
        let k = (MOST / (p.wide as f32 * p.high as f32)).sqrt();
        if k < 1.0 { p.small((p.wide as f32 * k) as u32) } else { p }
    };
    let first = less(load(0)?);
    let (fw, fh) = (first.wide as usize, first.high as usize);
    let ground = Grey::of(&first, SMALL.min(first.wide));
    // Small fields of a few pixels: sharpness is seen in an area and not in a point.
    let cell = (fw / 420).max(2);
    let (w, h) = (fw.div_ceil(cell), fh.div_ceil(cell));
    let k = fw as f32 / ground.wide as f32;
    let mut lie: Vec<(usize, Similar, Vec<f32>)> = Vec::new();
    // Neighbours in the row are most alike, so each is compared with the first and, if that fails, with the one before.
    let mut before: Option<(Grey, Similar)> = None;
    for index in 0..count {
        let p = if index == 0 {
            first.clone()
        } else {
            let Some(p) = load(index).map(less) else { continue };
            p
        };
        if (p.wide, p.high) != (first.wide, first.high) {
            continue;
        }
        let own = Grey::of(&p, SMALL.min(p.wide));
        let to = if index == 0 {
            Some(Similar::SAME)
        } else {
            lies(&ground, &own).or_else(|| {
                let (b, way) = before.as_ref()?;
                Some(way.then(&lies(b, &own)?))
            })
        };
        let Some(to) = to else { continue };
        before = Some((own, to));
        let far = to.grown(k);
        lie.push((index, to, clear(&p, &far, (fw, fh), cell, (w, h))));
    }

    // Each field takes the clearest one. Even walls, where none is clearer, take a little of all.
    let n = w * h;
    let mut sums = vec![0.0f32; n];
    let most: Vec<f32> = (0..n).map(|i| lie.iter().map(|l| l.2[i]).fold(1e-6, f32::max)).collect();
    for (.., e) in &mut lie {
        for (i, v) in e.iter_mut().enumerate() {
            *v = (*v / most[i]).powi(10);
        }
        let soft = boxed(e, w, h, 1);
        *e = soft;
        e.iter().zip(&mut sums).for_each(|(v, s)| *s += v);
    }
    let mut all = vec![0.0f32; fw * fh * 4];
    for (index, to, e) in &lie {
        let p = if *index == 0 {
            first.clone()
        } else {
            let Some(p) = load(*index).map(less) else { continue };
            p
        };
        let much = Grey::new(w, h, e.iter().zip(&sums).map(|(v, s)| v / s.max(1e-9)).collect());
        let to = to.grown(k);
        rows(&mut all, fw * 4, |y, row| {
            let my = ((y as f32 + 0.5) / cell as f32 - 0.5).clamp(0.0, h as f32 - 1.0);
            for (x, o) in row.as_chunks_mut::<4>().0.iter_mut().enumerate() {
                let m = much.at(((x as f32 + 0.5) / cell as f32 - 0.5).clamp(0.0, w as f32 - 1.0), my).unwrap_or(0.0);
                if m <= 0.004 {
                    continue;
                }
                let c = if *index == 0 {
                    p.between(x as f32 + 0.5, y as f32 + 0.5)
                } else {
                    let q = to.at([x as f32 + 0.5 - fw as f32 / 2.0, y as f32 + 0.5 - fh as f32 / 2.0]);
                    p.between(q[0] + fw as f32 / 2.0, q[1] + fh as f32 / 2.0)
                };
                (0..3).for_each(|n| o[n] += c[n] * m);
                o[3] += m;
            }
        });
    }
    let mut light = vec![f16::ONE; all.len()];
    rows(&mut light, fw * 4, |y, row| {
        for (o, s) in row.as_chunks_mut::<4>().0.iter_mut().zip(all[y * fw * 4..].as_chunks::<4>().0) {
            (0..3).for_each(|n| o[n] = f16::from_f32(s[n] / s[3].max(1e-9)));
        }
    });
    Some(Photo::light(first.wide, first.high, light))
}

/// How clear a picture is in each field of the first one.
fn clear(p: &Photo, to: &Similar, (fw, fh): (usize, usize), cell: usize, (w, h): (usize, usize)) -> Vec<f32> {
    // Brightness on the screen, once for each pixel.
    let mut grey = vec![0.0f32; fw * fh];
    rows(&mut grey, fw, |y, row| {
        for (x, o) in row.iter_mut().enumerate() {
            let c = p.between(x as f32 + 0.5, y as f32 + 0.5);
            *o = film(c[0] * 0.2126 + c[1] * 0.7152 + c[2] * 0.0722);
        }
    });
    let mut out = vec![0.0f32; w * h];
    rows(&mut out, w, |j, row| {
        for (i, o) in row.iter_mut().enumerate() {
            let (mut sum, mut n) = (0.0, 0.0);
            for y in j * cell..((j + 1) * cell).min(fh) {
                for x in i * cell..((i + 1) * cell).min(fw) {
                    let q = to.at([x as f32 + 0.5 - fw as f32 / 2.0, y as f32 + 0.5 - fh as f32 / 2.0]);
                    let (qx, qy) = ((q[0] + fw as f32 / 2.0) as i32, (q[1] + fh as f32 / 2.0) as i32);
                    if qx < 2 || qy < 2 || qx + 2 >= fw as i32 || qy + 2 >= fh as i32 {
                        continue;
                    }
                    let at = |dx: i32, dy: i32| grey[(qy + dy) as usize * fw + (qx + dx) as usize];
                    let c = at(0, 0) * 2.0;
                    sum += (c - at(-1, 0) - at(1, 0)).abs().max((c - at(-2, 0) - at(2, 0)).abs() * 0.5)
                        + (c - at(0, -1) - at(0, 1)).abs().max((c - at(0, -2) - at(0, 2)).abs() * 0.5);
                    n += 1.0;
                }
            }
            *o = if n > 0.0 { sum / n + 0.0015 } else { 0.0 };
        }
    });
    boxed(&out, w, h, 2)
}
