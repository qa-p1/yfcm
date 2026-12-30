//! All 88 cameras on three scenes, against `reference/engine.py`.
#![allow(clippy::unwrap_used, clippy::expect_used)]
mod common;
use std::process::Command;

use yfcm_core::Recipe;
use yfcm_engine::{Engine, Look, Picture, Shot};

fn between(p: &Picture, x: f32, y: f32) -> [f32; 3] {
    let (x, y) = (x.clamp(0.0, 478.999), y.clamp(0.0, 358.999));
    let (a, b) = (x as u32, y as u32);
    let (s, t) = (x - a as f32, y - b as f32);
    let [p00, p10, p01, p11] = [p.at(a, b), p.at(a + 1, b), p.at(a, b + 1), p.at(a + 1, b + 1)];
    [0, 1, 2].map(|c| (p00[c] * (1.0 - s) + p10[c] * s) * (1.0 - t) + (p01[c] * (1.0 - s) + p11[c] * s) * t)
}

#[test]
fn every_camera_looks_like_the_reference() {
    let folder = common::root().join("rust/target/reference");
    if !folder.join("night-watch.rgb").exists() {
        let python = std::env::var("YFCM_PYTHON").unwrap_or_else(|_| "python3".into());
        let done = Command::new(python).arg(common::root().join("reference/render.py")).arg(&folder).status().unwrap();
        assert!(done.success(), "the reference needs python with numpy and scipy, see reference/render.py");
    }
    let mut e = Engine::new().unwrap();
    let mut far: Vec<(f32, String)> = Vec::new();
    for scene in ["day", "sea", "night"] {
        let source = common::source(&e, scene);
        for camera in common::cameras() {
            let mut recipe = Recipe::of(&camera, 1);
            recipe.p = recipe.p.quiet();
            let look = Look::of(&e.gpu, &recipe);
            let got = e.develop(&source, &look, &Shot::new(480, 360, 1)).unwrap();
            let want = std::fs::read(folder.join(format!("{scene}-{}.rgb", camera.id))).unwrap();
            // The reference reads a sensor half a pixel beside its middle. Look at the same place.
            let k = camera.p.px / 480.0;
            let beside = if k > 0.0 && camera.p.hard == 0.0 { 0.5 / k - 0.5 } else { 0.0 };
            let mut sum = 0.0;
            for y in 0..360u32 {
                for x in 0..480u32 {
                    let seen = between(&got, x as f32 + beside, y as f32 + beside);
                    let i = (y * 480 + x) as usize * 3;
                    sum += (0..3).map(|c| (seen[c] - f32::from(want[i + c]) / 255.0).abs()).sum::<f32>();
                }
            }
            far.push((sum / want.len() as f32, format!("{scene} {}", camera.id)));
        }
    }
    far.sort_by(|a, b| b.0.total_cmp(&a.0));
    let mean = far.iter().map(|f| f.0).sum::<f32>() / far.len() as f32;
    println!("mean {mean:.4}, farthest {:?}", &far[..8]);
    assert!(far[0].0 < 0.015, "{:?}", far.iter().take_while(|f| f.0 >= 0.015).collect::<Vec<_>>());
}
