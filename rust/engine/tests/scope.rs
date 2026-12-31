//! What a photographer measures: the scopes, the marks on the live picture, and the camera for tests set by hand.
#![allow(clippy::unwrap_used, clippy::expect_used)]
mod common;
use std::time::Duration;

use yfcm_core::Recipe;
use yfcm_engine::{
    Fake, FakeSettings, Frame, Gpu, Hand, Live, LiveSettings, Look, Loupe, Marks, SCOPE_ACROSS, SCOPE_LEVELS, Scopes,
    Source,
};

/// Four upright bars: black, middle, white, red.
fn bars(gpu: &std::sync::Arc<Gpu>) -> Source {
    let (w, h) = (160u32, 120u32);
    let px: Vec<u8> = (0..w * h)
        .flat_map(|i| match i % w / 40 {
            0 => [0, 0, 0, 255],
            1 => [118, 118, 118, 255],
            2 => [255, 255, 255, 255],
            _ => [200, 20, 20, 255],
        })
        .collect();
    Source::screen(gpu, w, h, &px).unwrap()
}

fn live(gpu: &std::sync::Arc<Gpu>, size: (u32, u32)) -> Live {
    let look = Look::of(gpu, &Recipe::read(r#"{"version":1,"camera":"clear","p":{},"seed":1,"strength":0}"#).unwrap());
    Live::new(gpu.clone(), look, LiveSettings { size, ..Default::default() })
}

fn drawn(l: &mut Live, s: &Source) -> Frame {
    let mut f = Frame::default();
    l.draw(s, Duration::ZERO, &mut f).unwrap();
    f
}
fn at(f: &Frame, x: u32, y: u32) -> [i32; 3] {
    let i = ((y * f.wide + x) * 4) as usize;
    [0, 1, 2].map(|n| i32::from(f.rgba[i + n]))
}

#[test]
fn the_histogram_counts_what_is_there() {
    let gpu = Gpu::new().unwrap();
    let mut live = live(&gpu, (160, 120));
    // A look on the picture changes nothing: the scopes tell of the light that comes in.
    live.set_look(Look::of(&gpu, &Recipe::of(&common::cameras()[0], 1)));
    for on_card in [true, false] {
        let mut scopes = Scopes::new(gpu.clone(), on_card);
        let s = scopes.measure(&bars(&gpu), live.settings, 1.0).unwrap();
        let all: u32 = s.bright.iter().sum();
        let part = |v: u32| v as f32 / all as f32;
        let near = |h: &[u32], v: usize| h[v.saturating_sub(3)..(v + 4).min(256)].iter().sum::<u32>();
        assert!((part(near(&s.bright, 0)) - 0.25).abs() < 0.03, "black {on_card}");
        assert!((part(near(&s.bright, 118)) - 0.25).abs() < 0.03, "grey");
        assert!((part(near(&s.bright, 255)) - 0.25).abs() < 0.03, "white");
        assert!((part(near(&s.red, 200)) - 0.25).abs() < 0.03, "red");
        assert_eq!(near(&s.blue, 200), 0);
        assert!((s.blown - 0.25).abs() < 0.03, "{} is blown", s.blown);
        assert!((s.drowned - 0.25).abs() < 0.03, "{} is drowned", s.drowned);
        // The waveform keeps left and right: the first quarter is dark, the third is white.
        let wave = |x: usize, y: usize| s.wave[y * SCOPE_ACROSS + x];
        assert!(wave(SCOPE_ACROSS / 8, 0) > 0 && wave(SCOPE_ACROSS / 8, SCOPE_LEVELS - 1) == 0);
        assert!(wave(SCOPE_ACROSS * 5 / 8, SCOPE_LEVELS - 1) > 0 && wave(SCOPE_ACROSS * 5 / 8, 0) == 0);
        // The edge between grey and white is the middle.
        assert!(s.middle[0] > 0.1 && (s.middle[0] - s.middle[2]).abs() < 0.02, "{:?}", s.middle);
    }
}

#[test]
fn the_card_and_the_processor_count_the_same() {
    let gpu = Gpu::new().unwrap();
    let mut fake = Fake::new(gpu.clone(), &[common::scene("day")]).unwrap();
    let feed = fake.frame(&FakeSettings::default(), 0.0).unwrap();
    let settings = LiveSettings { size: (180, 240), quarters: 1, zoom: 1.5, ..Default::default() };
    let a = Scopes::new(gpu.clone(), true).measure(&feed, settings, 1.0).unwrap();
    let b = Scopes::new(gpu, false).measure(&feed, settings, 1.0).unwrap();
    let away: u32 = a.green.iter().zip(&b.green).map(|(a, b)| a.abs_diff(*b)).sum();
    assert!(away < a.green.iter().sum::<u32>() / 20, "{away}");
    assert!((0..3).all(|i| (a.middle[i] - b.middle[i]).abs() < 0.01), "{:?} {:?}", a.middle, b.middle);
}

#[test]
fn stripes_lie_on_white_and_on_black_and_lean_the_other_way() {
    let gpu = Gpu::new().unwrap();
    let mut l = live(&gpu, (480, 360));
    let s = bars(&gpu);
    let plain = drawn(&mut l, &s);
    l.set_marks(Some(Marks { blown: true, drowned: true, ..Marks::default() }));
    let f = drawn(&mut l, &s);
    let changed = |x0: u32| {
        (100..220)
            .flat_map(|y| (x0..x0 + 60).map(move |x| (x, y)))
            .filter(|(x, y)| at(&f, *x, *y) != at(&plain, *x, *y))
            .count() as f32
            / (120.0 * 60.0)
    };
    assert!((0.25..0.75).contains(&changed(30)), "black {}", changed(30));
    assert_eq!(changed(150), 0.0, "grey stays");
    assert!((0.25..0.75).contains(&changed(270)), "white {}", changed(270));
    // Along one diagonal the stripes of white go on, along the other those of black do.
    let same = |x0: u32, y0: u32, way: i32| {
        (0..40)
            .filter(|i| {
                let p = |k: i32| at(&f, x0 + k as u32, (y0 as i32 + way * k) as u32);
                let (a, b) = (p(*i), p(*i + 1));
                (0..3).map(|n| (a[n] - b[n]).abs()).sum::<i32>() < 40
            })
            .count()
    };
    assert!(same(265, 180, 1) > 34 && same(265, 180, -1) < 34, "{} {}", same(265, 180, 1), same(265, 180, -1));
    assert!(same(25, 180, -1) > 34 && same(25, 180, 1) < 34, "{} {}", same(25, 180, 1), same(25, 180, -1));
}

#[test]
fn false_colours_grow_brighter_with_the_light() {
    let gpu = Gpu::new().unwrap();
    let mut l = live(&gpu, (1000, 40));
    l.set_marks(Some(Marks { bands: true, ..Marks::default() }));
    let px: Vec<u8> =
        (0..1000 * 40).flat_map(|i| [[(i % 1000 * 255 / 999) as u8; 3].as_slice(), &[255]].concat()).collect();
    let f = drawn(&mut l, &Source::screen(&gpu, 1000, 40, &px).unwrap());
    let seen: Vec<f32> = (0..1000)
        .map(|x| {
            let c = at(&f, x, 20);
            0.299 * c[0] as f32 + 0.587 * c[1] as f32 + 0.114 * c[2] as f32
        })
        .collect();
    // Steps, and each one lighter than the one before. So they are read without colours too.
    let mut steps = vec![seen[5]];
    for w in seen.windows(12).step_by(12) {
        let even = w.iter().all(|v| (v - w[0]).abs() < 2.0);
        if even && (w[0] - steps[steps.len() - 1]).abs() > 4.0 {
            steps.push(w[0]);
        }
    }
    assert!((7..=12).contains(&steps.len()), "{steps:?}");
    assert!(steps.windows(2).all(|w| w[1] > w[0]), "{steps:?}");
}

/// Left half: fine lines. Right half: the same lines, blurred.
fn lines(gpu: &std::sync::Arc<Gpu>) -> Source {
    let (w, h) = (800u32, 600u32);
    let px: Vec<u8> = (0..w * h)
        .flat_map(|i| {
            let x = i % w;
            let v = if x < 400 {
                if x % 16 < 8 { 60 } else { 190 }
            } else {
                (125.0 + 65.0 * (x as f32 / 16.0 * std::f32::consts::TAU).sin()) as u8
            };
            [v, v, v, 255]
        })
        .collect();
    Source::screen(gpu, w, h, &px).unwrap()
}

#[test]
fn only_sharp_edges_get_a_colour() {
    let gpu = Gpu::new().unwrap();
    let mut l = live(&gpu, (800, 600));
    let s = lines(&gpu);
    let plain = drawn(&mut l, &s);
    l.set_marks(Some(Marks { edges: 1, ..Marks::default() }));
    let f = drawn(&mut l, &s);
    let much = |x0: u32| (x0..x0 + 320).filter(|x| at(&f, *x, 300) != at(&plain, *x, 300)).count();
    assert!(much(40) > 30, "{}", much(40));
    assert_eq!(much(440), 0);
}

#[test]
fn the_loupe_shows_the_place_larger() {
    let gpu = Gpu::new().unwrap();
    let mut l = live(&gpu, (800, 600));
    let s = lines(&gpu);
    l.set_marks(Some(Marks {
        loupe: Some(Loupe { of: [0.25, 0.5], at: [0.75, 0.5], round: 0.2, times: 4.0 }),
        ..Marks::default()
    }));
    let f = drawn(&mut l, &s);
    // Lines 8 pixels wide are 32 wide inside of it.
    let row: Vec<bool> = (540..660).map(|x| at(&f, x, 300)[1] > 125).collect();
    let turns = row.windows(2).filter(|w| w[0] != w[1]).count();
    assert!((3..=5).contains(&turns), "{turns}");
    assert!((at(&f, 100, 300)[1] - at(&f, 100, 40)[1]).abs() < 4, "nothing outside of it");
}

#[test]
fn a_camera_set_by_hand_shows_what_was_set() {
    let gpu = Gpu::new().unwrap();
    let mut fake = Fake::new(gpu.clone(), &["day", "night"].map(common::scene)).unwrap();
    let mut l = live(&gpu, (240, 320));
    let day = FakeSettings::default();
    let auto = fake.meter(&day);
    assert!(auto.off.abs() < 0.01, "{auto:?}");
    let mut see = |hand: Hand, scene: usize| {
        let s = FakeSettings { hand, scene, ..day };
        let f = drawn(&mut l, &fake.frame(&s, 0.0).unwrap());
        let mean = |n: usize| f.rgba.as_chunks::<4>().0.iter().map(|p| f32::from(p[n])).sum::<f32>() / (240.0 * 320.0);
        let rough = f.rgba.as_chunks::<4>().0.windows(2).map(|w| (f32::from(w[0][1]) - f32::from(w[1][1])).abs());
        ([0, 1, 2].map(mean), rough.sum::<f32>() / (240.0 * 320.0), fake.meter(&s))
    };
    let (usual, _, _) = see(Hand::default(), 0);
    // Half the time is half the light when both are held.
    let both = Hand { iso: Some(auto.iso), shutter: Some(auto.shutter / 4.0), ..Hand::default() };
    let (dark, _, m) = see(both, 0);
    assert!(dark[1] < usual[1] * 0.8 && (m.off + 2.0).abs() < 0.01, "{dark:?} {usual:?} {m:?}");
    // With one of them held the other makes up for it, and the noise shows.
    let (same, noisy, m) = see(Hand { iso: Some(6400.0), ..Hand::default() }, 1);
    let (night, calm, _) = see(Hand { iso: Some(100.0), ..Hand::default() }, 1);
    assert!((same[1] - night[1]).abs() < 12.0, "{same:?} {night:?}");
    assert!(noisy > calm * 1.3 && m.iso == 6400.0, "{noisy} {calm}");
    // White of a lamp in daylight is blue, white of shade is warm.
    let (cold, ..) = see(Hand { kelvin: Some(3000.0), ..Hand::default() }, 0);
    let (warm, ..) = see(Hand { kelvin: Some(9000.0), ..Hand::default() }, 0);
    assert!(cold[2] - cold[0] > usual[2] - usual[0] + 20.0 && warm[0] - warm[2] > usual[0] - usual[2] + 20.0);
    // Far and near are not sharp together.
    let (_, all, _) = see(Hand::default(), 0);
    let (_, near, _) = see(Hand { near: Some(1.0), ..Hand::default() }, 0);
    assert!(near < all * 0.93, "{near} {all}");
}

#[test]
fn the_meter_looks_where_it_is_told() {
    let gpu = Gpu::new().unwrap();
    let fake = Fake::new(gpu, &[common::scene("night")]).unwrap();
    let light = |spot| {
        let m = fake.meter(&FakeSettings { hand: Hand { spot, ..Hand::default() }, ..Default::default() });
        m.iso * m.shutter
    };
    let all: Vec<f32> =
        (0..16).map(|i| light(Some([(i % 4) as f32 / 4.0 + 0.12, (i / 4) as f32 / 4.0 + 0.12, 0.05]))).collect();
    let (least, most) = all.iter().fold((f32::MAX, 0.0f32), |(a, b), v| (a.min(*v), b.max(*v)));
    // A lamp needs less light than the wall beside it, and the whole lies between.
    assert!(most / least > 3.0, "{all:?}");
    assert!((least..=most).contains(&light(None)));
}
