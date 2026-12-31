//! Long light, on frames of a scene whose movement is known.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use std::time::Duration;

use yfcm_engine::{
    Engine, Fake, FakeSettings, Play, Source, f16,
    join::Photo,
    long::{Long, LongPlan, LongWay, matrix},
};

mod common;

const W: u32 = 640;
const H: u32 = 480;
const F: f32 = 0.7;

struct Dice(u32);
impl Dice {
    fn next(&mut self) -> f32 {
        self.0 = self.0.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
        (self.0 >> 8) as f32 / (1u32 << 24) as f32 - 0.5
    }
}

/// A frame of 8 bits as a camera gives it. `at` is light at a place counted from the middle in parts of the width.
fn frame(e: &Engine, turn: [f32; 3], noise: f32, seed: u32, at: impl Fn([f32; 2]) -> [f32; 3]) -> Source {
    let back = matrix(turn.map(|v| -v));
    let mut dice = Dice(seed.wrapping_mul(977) + 1);
    let light = (0..W * H)
        .flat_map(|i| {
            let p =
                [(i % W) as f32 + 0.5 - W as f32 / 2.0, (i / W) as f32 + 0.5 - H as f32 / 2.0].map(|v| v / W as f32);
            let d = yfcm_engine::long::on(&back, [p[0] / F, p[1] / F, 1.0]);
            at([F * d[0] / d[2], F * d[1] / d[2]]).into_iter().chain([1.0])
        })
        .map(f16::from_f32)
        .collect();
    let mut px = Photo::light(W, H, light).as_screen();
    for v in px.as_chunks_mut::<4>().0 {
        for c in &mut v[..3] {
            *c = (f32::from(*c) + dice.next() * 2.0 * noise * 255.0).clamp(0.0, 255.0) as u8;
        }
    }
    Source::screen(&e.gpu, W, H, &px).unwrap()
}

/// Writes what came out into the folder that `LOOK` names.
fn show(name: &str, p: &Photo) {
    let Ok(folder) = std::env::var("LOOK") else { return };
    let px = p.as_screen();
    let mut out = format!("P6 {} {} 255\n", p.wide, p.high).into_bytes();
    out.extend(px.as_chunks::<4>().0.iter().flat_map(|c| [c[0], c[1], c[2]]));
    std::fs::write(std::path::Path::new(&folder).join(format!("{name}.ppm")), out).unwrap();
}

struct Scene(Photo);
impl Scene {
    fn new(name: &str) -> Self {
        let (w, h, light) = common::scene(name);
        Self(Photo::light(w, h, light.to_vec()))
    }
    /// A part of it, with edges to hold on to.
    fn at(&self, p: [f32; 2]) -> [f32; 3] {
        let w = self.0.wide as f32;
        self.0.between(w * (0.5 + p[0] * 0.6), self.0.high as f32 * 0.52 + w * p[1] * 0.6)
    }
}

fn run(e: &Engine, way: LongWay, n: u32, fps: f32, mut each: impl FnMut(u32) -> Source) -> Long {
    let mut l = Long::new(e.gpu.clone(), LongPlan { way, seconds: n as f32 / fps, focal: F }).unwrap();
    for i in 0..n {
        l.see(&each(i), Duration::from_secs_f32(5.0 + i as f32 / fps), None).unwrap();
        assert!(l.picture().unwrap().is_some());
    }
    l
}

/// Mean difference on the screen, 0 to 1, over places where `here` says so.
fn apart(p: &Photo, want: impl Fn([f32; 2]) -> [f32; 3], here: impl Fn([f32; 2]) -> bool) -> f32 {
    let got = p.as_screen();
    let light = (0..W * H).flat_map(|i| {
        let q = [(i % W) as f32 + 0.5 - W as f32 / 2.0, (i / W) as f32 + 0.5 - H as f32 / 2.0].map(|v| v / W as f32);
        want(q).into_iter().chain([1.0])
    });
    let want = Photo::light(W, H, light.map(f16::from_f32).collect()).as_screen();
    let (mut sum, mut n) = (0.0, 0.0);
    for y in 24..H - 24 {
        for x in 24..W - 24 {
            let q = [(x as f32 + 0.5) / W as f32 - 0.5, (y as f32 + 0.5 - H as f32 / 2.0) / W as f32];
            if here(q) {
                let i = ((y * W + x) * 4) as usize;
                sum += (0..3).map(|c| f32::from(got[i + c].abs_diff(want[i + c]))).sum::<f32>() / 765.0;
                n += 1.0;
            }
        }
    }
    sum / n
}

/// How a hand moves: here the first frame, then away and around.
fn hand(i: u32) -> [f32; 3] {
    let t = i as f32;
    [0.004 * (t * 0.5).sin(), 0.006 * (t * 0.37).sin(), 0.003 * (t * 0.21).sin()]
}

#[test]
fn ground_stays_sharp_in_the_hand_and_noise_goes() {
    let e = Engine::new().unwrap();
    let s = Scene::new("day");
    let mut l = run(&e, LongWay::Smooth, 40, 30.0, |i| frame(&e, hand(i), 0.05, i, |p| s.at(p)));
    let one = frame(&e, [0.0; 3], 0.05, 0, |p| s.at(p));
    let mut alone = Long::new(e.gpu.clone(), LongPlan { way: LongWay::Smooth, seconds: 0.1, focal: F }).unwrap();
    alone.see(&one, Duration::ZERO, None).unwrap();
    let all = |_: [f32; 2]| true;
    let (one, many) = (apart(&alone.photo().unwrap(), |p| s.at(p), all), apart(&l.photo().unwrap(), |p| s.at(p), all));
    assert!(l.now.used == 40 && !l.now.lost, "{:?}", l.now);
    assert!(many < 0.011 && many < one * 0.5, "one frame is {one} off, forty are {many}");
}

#[test]
fn water_becomes_the_mean_of_its_waves() {
    let e = Engine::new().unwrap();
    let s = Scene::new("sea");
    let wave = |p: [f32; 2], i: u32| 0.4 + 0.35 * ((p[0] * 60.0 + p[1] * 25.0 + i as f32 * 1.3).sin());
    let at = |p: [f32; 2], i: u32| if p[1] > 0.1 { [wave(p, i); 3] } else { s.at(p) };
    let mut l = run(&e, LongWay::Smooth, 60, 30.0, |i| frame(&e, [0.0; 3], 0.01, i, |p| at(p, i)));
    let p = l.photo().unwrap();
    let off = apart(&p, |_| [0.4; 3], |p| p[1] > 0.12);
    assert!(off < 0.02, "{off}");
    assert!(apart(&p, |q| s.at(q), |p| p[1] < 0.08) < 0.01);
}

#[test]
fn a_lamp_leaves_its_way_and_the_night_stays_dark() {
    let e = Engine::new().unwrap();
    let s = Scene::new("night");
    let lamp = |p: [f32; 2], i: u32| {
        let x = -0.4 + 0.8 * i as f32 / 59.0;
        (p[0] - x).hypot(p[1] - 0.05) < 0.012
    };
    let mut l = run(&e, LongWay::Lights, 60, 30.0, |i| {
        frame(&e, [0.0; 3], 0.06, i, |p| if lamp(p, i) { [5.0, 3.0, 1.0] } else { s.at(p).map(|v| v * 0.3) })
    });
    let p = l.photo().unwrap();
    show("lights", &p);
    let px = p.as_screen();
    for x in (80..560).step_by(8) {
        let i = ((H / 2 + 32) * W + x) as usize * 4;
        assert!(px[i] > 200, "the way has a hole at {x}: {:?}", &px[i..i + 3]);
    }
    let rest = apart(&p, |q| s.at(q).map(|v| v * 0.3), |p| (p[1] - 0.05).abs() > 0.04);
    assert!(rest < 0.02, "the brightest noise lies over the night: {rest}");
}

#[test]
fn who_walks_by_is_not_there() {
    let e = Engine::new().unwrap();
    let s = Scene::new("day");
    let at = |p: [f32; 2], i: u32| {
        // Three people, and one of them stands still for a while at the start.
        let t = i as f32 / 90.0;
        let who =
            [(-0.5 + t, [0.8, 0.1, 0.1]), (0.5 - t * 1.1, [0.05, 0.05, 0.3]), (0.1 + (t - 0.2).max(0.0), [0.9; 3])];
        who.iter().find(|w| (p[0] - w.0).abs() < 0.04 && p[1] > -0.1 && p[1] < 0.25).map_or_else(|| s.at(p), |w| w.1)
    };
    let mut l = run(&e, LongWay::Empty, 90, 30.0, |i| frame(&e, hand(i), 0.03, i, |p| at(p, i)));
    let p = l.photo().unwrap();
    show("empty", &p);
    let off = apart(&p, |q| s.at(q), |_| true);
    assert!(off < 0.02, "{off}");
    let at_first = apart(&p, |q| s.at(q), |p| (p[0] - 0.1).abs() < 0.035 && p[1] > -0.08 && p[1] < 0.22);
    assert!(at_first < 0.03, "somebody who stood there is still seen: {at_first}");
}

#[test]
fn a_dark_place_gets_light_without_noise_and_without_ghosts() {
    let e = Engine::new().unwrap();
    let s = Scene::new("night");
    let dark = |p: [f32; 2]| s.at(p).map(|v| (v * 0.12).min(1.0));
    let walks = |p: [f32; 2], i: u32| (p[0] + 0.3 - 0.02 * i as f32).abs() < 0.04 && p[1].abs() < 0.12;
    let mut l = run(&e, LongWay::Night, 30, 15.0, |i| {
        frame(&e, hand(i), 0.05, i, |p| if walks(p, i) { [0.35, 0.3, 0.25] } else { dark(p) })
    });
    let p = l.photo().unwrap();
    show("night", &p);
    assert!(l.now.more > 0.8, "{:?}", l.now);
    let k = l.now.more.exp2();
    // Behind the place where they began to walk.
    let quiet = apart(&p, |q| dark(q).map(|v| v * k), |p| p[1].abs() > 0.14);
    assert!(quiet < 0.03, "{quiet}");
    let ghosts = apart(&p, |q| dark(q).map(|v| v * k), |p| p[0] > -0.2 && p[0] < 0.25 && p[1].abs() < 0.1);
    assert!(ghosts < 0.05, "they are still seen on their way: {ghosts}");
}

#[test]
fn only_a_flash_is_caught() {
    let e = Engine::new().unwrap();
    let s = Scene::new("night");
    let bolt = |p: [f32; 2], x: f32| (p[0] - x - 0.02 * (p[1] * 40.0).sin()).abs() < 0.006 && p[1] < 0.0;
    let at = |p: [f32; 2], i: u32| {
        let c = s.at(p).map(|v| v * 0.3);
        match i {
            20 | 21 if bolt(p, -0.2) => [7.0; 3],
            20 | 21 if p[1] < 0.0 => c.map(|v| v + 0.1),
            50 if bolt(p, 0.25) => [7.0; 3],
            _ => c,
        }
    };
    let mut l = run(&e, LongWay::Storm, 70, 30.0, |i| frame(&e, [0.0; 3], 0.04, i, |p| at(p, i)));
    assert_eq!(l.now.caught, 2, "{:?}", l.now);
    show("storm", &l.photo().unwrap());
    let px = l.photo().unwrap().as_screen();
    for x in [-0.2f32, 0.25] {
        let at = |x: f32| ((H as f32 / 2.0 - 64.0) as u32 * W + ((x + 0.5) * W as f32) as u32) as usize * 4;
        let bright = (-12..12).map(|d| px[at(x + d as f32 / W as f32) + 1]).max().unwrap();
        assert!(bright > 220, "the one at {x} is gone: {bright}");
    }
}

/// A sky that turns around a point left above the picture, over a roof with edges.
fn sky(e: &Engine, seconds: f32, seed: u32) -> Source {
    let mut dice = Dice(3);
    let stars: Vec<[f32; 3]> =
        (0..60).map(|_| [dice.next() * 1.5, dice.next() * 1.3, 0.25 + (dice.next() + 0.5).powi(3) * 2.0]).collect();
    let axis = [-0.4f32, -0.35, 1.0];
    let long = axis.iter().map(|v| v * v).sum::<f32>().sqrt();
    let turn = matrix(axis.map(|v| v / long * seconds * 0.0012));
    let mut light = vec![[0.004f32, 0.005, 0.008]; (W * H) as usize];
    let mut noise = Dice(seed * 31 + 7);
    for s in stars {
        let d = yfcm_engine::long::on(&turn, [s[0] / F, s[1] / F, 1.0]);
        let (x, y) = ((F * d[0] / d[2] + 0.5) * W as f32 - 0.5, F * d[1] / d[2] * W as f32 + H as f32 / 2.0 - 0.5);
        for j in -3..=3 {
            for i in -3..=3 {
                let (px, py) = (x.round() + i as f32, y.round() + j as f32);
                if px >= 0.0 && py >= 0.0 && px < W as f32 && py < H as f32 {
                    let much = s[2] * (-((px - x).powi(2) + (py - y).powi(2)) / 0.9).exp();
                    light[(py as u32 * W + px as u32) as usize].iter_mut().for_each(|v| *v += much);
                }
            }
        }
    }
    for y in H * 3 / 4..H {
        for x in 0..W {
            light[(y * W + x) as usize] = if (x / 14 + y / 14) % 2 == 0 { [0.002; 3] } else { [0.05, 0.04, 0.03] };
        }
    }
    let light = light.iter().flat_map(|c| [c[0], c[1], c[2], 1.0].map(f16::from_f32)).collect();
    let mut px = Photo::light(W, H, light).as_screen();
    px.iter_mut().for_each(|v| *v = (f32::from(*v) + noise.next() * 14.0).clamp(0.0, 255.0) as u8);
    Source::screen(&e.gpu, W, H, &px).unwrap()
}

/// How often a row of the lower part goes from dark to light, and the brightest things above.
fn looks(p: &Photo) -> (u32, Vec<u8>) {
    let px = p.as_screen();
    let g = |x: u32, y: u32| px[((y * W + x) * 4 + 1) as usize];
    let edges = (1..W).filter(|x| g(x - 1, H * 7 / 8).abs_diff(g(*x, H * 7 / 8)) > 25).count() as u32;
    let mut above: Vec<u8> = (0..W * H / 2).map(|i| g(i % W, i / W)).collect();
    above.sort_unstable_by(|a, b| b.cmp(a));
    (edges, above)
}

#[test]
fn stars_stay_points_over_a_ground_that_stands() {
    let e = Engine::new().unwrap();
    // Two frames in a second, for one minute, and a sky that is in a hurry.
    let mut l = run(&e, LongWay::Stars, 120, 2.0, |i| sky(&e, i as f32 / 2.0, i));
    let p = l.photo().unwrap();
    assert!(l.now.stars > 12 && l.now.turned > 3.0, "{:?}", l.now);
    let pole = l.now.pole.unwrap();
    assert!((pole[0] - (0.5 - 0.4 * F)).abs() < 0.03, "{pole:?}");
    let mut plain = run(&e, LongWay::Smooth, 120, 2.0, |i| sky(&e, i as f32 / 2.0, i));
    show("stars", &p);
    let still = plain.photo().unwrap();
    show("stars-plain", &still);
    let ((edges, above), (_, smeared)) = (looks(&p), looks(&still));
    assert!(edges > 38, "the roof is not sharp: {edges}");
    assert!(above[15] > smeared[15] + 40, "stars are smeared: {} and {}", above[15], smeared[15]);

    let mut l = run(&e, LongWay::Trails, 120, 2.0, |i| sky(&e, i as f32 / 2.0, i));
    show("trails", &l.photo().unwrap());
    let (edges, way) = looks(&l.photo().unwrap());
    let lit = |v: &[u8]| v.iter().filter(|v| **v > 90).count();
    assert!(edges > 38 && lit(&way) > lit(&above) * 3, "{edges} {} {}", lit(&way), lit(&above));
}

#[test]
fn it_ends_by_the_clock_and_keeps_what_is_there() {
    let e = Engine::new().unwrap();
    let s = Scene::new("day");
    let f = frame(&e, [0.0; 3], 0.0, 0, |p| s.at(p));
    let mut l = Long::new(e.gpu.clone(), LongPlan { way: LongWay::Smooth, seconds: 1.0, focal: F }).unwrap();
    assert!(l.photo().is_err());
    for i in 0..20 {
        l.see(&f, Duration::from_millis(100 * i), None).unwrap();
    }
    assert!(l.now.over && l.now.used == 10 && l.done() == 1.0, "{:?}", l.now);
    assert!(apart(&l.photo().unwrap(), |p| s.at(p), |_| true) < 0.004);
    // Long frames for a film: each is the mean of its own time.
    let mut l = Long::new(e.gpu.clone(), LongPlan { way: LongWay::Frames, seconds: 0.5, focal: F }).unwrap();
    for i in 0..31 {
        let g = frame(&e, [0.0; 3], 0.0, i, |_| [if i < 6 { 0.1 } else { 0.4 }; 3]);
        l.see(&g, Duration::from_millis(100 * u64::from(i)), None).unwrap();
        assert_eq!(l.picture().unwrap().is_some(), i >= 5);
    }
    assert_eq!(l.now.turn, 6);
    assert!(apart(&l.photo().unwrap(), |_| [0.4; 3], |_| true) < 0.01);
}

/// The camera made of scenes is seen by people who build this, so what it plays has to work as on a phone.
#[test]
fn the_camera_made_of_scenes_is_followed_too() {
    let e = Engine::new().unwrap();
    let (w, h, light) = common::scene("day");
    let mut fake = Fake::new(e.gpu.clone(), &[(w, h, light.to_vec())]).unwrap();
    for (play, way) in [(Play::Walkers, LongWay::Empty), (Play::Waves, LongWay::Smooth)] {
        let mut l = Long::new(e.gpu.clone(), LongPlan { way, seconds: 60.0, focal: 0.75 }).unwrap();
        let mut lost = 0;
        for i in 0..24 {
            let t = i as f32 * 0.3;
            let s = FakeSettings { play, ..FakeSettings::default() };
            let f = fake.frame(&s, t + 3.0).unwrap();
            l.see(&f, Duration::from_secs_f32(t), None).unwrap();
            lost += u32::from(l.now.lost);
        }
        show(if way == LongWay::Empty { "fake-empty" } else { "fake-smooth" }, &l.photo().unwrap());
        assert!(lost < 3, "{way:?}: {lost} of 24 were not found, {:?}", l.now);
    }
}
