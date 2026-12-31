#![allow(clippy::unwrap_used, clippy::expect_used)]
mod common;
use std::time::Duration;

use yfcm_core::Recipe;
use yfcm_engine::{Fake, FakeSettings, Frame, Gpu, Live, LiveSettings, Look, Way};

fn mean(f: &Frame) -> f32 {
    f.rgba.as_chunks::<4>().0.iter().map(|p| f32::from(p[1])).sum::<f32>() / (f.rgba.len() / 4) as f32
}

#[test]
fn the_live_picture_follows_the_camera_and_its_look() {
    let gpu = Gpu::new().unwrap();
    let scenes = ["day", "night"].map(common::scene);
    let mut fake = Fake::new(gpu.clone(), &scenes).unwrap();
    let cameras = common::cameras();
    let look = |id: &str| Look::of(&gpu, &Recipe::of(cameras.iter().find(|c| c.id == id).unwrap(), 1));
    let settings = LiveSettings { size: (180, 240), ..Default::default() };
    let mut live = Live::new(gpu.clone(), look("frost"), settings);
    let (mut one, mut two) = (Frame::default(), Frame::default());

    let day = FakeSettings::default();
    let feed = fake.frame(&day, 0.0).unwrap();
    assert!(live.draw(&feed, Duration::ZERO, &mut one).unwrap());
    assert_eq!((one.wide, one.high, one.rgba.len()), (180, 240, 180 * 240 * 4));

    // Another camera is there with the next frame.
    live.set_look(look("ember"));
    live.draw(&feed, Duration::from_millis(33), &mut two).unwrap();
    let red = |f: &Frame| f.rgba.as_chunks::<4>().0.iter().map(|p| i64::from(p[0]) - i64::from(p[2])).sum::<i64>();
    assert!(red(&two) > red(&one) * 2);

    // Night is darker, and the flash makes it lighter.
    live.set_look(look("frost"));
    let night = FakeSettings { scene: 1, ..day };
    live.draw(&fake.frame(&night, 0.0).unwrap(), Duration::from_millis(66), &mut two).unwrap();
    assert!(mean(&two) < mean(&one));
    let dark = mean(&two);
    live.draw(&fake.frame(&FakeSettings { flash: true, ..night }, 0.0).unwrap(), Duration::from_millis(99), &mut two)
        .unwrap();
    assert!(mean(&two) > dark);
}

#[test]
fn a_slow_camera_leaves_frames_out() {
    let gpu = Gpu::new().unwrap();
    let mut fake = Fake::new(gpu.clone(), &[common::scene("day")]).unwrap();
    let look = Look::of(&gpu, &Recipe::of(&common::cameras()[0], 1));
    let settings = LiveSettings { size: (60, 80), fps: 8.0, film: true, ..Default::default() };
    let mut live = Live::new(gpu, look, settings);
    let feed = fake.frame(&FakeSettings::default(), 0.0).unwrap();
    let mut f = Frame::default();
    let drawn = (0..30).filter(|i| live.draw(&feed, Duration::from_millis(i * 1000 / 30), &mut f).unwrap()).count();
    assert_eq!(drawn, 8);
    // A screen asks first and takes no texture for nothing.
    assert!(!live.is_due(Duration::from_millis(970)));
    assert!(live.is_due(Duration::from_millis(1010)));
}

#[test]
fn a_fake_photo_is_large_and_focus_matters() {
    let gpu = Gpu::new().unwrap();
    let mut fake = Fake::new(gpu, &[common::scene("day")]).unwrap();
    let edges =
        |p: &yfcm_engine::Picture| (0..600).map(|i| (p.at(400 + i, 700)[1] - p.at(401 + i, 700)[1]).abs()).sum::<f32>();
    let sharp = fake.photo(&FakeSettings::default(), 0.0).unwrap();
    let blurred = fake.photo(&FakeSettings { focus: 0.0, ..Default::default() }, 0.0).unwrap();
    assert_eq!((sharp.wide, sharp.high), (2016, 1512));
    assert!(edges(&sharp) > edges(&blurred) * 1.5, "{} {}", edges(&sharp), edges(&blurred));
}

#[test]
fn a_new_look_runs_over_the_picture_and_is_alone_afterwards() {
    let gpu = Gpu::new().unwrap();
    let mut fake = Fake::new(gpu.clone(), &[common::scene("day")]).unwrap();
    let cameras = common::cameras();
    let look = |id: &str| {
        let mut r = Recipe::of(cameras.iter().find(|c| c.id == id).unwrap(), 1);
        r.p = r.p.quiet();
        Look::of(&gpu, &r)
    };
    let feed = fake.frame(&FakeSettings::default(), 0.0).unwrap();
    let mut live = Live::new(gpu.clone(), look("frost"), LiveSettings { size: (120, 160), ..Default::default() });
    let draw = |live: &mut Live, ms: u64| {
        let mut f = Frame::default();
        assert!(live.draw(&feed, Duration::from_millis(ms), &mut f).unwrap());
        f
    };
    // How far the columns of a picture are from another one, from 0 to 255.
    let away = |a: &Frame, b: &Frame, from: usize, to: usize| {
        let mut sum = 0;
        for y in 0..160 {
            for x in from..to {
                for c in 0..3 {
                    let i = (y * 120 + x) * 4 + c;
                    sum += u32::from(a.rgba[i].abs_diff(b.rgba[i]));
                }
            }
        }
        sum as f32 / (160 * (to - from) * 3) as f32
    };
    let before = draw(&mut live, 0);
    live.set_look(look("ember"));
    let after = draw(&mut live, 10);
    assert!(away(&before, &after, 0, 120) > 20.0);

    live.set_look(look("frost"));
    live.run_look(look("ember"), Way::ToLeft, Duration::from_millis(300));
    assert!(away(&draw(&mut live, 1000), &before, 0, 120) < 2.0, "it starts with the old one, however late");
    let half = draw(&mut live, 1055);
    assert!(away(&half, &before, 0, 20) < 2.0 && away(&half, &after, 100, 120) < 2.0, "it comes from the right");
    assert!(away(&draw(&mut live, 1301), &after, 0, 120) < 2.0);

    // The other way, and slowly everywhere.
    live.run_look(look("frost"), Way::ToRight, Duration::from_millis(300));
    draw(&mut live, 2000);
    let half = draw(&mut live, 2055);
    assert!(away(&half, &before, 0, 20) < 2.0 && away(&half, &after, 100, 120) < 2.0);
    live.run_look(look("ember"), Way::Fade, Duration::from_millis(120));
    draw(&mut live, 3000);
    let half = draw(&mut live, 3025);
    let (a, b) = (away(&half, &before, 0, 120), away(&half, &after, 0, 120));
    assert!(a > 5.0 && b > 5.0, "{a} {b}");

    // Two looks and a line between them, as long as one wants.
    draw(&mut live, 3200);
    live.compare(Some((look("frost"), 0.5)));
    let two = draw(&mut live, 3300);
    assert!(away(&two, &after, 0, 58) < 2.0 && away(&two, &before, 62, 120) < 2.0);
    live.move_line(1.0);
    assert!(away(&draw(&mut live, 3400), &after, 0, 120) < 2.0);
    live.compare(None);
    assert!(away(&draw(&mut live, 3500), &after, 0, 120) < 2.0);
}

#[test]
fn a_still_is_what_the_camera_sees_without_a_look() {
    let gpu = Gpu::new().unwrap();
    let mut fake = Fake::new(gpu.clone(), &[common::scene("day")]).unwrap();
    let cameras = common::cameras();
    let look = Look::of(&gpu, &Recipe::of(cameras.iter().find(|c| c.id == "press").unwrap(), 1));
    let settings = LiveSettings { size: (120, 160), ..Default::default() };
    let mut live = Live::new(gpu, look, settings);
    let feed = fake.frame(&FakeSettings::default(), 0.0).unwrap();
    let p = live.still(&feed, 320).unwrap();
    assert_eq!((p.wide, p.high), (240, 320));
    assert_eq!(live.settings, settings);
    let coloured = (0..320)
        .filter(|y| {
            let [r, _, b] = p.at(120, *y);
            (r - b).abs() > 0.05
        })
        .count();
    assert!(coloured > 20, "a black and white camera leaves no mark on it");
}

#[test]
fn a_glimpse_has_the_look_and_the_shape_of_the_live_picture() {
    let gpu = Gpu::new().unwrap();
    let mut fake = Fake::new(gpu.clone(), &[common::scene("day")]).unwrap();
    let cameras = common::cameras();
    let look = Look::of(&gpu, &Recipe::of(cameras.iter().find(|c| c.id == "ink").unwrap(), 1));
    let settings = LiveSettings { size: (180, 240), ..Default::default() };
    let mut live = Live::new(gpu, look, settings);
    let feed = fake.frame(&FakeSettings::default(), 0.0).unwrap();
    let colour =
        |p: &yfcm_engine::Picture| (0..80).map(|i| p.at(4 + i, 60)).map(|[r, _, b]| (r - b).abs()).fold(0.0, f32::max);
    let (small, plain) = (live.glimpse(&feed, 120).unwrap(), live.still(&feed, 120).unwrap());
    assert_eq!((small.wide, small.high), (90, 120));
    assert!(colour(&small) < 0.1, "ink has no colours: {}", colour(&small));
    assert!(colour(&plain) > 0.2);
    // It changes nothing of the live picture.
    assert_eq!(live.settings.size, (180, 240));
}
