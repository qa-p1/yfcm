#![allow(clippy::unwrap_used, clippy::expect_used)]
use yfcm_core::{
    Exif, Flash, Params, RECIPE_VERSION, Recipe, Stamp,
    colour::to_lab,
    parts::{
        DateStamp, FlashLight, Flashed, Frame, Gel, Glass, Grain, Hex, Kind, Leaks, Pixels, Prism, PrismKind, Star,
        Stroke, Texture, Tilt, Tint, When, Written,
    },
};

fn plain() -> Recipe {
    Recipe::read(r#"{"version":1,"camera":"ruby","p":{"con":95},"flash":"hard","seed":5}"#).unwrap()
}

#[test]
fn an_old_recipe_has_none_of_it_and_does_not_grow() {
    let r = plain();
    assert_eq!(r.flash, Flashed::Word(Flash::Hard));
    assert!(r.flash.light().is_none(), "the word of a camera puts no light on an old shot");
    assert!(r.glass.is_none() && r.texture.is_none() && r.stamp.is_none() && r.frame.is_none());
    let said: serde_json::Value = serde_json::from_str(&r.write()).unwrap();
    assert_eq!(said.as_object().unwrap().len(), 5, "{said}");
    assert_eq!(said["version"], RECIPE_VERSION);
}

#[test]
fn every_part_comes_back_the_same() {
    let mut r = plain();
    r.flash = Flashed::Light(FlashLight { colour: Gel::Red, second: Some(Gel::Blue), ..FlashLight::default() });
    r.glass = Some(Glass {
        star: Some(Star { rays: 6, ..Star::default() }),
        prism: Some(Prism { kind: PrismKind::Facets, ..Prism::default() }),
        tilt: Some(Tilt { small: true, ..Tilt::default() }),
        unsqueeze: 1.33,
        ..Glass::default()
    });
    r.texture = Some(Texture {
        grain: Some(Grain::default()),
        leaks: Some(Leaks::default()),
        pixels: Some(Pixels { palette: vec![Hex::BLACK, Hex([1, 2, 3])], ..Pixels::default() }),
        push: -2.0,
        ..Texture::default()
    });
    r.stamp = Some(DateStamp { style: Stamp::Green, written: Written::Word, ..DateStamp::default() });
    r.frame = Some(Frame {
        kind: Kind::Mini,
        strokes: vec![Stroke { points: vec![0.1, 0.2, 0.3, 0.4], ..Stroke::default() }],
        ..Frame::default()
    });
    assert_eq!(Recipe::read(&r.write()).unwrap(), r);
}

#[test]
fn what_a_newer_yfcm_does_another_way_does_not_keep_a_shot_closed() {
    let new = r#"{"version":9,"camera":"ruby","seed":5,"flash":{"kind":"nova"},"glass":{"star":"big"},
        "frame":{"kind":"hologram"},"texture":{"dust":0.5,"smell":3},"stamp":7}"#;
    let r = Recipe::read(new).unwrap();
    assert!(r.flash.light().is_none() && r.glass.is_none() && r.frame.is_none() && r.stamp.is_none());
    assert_eq!(r.texture.unwrap().dust, 0.5);
}

#[test]
fn a_date_is_written_in_six_ways() {
    let w = When::try_from("2026-03-07T09:05:59".to_owned()).unwrap();
    let all = [Written::Year, Written::Day, Written::Month, Written::Long, Written::Word, Written::Time];
    let said = all.map(|k| k.say(w));
    assert_eq!(said, ["'26  3  7", " 7  3 '26", " 3  7 '26", "07.03.2026", "MAR  7 2026", " 7  9:05"]);
    assert_eq!(String::from(w), "2026-03-07T09:05");
    for wrong in ["", "2026-13-01", "2026-00-01", "2026-01-32", "yesterday", "2026-01-01T25:00"] {
        assert!(When::try_from(wrong.to_owned()).is_err(), "{wrong}");
    }
}

#[test]
fn colours_are_read_and_written() {
    assert_eq!(Hex::read("#ff8000"), Some(Hex([255, 128, 0])));
    for wrong in ["ff8000", "#ff80", "#gg0000", "#é000"] {
        assert_eq!(Hex::read(wrong), None, "{wrong}");
    }
}

#[test]
fn a_texture_that_does_nothing_changes_no_number() {
    let p = Params { grain: 30.0, dust: 4.0, ..Params::default() };
    assert_eq!(Texture::default().on(&p), p);
    assert!(Texture::default().tone(None, [0.5; 2]).is_none() && Texture::default().grain().is_none());
}

#[test]
fn time_and_the_developer_do_what_they_do_to_film() {
    let at = |t: Texture, v: f32| to_lab(t.tone(None, [0.4, 0.5]).unwrap()([v; 3]));
    let old = Texture { years: 30.0, ..Texture::default() };
    // Old film has no black and no white any more, and a colour in the dark.
    let (dark, light) = (at(old.clone(), 0.0), at(old.clone(), 1.0));
    assert!(dark[0] > 0.08 && light[0] < 0.99 && dark[1].hypot(dark[2]) > 0.02, "{dark:?} {light:?}");
    assert!(old.grain().unwrap().much > 0.1);
    // Pushed film is steeper.
    let push = Texture { push: 2.0, ..Texture::default() };
    assert!(at(push.clone(), 0.2)[0] < to_lab([0.2; 3])[0] && at(push.clone(), 0.85)[0] > to_lab([0.85; 3])[0]);
    assert!(push.on(&Params::default()).ev > 1.1 && push.grain().unwrap().much > 0.2);
    let pull = Texture { push: -2.0, ..Texture::default() };
    assert!(pull.on(&Params::default()).ev < -1.1 && pull.grain().is_none());
    // Fade lifts black, yellow changes white and leaves black alone.
    assert!(at(Texture { fade: 1.0, ..Texture::default() }, 0.0)[0] > 0.15);
    let yellow = Texture { yellow: 1.0, ..Texture::default() };
    assert!(at(yellow.clone(), 1.0)[2] > 0.04 && at(yellow, 0.0)[2].abs() < 0.01);
}

#[test]
fn coloured_glass_lets_its_own_colour_through() {
    let red = Tint { colour: Hex([230, 30, 20]), much: 1.0 }.light();
    assert!(red[0] > 1.0 && red[1] < 0.6 && red[2] < 0.6, "{red:?}");
    let none = Tint { much: 0.0, ..Tint::default() }.light();
    assert!(none.iter().all(|v| (v - 1.0).abs() < 1e-5));
}

#[test]
fn the_data_of_a_photo_come_into_the_words_that_ask_for_them() {
    let facts = Exif {
        taken: Some("2026:12:30 20:14:09".into()),
        iso: Some(200),
        shutter: Some(1.0 / 125.0),
        aperture: Some(1.78),
        focal35: Some(24),
        ..Exif::default()
    };
    assert_eq!(facts.light(), "24 mm  f1.8  1/125  ISO 200");
    let long = Exif { shutter: Some(2.0), ..Exif::default() };
    assert_eq!((long.light().as_str(), Exif::default().light().as_str()), ("2 s", ""));
    let more = r#"{"version":2,"camera":"ruby","seed":5,"stamp":{"line":{"text":"Goa","facts":true}},
        "frame":{"kind":"border","data":{"name":"ruby","facts":true}}}"#;
    let mut r = Recipe::read(more).unwrap();
    r.told(&facts);
    let d = r.frame.clone().unwrap().data.unwrap();
    assert_eq!((d.right.as_str(), d.under.as_str()), ("24 mm  f1.8  1/125  ISO 200", "30.12.2026 20:14"));
    let line = |r: &Recipe| r.stamp.clone().unwrap().line.unwrap().text;
    assert_eq!(line(&r), "Goa  24 mm  f1.8  1/125  ISO 200");
    r.told(&facts);
    assert_eq!(line(&r), "Goa  24 mm  f1.8  1/125  ISO 200");
}

#[test]
fn a_second_camera_is_optional_and_kept() {
    let mut r = plain();
    assert!(!r.write().contains("second"));
    r = Recipe::read(r#"{"version":2,"camera":"ruby","seed":1,"second":{"camera":"ink","p":{"mono":1,"px":640}}}"#)
        .unwrap();
    let s = r.second.clone().unwrap();
    assert_eq!((s.camera.as_str(), s.mix, s.strength, s.p.px), ("ink", 0.5, 1.0, 640.0));
    assert_eq!(Recipe::read(&r.write()).unwrap(), r);
    // One that nobody can read is not there, and the shot still opens.
    let odd = Recipe::read(r#"{"version":9,"camera":"ruby","seed":1,"second":"another"}"#).unwrap();
    assert!(odd.second.is_none());
}

#[test]
fn numbers_between_two_cameras() {
    let film = Params { grain: 40.0, red: [10.0, 0.0], ..Default::default() };
    let phone = Params { px: 640.0, pal: 5.0, hard: 1.0, sat: 60.0, ..Default::default() };
    assert_eq!(film.between(&phone, 0.0), film);
    assert_eq!(film.between(&phone, 1.0), phone);
    let half = film.between(&phone, 0.5);
    assert_eq!((half.grain, half.sat, half.red, half.hard), (20.0, 80.0, [5.0, 0.0], 1.0));
    assert!((1500.0..1700.0).contains(&half.px), "{}", half.px);
    assert!((14.0..17.0).contains(&half.pal), "{}", half.pal);
}
