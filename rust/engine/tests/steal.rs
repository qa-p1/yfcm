//! Stealing a look and getting it back: from a picture that a known camera made, and from tables.
#![allow(clippy::unwrap_used, clippy::expect_used)]
mod common;
use yfcm_core::{Params, Recipe, Traits, look, measure, write_cube};
use yfcm_engine::{Engine, Look, Picture, Shot, Source};

fn plain(p: Params) -> Recipe {
    let mut r = Recipe::of(&common::cameras()[0], 5);
    r.p = p;
    r
}
fn make(e: &mut Engine, s: &Source, r: &Recipe, size: (u32, u32)) -> Picture {
    let l = Look::of(&e.gpu, r);
    e.develop(s, &l, &Shot::new(size.0, size.1, 5)).unwrap()
}
fn pixels(p: &Picture) -> Vec<[f32; 3]> {
    (0..p.wide * p.high).map(|i| p.at(i % p.wide, i / p.wide)).collect()
}
fn mean_far(a: &Picture, b: &Picture) -> f32 {
    let (a, b) = (pixels(a), pixels(b));
    let lab = yfcm_core::colour::to_lab;
    a.iter()
        .zip(&b)
        .map(|(p, q)| {
            let (p, q) = (lab(*p), lab(*q));
            (0..3).map(|k| (p[k] - q[k]).powi(2)).sum::<f32>().sqrt()
        })
        .sum::<f32>()
        / a.len() as f32
}

#[test]
fn a_stolen_look_brings_a_picture_near_to_the_one_it_came_from() {
    let mut e = Engine::new().unwrap();
    let scenes = ["day", "sea"].map(|s| common::source(&e, s));
    let clean = |e: &mut Engine, s: &Source| make(e, s, &plain(Params::default()), (200, 150));
    for id in ["marigold", "neon", "plum", "cross", "drain", "cream", "noir", "tape89", "expired"] {
        let Some(c) = common::cameras().into_iter().find(|c| c.id == id) else { continue };
        let graded = plain(Params { px: 0.0, soft: 0.0, fish: 0.0, ..c.p.quiet() });
        // The look is taken from the one scene and put onto the other one.
        let photo = make(&mut e, &scenes[0], &graded, (200, 150));
        let mut stolen = plain(Params::default());
        stolen.look = look::steal(&pixels(&photo));
        assert!(stolen.look.is_some());
        let (want, got) =
            (make(&mut e, &scenes[1], &graded, (200, 150)), make(&mut e, &scenes[1], &stolen, (200, 150)));
        let own = make(&mut e, &scenes[0], &stolen, (200, 150));
        let (a, b) = (clean(&mut e, &scenes[0]), clean(&mut e, &scenes[1]));
        let (same, was) = (mean_far(&own, &photo), mean_far(&a, &photo));
        let (other, other_was) = (mean_far(&got, &want), mean_far(&b, &want));
        // A soft look is within what one scene can tell. A strong one must come clearly nearer.
        assert!(same < 0.10 && other < 0.115, "{id}: {same} {other}");
        if was > 0.10 {
            assert!(same < 0.72 * was && other < 0.80 * other_was, "{id}: {same} of {was}, {other} of {other_was}");
        }
    }
}

#[test]
fn grain_glow_and_edges_are_found_again() {
    let mut e = Engine::new().unwrap();
    let day = common::source(&e, "day");
    let night = common::source(&e, "night");
    let mut of = |s: &Source, p: Params, size: (u32, u32)| {
        let p = make(&mut e, s, &plain(p), size);
        measure(p.wide as usize, &pixels(&p))
    };
    let none = of(&day, Params::default(), (1600, 1200));
    assert!(none.grain < 6.0 && none.vig < 12.0 && none.glow < 8.0, "{none:?}");
    for much in [30.0, 60.0] {
        for size in [(1600, 1200), (2800, 2100)] {
            let t = of(&day, Params { grain: much, gs: 14.0, ..Params::default() }, size);
            assert!((t.grain - much).abs() < much * 0.2, "{much} at {size:?}: {t:?}");
            assert!((t.gs - 14.0).abs() < 3.0, "{size:?}: {t:?}");
        }
    }
    let t = of(&day, Params { vig: 60.0, ..Params::default() }, (1600, 1200));
    assert!((t.vig - 60.0).abs() < 25.0 && t.vig > none.vig + 25.0, "{t:?}");
    let dark = of(&night, Params::default(), (1600, 1200));
    let t = of(&night, Params { glow: 70.0, ..Params::default() }, (1600, 1200));
    assert!(t.glow > dark.glow + 10.0, "{t:?} {dark:?}");
    // Put into a camera, they are its numbers.
    let mut p = Params::default();
    Traits { grain: 31.26, gs: 14.0, ..Traits::default() }.put(&mut p);
    assert_eq!((p.grain, p.gs, p.vig), (31.3, 14.0, 0.0));
}

#[test]
fn a_table_from_a_file_is_a_camera() {
    let mut e = Engine::new().unwrap();
    let s = common::source(&e, "day");
    let home = std::env::temp_dir().join(format!("yfcm-tables-{}", std::process::id()));
    std::fs::create_dir_all(home.join("tables")).unwrap();
    let camera = common::cameras().into_iter().find(|c| c.id == "plum").unwrap();
    let own = plain(Params { px: 0.0, ..camera.p.quiet() });
    let want = make(&mut e, &s, &own, (240, 180));
    for size in [17, 33, 65] {
        let table = yfcm_core::Table::of(size, |c| yfcm_core::colour::look(c, &own.p));
        std::fs::write(home.join(format!("tables/{size}.cube")), write_cube("plum", &table)).unwrap();
        // Everything but the colours comes from the numbers.
        let mut r = own.clone();
        r.table = Some(format!("tables/{size}.cube"));
        let l = Look::at_home(&e.gpu, &r, &home);
        let got = e.develop(&s, &l, &Shot::new(240, 180, 5)).unwrap();
        assert!(mean_far(&got, &want) < 0.004, "{size}: {}", mean_far(&got, &want));
    }
    let mut gone = own.clone();
    gone.table = Some("tables/no.cube".into());
    let l = Look::at_home(&e.gpu, &gone, &home);
    assert_eq!(e.develop(&s, &l, &Shot::new(240, 180, 5)).unwrap(), want, "a table that is gone leaves the numbers");
    std::fs::remove_dir_all(&home).unwrap();
}
