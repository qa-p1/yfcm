#![allow(clippy::unwrap_used, clippy::expect_used)]
mod common;
use std::time::Duration;

use yfcm_core::Recipe;
use yfcm_engine::{Fake, FakeSettings, Frame, Gpu, Live, LiveSettings, Look};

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
