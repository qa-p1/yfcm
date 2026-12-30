//! The numbers of `reference/engine.py` and `reference/steal.py`, written by `reference/golden.py`.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use std::collections::BTreeMap;

use serde::Deserialize;
use yfcm_core::{Camera, Table, cameras, colour, look::steal};

#[derive(Deserialize)]
struct Colours {
    at: Vec<f32>,
    looks: BTreeMap<String, Vec<f32>>,
    light: Vec<f32>,
    film: Vec<f32>,
}
#[derive(Deserialize)]
struct Steals {
    at: Vec<f32>,
    looks: BTreeMap<String, Vec<f32>>,
}

fn three(v: &[f32]) -> Vec<[f32; 3]> {
    v.as_chunks::<3>().0.to_vec()
}
fn all() -> Vec<Camera> {
    cameras(include_str!("../../../assets/cameras.jsonl")).unwrap()
}
fn far(a: [f32; 3], b: [f32; 3]) -> f32 {
    (0..3).map(|i| (a[i] - b[i]).abs()).fold(0.0, f32::max)
}

#[test]
fn every_camera_gives_the_colours_of_the_reference() {
    let g: Colours = serde_json::from_str(include_str!("golden/colour.json")).unwrap();
    let at = three(&g.at);
    let cams = all();
    assert_eq!(cams.len(), 88);
    for c in &cams {
        for (p, want) in at.iter().zip(three(&g.looks[&c.id])) {
            let got = colour::look(*p, &c.p);
            assert!(far(got, want) < 0.002, "{} at {p:?}: {got:?} instead of {want:?}", c.id);
        }
    }
}

#[test]
fn light_becomes_screen_like_the_reference() {
    let g: Colours = serde_json::from_str(include_str!("golden/colour.json")).unwrap();
    for (x, want) in g.light.iter().zip(&g.film) {
        assert!((colour::film(*x) - want).abs() < 1e-4);
    }
}

#[test]
fn a_table_is_close_to_what_it_was_made_from() {
    let g: Colours = serde_json::from_str(include_str!("golden/colour.json")).unwrap();
    let at = three(&g.at);
    for c in &all() {
        let t = Table::of(33, |p| colour::look(p, &c.p));
        let sum: f32 = at.iter().map(|p| far(t.at(*p), colour::look(*p, &c.p))).sum();
        assert!(sum / (at.len() as f32) < 0.01, "{}: {}", c.id, sum / at.len() as f32);
    }
}

#[test]
fn stolen_looks_are_those_of_the_reference() {
    let g: Steals = serde_json::from_str(include_str!("golden/steal.json")).unwrap();
    let day = include_bytes!("golden/day.rgb").as_slice();
    let sea = include_bytes!("golden/sea.rgb").as_slice();
    let night = include_bytes!("golden/night.rgb").as_slice();
    let photo =
        |b: &[u8]| -> Vec<[f32; 3]> { b.as_chunks::<3>().0.iter().map(|c| c.map(|v| f32::from(v) / 255.0)).collect() };
    let everything: Vec<_> = [day, sea, night].iter().flat_map(|b| photo(b)).collect();
    for (name, pixels) in [("day", photo(day)), ("sea", photo(sea)), ("night", photo(night)), ("all", everything)] {
        let look = steal(&pixels).unwrap();
        for (p, want) in three(&g.at).into_iter().zip(three(&g.looks[name])) {
            let got = look.at(p);
            assert!(far(got, want) < 0.004, "{name} at {p:?}: {got:?} instead of {want:?}");
        }
    }
}
