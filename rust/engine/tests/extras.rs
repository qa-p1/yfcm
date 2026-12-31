//! Glass, flash, texture, date and frame: each one does its own work and nothing else.
#![allow(clippy::unwrap_used, clippy::expect_used)]
mod common;
#[path = "common/looks.rs"]
mod looks;
use serde_json::{Value, json};
use yfcm_core::Recipe;
use yfcm_engine::{Engine, Live, LiveSettings, Look, Picture, Pixels, Sheet, Shot, Source, View};

fn recipe(more: &Value, seed: u32) -> Recipe {
    let mut r = json!({"version": 2, "camera": "plain", "seed": seed, "p": {"con": 25}});
    for (k, v) in more.as_object().unwrap() {
        r[k] = v.clone();
    }
    Recipe::read(&r.to_string()).unwrap()
}

fn make(e: &mut Engine, s: &Source, more: &Value, size: (u32, u32), seed: u32) -> Picture {
    let look = Look::of(&e.gpu, &recipe(more, seed));
    e.develop(s, &look, &Shot::new(size.0, size.1, seed)).unwrap()
}

/// Mean and largest difference in a part of the picture: left, top, right, bottom, 0 to 1.
fn far(a: &Picture, b: &Picture, part: [f32; 4]) -> (f32, f32) {
    assert_eq!((a.wide, a.high), (b.wide, b.high));
    let at = |v: f32, n: u32| (v * n as f32) as u32;
    let (mut sum, mut most, mut n) = (0.0, 0.0f32, 0.0);
    for y in at(part[1], a.high)..at(part[3], a.high) {
        for x in at(part[0], a.wide)..at(part[2], a.wide) {
            let (p, q) = (a.at(x, y), b.at(x, y));
            for c in 0..3 {
                let d = (p[c] - q[c]).abs();
                sum += d;
                most = most.max(d);
                n += 1.0;
            }
        }
    }
    (sum / n, most)
}
const ALL: [f32; 4] = [0.0, 0.0, 1.0, 1.0];

fn light(p: &Picture, part: [f32; 4]) -> f32 {
    let black = Picture { wide: p.wide, high: p.high, pixels: Pixels::Eight(vec![0; (p.wide * p.high * 4) as usize]) };
    far(p, &black, part).0
}

#[test]
fn parts_that_are_empty_change_nothing_at_all() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "day");
    let plain = make(&mut e, &s, &json!({}), (320, 240), 4);
    for nothing in [
        json!({"glass": {}, "texture": {}, "flash": "hard"}),
        json!({"texture": {"dust": 0.0, "digital": {}, "tape": {}, "edges": {"much": 0.0}}, "stamp": {}}),
        json!({"glass": {"star": {"much": 0.0}, "tilt": {"much": 0.0}, "unsqueeze": 1.0}, "frame": {"kind": "none"}}),
        json!({"flash": {"kind": "none", "colour": "red"}}),
    ] {
        assert_eq!(make(&mut e, &s, &nothing, (320, 240), 4), plain, "{nothing}");
    }
}

#[test]
fn every_effect_is_seen_and_belongs_to_its_seed() {
    let mut e = Engine::new().unwrap();
    let (day, night) = (common::source(&e, "day"), common::source(&e, "night"));
    let plain = [&day, &night].map(|s| make(&mut e, s, &json!({}), (360, 270), 4));
    for group in ["glass", "texture", "stamp"] {
        for (name, more) in looks::all(group) {
            if name == "plain" {
                continue;
            }
            let one = [&day, &night].map(|s| make(&mut e, s, &more, (360, 270), 4));
            // Some change all of it a little, a hair changes a few pixels a lot.
            let seen = [0, 1].map(|i| far(&one[i], &plain[i], ALL));
            assert!(seen.iter().any(|(mean, most)| *mean > 0.001 && *most > 0.02 || *most > 0.2), "{name}: {seen:?}");
            assert_eq!(make(&mut e, &day, &more, (360, 270), 4), one[0], "{name} is thrown again");
        }
    }
    // What time and chance do is never the same twice.
    for more in [
        json!({"leaks": {}}),
        json!({"dust": 1.0}),
        json!({"scratches": 0.6}),
        json!({"hair": 0.9}),
        json!({"folds": 0.6}),
        json!({"grain": {}}),
    ] {
        let more = json!({ "texture": more });
        let (a, b) = (make(&mut e, &day, &more, (360, 270), 4), make(&mut e, &day, &more, (360, 270), 5));
        assert_ne!(a, b, "{more}");
    }
}

#[test]
fn effects_have_no_seams_between_bands() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "night");
    for group in ["glass", "texture", "stamp"] {
        for (name, more) in looks::all(group) {
            e.band = 4_000_000;
            let whole = make(&mut e, &s, &more, (640, 480), 9);
            e.band = 640 * 100;
            let bands = make(&mut e, &s, &more, (640, 480), 9);
            let (mean, most) = far(&whole, &bands, ALL);
            // A colour of a small palette is one or the other, so a rounding can turn one dot.
            assert!(mean < 0.003 && (most < 0.09 || name.starts_with("pixels")), "{name}: {mean} {most}");
        }
    }
}

#[test]
fn small_and_large_look_the_same() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "night");
    // What is finer than a pixel of the small one is left out.
    let fine =
        ["grain", "dust", "hair", "scratches", "digital", "tape", "pixels", "paper", "folds", "old", "years", "push"];
    let mut names = 0;
    for group in ["glass", "texture", "stamp"] {
        for (name, more) in looks::all(group) {
            if fine.iter().any(|f| name.starts_with(f)) {
                continue;
            }
            names += 1;
            let small = make(&mut e, &s, &more, (240, 180), 9);
            let large = make(&mut e, &s, &more, (1200, 900), 9);
            let mut rgba = Vec::new();
            for y in 0..180 {
                for x in 0..240 {
                    let mut sum = [0.0; 3];
                    for d in 0..25 {
                        let p = large.at(x * 5 + d % 5, y * 5 + d / 5);
                        (0..3).for_each(|c| sum[c] += p[c]);
                    }
                    rgba.extend([sum[0], sum[1], sum[2], 25.0].map(|v| (v / 25.0 * 255.0).round() as u8));
                }
            }
            let shrunk = Picture { wide: 240, high: 180, pixels: Pixels::Eight(rgba) };
            let mean = far(&small, &shrunk, ALL).0;
            assert!(mean < 0.02, "{name}: {mean}");
        }
    }
    assert!(names > 45);
}

#[test]
fn each_one_stays_where_it_belongs() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "day");
    let size = (400, 300);
    let plain = make(&mut e, &s, &json!({}), size, 4);
    let mut at = |more: Value| make(&mut e, &s, &more, size, 4);
    // The line of sharpness is sharp, the rest is not.
    let p = at(json!({"glass": {"tilt": {"y": 0.5, "wide": 0.15}}}));
    assert!(far(&p, &plain, [0.0, 0.40, 1.0, 0.60]).1 <= 0.005);
    assert!(far(&p, &plain, [0.0, 0.0, 1.0, 0.15]).0 > 0.01);
    let p = at(json!({"glass": {"tilt": {"kind": "circle", "x": 0.25, "y": 0.5, "wide": 0.12}}}));
    assert!(far(&p, &plain, [0.20, 0.45, 0.30, 0.55]).1 <= 0.005);
    assert!(far(&p, &plain, [0.7, 0.0, 1.0, 1.0]).0 > 0.01);
    // Glass for the sky leaves the ground alone, and the other way round when it is turned.
    let p = at(json!({"glass": {"graded": {"at": 0.4, "edge": 0.2}}}));
    assert!(far(&p, &plain, [0.0, 0.6, 1.0, 1.0]).1 <= 0.005 && far(&p, &plain, [0.0, 0.0, 1.0, 0.2]).0 > 0.05);
    let p = at(json!({"glass": {"graded": {"at": 0.5, "edge": 0.2, "angle": 180}}}));
    assert!(far(&p, &plain, [0.0, 0.0, 1.0, 0.3]).1 <= 0.005 && far(&p, &plain, [0.0, 0.8, 1.0, 1.0]).0 > 0.05);
    // A date stands in its corner.
    let p = at(json!({"stamp": {"date": "2026-12-30", "place": "right"}}));
    assert!(far(&p, &plain, [0.0, 0.0, 1.0, 0.7]).1 <= 0.005 && far(&p, &plain, [0.65, 0.85, 1.0, 1.0]).0 > 0.01);
    let p = at(json!({"stamp": {"date": "2026-12-30", "at": [0.3, 0.3]}}));
    assert!(far(&p, &plain, [0.0, 0.6, 1.0, 1.0]).1 <= 0.005 && far(&p, &plain, [0.15, 0.2, 0.45, 0.4]).0 > 0.01);
    // Edges leave the middle.
    let p = at(json!({"texture": {"edges": {"much": 1.0}}}));
    assert!(far(&p, &plain, [0.45, 0.45, 0.55, 0.55]).1 <= 0.005);
    assert!(light(&p, [0.0, 0.0, 0.08, 0.08]) < 0.4 * light(&plain, [0.0, 0.0, 0.08, 0.08]));
    // The flash dies on its way and gives the ground little.
    let p = at(json!({"flash": {"kind": "hard"}}));
    let more = |part| light(&p, part) - light(&plain, part);
    assert!(
        more([0.4, 0.35, 0.6, 0.55]) > 0.0 && more([0.0, 0.0, 0.1, 0.1]) < -0.03 && more([0.4, 0.9, 0.6, 1.0]) < -0.03
    );
    let p = at(json!({"flash": {"kind": "hard", "colour": "red", "second": "blue"}}));
    let (l, r) = (p.at(100, 130), p.at(300, 130));
    assert!(l[0] > l[2] + 0.1 && r[2] > r[0], "{l:?} {r:?}");
}

/// A dark picture with one strong lamp in the middle.
fn lamp(e: &Engine) -> Source {
    let (w, h) = (400u32, 300u32);
    let light: Vec<half::f16> = (0..w * h)
        .flat_map(|i| {
            let (x, y) = ((i % w) as f32 - 200.0, (i / w) as f32 - 150.0);
            let v = if x.hypot(y) < 5.0 { 14.0 } else { 0.015 };
            [v, v, v, 1.0].map(half::f16::from_f32)
        })
        .collect();
    Source::linear(&e.gpu, w, h, &light).unwrap()
}

#[test]
fn lamps_do_what_lamps_do() {
    let mut e = Engine::new().unwrap();
    let s = lamp(&e);
    let mut at = |more: Value| make(&mut e, &s, &more, (800, 600), 4);
    let plain = at(json!({}));
    // Light that comes back from behind the film is red, and only at the edge: the lamp itself stays white.
    let p = at(json!({"texture": {"halation": 1.0}}));
    let (ring, mid, off) = (p.at(400 + 22, 300), p.at(400, 300), p.at(400 + 200, 300));
    assert!(ring[0] > ring[1] * 1.8 && ring[0] > 0.25, "{ring:?}");
    assert!((mid[0] - mid[1]).abs() < 0.03 && mid[1] > 0.9, "{mid:?}");
    assert!((off[0] - plain.at(600, 300)[0]).abs() < 0.01);
    // A star with four rays has light along its lines and none between them.
    let p = at(json!({"glass": {"star": {"rays": 4, "angle": 0, "long": 0.6, "much": 1.0}}}));
    let v =
        |x: i32, y: i32| p.at((400 + x) as u32, (300 + y) as u32)[1] - plain.at((400 + x) as u32, (300 + y) as u32)[1];
    assert!(v(60, 0) > 0.05 && v(-60, 0) > 0.05 && v(0, 60) > 0.05 && v(43, 43) < 0.02, "{} {}", v(60, 0), v(43, 43));
    // Streaks are blue and lie down, ovals stand.
    let p = at(json!({"glass": {"cine": {"streaks": 1.0, "ovals": 0.0}}}));
    let c = p.at(500, 300);
    assert!(c[2] > c[0] + 0.05 && p.at(400, 400)[2] < 0.2, "{c:?}");
    let p = at(json!({"glass": {"cine": {"streaks": 0.0, "ovals": 1.0}}}));
    assert!(p.at(400, 300 + 17)[1] > p.at(400 + 17, 300)[1] + 0.05);
    // Old chips drew lines through lamps from top to bottom.
    let p = at(json!({"texture": {"digital": {"smear": 1.0}}}));
    assert!(p.at(400, 20)[1] > plain.at(400, 20)[1] + 0.05 && p.at(300, 20)[1] < plain.at(300, 20)[1] + 0.02);
}

#[test]
fn a_few_colours_are_only_those_colours() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "day");
    let palette = ["#0e2a1c", "#2f5f36", "#86a83a", "#d2e06a"];
    let p = make(&mut e, &s, &json!({"texture": {"pixels": {"across": 160, "palette": palette}}}), (640, 480), 4);
    let want: Vec<[u8; 3]> = palette.iter().map(|c| yfcm_core::parts::Hex::read(c).unwrap().0).collect();
    let mut used = [0; 4];
    for i in 0..640 * 480 {
        let c = p.at(i % 640, i / 640).map(|v| (v * 255.0).round() as i32);
        let n = want.iter().position(|w| (0..3).all(|k| (c[k] - i32::from(w[k])).abs() <= 1));
        used[n.unwrap_or_else(|| panic!("{c:?} is none of them"))] += 1;
    }
    assert!(used.iter().all(|n| *n > 1000), "{used:?}");
    // Its pixels are four of the picture wide.
    assert!((0..160).all(|x| {
        let (a, b) = (p.at(x * 4, 100), p.at(x * 4 + 3, 103));
        (0..3).all(|c| (a[c] - b[c]).abs() < 0.01)
    }));
}

#[test]
fn a_frame_goes_around_the_picture_and_leaves_it_as_it_is() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "day");
    for (name, more) in looks::all("frame") {
        let r = recipe(&more, 4);
        let look = Look::of(&e.gpu, &r);
        let shape = more["shape"].as_f64().unwrap_or(4.0 / 3.0) as f32;
        let shot = Shot::new(480, (480.0 / shape) as u32, 4);
        let sheet = Sheet::of(&r).unwrap();
        let room = sheet.room(shot.size, 0, 65_000);
        let p = e.develop_framed(&s, &look, &shot, &sheet, 0).unwrap();
        assert_eq!((p.wide, p.high), (room.wide, room.high), "{name}");
        let [x, y, w, h] = room.places[0];
        let alone = e.develop(&s, &look, &Shot::new(w, h, 4)).unwrap();
        // The middle of the picture is untouched, except by what the person put there.
        for (i, j) in [(w / 2, h / 2), (w / 3, h / 2), (w / 2, h / 3)] {
            assert_eq!(p.at(x + i, y + j), alone.at(i, j), "{name}");
        }
        if r.frame.as_ref().unwrap().kind != yfcm_core::parts::Kind::None {
            assert!(p.wide > w && p.high > h, "{name}");
            assert!(p.at(1, 1) != [1.0; 3], "{name}: the corner has nothing on it");
        }
        // The same paper as in the preview.
        let again = e.develop_framed(&s, &look, &shot, &sheet, 0).unwrap();
        assert_eq!(p, again, "{name} is thrown again");
        let limited = e.develop_framed(&s, &look, &shot, &sheet, 300).unwrap();
        assert!(limited.wide.max(limited.high) <= 301, "{name}: {} by {}", limited.wide, limited.high);
    }
}

#[test]
fn the_live_picture_has_what_lies_on_the_photo() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "day");
    let live = |e: &Engine, more: Value| {
        let look = Look::of(&e.gpu, &recipe(&more, 4));
        let settings = LiveSettings { size: (400, 300), seed: 4, ..LiveSettings::default() };
        let mut live = Live::new(e.gpu.clone(), look, settings);
        let mut f = yfcm_engine::Frame::default();
        assert!(live.draw(&s, std::time::Duration::ZERO, &mut f).unwrap());
        Picture { wide: f.wide, high: f.high, pixels: Pixels::Eight(f.rgba) }
    };
    let plain = live(&e, json!({}));
    // Straight paper is not in the finder. Round corners, dates and stickers are.
    assert_eq!(live(&e, json!({"frame": {"kind": "border"}})), plain);
    let p = live(&e, json!({"frame": {"kind": "gate"}}));
    assert!(light(&p, [0.0, 0.0, 0.015, 0.015]) < 0.12);
    let more = json!({"stamp": {"date": "2026-12-30"}, "texture": {"leaks": {"place": "left"}}, "glass": {"star": {}}});
    let photo = {
        let (w, h) = (s.size.0 as f32, s.size.1 as f32);
        let look = Look::of(&e.gpu, &recipe(&more, 4));
        e.develop(&s, &look, &Shot { view: View::middle((w, h), 4.0 / 3.0), ..Shot::new(400, 300, 4) }).unwrap()
    };
    let (mean, most) = far(&live(&e, more), &photo, ALL);
    assert!(mean < 0.002 && most < 0.02, "what is seen is what is taken: {mean} {most}");
}

#[test]
fn a_picture_pressed_together_is_stretched_again() {
    let mut e = Engine::new().unwrap();
    let s = lamp(&e);
    let look = Look::of(&e.gpu, &recipe(&json!({"glass": {"unsqueeze": 2.0}}), 4));
    assert_eq!(look.stretch(), 2.0);
    let mut live =
        Live::new(e.gpu.clone(), look, LiveSettings { size: (800, 300), seed: 4, ..LiveSettings::default() });
    let mut f = yfcm_engine::Frame::default();
    live.draw(&s, std::time::Duration::ZERO, &mut f).unwrap();
    let p = Picture { wide: f.wide, high: f.high, pixels: Pixels::Eight(f.rgba) };
    let wide = (0..800).filter(|x| p.at(*x, 150)[1] > 0.6).count();
    let high = (0..300).filter(|y| p.at(400, *y)[1] > 0.6).count();
    assert!((wide as f32 / high as f32 - 2.0).abs() < 0.3, "{wide} by {high}");
    // The other tests need this engine to go on.
    assert!(make(&mut e, &s, &json!({}), (40, 30), 1).wide == 40);
}

#[test]
fn two_cameras_on_one_picture_lie_between_both() {
    let mut e = Engine::new().unwrap();
    let source = common::source(&e, "day");
    let cameras = common::cameras();
    let p = |id: &str| cameras.iter().find(|c| c.id == id).unwrap().p.quiet();
    let shot = Shot::new(240, 180, 1);
    let mut make = |mix: Option<f32>, own: f32| {
        let mut r = Recipe::of(&cameras[0], 1);
        (r.p, r.strength) = (p("velour"), own);
        r.second = mix.map(|mix| yfcm_core::parts::Second {
            camera: "drain".into(),
            p: p("drain"),
            look: None,
            strength: 1.0,
            mix,
        });
        e.develop(&source, &Look::of(&e.gpu.clone(), &r), &shot).unwrap()
    };
    let (first, none, half, all) = (make(None, 1.0), make(Some(0.0), 1.0), make(Some(0.5), 1.0), make(Some(1.0), 1.0));
    let weak = make(Some(0.5), 0.0);
    let away = |a: &yfcm_engine::Picture, b: &dyn Fn(u32, u32) -> [f32; 3]| {
        let sum: f32 = (0..240 * 180)
            .map(|i| {
                let (a, b) = (a.at(i % 240, i / 240), b(i % 240, i / 240));
                (0..3).map(|c| (a[c] - b[c]).abs()).sum::<f32>() / 3.0
            })
            .sum();
        sum / (240.0 * 180.0)
    };
    assert!(away(&none, &|x, y| first.at(x, y)) < 0.002);
    assert!(away(&all, &|x, y| first.at(x, y)) > 0.05);
    let middle = |x, y| {
        let (a, b) = (first.at(x, y), all.at(x, y));
        [0, 1, 2].map(|c| (a[c] + b[c]) / 2.0)
    };
    assert!(away(&half, &middle) < 0.02, "{}", away(&half, &middle));
    // The strength of the first camera is its own.
    assert!(away(&weak, &middle) > 0.02);
}
