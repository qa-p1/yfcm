//! One recipe for each effect and frame, for the tests and for looking at them.
#![allow(dead_code)]
use serde_json::{Value, json};

pub fn all(group: &str) -> Vec<(&'static str, Value)> {
    match group {
        "glass" => glass(),
        "texture" => texture(),
        "stamp" => stamp(),
        "frame" => frame(),
        "sticker" => sticker(),
        _ => [glass(), texture(), stamp(), frame()].concat(),
    }
}

fn glass() -> Vec<(&'static str, Value)> {
    let g = |v: Value| json!({ "glass": v });
    vec![
        ("plain", json!({})),
        ("fish slight", g(json!({"fish": {"much": 0.25}}))),
        ("fish full", g(json!({"fish": {"much": 1.0}}))),
        ("fish round", g(json!({"fish": {"much": 0.8, "round": true}}))),
        ("star 4", g(json!({"star": {"rays": 4, "long": 0.5}}))),
        ("star 6", g(json!({"star": {"rays": 6, "long": 0.4, "angle": 15}}))),
        ("star 8", g(json!({"star": {"rays": 8, "long": 0.8, "angle": 20, "much": 1.0}}))),
        ("sparkle", g(json!({"sparkle": 0.8}))),
        ("prism double", g(json!({"prism": {"kind": "double", "x": 0.55}}))),
        ("prism rainbow", g(json!({"prism": {"kind": "rainbow", "angle": -25, "much": 0.8}}))),
        ("prism split", g(json!({"prism": {"kind": "split", "angle": -70, "x": 0.55}}))),
        ("prism facets", g(json!({"prism": {"kind": "facets"}}))),
        ("mirrors 3", g(json!({"mirrors": {"count": 3}}))),
        ("mirrors 8", g(json!({"mirrors": {"count": 8, "x": 0.4, "y": 0.45, "angle": 20}}))),
        ("tilt line", g(json!({"tilt": {"kind": "line", "y": 0.6, "wide": 0.08}}))),
        ("tilt circle", g(json!({"tilt": {"kind": "circle", "wide": 0.18, "much": 0.8}}))),
        ("tilt small world", g(json!({"tilt": {"y": 0.6, "wide": 0.06, "angle": 6, "much": 0.9, "small": true}}))),
        ("red glass", g(json!({"colour": {"colour": "#e01b12", "much": 0.9}}))),
        ("yellow glass", g(json!({"colour": {"colour": "#ffcc22", "much": 0.8}}))),
        ("graded blue", g(json!({"graded": {}}))),
        ("graded grey", g(json!({"graded": {"colour": "#303030", "at": 0.5, "edge": 0.3}}))),
        ("polariser", g(json!({"polar": 1.0}))),
        ("swirl", g(json!({"swirl": 0.9}))),
        ("bubbles", g(json!({"bubbles": 0.9}))),
        ("portrait", g(json!({"portrait": 0.7}))),
        ("dream", g(json!({"dream": 0.8}))),
        ("cine", g(json!({"cine": {"ovals": 0.7, "streaks": 0.8}}))),
        ("flash hard", json!({"flash": {"kind": "hard"}})),
        ("flash soft", json!({"flash": {"kind": "soft"}})),
        ("flash screen", json!({"flash": {"kind": "screen"}})),
        ("flash lamp", json!({"flash": {"kind": "lamp"}})),
        ("flash red", json!({"flash": {"kind": "hard", "colour": "red"}})),
        ("flash orange", json!({"flash": {"kind": "hard", "colour": "orange"}})),
        ("flash yellow", json!({"flash": {"kind": "hard", "colour": "yellow"}})),
        ("flash green", json!({"flash": {"kind": "hard", "colour": "green"}})),
        ("flash blue", json!({"flash": {"kind": "hard", "colour": "blue"}})),
        ("flash violet", json!({"flash": {"kind": "hard", "colour": "violet"}})),
        ("flash pink", json!({"flash": {"kind": "hard", "colour": "pink"}})),
        ("flash halves", json!({"flash": {"kind": "hard", "colour": "red", "second": "blue"}})),
    ]
}

fn texture() -> Vec<(&'static str, Value)> {
    let t = |v: Value| json!({ "texture": v });
    vec![
        ("grain fine", t(json!({"grain": {"much": 0.5, "size": 0.1}}))),
        ("grain coarse", t(json!({"grain": {"much": 0.9, "size": 0.8, "colour": 0.0}}))),
        ("grain colour", t(json!({"grain": {"much": 0.7, "size": 0.4, "colour": 1.0}}))),
        ("halation", t(json!({"halation": 0.8}))),
        ("bloom", t(json!({"bloom": 0.8}))),
        ("mist black quarter", t(json!({"mist": {"kind": "black", "step": 0.25}}))),
        ("mist black one", t(json!({"mist": {"kind": "black", "step": 1.0}}))),
        ("mist white", t(json!({"mist": {"kind": "white", "step": 0.5}}))),
        ("mist glow", t(json!({"mist": {"kind": "glow", "step": 0.5}}))),
        ("leak any 1", t(json!({"leaks": {}}))),
        ("leak any 2", t(json!({"leaks": {"much": 0.8}}))),
        ("leak any 3", t(json!({"leaks": {"much": 0.8}}))),
        ("leak left red", t(json!({"leaks": {"place": "left", "colour": "red", "much": 0.9}}))),
        ("leak top pink", t(json!({"leaks": {"place": "top", "colour": "pink", "much": 0.9}}))),
        ("leak corner gold", t(json!({"leaks": {"place": "corner", "colour": "gold", "much": 0.9}}))),
        ("leak across", t(json!({"leaks": {"place": "across", "much": 0.9}}))),
        ("leak blue", t(json!({"leaks": {"place": "right", "colour": "blue", "much": 0.9}}))),
        ("leak rainbow", t(json!({"leaks": {"place": "bottom", "colour": "rainbow", "much": 0.9}}))),
        ("dust", t(json!({"dust": 0.7}))),
        ("hair", t(json!({"hair": 0.8}))),
        ("scratches", t(json!({"scratches": 0.8}))),
        ("edges dark", t(json!({"edges": {"much": 0.7}}))),
        ("edges light round", t(json!({"edges": {"much": -0.8, "round": 1.0}}))),
        ("fade", t(json!({"fade": 0.8}))),
        ("yellow", t(json!({"yellow": 0.9}))),
        ("paper", t(json!({"paper": 1.0}))),
        ("folds", t(json!({"folds": 0.9}))),
        (
            "old print",
            t(json!({"fade": 0.5, "yellow": 0.7, "paper": 0.8, "folds": 0.7, "dust": 0.4, "scratches": 0.2})),
        ),
        ("years 10", t(json!({"years": 10}))),
        ("years 35", t(json!({"years": 35}))),
        ("push 2", t(json!({"push": 2}))),
        ("pull 2", t(json!({"push": -2}))),
        ("digital noise", t(json!({"digital": {"noise": 0.7, "hard": 0.5}}))),
        ("digital blocks", t(json!({"digital": {"blocks": 0.8}}))),
        ("digital lines", t(json!({"digital": {"lines": 0.9, "dead": 0.8}}))),
        ("digital smear", t(json!({"digital": {"smear": 0.9}}))),
        ("tape tracking", t(json!({"tape": {"tracking": 0.8, "run": 0.4}}))),
        ("tape dropouts", t(json!({"tape": {"dropouts": 0.8, "head": 0.9, "run": 0.6}}))),
        ("pixels", t(json!({"pixels": {"across": 160}}))),
        (
            "pixels green",
            t(json!({"pixels": {"across": 200, "palette": ["#0e2a1c", "#2f5f36", "#86a83a", "#d2e06a"]}})),
        ),
        (
            "pixels sixteen",
            t(json!({"pixels": {"across": 260, "palette": ["#101018", "#ffffff", "#8c2e34", "#74c4c0",
            "#8a4696", "#5aa04e", "#3e3a8e", "#d6dc78", "#8f5c2c", "#5a4212", "#c4787c", "#50505a", "#80808a", "#a6e49a",
            "#7a78cc", "#b4b4bc"]}})),
        ),
        (
            "pixels bare",
            t(
                json!({"pixels": {"across": 160, "dots": false, "palette": ["#22203a", "#7a3b69", "#e4695e", "#ffd08a"]}}),
            ),
        ),
    ]
}

fn stamp() -> Vec<(&'static str, Value)> {
    let s = |mut v: Value| {
        v["date"] = json!("2026-12-30T20:14");
        json!({ "stamp": v })
    };
    vec![
        ("orange", s(json!({"style": "orange"}))),
        ("white day", s(json!({"style": "white", "written": "day", "place": "left"}))),
        ("green month", s(json!({"style": "green", "written": "month", "place": "top right"}))),
        ("pink long", s(json!({"style": "pink", "written": "long", "place": "middle"}))),
        ("word", s(json!({"style": "orange", "written": "word", "size": 1.4, "glow": 1.0}))),
        ("time own colour", s(json!({"colour": "#58c8ff", "written": "time", "at": [0.3, 0.3], "size": 2.0}))),
        ("tape", s(json!({"style": "tape"}))),
        ("line", s(json!({"line": {"text": "Sarafa, Indore"}}))),
        (
            "line side",
            json!({"stamp": {"style": "white", "line": {"text": "marigold  ISO 200  1/125  f1.8", "side": "right"}}}),
        ),
    ]
}

fn frame() -> Vec<(&'static str, Value)> {
    let f = |v: Value| json!({ "frame": v });
    let shaped = |v: Value, shape: f64| json!({ "frame": v, "shape": shape });
    let wave: Vec<f32> = (0..40)
        .flat_map(|i| {
            let t = i as f32 / 39.0;
            [0.18 + 0.30 * t, 0.915 + 0.018 * (t * 14.0).sin()]
        })
        .collect();
    vec![
        ("instant square", shaped(json!({"kind": "square"}), 1.0)),
        ("instant mini", shaped(json!({"kind": "mini"}), 0.75)),
        ("instant wide", shaped(json!({"kind": "wide"}), 1.6)),
        (
            "instant classic",
            shaped(json!({"kind": "classic", "words": [{"text": "Mandu, December", "at": [0.5, 0.90]}]}), 1.0),
        ),
        (
            "instant black",
            shaped(
                json!({"kind": "square", "paper": "#17161a", "words": [{"text": "first night", "at": [0.5, 0.9], "ink": "#f4f1ea"}]}),
                1.0,
            ),
        ),
        (
            "instant hearts",
            shaped(json!({"kind": "mini", "paper": "#ffe3ea", "pattern": "hearts", "second": "#f2607d"}), 0.75),
        ),
        (
            "instant confetti",
            shaped(
                json!({"kind": "square", "pattern": "confetti", "strokes": [{"ink": "#2456c4", "points": wave}]}),
                1.0,
            ),
        ),
        ("instant on table", shaped(json!({"kind": "square", "table": "#b9a88f", "hold": "tape"}), 1.0)),
        ("peel", shaped(json!({"kind": "peel"}), 0.8)),
        ("film", f(json!({"kind": "film", "date": "2026-12-30"}))),
        ("film upright", shaped(json!({"kind": "film"}), 0.6667)),
        ("half", shaped(json!({"kind": "half"}), 0.75)),
        ("contact", shaped(json!({"kind": "contact"}), 1.5)),
        ("medium", shaped(json!({"kind": "medium"}), 1.0)),
        ("holes", shaped(json!({"kind": "holes"}), 1.7778)),
        ("gate", f(json!({"kind": "gate"}))),
        ("slide card", shaped(json!({"kind": "slide", "date": "2026-12-30", "note": "Hampta Pass 4"}), 1.5)),
        (
            "slide plastic",
            shaped(
                json!({"kind": "slide", "plastic": true, "date": "2026-12-30", "note": "Goa", "table": "#d8d4cc"}),
                0.6667,
            ),
        ),
        ("border", f(json!({"kind": "border", "wide": 0.08}))),
        ("border round colour", f(json!({"kind": "border", "wide": 0.10, "round": 0.18, "paper": "#e2684a"}))),
        ("border blur", f(json!({"kind": "border", "wide": 0.16, "fill": "blur", "round": 0.06}))),
        ("border own", f(json!({"kind": "border", "wide": 0.10, "fill": "own"}))),
        (
            "border checks",
            f(json!({"kind": "border", "wide": 0.14, "paper": "#f7f0dc", "second": "#d2603f", "pattern": "checks"})),
        ),
        (
            "data",
            f(json!({"kind": "border", "wide": 0.045, "data": {"name": "marigold", "under": "30 December 2026, 20:14",
            "right": "24 mm  f1.8  1/125  ISO 200", "right_under": "Indore"}})),
        ),
        ("print deckle", f(json!({"kind": "print", "edge": "deckle", "table": "#6f5b49"}))),
        ("print corners", f(json!({"kind": "print", "hold": "corners", "table": "#2b2a2e"}))),
        ("print tape", f(json!({"kind": "print", "hold": "tape", "table": "#d9d2c4"}))),
        ("print clip", f(json!({"kind": "print", "hold": "clip", "table": "#c7ccd1", "edge": "plain"}))),
        ("circle", shaped(json!({"kind": "circle"}), 1.0)),
        ("circle black", shaped(json!({"kind": "circle", "paper": "#0d0c0c"}), 1.0)),
        ("plate", shaped(json!({"kind": "plate"}), 0.8)),
        ("grid", shaped(json!({"kind": "grid"}), 1.0)),
        (
            "stickers",
            f(json!({"kind": "none", "stickers": [
            {"name": "heart", "at": [0.14, 0.18]}, {"name": "camera", "at": [0.86, 0.2], "angle": 12},
            {"name": "washi", "at": [0.5, 0.06], "size": 0.3, "angle": -3}, {"name": "postmark", "at": [0.82, 0.8], "size": 0.26},
            {"name": "rainbow", "at": [0.16, 0.8], "size": 0.2}], "words": [{"text": "so good", "at": [0.5, 0.86], "ink": "#ffffff", "size": 0.12, "angle": -6}]})),
        ),
    ]
}

/// The whole set on one page.
fn sticker() -> Vec<(&'static str, Value)> {
    let all: Vec<Value> = (yfcm_engine::STICKERS.iter().enumerate())
        .map(|(i, n)| {
            let (x, y) = ((i % 8) as f32, (i / 8) as f32);
            json!({"name": n, "at": [0.065 + x * 0.124, 0.10 + y * 0.195], "size": 0.112})
        })
        .collect();
    vec![("all stickers", json!({"frame": {"kind": "none", "stickers": all}, "p": {"lo": 60}}))]
}
