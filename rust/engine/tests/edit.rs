//! Every step of an edit: it does what it should, nothing when it is off, the same small and large, and has no seams.
#![allow(clippy::unwrap_used, clippy::expect_used)]
mod common;
use yfcm_core::{Recipe, parts::Crop};
use yfcm_engine::{Engine, Look, Negative, Picture, Pixels, Shot, Source, View, f16};

const SIDE: u32 = 400;

/// Light of the scene, for a picture of 400 by 300.
fn scene(e: &Engine, at: impl Fn(f32, f32) -> [f32; 3]) -> Source {
    scene_of(e, (SIDE, 300), at)
}
fn scene_of(e: &Engine, (w, h): (u32, u32), at: impl Fn(f32, f32) -> [f32; 3]) -> Source {
    let light: Vec<f16> = (0..w * h)
        .flat_map(|i| {
            let c = at(((i % w) as f32 + 0.5) / w as f32, ((i / w) as f32 + 0.5) / h as f32);
            [c[0], c[1], c[2], 1.0].map(f16::from_f32)
        })
        .collect();
    Source::linear(&e.gpu, w, h, &light).unwrap()
}

fn recipe(edit: &str) -> Recipe {
    // No camera at all: what is seen is the edit alone.
    Recipe::read(&format!(r#"{{"version":3,"camera":"none","strength":0,"seed":4,"edit":{edit}}}"#)).unwrap()
}
fn shot(w: u32, h: u32) -> Shot {
    Shot { negative: Negative::new(View::WHOLE, (4.0, 3.0)), ..Shot::new(w, h, 4) }
}
fn make(e: &mut Engine, s: &Source, edit: &str) -> Picture {
    make_as(e, s, edit, &shot(SIDE, 300))
}
fn make_as(e: &mut Engine, s: &Source, edit: &str, shot: &Shot) -> Picture {
    let look = Look::of(&e.gpu, &recipe(edit));
    e.develop_deep(s, &look, shot).unwrap()
}
fn bright(c: [f32; 3]) -> f32 {
    c[0] * 0.2126 + c[1] * 0.7152 + c[2] * 0.0722
}
fn mean(p: &Picture, [x, y, w, h]: [u32; 4]) -> [f32; 3] {
    let mut sum = [0.0; 3];
    for j in y..y + h {
        for i in x..x + w {
            let c = p.at(i, j);
            (0..3).for_each(|k| sum[k] += c[k] / (w * h) as f32);
        }
    }
    sum
}
fn rough(p: &Picture, part: [u32; 4]) -> f32 {
    let m = bright(mean(p, part));
    let [x, y, w, h] = part;
    let all = (0..w * h).map(|i| (bright(p.at(x + i % w, y + i / w)) - m).powi(2)).sum::<f32>();
    (all / (w * h) as f32).sqrt()
}
fn far(a: &Picture, b: &Picture) -> (f32, f32) {
    assert_eq!((a.wide, a.high), (b.wide, b.high));
    let (mut sum, mut most) = (0.0, 0.0f32);
    for i in 0..a.wide * a.high {
        let (p, q) = (a.at(i % a.wide, i / a.wide), b.at(i % a.wide, i / a.wide));
        for c in 0..3 {
            sum += (p[c] - q[c]).abs();
            most = most.max((p[c] - q[c]).abs());
        }
    }
    (sum / (a.wide * a.high * 3) as f32, most)
}
/// Noise that is the same each time.
fn dice(x: f32, y: f32, n: f32) -> f32 {
    let v = (x * 12_989.8 + y * 78_233.1 + n * 37.7).sin() * 43_758.547;
    (v - v.floor()) * 2.0 - 1.0
}

/// Even grey fields from dark to light, six steps beside each other.
fn steps(e: &Engine) -> Source {
    scene(e, |x, _| [0.18 * 2f32.powf((x * 6.0).floor() * 1.6 - 5.0); 3])
}
fn field(p: &Picture, i: u32) -> f32 {
    bright(mean(p, [i * p.wide / 6 + p.wide / 20, p.high / 4, p.wide / 15, p.high / 3]))
}

#[test]
fn an_edit_of_nothing_is_the_same_picture_down_to_the_last_bit() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "day");
    let plain = make(&mut e, &s, "null");
    for nothing in ["{}", r#"{"light":{},"wheels":{"middle":[40,0,0]},"detail":{},"heal":[],"local":[{"kind":"sky"}]}"#]
    {
        assert_eq!(make(&mut e, &s, nothing), plain, "{nothing}");
    }
    // The pass with an edit in it changes nothing by itself: a part with a place far away.
    let far_away = r#"{"local":[{"kind":"circle","x":9,"y":9,"wide":0.01,"high":0.01,"light":{"ev":1}}]}"#;
    let (sum, most) = far(&make(&mut e, &s, far_away), &plain);
    assert!(sum < 1e-4 && most < 3e-3, "{sum} {most}");
}

#[test]
fn light_moves_what_it_names() {
    let mut e = Engine::new().unwrap();
    let s = steps(&e);
    let plain = make(&mut e, &s, "null");
    let by = |e: &mut Engine, edit: &str| {
        let p = make(e, &s, edit);
        [0, 1, 2, 3, 4, 5].map(|i| field(&p, i) - field(&plain, i))
    };
    let d = by(&mut e, r#"{"light":{"ev":1}}"#);
    assert!(d.iter().take(5).all(|v| *v > 0.01), "{d:?}");
    // The same as the camera's own exposure.
    let mut r = recipe("null");
    r.p.ev = 1.0;
    let look = Look::of(&e.gpu, &r);
    let own = e.develop_deep(&s, &look, &shot(SIDE, 300)).unwrap();
    assert!(far(&own, &make(&mut e, &s, r#"{"light":{"ev":1}}"#)).1 < 0.004);

    let d = by(&mut e, r#"{"light":{"shadows":1}}"#);
    assert!(d[0] > 0.05 && d[1] > 0.08 && d[4].abs() < 0.03 && d[5].abs() < 0.02, "shadows {d:?}");
    let d = by(&mut e, r#"{"light":{"highlights":-1}}"#);
    assert!(d[5] < -0.05 && d[4] < -0.05 && d[0].abs() < 0.01 && d[1].abs() < 0.01, "highlights {d:?}");
    let d = by(&mut e, r#"{"light":{"contrast":1}}"#);
    assert!(d[1] < -0.03 && d[4] > 0.03, "contrast {d:?}");
    let d = by(&mut e, r#"{"light":{"white":-1}}"#);
    assert!(d[5] < -0.1 && d[1].abs() < 0.02, "white {d:?}");
    let d = by(&mut e, r#"{"light":{"black":1}}"#);
    assert!(d[0] > 0.05 && d[4].abs() < 0.02, "black {d:?}");
    let d = by(&mut e, r#"{"light":{"brilliance":1}}"#);
    assert!(d[1] > 0.03 && d[5] < -0.01, "brilliance {d:?}");
}

#[test]
fn more_light_never_comes_out_darker() {
    let mut e = Engine::new().unwrap();
    // One smooth way from black to white, twice as wide as a halo.
    let s = scene(&e, |x, _| [0.18 * 2f32.powf(x * 11.0 - 6.5); 3]);
    for edit in [
        r#"{"light":{"shadows":1,"highlights":-1}}"#,
        r#"{"light":{"shadows":-1,"highlights":1}}"#,
        r#"{"light":{"contrast":-1,"white":-1,"black":1}}"#,
        r#"{"light":{"contrast":1,"white":1,"black":-1}}"#,
        r#"{"light":{"brilliance":1},"detail":{"clarity":1}}"#,
    ] {
        let p = make(&mut e, &s, edit);
        let row: Vec<f32> = (0..SIDE).map(|x| bright(p.at(x, 150))).collect();
        let worst = row.windows(2).map(|w| w[1] - w[0]).fold(0.0, f32::min);
        assert!(worst > -0.0015, "{edit}: falls by {worst}");
    }
}

#[test]
fn shadows_and_highlights_leave_no_rim_of_light() {
    let mut e = Engine::new().unwrap();
    // A dark house before a bright sky.
    let s = scene(&e, |x, _| if x < 0.5 { [0.02; 3] } else { [1.6; 3] });
    let p = make(&mut e, &s, r#"{"light":{"shadows":1,"highlights":-1}}"#);
    let at = |x: u32| bright(mean(&p, [x, 140, 1, 20]));
    let (dark, light) = (at(20), at(380));
    for x in (100..197).chain(203..300) {
        let want = if x < 200 { dark } else { light };
        assert!((at(x) - want).abs() < 0.035, "{x}: {} and not {want}", at(x));
    }
    // And they are local: the wall of the house keeps its bricks.
    let wall = scene(&e, |x, y| {
        [0.02 * (1.0 + 0.25 * f32::from(u8::from((x * 60.0) as u32 % 2 == (y * 45.0) as u32 % 2))); 3]
    });
    let part = [100, 100, 200, 100];
    let before = make(&mut e, &wall, "null");
    let after = make(&mut e, &wall, r#"{"light":{"shadows":1}}"#);
    let k = |p: &Picture| rough(p, part) / bright(mean(p, part));
    assert!(k(&after) > 0.75 * k(&before), "{} {}", k(&after), k(&before));
}

#[test]
fn colour_moves_what_it_names() {
    let mut e = Engine::new().unwrap();
    let grey = scene(&e, |_, _| [0.18; 3]);
    let middle = |p: &Picture| mean(p, [150, 100, 100, 100]);
    let plain = middle(&make(&mut e, &grey, "null"));
    let warm = middle(&make(&mut e, &grey, r#"{"colour":{"warmth":0.5}}"#));
    assert!(warm[0] > plain[0] + 0.03 && warm[2] < plain[2] - 0.03);
    assert!((bright(warm) - bright(plain)).abs() < 0.03, "grey keeps its brightness");
    let pink = middle(&make(&mut e, &grey, r#"{"colour":{"tint":0.5}}"#));
    assert!(pink[1] < plain[1] - 0.01 && pink[0] > plain[0]);
    for none in [r#"{"colour":{"saturation":1}}"#, r#"{"colours":{"red":[1,1,1],"blue":[1,1,1]}}"#] {
        let c = middle(&make(&mut e, &grey, none));
        assert!((0..3).all(|i| (c[i] - plain[i]).abs() < 0.003), "grey has no colour to change: {none} {c:?}");
    }
    let strong = |c: [f32; 3]| c.iter().copied().fold(0.0, f32::max) - c.iter().copied().fold(1.0, f32::min);
    let weak = scene(&e, |x, _| if x < 0.5 { [0.16, 0.18, 0.22] } else { [0.03, 0.09, 0.60] });
    let halves = |p: &Picture| [mean(p, [50, 100, 100, 100]), mean(p, [250, 100, 100, 100])];
    let [a, b] = halves(&make(&mut e, &weak, "null"));
    let [c, d] = halves(&make(&mut e, &weak, r#"{"colour":{"vibrance":1}}"#));
    assert!(
        strong(c) / strong(a) > 1.3 && strong(c) / strong(a) > strong(d) / strong(b) + 0.15,
        "weak colours gain more"
    );
    let [c, d] = halves(&make(&mut e, &weak, r#"{"colour":{"saturation":-1}}"#));
    assert!(strong(c) < 0.004 && strong(d) < 0.004);
}

#[test]
fn eight_colours_know_their_own_things() {
    let mut e = Engine::new().unwrap();
    // Red, orange, yellow, green, aqua, blue, violet, pink as things have them.
    let things = [
        [0.45, 0.03, 0.03],
        [0.60, 0.16, 0.03],
        [0.60, 0.42, 0.04],
        [0.06, 0.25, 0.05],
        [0.04, 0.32, 0.34],
        [0.03, 0.09, 0.50],
        [0.17, 0.04, 0.45],
        [0.55, 0.06, 0.25],
    ];
    let s = scene(&e, |x, _| things[((x * 8.0) as usize).min(7)]);
    let look = |p: &Picture| -> Vec<[f32; 3]> { (0..8).map(|i| mean(p, [i * 50 + 15, 100, 20, 100])).collect() };
    let plain = look(&make(&mut e, &s, "null"));
    let names = ["red", "orange", "yellow", "green", "aqua", "blue", "violet", "pink"];
    for (i, name) in names.iter().enumerate() {
        for (what, part) in [("hue", "[1,0,0]"), ("strength", "[0,-1,0]"), ("brightness", "[0,0,-1]")] {
            let now = look(&make(&mut e, &s, &format!(r#"{{"colours":{{"{name}":{part}}}}}"#)));
            let moved: Vec<f32> =
                now.iter().zip(&plain).map(|(a, b)| (0..3).map(|c| (a[c] - b[c]).abs()).fold(0.0, f32::max)).collect();
            assert!(moved[i] > 0.06, "{what} of {name}: {moved:?}");
            for (j, m) in moved.iter().enumerate() {
                let near = (i + 8 - j) % 8 <= 1 || (j + 8 - i) % 8 <= 1;
                assert!(near || *m < 0.004, "{what} of {name} moves {}: {moved:?}", names[j]);
            }
        }
    }
}

#[test]
fn curves_do_what_their_line_says() {
    let mut e = Engine::new().unwrap();
    let s = steps(&e);
    let plain = make(&mut e, &s, "null");
    let p = make(&mut e, &s, r#"{"curves":{"all":[[0,1],[1,0]]}}"#);
    for i in 0..6 {
        assert!((field(&p, i) - (1.0 - field(&plain, i))).abs() < 0.004);
    }
    let p = make(&mut e, &s, r#"{"curves":{"red":[[0,0],[0.5,0.7],[1,1]]}}"#);
    let (a, b) = (mean(&p, [220, 100, 20, 50]), mean(&plain, [220, 100, 20, 50]));
    assert!(a[0] > b[0] + 0.05 && (a[1] - b[1]).abs() < 0.003);
    // Brightness alone keeps the colour.
    let red = scene(&e, |_, _| [0.30, 0.10, 0.08]);
    let (a, b) = (make(&mut e, &red, r#"{"curves":{"bright":[[0,0],[0.5,0.62],[1,1]]}}"#), make(&mut e, &red, "null"));
    let lab = |p: &Picture| yfcm_core::colour::to_lab(p.at(200, 150));
    let (a, b) = (lab(&a), lab(&b));
    assert!(a[0] > b[0] + 0.05 && (a[1] - b[1]).abs() < 0.006 && (a[2] - b[2]).abs() < 0.006, "{a:?} {b:?}");
}

#[test]
fn wheels_colour_their_own_part_of_the_print() {
    let mut e = Engine::new().unwrap();
    let s = steps(&e);
    let blue = |p: &Picture, i: u32| {
        let c = mean(p, [i * 400 / 6 + 20, 100, 25, 80]);
        c[2] - c[0]
    };
    let p = make(&mut e, &s, r#"{"wheels":{"shadows":[260,1,0],"lights":[80,1,0]}}"#);
    assert!(blue(&p, 1) > 0.05 && blue(&p, 4) < -0.05, "{} {}", blue(&p, 1), blue(&p, 4));
    let p = make(&mut e, &s, r#"{"wheels":{"split_shadows":[260,1],"split_lights":[80,1]}}"#);
    assert!(blue(&p, 1) > 0.03 && blue(&p, 4) < -0.05);
    // More of the light: the middle turns warm, before it was between.
    let more = make(&mut e, &s, r#"{"wheels":{"split_shadows":[260,1],"split_lights":[80,1],"balance":1}}"#);
    assert!(blue(&more, 3) < blue(&p, 3) - 0.01);
    let plain = make(&mut e, &s, "null");
    let p = make(&mut e, &s, r#"{"wheels":{"middle":[0,0,1]}}"#);
    assert!(field(&p, 2) > field(&plain, 2) + 0.05);
    // A camera that sees no colour can be toned, because this is the print and not the negative.
    let mut r = recipe(r#"{"wheels":{"middle":[80,1,0]}}"#);
    (r.p.mono, r.strength) = (1.0, 1.0);
    let look = Look::of(&e.gpu, &r);
    let toned = e.develop_deep(&s, &look, &shot(SIDE, 300)).unwrap();
    assert!(blue(&toned, 3) < -0.05);
}

#[test]
fn detail_grows_and_noise_goes() {
    let mut e = Engine::new().unwrap();
    // Left an edge, in the middle fine and wide waves, right noise on even grey.
    let s = scene(&e, |x, y| {
        let v = if x < 0.25 {
            if x < 0.125 { 0.10 } else { 0.30 }
        } else if x < 0.70 {
            0.18 * (1.0 + 0.10 * (x * 400.0 * std::f32::consts::PI / 5.0).sin())
        } else {
            0.18
        };
        let n = if x > 0.75 { 0.02 } else { 0.0 };
        [0.0, 1.0, 2.0].map(|k| v + n * dice(x, y, k))
    });
    let plain = make(&mut e, &s, "null");
    let (waves, noise) = ([140, 60, 120, 180], [320, 60, 70, 180]);
    let sharp = make(&mut e, &s, r#"{"detail":{"sharp":1}}"#);
    let across = |p: &Picture| bright(p.at(50, 150)) - bright(p.at(49, 150));
    assert!(across(&sharp) > across(&plain) * 1.05, "{} {}", across(&sharp), across(&plain));
    assert!((bright(mean(&sharp, waves)) - bright(mean(&plain, waves))).abs() < 0.005, "brightness stays");
    let clear = make(&mut e, &s, r#"{"detail":{"texture":1}}"#);
    let calm = make(&mut e, &s, r#"{"detail":{"texture":-1}}"#);
    let k = |p: &Picture| rough(p, waves) / rough(&plain, waves);
    assert!(k(&clear) > 1.2 && k(&calm) < 0.8, "{} {}", k(&clear), k(&calm));

    let quiet = make(&mut e, &s, r#"{"detail":{"noise":1,"colour_noise":1}}"#);
    assert!(rough(&quiet, noise) < 0.35 * rough(&plain, noise), "{} {}", rough(&quiet, noise), rough(&plain, noise));
    assert!(across(&quiet) > 0.93 * across(&plain), "edges stay");
    let only = make(&mut e, &s, r#"{"detail":{"colour_noise":1}}"#);
    assert!(rough(&only, noise) > 0.9 * rough(&plain, noise), "noise of brightness stays when only colour is calmed");
    let colour = |p: &Picture| {
        let [x, y, w, h] = noise;
        (0..w * h).map(|i| p.at(x + i % w, y + i / w)).map(|c| (c[0] - c[2]).abs()).sum::<f32>() / (w * h) as f32
    };
    assert!(colour(&only) < 0.4 * colour(&plain), "{} {}", colour(&only), colour(&plain));
}

#[test]
fn clarity_works_in_the_middle_and_haze_goes() {
    let mut e = Engine::new().unwrap();
    let hills = |x: f32, y: f32| 0.05 + 0.10 * (1.0 + (x * 40.0).sin() * (y * 30.0).sin());
    let clean = scene(&e, |x, y| [hills(x, y), hills(x, y) * 0.9, hills(x, y) * 0.5]);
    let part = [100, 80, 200, 140];
    let plain = make(&mut e, &clean, "null");
    let clear = make(&mut e, &clean, r#"{"detail":{"clarity":1}}"#);
    let soft = make(&mut e, &clean, r#"{"detail":{"clarity":-1}}"#);
    assert!(rough(&clear, part) > 1.1 * rough(&plain, part) && rough(&soft, part) < 0.9 * rough(&plain, part));
    // Two parts of three are light of the air.
    let hazy = scene(&e, |x, y| [hills(x, y), hills(x, y) * 0.9, hills(x, y) * 0.5].map(|v| v * 0.4 + 0.75 * 0.6));
    let before = make(&mut e, &hazy, "null");
    let after = make(&mut e, &hazy, r#"{"detail":{"haze":1}}"#);
    assert!(rough(&after, part) > 1.8 * rough(&before, part), "{} {}", rough(&after, part), rough(&before, part));
    let more = make(&mut e, &clean, r#"{"detail":{"haze":-1}}"#);
    assert!(rough(&more, part) < 0.7 * rough(&plain, part));
}

#[test]
fn taking_haze_away_draws_no_rim_around_dark_things() {
    let mut e = Engine::new().unwrap();
    // A dark tree before a sky that glows at night.
    let s = scene(&e, |x, _| if x < 0.5 { [0.012, 0.010, 0.006] } else { [0.62, 0.50, 0.36] });
    let was = make(&mut e, &s, "null");
    let p = make(&mut e, &s, r#"{"detail":{"haze":0.8}}"#);
    let at = |p: &Picture, x: u32| bright(mean(p, [x, 140, 1, 20]));
    let inside = at(&p, 20);
    for x in 100..197 {
        assert!((at(&p, x) - inside).abs() < 0.02, "{x}: {} and not {inside}", at(&p, x));
    }
    assert!(at(&p, 380) <= at(&was, 380), "a sky that is haze itself stays");
    assert!(inside > 0.5 * at(&was, 20), "and the tree is not made black");
}

#[test]
fn skin_gets_smooth_and_keeps_its_pores() {
    let mut e = Engine::new().unwrap();
    // Spots of about four pixels, and pores of one. Left skin, right a grey wall of the same kind.
    let s = scene(&e, |x, y| {
        let spots = 0.10 * (x * 400.0 * 0.8).sin() * (y * 300.0 * 0.8).sin();
        let pores = 0.05 * dice(x, y, 1.0);
        let c = if x < 0.5 { [0.42, 0.24, 0.16] } else { [0.25; 3] };
        c.map(|v| v * (1.0 + spots + pores))
    });
    let plain = make(&mut e, &s, "null");
    let smooth = make(&mut e, &s, r#"{"detail":{"skin":1}}"#);
    let (skin, wall) = ([40, 60, 120, 180], [240, 60, 120, 180]);
    let k = rough(&smooth, skin) / rough(&plain, skin);
    assert!(k < 0.75 && k > 0.25, "{k}");
    assert!(rough(&smooth, wall) > 0.98 * rough(&plain, wall));
    // Neighbours still differ as pores do.
    let pores =
        |p: &Picture| (0..100u32).map(|i| (bright(p.at(50 + i, 100)) - bright(p.at(51 + i, 100))).abs()).sum::<f32>();
    assert!(pores(&smooth) > 0.5 * pores(&plain));
}

#[test]
fn places_have_light_and_colour_of_their_own() {
    let mut e = Engine::new().unwrap();
    let s = scene(&e, |_, _| [0.18; 3]);
    let plain = bright(make(&mut e, &s, "null").at(5, 5));
    let light = r#""light":{"ev":1}"#;
    let mut lit = |more: &str| {
        let p = make(&mut e, &s, &format!(r#"{{"local":[{{{more},{light}}}]}}"#));
        move |x: u32, y: u32| (bright(p.at(x, y)) - plain) / 0.13
    };
    let circle = lit(r#""kind":"circle","x":0.25,"y":0.5,"wide":0.1,"high":0.2,"soft":0.2"#);
    assert!(circle(100, 150) > 0.9 && circle(100, 215) > 0.9 && circle(145, 150) < 0.02 && circle(300, 150) < 0.02);
    let turned = lit(r#""kind":"circle","x":0.25,"y":0.5,"wide":0.1,"high":0.2,"soft":0.2,"angle":90"#);
    assert!(turned(165, 150) > 0.9 && turned(100, 215) < 0.02);
    let around = lit(r#""kind":"circle","x":0.25,"y":0.5,"wide":0.1,"high":0.1,"invert":true"#);
    assert!(around(100, 150) < 0.02 && around(300, 150) > 0.9);
    let line = lit(r#""kind":"line","x":0.5,"y":0.5,"wide":0.1"#);
    let three = [20, 150, 280].map(|y| line(200, y));
    assert!(three[0] > 0.9 && three[2] < 0.02 && (three[1] / three[0] - 0.5).abs() < 0.1, "{three:?}");
    let brush = lit(r#""kind":"brush","strokes":[{"points":[0.2,0.2,0.8,0.2],"size":0.04,"soft":0.3}]"#);
    assert!(brush(200, 60) > 0.9 && brush(200, 150) < 0.02 && brush(100, 60) > 0.9);

    // A place stays on its thing when the picture is cut and turned.
    let spot = scene(&e, |x, y| if (x - 0.25).hypot((y - 0.5) * 0.75) < 0.05 { [0.4; 3] } else { [0.05; 3] });
    let crop = Crop { x: 0.3, y: 0.5, wide: 0.5, high: 0.5, angle: 20.0, quarters: 1, ..Crop::default() };
    let (negative, view, _) = Negative::new(View::WHOLE, (4.0, 3.0)).with_crop(&crop);
    let shot = Shot { negative, view, ..Shot::new(300, 400, 1) };
    let black = r#"{"local":[{"x":0.25,"y":0.5,"wide":0.07,"high":0.07,"soft":0.1,"light":{"ev":-6}}]}"#;
    let (a, b) = (make_as(&mut e, &spot, "null", &shot), make_as(&mut e, &spot, black, &shot));
    let most = |p: &Picture| (0..300 * 400).map(|i| bright(p.at(i % 300, i / 300))).fold(0.0, f32::max);
    assert!(most(&a) > 0.6 && most(&b) < 0.4, "{} {}", most(&a), most(&b));
}

#[test]
fn found_places_and_depth_come_from_files() {
    let mut e = Engine::new().unwrap();
    let home = std::env::temp_dir().join(format!("yfcm-places-{}", std::process::id()));
    std::fs::create_dir_all(&home).unwrap();
    let grey = |name: &str, at: &dyn Fn(u32, u32) -> u8| {
        let mut out = Vec::new();
        let mut w = png::Encoder::new(&mut out, 80, 60);
        w.set_color(png::ColorType::Grayscale);
        let cells: Vec<u8> = (0..80 * 60).map(|i| at(i % 80, i / 80)).collect();
        w.write_header().unwrap().write_image_data(&cells).unwrap();
        std::fs::write(home.join(name), out).unwrap();
    };
    grey("sky.png", &|_, y| if y < 30 { 255 } else { 0 });
    // A ball in the middle.
    grey("depth.png", &|x, y| {
        (255.0 * (1.0 - ((x as f32 - 40.0).hypot(y as f32 - 30.0) / 25.0).powi(2)).max(0.0).sqrt()) as u8
    });
    let s = scene(&e, |_, _| [0.10; 3]);
    let plain = make(&mut e, &s, "null");
    let mut with = |edit: &str| {
        let look = Look::at_home(&e.gpu, &recipe(edit), &home);
        e.develop_deep(&s, &look, &shot(SIDE, 300)).unwrap()
    };
    let p = with(r#"{"local":[{"kind":"sky","file":"sky.png","light":{"ev":-1}}]}"#);
    assert!(
        bright(p.at(200, 50)) < bright(plain.at(200, 50)) - 0.05
            && (bright(p.at(200, 250)) - bright(plain.at(200, 250))).abs() < 0.003
    );
    let gone = with(r#"{"local":[{"kind":"person","file":"gone.png","light":{"ev":-1}}]}"#);
    assert!(far(&gone, &plain).1 < 0.004, "a file that is gone changes nothing");
    let lamp = with(r#"{"lamp":{"x":0.2,"y":0.3,"much":1,"depth":"depth.png"}}"#);
    let gain = |x: u32, y: u32| bright(lamp.at(x, y)) - bright(plain.at(x, y));
    assert!(gain(140, 120) > 0.08, "{}", gain(140, 120));
    assert!(gain(140, 120) > gain(280, 180) + 0.05, "the side of the lamp is brighter");
    assert!(gain(10, 10) < 0.01, "what is far gets nothing");
    let none = with(r#"{"lamp":{"x":0.2,"y":0.3,"much":1}}"#);
    assert_eq!(none, plain, "without depth there is no lamp");
    std::fs::remove_dir_all(&home).unwrap();
}

#[test]
fn a_spot_is_covered_without_an_edge() {
    let mut e = Engine::new().unwrap();
    // A sky that gets lighter to the right, with a bird in it.
    let sky = |x: f32| [0.10 + 0.25 * x, 0.15 + 0.3 * x, 0.35 + 0.3 * x];
    let clean = scene(&e, |x, _| sky(x));
    let bird = scene(&e, |x, y| if ((x - 0.4) * 400.0).hypot((y - 0.5) * 300.0) < 6.0 { [0.01; 3] } else { sky(x) });
    let healed = make(&mut e, &bird, r#"{"heal":[{"x":0.4,"y":0.5,"size":0.022,"from":[0.52,0.5]}]}"#);
    let (sum, most) = far(&healed, &make(&mut e, &clean, "null"));
    assert!(most < 0.012, "{sum} {most}");
}

#[test]
fn a_lens_is_put_right() {
    let mut e = Engine::new().unwrap();
    // A line near the upper edge that a lens bent outwards.
    let s = scene(&e, |x, y| {
        let line = 0.12 + 0.05 * ((x - 0.5) * 2.0).powi(2);
        if (y - line).abs() < 0.006 { [1.0; 3] } else { [0.02; 3] }
    });
    let row = |p: &Picture, x: u32| {
        (0..150).max_by(|a, b| bright(p.at(x, *a)).total_cmp(&bright(p.at(x, *b)))).unwrap() as f32
    };
    let bow = |p: &Picture| row(p, 30) - row(p, 200);
    let (before, after) = (make(&mut e, &s, "null"), make(&mut e, &s, r#"{"lens":{"bend":0.7}}"#));
    assert!(bow(&before) > 9.0 && bow(&after).abs() < 3.0, "{} {}", bow(&before), bow(&after));
    // Red that a lens made a little larger than green.
    let edge = |v: f32, k: f32| f32::from(u8::from((v - 0.5) * 400.0 * k > 150.0)) * 0.5 + 0.05;
    let s = scene(&e, |x, _| [edge(x, 1.0 / 1.012), edge(x, 1.0), edge(x, 1.0)]);
    let parts = |p: &Picture| (340..360).map(|x| (p.at(x, 150)[0] - p.at(x, 150)[1]).abs()).sum::<f32>();
    let before = parts(&make(&mut e, &s, "null"));
    let (a, b) =
        (parts(&make(&mut e, &s, r#"{"lens":{"red":1}}"#)), parts(&make(&mut e, &s, r#"{"lens":{"red":-1}}"#)));
    assert!(a.min(b) < 0.75 * before && a.max(b) > before, "{before} {a} {b}");
    let grey = scene(&e, |_, _| [0.1; 3]);
    let p = make(&mut e, &grey, r#"{"lens":{"corners":1}}"#);
    assert!(bright(p.at(2, 2)) > bright(p.at(200, 150)) + 0.15);
}

#[test]
fn a_leaning_cut_makes_lines_parallel() {
    let mut e = Engine::new().unwrap();
    let lines = |x: f32, y: f32| {
        // Two walls that run together at the top.
        let far = (x - 0.5).abs() * 2.0;
        if (far - (0.45 + 0.25 * y)).abs() < 0.01 { [1.0; 3] } else { [0.02; 3] }
    };
    let s = scene(&e, lines);
    let mut wall = |crop: &Crop| {
        let (negative, view, _) = Negative::new(View::WHOLE, (4.0, 3.0)).with_crop(crop);
        let p = make_as(&mut e, &s, "null", &Shot { negative, view, ..Shot::new(400, 300, 1) });
        let at = |y: u32| (0..200).max_by(|a, b| bright(p.at(*a, y)).total_cmp(&bright(p.at(*b, y)))).unwrap() as f32;
        at(20) - at(280)
    };
    let before = wall(&Crop::default());
    let (a, b) = (wall(&Crop { down: 0.6, ..Crop::default() }), wall(&Crop { down: -0.6, ..Crop::default() }));
    assert!(
        before.abs() > 30.0 && a.abs().min(b.abs()) < 0.7 * before.abs() && a.abs().max(b.abs()) > before.abs(),
        "{before} {a} {b}"
    );
}

/// Every kind of step at once.
const ALL: &str = r#"{"light":{"ev":0.3,"contrast":0.3,"highlights":-0.6,"shadows":0.6,"white":0.2,"black":-0.2,"brilliance":0.3},
    "colour":{"warmth":0.2,"tint":-0.1,"saturation":0.1,"vibrance":0.4},"colours":{"blue":[0.3,0.2,-0.4],"orange":[0,0.2,0.1]},
    "curves":{"all":[[0,0.03],[0.5,0.55],[1,0.98]],"bright":[[0,0],[0.3,0.27],[1,1]]},
    "wheels":{"shadows":[250,0.4,0.1],"split_lights":[70,0.4]},
    "detail":{"sharp":0.5,"texture":0.5,"clarity":0.4,"haze":0.3,"noise":0.4,"colour_noise":0.6,"skin":0.4},
    "local":[{"x":0.3,"y":0.4,"wide":0.2,"high":0.1,"light":{"ev":0.7,"shadows":0.5}},
        {"kind":"brush","strokes":[{"points":[0.1,0.8,0.6,0.7,0.9,0.9],"size":0.06}],"colour":{"saturation":-1}}],
    "heal":[{"x":0.7,"y":0.2,"size":0.03,"from":[0.8,0.2]}],"lens":{"bend":0.2,"red":0.4,"blue":-0.3,"corners":0.3}}"#;

#[test]
fn an_edit_made_in_bands_has_no_seams() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "day");
    let shot = shot(900, 675);
    for camera in ["none", "neon", "pinhole", "dv05"] {
        let mut r = recipe(ALL);
        if let Some(c) = common::cameras().iter().find(|c| c.id == camera) {
            (r.p, r.strength) = (c.p.clone(), 1.0);
        }
        let look = Look::of(&e.gpu, &r);
        e.band = 10_000_000;
        let whole = e.develop(&s, &look, &shot).unwrap();
        e.band = 900 * 110;
        let bands = e.develop(&s, &look, &shot).unwrap();
        let (mean, most) = far(&whole, &bands);
        assert!(mean < 0.002 && most < 0.05, "{camera}: {mean} {most}");
    }
}

fn shrunk(p: &Picture, k: u32) -> Picture {
    let (wide, high) = (p.wide / k, p.high / k);
    let pixels = (0..wide * high)
        .flat_map(|i| {
            let c = mean(p, [i % wide * k, i / wide * k, k, k]);
            [c[0], c[1], c[2], 1.0].map(f16::from_f32)
        })
        .collect();
    Picture { wide, high, pixels: Pixels::Deep(pixels) }
}

#[test]
fn an_edit_looks_the_same_small_and_large() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "day");
    let mut worst = Vec::new();
    for edit in [
        ALL,
        r#"{"detail":{"noise":1,"colour_noise":1}}"#,
        r#"{"light":{"shadows":1,"highlights":-1}}"#,
        r#"{"detail":{"texture":1}}"#,
        r#"{"detail":{"clarity":1,"haze":0.6}}"#,
        r#"{"detail":{"sharp":0.6}}"#,
    ] {
        let small = make_as(&mut e, &s, edit, &shot(300, 225));
        let large = shrunk(&make_as(&mut e, &s, edit, &shot(1200, 900)), 4);
        let (mean, _) = far(&small, &large);
        worst.push((mean, &edit[..edit.len().min(40)]));
    }
    assert!(worst.iter().all(|w| w.0 < 0.02), "{worst:#?}");
}

#[test]
fn an_edit_is_on_the_live_picture_as_on_the_photo() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "sea");
    let look = Look::of(&e.gpu, &recipe(ALL));
    let settings = yfcm_engine::LiveSettings { size: (400, 300), ..Default::default() };
    let mut live = yfcm_engine::Live::new(e.gpu.clone(), look.clone(), settings);
    let mut frame = yfcm_engine::Frame::default();
    assert!(live.draw(&s, std::time::Duration::ZERO, &mut frame).unwrap());
    let live = Picture { wide: 400, high: 300, pixels: Pixels::Eight(frame.rgba) };
    let photo = e.develop(&s, &look, &Shot { seed: 1, ..shot(400, 300) }).unwrap();
    let (mean, most) = far(&live, &photo);
    assert!(mean < 0.001 && most < 0.02, "{mean} {most}");
}
