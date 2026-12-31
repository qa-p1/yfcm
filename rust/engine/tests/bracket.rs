//! Exposures and focus rows that become one picture, measured against the scene they were cut out of.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use yfcm_engine::{
    f16,
    join::{Photo, bracket, focus},
};

mod common;

const W: u32 = 900;
const H: u32 = 675;

/// A window of a scene, moved by some pixels, as a camera with 8 bits writes it.
fn taken(world: &Photo, gain: f32, by: [f32; 2], more: impl Fn(f32, f32) -> Option<[f32; 3]>) -> Photo {
    let k = world.wide as f32 * 0.8 / W as f32;
    let light = (0..W * H)
        .flat_map(|i| {
            let (x, y) = ((i % W) as f32 + 0.5 + by[0], (i / W) as f32 + 0.5 + by[1]);
            let c = more(x, y).unwrap_or_else(|| world.between(x * k + 100.0, y * k + 60.0));
            [c[0] * gain, c[1] * gain, c[2] * gain, 1.0].map(f16::from_f32)
        })
        .collect();
    Photo::screen(W, H, Photo::light(W, H, light).as_screen())
}

fn scene(name: &str) -> Photo {
    let (w, h, light) = common::scene(name);
    Photo::light(w, h, light.to_vec())
}

fn detail(p: &Photo, [x0, y0, x1, y1]: [u32; 4]) -> f32 {
    let px = p.as_screen();
    let g = |x: u32, y: u32| f32::from(px[((y * p.wide + x) * 4 + 1) as usize]);
    let mut sum = 0.0;
    for y in y0..y1 {
        for x in x0..x1 {
            sum += (g(x, y) - g(x + 1, y)).abs() + (g(x, y) - g(x, y + 1)).abs();
        }
    }
    sum / ((x1 - x0) * (y1 - y0)) as f32
}

/// How close two pictures are where one of them was made elsewhere: the mean over a field of steps between neighbours.
fn mean(p: &Photo, [x0, y0, x1, y1]: [u32; 4]) -> [f32; 3] {
    let mut sum = [0.0f32; 3];
    for y in y0..y1 {
        for x in x0..x1 {
            let c = p.between(x as f32 + 0.5, y as f32 + 0.5);
            (0..3).for_each(|n| sum[n] += c[n]);
        }
    }
    sum.map(|v| v / ((x1 - x0) * (y1 - y0)) as f32)
}

/// Left a lamp far too bright with fine lines in it, right a dark wall with fine lines.
fn window(x: f32, y: f32) -> Option<[f32; 3]> {
    let line = if ((x / 6.0) as i32 + (y / 6.0) as i32) % 2 == 0 { 1.0 } else { 0.55 };
    if (60.0..260.0).contains(&x) && (80.0..300.0).contains(&y) {
        return Some([9.0 * line, 8.0 * line, 6.0 * line]);
    }
    if (620.0..860.0).contains(&x) && (380.0..600.0).contains(&y) {
        return Some([0.006 * line, 0.007 * line, 0.009 * line]);
    }
    None
}

#[test]
fn a_bracket_shows_the_lamp_and_the_dark_wall() {
    let world = scene("day");
    let shots = [
        taken(&world, 1.0, [0.0, 0.0], window),
        taken(&world, 0.125, [5.4, -3.2], window),
        taken(&world, 8.0, [-4.3, 6.1], window),
    ];
    let one = &shots[0];
    let all = bracket(3, &mut |i| shots.get(i).cloned(), &[1.0, 0.125, 8.0]).unwrap();
    let (lamp, wall) = ([90, 110, 230, 270], [660, 410, 830, 570]);
    // In one photo the lamp is white and the wall black. In the joined one both have their lines.
    println!("lamp {} {}, wall {} {}", detail(one, lamp), detail(&all, lamp), detail(one, wall), detail(&all, wall));
    assert!(detail(one, lamp) < 1.0, "{}", detail(one, lamp));
    assert!(detail(&all, lamp) > 2.5, "lamp {}", detail(&all, lamp));
    assert!(detail(&all, wall) > detail(one, wall) * 1.3, "wall {} {}", detail(&all, wall), detail(one, wall));
    // Lamp stays the lightest, the wall the darkest.
    let (l, m, d) = (mean(&all, lamp)[1], mean(&all, [320, 200, 560, 400])[1], mean(&all, wall)[1]);
    assert!(l > m && m > d, "{l} {m} {d}");
    // The middle of the picture is as it was, and as sharp: nothing doubled.
    let field = [320, 120, 560, 330];
    let (a, b) = (mean(&all, field), mean(one, field));
    assert!((0..3).all(|n| (a[n] / b[n]).log2().abs() < 0.35), "{a:?} {b:?}");
    let k = detail(&all, field) / detail(one, field);
    assert!((0.75..1.4).contains(&k), "{k}");
}

#[test]
fn the_same_light_three_times_changes_nothing() {
    let world = scene("sea");
    let one = taken(&world, 0.8, [0.0; 2], |_, _| None);
    let all = bracket(3, &mut |_| Some(one.clone()), &[1.0, 1.0, 1.0]).unwrap();
    let (a, b) = (all.as_screen(), one.as_screen());
    let off = a.iter().zip(&b).map(|(a, b)| u32::from(a.abs_diff(*b))).sum::<u32>() as f32 / a.len() as f32;
    assert!(off < 6.0, "{off}");
}

/// Night: six pictures with noise, each a little moved, are one with much less of it.
#[test]
fn six_pictures_of_the_night_have_less_noise_than_one() {
    let world = scene("sea");
    let mut dice = 7u32;
    let mut noisy = |by: [f32; 2]| {
        let mut p = taken(&world, 0.6, by, |_, _| None).as_light().to_vec();
        for c in p.as_chunks_mut::<4>().0 {
            for v in &mut c[..3] {
                dice = dice.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                let n = (dice >> 16) as f32 / 65535.0 - 0.5;
                *v = f16::from_f32((v.to_f32() + n * 0.12).max(0.0));
            }
        }
        Photo::screen(W, H, Photo::light(W, H, p).as_screen())
    };
    let shots: Vec<_> = (0..6).map(|i| noisy([i as f32 * 1.7 - 4.0, 3.0 - i as f32 * 1.1])).collect();
    let all = bracket(6, &mut |i| shots.get(i).cloned(), &[1.0; 6]).unwrap();
    // Sky, where nothing but the noise can have lines.
    let sky = [120, 40, 420, 160];
    println!("{} {}", detail(&shots[0], sky), detail(&all, sky));
    assert!(detail(&all, sky) < detail(&shots[0], sky) * 0.55, "{} {}", detail(&all, sky), detail(&shots[0], sky));
}

#[test]
fn somebody_who_walks_on_is_there_once() {
    let world = scene("day");
    let body = |at: f32| {
        move |x: f32, y: f32| ((x - at).abs() < 26.0 && (y - 420.0).abs() < 90.0).then_some([0.5, 0.05, 0.05])
    };
    let shots = [
        taken(&world, 1.0, [0.0; 2], body(300.0)),
        taken(&world, 0.25, [0.0; 2], body(400.0)),
        taken(&world, 4.0, [0.0; 2], body(520.0)),
    ];
    let clean = taken(&world, 1.0, [0.0; 2], |_, _| None);
    let all = bracket(3, &mut |i| shots.get(i).cloned(), &[1.0, 0.25, 4.0]).unwrap();
    let red = |p: &Photo, at: u32| {
        let c = mean(p, [at - 18, 350, at + 18, 490]);
        c[0] / c[1].max(1e-3)
    };
    assert!(red(&all, 300) > 4.0, "{}", red(&all, 300));
    for at in [400, 520] {
        assert!((red(&all, at) / red(&clean, at)).log2().abs() < 0.3, "{at}: {} {}", red(&all, at), red(&clean, at));
    }
}

/// A photo that is sharp in one upright band and soft elsewhere, and a little larger, as lenses do.
fn sharp_at(world: &Photo, band: u32, size: f32) -> Photo {
    let sharp = taken(world, 1.0, [0.0; 2], |_, _| None);
    let soft = sharp.small(W / 7);
    let k = soft.wide as f32 / W as f32;
    let light = (0..W * H)
        .flat_map(|i| {
            let (x, y) = ((i % W) as f32 + 0.5, (i / W) as f32 + 0.5);
            let (x, y) = ((x - W as f32 / 2.0) / size + W as f32 / 2.0, (y - H as f32 / 2.0) / size + H as f32 / 2.0);
            let away = ((x / W as f32 * 3.0 - 0.5 - band as f32).abs() - 0.5).max(0.0) * 6.0;
            let (a, b) = (sharp.between(x, y), soft.between(x * k, y * k));
            let m = away.min(1.0);
            [0, 1, 2, 3].map(|n| f16::from_f32(if n == 3 { 1.0 } else { a[n] * (1.0 - m) + b[n] * m }))
        })
        .collect();
    Photo::screen(W, H, Photo::light(W, H, light).as_screen())
}

#[test]
fn a_row_of_distances_is_sharp_everywhere() {
    let world = scene("day");
    let whole = taken(&world, 1.0, [0.0; 2], |_, _| None);
    let row = [sharp_at(&world, 0, 1.0), sharp_at(&world, 1, 1.012), sharp_at(&world, 2, 1.024)];
    let all = focus(3, &mut |i| row.get(i).cloned()).unwrap();
    for band in 0..3u32 {
        let field = [band * 300 + 40, 260, band * 300 + 240, 560];
        let (now, best) = (detail(&all, field), detail(&whole, field));
        println!("band {band}: {now} of {best}, alone {}", detail(&row[0], field));
        assert!(now > best * 0.8, "band {band}: {now} of {best}");
        assert!(now < best * 1.25, "band {band}: {now} of {best}");
        if band > 0 {
            assert!(detail(&row[0], field) < best * 0.75, "alone {} of {best}", detail(&row[0], field));
        }
    }
}
