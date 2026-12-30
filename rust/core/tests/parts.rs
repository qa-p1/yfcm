#![allow(clippy::unwrap_used, clippy::expect_used)]
use yfcm_core::{
    Aspect, CubeError, Flash, Mode, Params, RECIPE_VERSION, Recipe, Stamp, Table, cameras, look::steal, read_cube,
    write_cube,
};

const LINES: &str = include_str!("../../../assets/cameras.jsonl");

#[test]
fn every_line_says_what_it_said_after_reading_and_writing() {
    for (line, camera) in LINES.lines().zip(cameras(LINES).unwrap()) {
        let mut want: serde_json::Value = serde_json::from_str(line).unwrap();
        let mut got = serde_json::to_value(&camera).unwrap();
        fn floats(v: &mut serde_json::Value) {
            match v {
                serde_json::Value::Number(n) => *v = ((n.as_f64().unwrap() * 1e4).round() / 1e4).into(),
                serde_json::Value::Array(a) => a.iter_mut().for_each(floats),
                serde_json::Value::Object(o) => o.values_mut().for_each(floats),
                _ => {}
            }
        }
        // What does nothing is not written again.
        let p = want["p"].as_object_mut().unwrap();
        for zero in ["ev", "con", "lo", "temp", "split", "ca"] {
            if p.get(zero).is_some_and(|v| v.as_f64() == Some(0.0)) {
                p.remove(zero);
            }
        }
        for (key, usual) in [("gs", 12.0), ("sat", 100.0), ("hi", 100.0)] {
            if p.get(key).is_some_and(|v| v.as_f64() == Some(usual)) {
                p.remove(key);
            }
        }
        for v in [&mut want, &mut got] {
            floats(v);
        }
        assert_eq!(want, got, "{}", camera.id);
    }
}

#[test]
fn what_is_special_about_a_camera_is_read() {
    let all = cameras(LINES).unwrap();
    let one = |id: &str| all.iter().find(|c| c.id == id).unwrap();
    assert_eq!(one("ruby").flash, Flash::Hard);
    assert_eq!(one("tape89").stamp, Some(Stamp::Tape));
    assert_eq!(one("sampler").mode, Some(Mode::FourInOne));
    assert_eq!(one("half").aspect, Some(Aspect { wide: 3.0, high: 4.0, count: 2 }));
    assert!((one("matinee").aspect.unwrap().ratio() - 2.39).abs() < 1e-6);
    assert_eq!(one("reel8").fps, Some(18.0));
    assert_eq!(one("frost").p.con, 60.0);
    assert_eq!(one("frost").p.gs, 12.0);
}

#[test]
fn a_wrong_line_is_named() {
    assert!(cameras("\n{\"id\":3}").unwrap_err().starts_with("line 2:"));
    assert!(Aspect::try_from("wide".to_owned()).is_err());
    assert!(Aspect::try_from("0:1".to_owned()).is_err());
}

#[test]
fn a_recipe_comes_back_the_same() {
    let ruby = cameras(LINES).unwrap().remove(0);
    let mut r = Recipe::of(&ruby, 77);
    let pixels: Vec<_> = (0..400).map(|i| [i as f32 / 400.0, (i % 7) as f32 / 7.0, 0.3]).collect();
    r.look = steal(&pixels);
    r.strength = 0.4;
    assert_eq!(Recipe::read(&r.write()).unwrap(), r);
}

#[test]
fn the_first_recipe_ever_written_still_opens() {
    let old = r#"{"version":1,"camera":"ruby","p":{"con":95},"seed":5}"#;
    let r = Recipe::read(old).unwrap();
    assert_eq!((r.camera.as_str(), r.seed, r.p.con, r.p.sat, r.strength), ("ruby", 5, 95.0, 100.0, 1.0));
}

#[test]
fn a_recipe_of_a_newer_yfcm_loses_nothing() {
    let new = r#"{"version":9,"camera":"ruby","seed":5,"smell":{"of":"film"}}"#;
    let r = Recipe::read(new).unwrap();
    assert!(r.version > RECIPE_VERSION);
    assert!(r.write().contains("\"smell\""));
    assert!(Recipe::read("not a recipe").is_err());
}

#[test]
fn a_cube_file_comes_back_the_same() {
    let t = Table::of(17, |c| [c[0] * 0.5, c[1], 1.0 - c[2]]);
    let (title, back) = read_cube(&write_cube("my \"look\"", &t)).unwrap();
    assert_eq!(title.as_deref(), Some("my look"));
    assert_eq!(back.size(), 17);
    assert!(t.cells().iter().flatten().zip(back.cells().iter().flatten()).all(|(a, b)| (a - b).abs() < 1e-5));
}

#[test]
fn red_runs_fastest_in_a_cube_file() {
    let text = "# comment\nLUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n";
    let (_, t) = read_cube(text).unwrap();
    for c in [[0.2, 0.5, 0.9], [1.0, 0.0, 0.3]] {
        let got = t.at(c);
        assert!((0..3).all(|i| (got[i] - c[i]).abs() < 1e-6));
    }
}

#[test]
fn a_flat_table_and_another_range_are_understood() {
    let (_, t) = read_cube("LUT_1D_SIZE 3\n0 0 0\n0.25 0.25 0.25\n1 1 1").unwrap();
    assert!((t.at([0.5, 0.0, 1.0])[0] - 0.25).abs() < 1e-3);
    let (_, t) = read_cube(&format!("DOMAIN_MAX 2 2 2\n{}", write_cube("", &Table::plain(33)))).unwrap();
    assert!((t.at([1.0, 1.0, 1.0])[0] - 0.5).abs() < 1e-5);
}

#[test]
fn a_broken_cube_file_says_what_is_wrong() {
    assert_eq!(read_cube("0 0 0").unwrap_err(), CubeError::Size);
    assert_eq!(read_cube("LUT_3D_SIZE 400").unwrap_err(), CubeError::Size);
    assert_eq!(read_cube("LUT_3D_SIZE 2\n0 0 0").unwrap_err(), CubeError::Count { want: 8, have: 1 });
    assert_eq!(read_cube("LUT_3D_SIZE 2\n0 0").unwrap_err(), CubeError::Line(2));
    assert_eq!(read_cube("LUT_3D_SIZE 2\n0 0 nan").unwrap_err(), CubeError::Line(2));
}

#[test]
fn tables_can_be_joined_and_mixed() {
    let half = Table::of(33, |c| c.map(|v| v * 0.5));
    let turn = Table::of(17, |c| c.map(|v| 1.0 - v));
    assert!((half.then(&turn).at([1.0; 3])[0] - 0.5).abs() < 1e-5);
    assert!((Table::plain(33).mix(&half, 0.5).at([1.0; 3])[0] - 0.75).abs() < 1e-5);
}

#[test]
fn a_look_fits_into_a_qr_code_and_too_few_pixels_give_none() {
    let pixels: Vec<_> = (0..400).map(|i| [i as f32 / 400.0, (i % 7) as f32 / 7.0, 0.3]).collect();
    let look = steal(&pixels).unwrap();
    assert!(look.tone.windows(2).all(|w| w[1] > w[0]), "the tones must rise");
    assert_eq!(look.tone.len() + look.parts.len() * 6, 67);
    assert!(steal(&pixels[..10]).is_none());
    // One colour everywhere must not break anything.
    let flat = steal(&[[0.5; 3]; 100]).unwrap();
    assert!(flat.at([0.2, 0.5, 0.8]).iter().all(|v| v.is_finite()));
}

#[test]
fn quiet_takes_only_what_is_thrown_like_dice() {
    let p = Params { grain: 50.0, dust: 3.0, con: 40.0, ..Params::default() };
    assert_eq!(p.quiet(), Params { con: 40.0, ..Params::default() });
}
