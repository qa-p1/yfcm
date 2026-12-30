//! The part `layers` of a recipe.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use yfcm_core::{
    RECIPE_VERSION, Recipe,
    parts::{Join, Layers, Place, Way},
};

fn read(more: &str) -> Recipe {
    Recipe::read(&format!(r#"{{"version":2,"camera":"ruby","seed":5{more}}}"#)).unwrap()
}

#[test]
fn an_old_recipe_has_no_layers_and_says_nothing_of_them() {
    let r = read("");
    assert_eq!((r.version, r.layers.is_none()), (RECIPE_VERSION, true));
    assert!(!r.write().contains("layers"));
}

#[test]
fn layers_are_read_with_the_usual_numbers() {
    let r = read(r#","layers":{"pictures":[{"file":"2.jpg","turn":12,"much":0.5},{"file":"shots/x/original.jpg"}]}"#);
    let l = r.layers.clone().unwrap();
    assert_eq!((l.kind, l.way, l.own), (Join::Mix, Way::Film, Place::default()));
    assert_eq!(l.pictures[0].place, Place { turn: 12.0, much: 0.5, ..Place::default() });
    assert_eq!(l.pictures[1].place, Place::default());
    assert!(l.works() && l.joins());
    assert_eq!(Recipe::read(&r.write()).unwrap(), r);
    // What is as usual is not written.
    assert!(!r.write().contains("size") && !r.write().contains("way"));
}

#[test]
fn layers_without_pictures_do_nothing() {
    assert!(!Layers::default().works());
    let l = Layers { kind: Join::Places, pictures: vec![Default::default()], ..Layers::default() };
    assert!(l.works() && !l.joins());
}

#[test]
fn a_double_exposure_ends_with_nine() {
    let l = Layers { pictures: vec![Default::default(); 20], ..Layers::default() };
    assert_eq!(l.held().len(), 8);
    assert_eq!(Layers { kind: Join::Wide, ..l }.held().len(), 20);
}

#[test]
fn layers_of_a_newer_yfcm_count_as_not_there() {
    assert!(read(r#","layers":{"kind":"holo"}"#).layers.is_none());
}
