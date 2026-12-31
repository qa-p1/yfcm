#![allow(clippy::unwrap_used, clippy::expect_used)]
mod common;

use yfcm_core::{
    Params, Recipe, Table,
    cut::{JoinKind, Piece},
    parts::Crop,
};
use yfcm_engine::{
    Frame, Gpu, Look, Source,
    cutting::{Composer, Lay},
};

const SIZE: (u32, u32) = (160, 90);

/// Red on the left and blue on the right, or any two colours.
fn two(gpu: &std::sync::Arc<Gpu>, a: [u8; 4], b: [u8; 4]) -> Source {
    let px: Vec<u8> = (0..90).flat_map(|_| (0..160).flat_map(|x| if x < 80 { a } else { b })).collect();
    Source::screen(gpu, 160, 90, &px).unwrap()
}
fn plain(gpu: &std::sync::Arc<Gpu>) -> Look {
    Look::with(gpu, &Params::default(), &Table::plain(2), 0.0)
}
fn lay<'a>(source: &'a Source, look: &'a Look) -> Lay<'a> {
    Lay {
        source,
        look,
        quarters: 0,
        mirror: false,
        crop: Crop::default(),
        whole: false,
        seed: 1,
        frame: 0,
        moved: None,
    }
}
fn at(f: &Frame, x: u32, y: u32) -> [u8; 3] {
    let i = ((y * f.wide + x) * 4) as usize;
    [f.rgba[i], f.rgba[i + 1], f.rgba[i + 2]]
}
fn close(a: [u8; 3], b: [u8; 3]) -> bool {
    a.iter().zip(b).all(|(a, b)| a.abs_diff(b) <= 4)
}
const RED: [u8; 4] = [200, 30, 20, 255];
const BLUE: [u8; 4] = [20, 40, 190, 255];
const GREY: [u8; 4] = [120, 120, 120, 255];

#[test]
fn a_piece_alone_comes_out_as_it_went_in() {
    let gpu = Gpu::new().unwrap();
    let (s, look) = (two(&gpu, RED, BLUE), plain(&gpu));
    let mut c = Composer::new(gpu);
    let mut f = Frame::default();
    let t = c.draw(SIZE, Some(&lay(&s, &look)), None, (JoinKind::Cut, 0.0, 1)).unwrap();
    c.read(&t, &mut f).unwrap();
    assert!(close(at(&f, 10, 40), [200, 30, 20]) && close(at(&f, 150, 40), [20, 40, 190]), "{:?}", at(&f, 10, 40));
    // Turned and mirrored as the file says.
    let l = Lay { quarters: 2, ..lay(&s, &look) };
    let t = c.draw(SIZE, Some(&l), None, (JoinKind::Cut, 0.0, 1)).unwrap();
    c.read(&t, &mut f).unwrap();
    assert!(close(at(&f, 10, 40), [20, 40, 190]));
}

#[test]
fn every_join_begins_with_one_and_ends_with_the_other() {
    let gpu = Gpu::new().unwrap();
    let (a, b, look) = (two(&gpu, RED, RED), two(&gpu, BLUE, BLUE), plain(&gpu));
    let mut c = Composer::new(gpu);
    let mut f = Frame::default();
    for join in [JoinKind::Fade, JoinKind::Dip, JoinKind::Flash, JoinKind::Burn, JoinKind::Holes, JoinKind::Flare] {
        for seed in [1, 5, 77] {
            for (part, want) in [(0.0, [200, 30, 20]), (1.0, [20, 40, 190])] {
                let t = c.draw(SIZE, Some(&lay(&a, &look)), Some(&lay(&b, &look)), (join, part, seed)).unwrap();
                c.read(&t, &mut f).unwrap();
                for (x, y) in [(3, 3), (80, 45), (156, 86), (3, 86), (156, 3)] {
                    assert!(close(at(&f, x, y), want), "{join:?} {seed} at {part}: {:?}", at(&f, x, y));
                }
            }
            // On the way it is neither.
            let t = c.draw(SIZE, Some(&lay(&a, &look)), Some(&lay(&b, &look)), (join, 0.5, seed)).unwrap();
            c.read(&t, &mut f).unwrap();
            let still = (0..160 * 90)
                .filter(|i| {
                    close(at(&f, i % 160, i / 160), [200, 30, 20]) || close(at(&f, i % 160, i / 160), [20, 40, 190])
                })
                .count();
            assert!(still < 160 * 90 * 9 / 10, "{join:?} {still}");
        }
    }
    let t = c.draw(SIZE, Some(&lay(&a, &look)), Some(&lay(&b, &look)), (JoinKind::Dip, 0.5, 1)).unwrap();
    c.read(&t, &mut f).unwrap();
    assert!(close(at(&f, 80, 45), [0, 0, 0]));
    let t = c.draw(SIZE, Some(&lay(&a, &look)), Some(&lay(&b, &look)), (JoinKind::Flash, 0.5, 1)).unwrap();
    c.read(&t, &mut f).unwrap();
    assert!(close(at(&f, 80, 45), [255, 255, 255]));
}

#[test]
fn out_of_the_dark_and_back() {
    let gpu = Gpu::new().unwrap();
    let (a, look) = (two(&gpu, GREY, GREY), plain(&gpu));
    let mut c = Composer::new(gpu);
    let mut f = Frame::default();
    let mut light = |first: bool, join, part| {
        let l = lay(&a, &look);
        let (x, y) = if first { (Some(&l), None) } else { (None, Some(&l)) };
        let t = c.draw(SIZE, x, y, (join, part, 1)).unwrap();
        c.read(&t, &mut f).unwrap();
        at(&f, 80, 45)[1]
    };
    assert!(light(false, JoinKind::Fade, 0.0) < 3 && light(false, JoinKind::Fade, 1.0).abs_diff(120) < 4);
    assert!(light(true, JoinKind::Dip, 0.0).abs_diff(120) < 4 && light(true, JoinKind::Dip, 1.0) < 3);
    assert!(light(false, JoinKind::Flash, 0.0) > 252 && light(true, JoinKind::Flash, 1.0) > 252);
}

#[test]
fn a_picture_of_another_shape_is_cut_or_whole() {
    let gpu = Gpu::new().unwrap();
    let (s, look) = (two(&gpu, RED, BLUE), plain(&gpu));
    let mut c = Composer::new(gpu);
    let mut f = Frame::default();
    let tall = (90, 160);
    // The left end of a film that lies, in a frame that stands.
    let p = Piece { places: vec![yfcm_core::cut::Place { x: 0.0, ..Default::default() }], ..Piece::default() };
    let crop = p.crop(0.0, (160.0, 90.0), 90.0 / 160.0);
    let t = c.draw(tall, Some(&Lay { crop, ..lay(&s, &look) }), None, (JoinKind::Cut, 0.0, 1)).unwrap();
    c.read(&t, &mut f).unwrap();
    assert!(close(at(&f, 5, 80), [200, 30, 20]) && close(at(&f, 85, 80), [200, 30, 20]));
    // All of it, with a soft and darker copy above and below.
    let crop = Piece::default().crop(0.0, (160.0, 90.0), 90.0 / 160.0);
    let t = c.draw(tall, Some(&Lay { crop, whole: true, ..lay(&s, &look) }), None, (JoinKind::Cut, 0.0, 1)).unwrap();
    c.read(&t, &mut f).unwrap();
    assert!(close(at(&f, 5, 80), [200, 30, 20]) && close(at(&f, 85, 80), [20, 40, 190]));
    let above = at(&f, 3, 10);
    assert!(above[0] > 60 && above[0] < 150, "{above:?}");
}

#[test]
fn a_gate_that_shakes_moves_the_picture_and_only_it() {
    let gpu = Gpu::new().unwrap();
    let (s, look) = (two(&gpu, RED, BLUE), plain(&gpu));
    let mut c = Composer::new(gpu);
    let mut f = Frame::default();
    let moved = yfcm_core::parts::Moved { shift: [0.2, 0.0], ..yfcm_core::parts::Moved::STILL };
    for (moved, dark) in [(Some(moved), true), (None, false), (Some(yfcm_core::parts::Moved::STILL), false)] {
        let t = c.draw(SIZE, Some(&Lay { moved, ..lay(&s, &look) }), None, (JoinKind::Cut, 0.0, 1)).unwrap();
        c.read(&t, &mut f).unwrap();
        assert_eq!(at(&f, 10, 45)[0] < 20, dark);
        assert_eq!(at(&f, 95, 45)[0] > 110, dark);
    }
    let mut g = yfcm_engine::Grab::default();
    let t = c.draw(SIZE, Some(&lay(&s, &look)), None, (JoinKind::Cut, 0.0, 1)).unwrap();
    let view = t.create_view(&Default::default());
    yfcm_engine::Files::new(&c.gpu()).grab(&view, SIZE, yfcm_engine::FileMix::Photo, &mut g).unwrap();
    assert_eq!((g.wide, g.high, g.y.len(), g.c.len()), (160, 90, 14_400, 7_200));
    assert!(g.c[1] > 170 && g.c[158] > 160);
}

#[test]
fn a_camera_looks_the_same_as_on_a_photo() {
    let gpu = Gpu::new().unwrap();
    let cameras = common::cameras();
    let mut r = Recipe::of(cameras.iter().find(|c| c.id == "ember").unwrap(), 7);
    r.p = r.p.quiet();
    let look = Look::of(&gpu, &r);
    let s = common::source(&yfcm_engine::Engine::with(gpu.clone()), "day");
    let mut c = Composer::new(gpu.clone());
    let crop = Piece::default().crop(0.0, (s.size.0 as f32, s.size.1 as f32), 16.0 / 9.0);
    let l =
        Lay { source: &s, look: &look, quarters: 0, mirror: false, crop, whole: false, seed: 7, frame: 0, moved: None };
    let mut f = Frame::default();
    let t = c.draw(SIZE, Some(&l), None, (JoinKind::Cut, 0.0, 1)).unwrap();
    c.read(&t, &mut f).unwrap();
    let mut shot = yfcm_engine::Shot::new(SIZE.0, SIZE.1, 7);
    shot.view = yfcm_engine::View::middle((s.size.0 as f32, s.size.1 as f32), 16.0 / 9.0);
    shot.negative = yfcm_engine::Negative::new(yfcm_engine::View::WHOLE, (s.size.0 as f32, s.size.1 as f32));
    let p = yfcm_engine::Engine::with(gpu).develop(&s, &look, &shot).unwrap();
    let far: f32 = (0..160 * 90)
        .map(|i| (f32::from(at(&f, i % 160, i / 160)[0]) / 255.0 - p.at(i % 160, i / 160)[0]).abs())
        .sum::<f32>()
        / (160.0 * 90.0);
    assert!(far < 0.006, "{far}");
}

/// Writes the joins as pictures, to be looked at: `YFCM_LOOK=/tmp/joins cargo test ... joins_to_look_at`.
#[test]
fn joins_to_look_at() {
    let Ok(to) = std::env::var("YFCM_LOOK") else { return };
    let gpu = Gpu::new().unwrap();
    let e = yfcm_engine::Engine::with(gpu.clone());
    let cameras = common::cameras();
    let look = Look::of(&gpu, &Recipe::of(cameras.iter().find(|c| c.id == "marigold").unwrap(), 7));
    let (a, b) = (common::source(&e, "day"), common::source(&e, "sea"));
    let mut c = Composer::new(gpu);
    std::fs::create_dir_all(&to).unwrap();
    let mut f = Frame::default();
    let size = (320, 180);
    let mut all = vec![0u8; 320 * 5 * 180 * 4 * 4];
    for (row, join) in [JoinKind::Burn, JoinKind::Holes, JoinKind::Flare, JoinKind::Fade].into_iter().enumerate() {
        for col in 0..5 {
            let crop = |s: &Source| Piece::default().crop(0.0, (s.size.0 as f32, s.size.1 as f32), 16.0 / 9.0);
            let (x, y) = (Lay { crop: crop(&a), ..lay(&a, &look) }, Lay { crop: crop(&b), ..lay(&b, &look) });
            let t = c.draw(size, Some(&x), Some(&y), (join, [0.15, 0.35, 0.5, 0.65, 0.85][col], 3)).unwrap();
            c.read(&t, &mut f).unwrap();
            for (y, line) in f.rgba.as_chunks::<{ 320 * 4 }>().0.iter().enumerate() {
                let at = ((row * 180 + y) * 320 * 5 + col * 320) * 4;
                all[at..at + 320 * 4].copy_from_slice(line);
            }
        }
    }
    let p = yfcm_engine::Picture { wide: 1600, high: 720, pixels: yfcm_engine::Pixels::Eight(all) };
    let data = yfcm_engine::jpeg(&p, 90, &yfcm_core::Exif::default()).unwrap();
    std::fs::write(format!("{to}/joins.jpg"), data).unwrap();
}
