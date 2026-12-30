#![allow(clippy::unwrap_used, clippy::expect_used)]
mod common;
use yfcm_core::{Params, Recipe};
use yfcm_engine::{Engine, EngineError, Look, Picture, Shot, Source, View};

fn far(a: &Picture, b: &Picture) -> (f32, f32) {
    assert_eq!((a.wide, a.high), (b.wide, b.high));
    let (mut sum, mut most) = (0.0, 0.0f32);
    for y in 0..a.high {
        for x in 0..a.wide {
            let (p, q) = (a.at(x, y), b.at(x, y));
            for c in 0..3 {
                sum += (p[c] - q[c]).abs();
                most = most.max((p[c] - q[c]).abs());
            }
        }
    }
    (sum / (a.wide * a.high * 3) as f32, most)
}

fn look(e: &Engine, id: &str, change: impl Fn(&mut Params)) -> Look {
    let camera = common::cameras().into_iter().find(|c| c.id == id).unwrap();
    let mut r = Recipe::of(&camera, 3);
    change(&mut r.p);
    Look::of(&e.gpu, &r)
}

/// A finished picture of many colours: width, height, bytes.
fn card() -> (u32, u32, Vec<u8>) {
    let bytes = (0..64u32 * 48).flat_map(|i| [(i % 64 * 4) as u8, (i / 64 * 5) as u8, (i * 7 % 256) as u8, 255]);
    (64, 48, bytes.collect())
}

#[test]
fn a_photo_made_in_bands_has_no_seams() {
    let mut e = Engine::new().unwrap();
    let source = common::source(&e, "night");
    // One with halation and grain, one with few pixels and tape, one with bent glass, one that blurs far.
    for id in ["neon", "tape89", "bubble", "pinhole", "honey"] {
        let look = look(&e, id, |_| {});
        let shot = Shot::new(700, 525, 9);
        e.band = 4_000_000;
        let whole = e.develop(&source, &look, &shot).unwrap();
        e.band = 700 * 100;
        let bands = e.develop(&source, &look, &shot).unwrap();
        let (mean, most) = far(&whole, &bands);
        assert!(mean < 0.002 && most < 0.06, "{id}: {mean} {most}");
    }
}

#[test]
fn small_and_large_look_the_same() {
    let mut e = Engine::new().unwrap();
    let source = common::source(&e, "day");
    for id in ["sunday", "neon", "reel8", "plum", "tape89"] {
        let look = look(&e, id, |p| *p = Params { scan: 0.0, ..p.quiet() });
        let small = e.develop(&source, &look, &Shot::new(240, 180, 9)).unwrap();
        let large = e.develop(&source, &look, &Shot::new(1200, 900, 9)).unwrap();
        // The large one, made small.
        let pixels = (0..180 * 240)
            .flat_map(|i| {
                let (x, y) = (i % 240 * 5, i / 240 * 5);
                let mut sum = [0.0; 3];
                for d in 0..25 {
                    let p = large.at(x + d % 5, y + d / 5);
                    (0..3).for_each(|c| sum[c] += p[c]);
                }
                [sum[0], sum[1], sum[2], 25.0].map(|v| (v / 25.0 * 255.0).round() as u8)
            })
            .collect();
        let shrunk = Picture { wide: 240, high: 180, pixels: yfcm_engine::Pixels::Eight(pixels) };
        let (mean, _) = far(&small, &shrunk);
        assert!(mean < 0.02, "{id}: {mean}");
    }
}

#[test]
fn an_old_photo_comes_out_as_it_went_in_without_a_look() {
    let mut e = Engine::new().unwrap();
    let (w, h, bytes) = card();
    let source = Source::screen(&e.gpu, w, h, &bytes).unwrap();
    let mut recipe = Recipe::of(&common::cameras()[0], 1);
    (recipe.p, recipe.strength) = (Params::default(), 0.0);
    let look = Look::of(&e.gpu, &recipe);
    let got = e.develop(&source, &look, &Shot::new(w, h, 1)).unwrap();
    let went_in = Picture { wide: w, high: h, pixels: yfcm_engine::Pixels::Eight(bytes) };
    assert!(far(&got, &went_in).1 <= 2.01 / 255.0, "{:?}", far(&got, &went_in));
}

#[test]
fn a_photo_can_be_turned_mirrored_and_cut() {
    let mut e = Engine::new().unwrap();
    let (w, h, bytes) = card();
    let source = Source::screen(&e.gpu, w, h, &bytes).unwrap();
    let mut recipe = Recipe::of(&common::cameras()[0], 1);
    (recipe.p, recipe.strength) = (Params::default(), 0.0);
    let look = Look::of(&e.gpu, &recipe);
    let plain = |x: u32, y: u32| bytes[((y * w + x) * 4) as usize];
    let mut red = |view: View, size: (u32, u32), x: u32, y: u32| {
        let p = e.develop(&source, &look, &Shot { size, view, ..Shot::new(1, 1, 1) }).unwrap().at(x, y);
        (p[0] * 255.0).round() as i32
    };
    // Clockwise: the lower left corner of the source comes to the upper left.
    assert!((red(View::turned(1, false), (48, 64), 0, 10) - i32::from(plain(10, 47))).abs() <= 2);
    assert!((red(View::turned(0, true), (64, 48), 0, 5) - i32::from(plain(63, 5))).abs() <= 2);
    let cut = View::part(0.25, 0.5, 0.5, 0.5);
    assert!((red(cut, (32, 24), 0, 0) - i32::from(plain(16, 24))).abs() <= 2);
}

#[test]
fn grain_is_as_strong_as_in_the_reference_and_belongs_to_its_seed() {
    let mut e = Engine::new().unwrap();
    // Even middle grey, where grain is strongest.
    let grey: Vec<half::f16> = (0..400 * 300 * 4).map(|_| half::f16::from_f32(0.10)).collect();
    let source = Source::linear(&e.gpu, 400, 300, &grey).unwrap();
    let mut recipe = Recipe::of(&common::cameras()[0], 1);
    recipe.p = Params { grain: 60.0, gs: 14.0, ..Params::default() };
    let look = Look::of(&e.gpu, &recipe);
    let one = e.develop(&source, &look, &Shot::new(800, 600, 5)).unwrap();
    let again = e.develop(&source, &look, &Shot::new(800, 600, 5)).unwrap();
    let other = e.develop(&source, &look, &Shot::new(800, 600, 6)).unwrap();
    let later = e.develop(&source, &look, &Shot { frame: 1, ..Shot::new(800, 600, 5) }).unwrap();
    assert_eq!(one, again);
    assert!(far(&one, &other).0 > 0.02 && far(&one, &later).0 > 0.02);
    let v: Vec<f32> = (0..800 * 600).map(|i| one.at(i % 800, i / 800)[1]).collect();
    let mean = v.iter().sum::<f32>() / v.len() as f32;
    let spread = (v.iter().map(|x| (x - mean).powi(2)).sum::<f32>() / v.len() as f32).sqrt();
    // 60 percent of 0.10, all of it at this brightness.
    assert!((spread - 0.06).abs() < 0.006, "{spread}");
}

#[test]
fn a_file_with_more_than_eight_bits_has_them() {
    let mut e = Engine::new().unwrap();
    let source = common::source(&e, "sea");
    let look = look(&e, "linen", |p| *p = p.quiet());
    let eight = e.develop(&source, &look, &Shot::new(300, 225, 1)).unwrap();
    let deep = e.develop_deep(&source, &look, &Shot::new(300, 225, 1)).unwrap();
    assert!(far(&eight, &deep).1 < 1.6 / 255.0);
    let steps = |p: &Picture| {
        let mut seen: Vec<u32> = (0..300).map(|x| (p.at(x, 20)[2] * 65535.0) as u32).collect();
        seen.sort_unstable();
        seen.dedup();
        seen.len()
    };
    assert!(steps(&deep) > 3 * steps(&eight), "a sky has many steps: {} and {}", steps(&deep), steps(&eight));
}

#[test]
fn wrong_sizes_are_an_error_and_not_a_crash() {
    let mut e = Engine::new().unwrap();
    assert!(matches!(Source::screen(&e.gpu, 10, 10, &[0; 8]), Err(EngineError::Size(_))));
    assert!(matches!(Source::screen(&e.gpu, 0, 0, &[]), Err(EngineError::Size(_))));
    let source = Source::screen(&e.gpu, 1, 1, &[1, 2, 3, 4]).unwrap();
    let look = look(&e, "ruby", |_| {});
    assert!(e.develop(&source, &look, &Shot::new(0, 5, 1)).is_err());
    assert!(e.develop(&source, &look, &Shot::new(1_000_000, 5, 1)).is_err());
    assert!(e.develop(&source, &look, &Shot::new(1, 1, 1)).is_ok());
}
