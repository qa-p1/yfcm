//! Blur and ground out of depth, on scenes whose depth is known.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use std::time::Duration;

use yfcm_core::Recipe;
use yfcm_engine::{Engine, Grey, Live, LiveSettings, Look, Picture, Shot, Source, View, deep::Map, f16};

const W: u32 = 1200;
const H: u32 = 900;

/// Somebody in red: a head and shoulders. Places are parts of the width, from the middle.
fn who(x: f32, y: f32) -> bool {
    (x / 0.085).hypot((y + 0.10) / 0.105) < 1.0 || (x / 0.21).hypot((y - 0.38) / 0.36) < 1.0
}

/// Pixels to the edge of the person, above 0 outside.
fn beside(x: u32, y: u32) -> f32 {
    static ALL: std::sync::OnceLock<Vec<f32>> = std::sync::OnceLock::new();
    // Every second pixel is enough, and they are asked for often.
    let all = ALL.get_or_init(|| (0..W * H / 4).map(|i| measured(i % (W / 2) * 2, i / (W / 2) * 2)).collect());
    all[(y / 2 * (W / 2) + x / 2) as usize]
}

fn measured(x: u32, y: u32) -> f32 {
    let at = |x: f32, y: f32| who(x / W as f32 - 0.5, (y - H as f32 / 2.0) / W as f32);
    let (x, y) = (x as f32 + 0.5, y as f32 + 0.5);
    let own = at(x, y);
    let mut far = 60.0f32;
    for i in 0..32 {
        let (s, c) = (i as f32 / 32.0 * std::f32::consts::TAU).sin_cos();
        let hit = (1..60).find(|r| at(x + c * *r as f32, y + s * *r as f32) != own);
        far = far.min(hit.map_or(60.0, |r| r as f32));
    }
    if own { -far } else { far }
}

fn light(at: impl Fn(u32, u32) -> [f32; 3]) -> Vec<f16> {
    (0..W * H).flat_map(|i| at(i % W, i / W).into_iter().chain([1.0]).map(f16::from_f32)).collect()
}

/// Depth as a phone gives it: small, soft at the edges, a little too large, and not quite still.
fn depth() -> Grey {
    let (w, h) = (160u32, 120u32);
    let cells = (0..w * h)
        .map(|i| {
            let mut sum = 0.0;
            for (dx, dy) in [(0.0, 0.0), (1.2, 0.0), (-1.2, 0.0), (0.0, 1.2), (0.0, -1.2)] {
                let (x, y) = ((i % w) as f32 + 0.5 + dx, (i / w) as f32 + 0.5 + dy);
                let p = ((x / w as f32 - 0.5) * 0.97, (y - h as f32 / 2.0) / w as f32 * 0.97);
                sum += if who(p.0, p.1) { 0.9 } else { 0.25 };
            }
            (sum / 5.0 * 255.0) as u8 + (i * 31 % 5) as u8
        })
        .collect();
    Grey { wide: w, high: h, cells }
}

const RED: [f32; 3] = [0.42, 0.05, 0.05];

/// Red on a wall of green and blue stripes.
fn scene() -> Vec<f16> {
    light(|x, y| {
        if who((x as f32 + 0.5) / W as f32 - 0.5, (y as f32 + 0.5 - H as f32 / 2.0) / W as f32) {
            return RED.map(|v| v * if (x / 4 + y / 4) % 2 == 0 { 1.0 } else { 0.7 });
        }
        if (x / 12) % 2 == 0 { [0.03, 0.30, 0.10] } else { [0.03, 0.08, 0.34] }
    })
}

fn look(e: &Engine, depth: &str) -> Look {
    let r = Recipe::read(&format!(r#"{{"version":3,"camera":"none","strength":0,"seed":1,"depth":{depth}}}"#)).unwrap();
    Look::of(&e.gpu, &r)
}

fn develop(e: &mut Engine, light: &[f16], depth_: &str, size: (u32, u32)) -> Picture {
    let s = Source::linear(&e.gpu, W, H, light).unwrap();
    e.set_depth(Some(Map::new(&e.gpu, depth(), false)), false);
    let l = look(e, depth_);

    e.develop(&s, &l, &Shot::new(size.0, size.1, 1)).unwrap()
}

fn show(name: &str, p: &Picture) {
    let Ok(folder) = std::env::var("LOOK") else { return };
    let mut out = format!("P6 {} {} 255\n", p.wide, p.high).into_bytes();
    for i in 0..p.wide * p.high {
        out.extend(p.at(i % p.wide, i / p.wide).map(|v| (v * 255.0) as u8));
    }
    std::fs::write(std::path::Path::new(&folder).join(format!("{name}.ppm")), out).unwrap();
}

/// The mean of something over all pixels of a kind.
fn mean(p: &Picture, on: impl Fn(u32, u32) -> bool, of: impl Fn([f32; 3]) -> f32) -> f32 {
    let (mut sum, mut n) = (0.0, 0.0);
    for y in (0..p.high).step_by(2) {
        for x in (0..p.wide).step_by(2) {
            if on(x, y) {
                sum += of(p.at(x, y));
                n += 1.0;
            }
        }
    }
    sum / f32::max(n, 1.0)
}

/// How rough a place is: what a pixel differs from the one four to its right.
fn rough(p: &Picture, x0: u32, x1: u32, y: u32) -> f32 {
    (x0..x1).map(|x| (0..3).map(|k| (p.at(x, y)[k] - p.at(x + 4, y)[k]).abs()).sum::<f32>()).sum::<f32>()
        / (x1 - x0) as f32
}

#[test]
fn nobody_gets_a_glow_and_nobody_gets_soft() {
    let mut e = Engine::new().unwrap();
    let light = scene();
    let sharp = develop(&mut e, &light, "{}", (W, H));
    let p = develop(&mut e, &light, r#"{"f":1.2,"y":0.6}"#, (W, H));
    show("blur", &p);
    let red = |c: [f32; 3]| c[0] - (c[1] + c[2]) / 2.0;
    let ring = |a: f32, b: f32| move |x: u32, y: u32| (a..b).contains(&beside(x, y));
    let wall = mean(&p, |x, y| x < 200 && y < 300, red);
    // Two pixels at the edge belong to both. After that the wall is only the wall.
    for (a, b) in [(4.0, 8.0), (8.0, 20.0), (20.0, 45.0)] {
        let r = mean(&p, ring(a, b), red);
        assert!((r - wall).abs() < 0.035, "{a} to {b} pixels beside: {r}, far away: {wall}");
    }
    let off = |a: f32, b: f32| {
        let mut sum = 0.0;
        let mut n = 0.0;
        for y in (0..H).step_by(3) {
            for x in (0..W).step_by(3) {
                if (a..b).contains(&-beside(x, y)) {
                    sum += (0..3).map(|k| (p.at(x, y)[k] - sharp.at(x, y)[k]).abs()).sum::<f32>() / 3.0;
                    n += 1.0;
                }
            }
        }
        sum / n
    };
    assert!(off(4.0, 59.0) < 0.01, "inside: {}", off(4.0, 59.0));
    // The stripes of the wall are gone.
    assert!(rough(&p, 60, 300, 100) < rough(&sharp, 60, 300, 100) * 0.08);
}

#[test]
fn a_wider_lens_blurs_more_and_another_place_can_be_sharp() {
    let mut e = Engine::new().unwrap();
    let light = scene();
    let wall = |p: &Picture| rough(p, 60, 300, 100);
    let shirt = |p: &Picture| rough(p, 500, 700, 750);
    let all: Vec<Picture> = ["{}", r#"{"f":16,"y":0.6}"#, r#"{"f":5.6,"y":0.6}"#, r#"{"f":1.2,"y":0.6}"#]
        .iter()
        .map(|d| develop(&mut e, &light, d, (W, H)))
        .collect();
    let v: Vec<f32> = all.iter().map(wall).collect();
    assert!(v[0] > v[1] && v[1] > v[2] * 1.3 && v[2] > v[3] * 1.3, "{v:?}");
    assert!((shirt(&all[3]) / shirt(&all[0]) - 1.0).abs() < 0.02);
    // Now the wall.
    let p = develop(&mut e, &light, r#"{"f":1.2,"x":0.1,"y":0.1}"#, (W, H));
    show("wall", &p);
    assert!((wall(&p) / v[0] - 1.0).abs() < 0.02 && shirt(&p) < shirt(&all[0]) * 0.2, "{} {}", wall(&p), shirt(&p));
}

/// A dark wall with a few small lights.
fn lamps() -> Vec<f16> {
    light(|x, y| {
        let near = |a: u32, b: u32| (x as f32 - a as f32).hypot(y as f32 - b as f32) < 2.6;
        if near(200, 150) || near(1000, 150) || near(200, 450) || near(1050, 780) {
            [1.0, 0.95, 0.8]
        } else {
            [0.012; 3]
        }
    })
}

#[test]
fn small_lights_grow_into_the_shape() {
    let mut e = Engine::new().unwrap();
    let light = lamps();
    let mut pictures = Vec::new();
    for shape in ["round", "six", "eight", "heart", "star", "cat", "swirl"] {
        let p = develop(&mut e, &light, &format!(r#"{{"f":1.2,"y":0.6,"shape":"{shape}"}}"#), (W, H));
        show(shape, &p);
        // Pixels that are lit around the lamp in the upper left.
        let lit: Vec<(f32, f32)> = (0..160 * 160)
            .map(|i| (i % 160 + 120, i / 160 + 70))
            .filter(|(x, y)| p.at(*x, *y)[1] > 0.45)
            .map(|(x, y)| (x as f32 - 200.0, y as f32 - 150.0))
            .collect();
        pictures.push((shape, lit));
    }
    let n = |i: usize| pictures[i].1.len() as f32;
    // Radius 0.030 times what depth says, of 1200 pixels: about 39.
    assert!((3000.0..6500.0).contains(&n(0)), "{}", n(0));
    #[allow(clippy::needless_range_loop)]
    for i in 1..5 {
        assert!((0.70..1.25).contains(&(n(i) / n(0))), "{}: {} of {}", pictures[i].0, n(i), n(0));
    }
    let wide = |i: usize, y: f32| pictures[i].1.iter().filter(|p| (p.1 - y).abs() < 1.5).count();
    // A heart is wide above and narrow below, a star has its corner on top.
    assert!(wide(3, -14.0) > wide(3, 31.0) * 2, "{} {}", wide(3, -14.0), wide(3, 31.0));
    assert!(wide(4, -34.0) * 3 < wide(4, -12.0), "{} {}", wide(4, -34.0), wide(4, -12.0));
    // The lens covers a part of the light of the corner.
    assert!(n(5) < n(0) * 0.85 && n(6) < n(0) * 0.8, "{} {} of {}", n(5), n(6), n(0));
}

#[test]
fn a_wall_in_the_sun_stays_as_it_is() {
    let mut e = Engine::new().unwrap();
    // The left half is nearly white, with thin lines, the right one is dark.
    let light = light(|x, y| {
        let v = if x < 600 { if (x + y) % 40 < 3 { 1.3 } else { 0.55 } } else { 0.05 };
        [v; 3]
    });
    let sharp = develop(&mut e, &light, "{}", (W, H));
    let p = develop(&mut e, &light, r#"{"f":1.2,"y":0.6}"#, (W, H));
    show("sun", &p);
    let part = |p: &Picture, from: u32, to: u32| mean(p, |x, y| x >= from && x < to && y < 200, |c| c[1]);
    assert!(
        (part(&p, 100, 500) - part(&sharp, 100, 500)).abs() < 0.07,
        "{} {}",
        part(&p, 100, 500),
        part(&sharp, 100, 500)
    );
    assert!((part(&p, 660, 900) - part(&sharp, 660, 900)).abs() < 0.03, "{}", part(&p, 660, 900));
}

#[test]
fn the_ground_behind_somebody_can_be_another_one() {
    let mut e = Engine::new().unwrap();
    let light = scene();
    let plain = develop(&mut e, &light, "{}", (W, H));
    let inside = |x: u32, y: u32| beside(x, y) < -5.0;
    let outside = |x: u32, y: u32| beside(x, y) > 5.0;
    let bright = |c: [f32; 3]| (c[0] + c[1] + c[2]) / 3.0;
    let strong = |c: [f32; 3]| c.iter().fold(0.0f32, |a, v| a.max(*v)) - c.iter().fold(1.0f32, |a, v| a.min(*v));
    let own = (mean(&plain, inside, bright), mean(&plain, inside, strong));
    for (name, d) in [
        ("dark", r#"{"y":0.6,"darker":1}"#),
        ("grey", r#"{"y":0.6,"grey":1}"#),
        ("paper", r##"{"y":0.6,"colour":"#e8c0c8"}"##),
    ] {
        let p = develop(&mut e, &light, d, (W, H));
        show(name, &p);
        assert!((mean(&p, inside, bright) - own.0).abs() < 0.012 && (mean(&p, inside, strong) - own.1).abs() < 0.012);
        match name {
            "dark" => assert!(mean(&p, outside, bright) < mean(&plain, outside, bright) * 0.35),
            "grey" => assert!(mean(&p, outside, strong) < 0.03),
            _ => assert!((mean(&p, outside, |c| c[0]) - 0.9).abs() < 0.12 && mean(&p, outside, strong) < 0.25),
        }
    }
}

#[test]
fn a_flash_dies_on_its_way() {
    let mut e = Engine::new().unwrap();
    let light = scene();
    let bright = |c: [f32; 3]| (c[0] + c[1] + c[2]) / 3.0;
    let (inside, outside) = (|x: u32, y: u32| beside(x, y) < -5.0, |x: u32, y: u32| beside(x, y) > 5.0);
    let a = develop(&mut e, &light, "{}", (W, H));
    let b = develop(&mut e, &light, r#"{"y":0.6,"fall":1}"#, (W, H));
    show("flash", &b);
    assert!((mean(&b, inside, bright) / mean(&a, inside, bright) - 1.0).abs() < 0.03);
    assert!(mean(&b, outside, bright) < mean(&a, outside, bright) * 0.6);
}

#[test]
fn a_small_picture_the_live_one_and_a_large_one_look_the_same() {
    let mut e = Engine::new().unwrap();
    let light = scene();
    let d = r#"{"f":2,"y":0.6}"#;
    let large = develop(&mut e, &light, d, (W, H));
    let small = develop(&mut e, &light, d, (W / 3, H / 3));
    let mut live =
        Live::new(e.gpu.clone(), look(&e, d), LiveSettings { size: (W / 3, H / 3), ..LiveSettings::default() });
    live.set_depth(Some(Map::new(&e.gpu, depth(), true)));
    let s = Source::linear(&e.gpu, W, H, &light).unwrap();
    let mut f = yfcm_engine::Frame::default();
    for i in 0..2 {
        assert!(live.draw(&s, Duration::from_millis(i * 100), &mut f).unwrap());
    }
    let (mut a, mut b, mut n) = (0.0, 0.0, 0.0);
    for y in (2..H / 3 - 2).step_by(3) {
        for x in (2..W / 3 - 2).step_by(3) {
            let i = ((y * f.wide + x) * 4) as usize;
            for k in 0..3 {
                let big = (0..9).map(|j| large.at(x * 3 + j % 3, y * 3 + j / 3)[k]).sum::<f32>() / 9.0;
                a += (small.at(x, y)[k] - big).abs();
                b += (f32::from(f.rgba[i + k]) / 255.0 - small.at(x, y)[k]).abs();
                n += 1.0;
            }
        }
    }
    assert!(a / n < 0.012 && b / n < 0.02, "small {} live {}", a / n, b / n);
}

#[test]
fn a_picture_that_lies_on_the_sensor_is_the_same_one() {
    let mut e = Engine::new().unwrap();
    let light = scene();
    let l = look(&e, r#"{"f":1.6,"x":0.5,"y":0.6,"shape":"heart"}"#);
    e.set_depth(Some(Map::new(&e.gpu, depth(), false)), false);
    let s = Source::linear(&e.gpu, W, H, &light).unwrap();
    let up = e.develop(&s, &l, &Shot::new(400, 300, 1)).unwrap();
    // The same light, turned a quarter back, as a phone keeps it.
    let turned: Vec<f16> = (0..W * H)
        .flat_map(|i| {
            // In the lying one: `u` along H, `v` along W.
            let (u, v) = (i % H, i / H);
            let (x, y) = (W - 1 - v, u);
            let at = ((y * W + x) * 4) as usize;
            [light[at], light[at + 1], light[at + 2], light[at + 3]]
        })
        .collect();
    let s = Source::linear(&e.gpu, H, W, &turned).unwrap();
    let view = View::turned(3, false);
    let wide =
        Shot { view, negative: yfcm_engine::Negative::new(view, (W as f32, H as f32)), ..Shot::new(400, 300, 1) };
    let mut lies = e.develop(&s, &l, &wide).unwrap();
    let apart = |a: &Picture, b: &Picture| {
        (0..400 * 300)
            .map(|i| (0..3).map(|k| (a.at(i % 400, i / 400)[k] - b.at(i % 400, i / 400)[k]).abs()).sum::<f32>())
            .sum::<f32>()
            / (400.0 * 300.0 * 3.0)
    };
    if apart(&up, &lies) > 0.05 {
        // The other quarter.
        let view = View::turned(1, false);
        let shot = Shot { view, negative: yfcm_engine::Negative::new(view, (W as f32, H as f32)), ..wide };
        lies = e.develop(&s, &l, &shot).unwrap();
    }
    assert!(apart(&up, &lies) < 0.012, "{}", apart(&up, &lies));
}

#[test]
fn from_a_little_aside_near_things_move_more() {
    let mut e = Engine::new().unwrap();
    let light = scene();
    let s = Source::linear(&e.gpu, W, H, &light).unwrap();
    let map = Map::new(&e.gpu, depth(), false);
    let plain = Look::of(&e.gpu, &Recipe::read(r#"{"version":3,"camera":"none","strength":0,"seed":1}"#).unwrap());
    let mut seen = |by: [f32; 2]| {
        let a = e.aside(&s, &map, View::WHOLE, W, ([0.1, 0.1], by, 0.0)).unwrap();
        e.develop(&a, &plain, &Shot::new(W, H, 1)).unwrap()
    };
    let (a, b) = (seen([0.0, 0.0]), seen([0.05, 0.0]));
    show("aside", &b);
    // The middle of what is red in a row through the chest.
    let middle = |p: &Picture| {
        let r: Vec<u32> = (0..W).filter(|x| p.at(*x, 700)[0] > 0.4 && p.at(*x, 700)[1] < 0.4).collect();
        (r.iter().sum::<u32>() as f32 / r.len() as f32, r.len() as f32)
    };
    let ((x0, n0), (x1, n1)) = (middle(&a), middle(&b));
    // 0.65 of depth lie between them.
    assert!((x1 - x0 - 0.05 * 0.65 * W as f32).abs() < 5.0, "{x0} {x1}");
    assert!((n1 / n0 - 1.0).abs() < 0.04, "nobody gets wider: {n0} {n1}");
    // The wall in focus stands still.
    let wall = (20..260).map(|x| (a.at(x, 100)[1] - b.at(x, 100)[1]).abs()).sum::<f32>() / 240.0;
    assert!(wall < 0.03, "{wall}");
}
