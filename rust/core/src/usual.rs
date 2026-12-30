//! What a camera puts on a photo by itself when nobody chose anything: its date, paper, glass and shape. The app has the same
//! list in `lib/core/look/extras.dart`, and a test in Dart compares both for all cameras.
use serde_json::{Value, json};

use crate::{Camera, Front, Recipe};

fn glass(front: Front) -> Value {
    match front {
        Front::Prism => json!({"prism": {"kind": "double", "x": 0.45, "y": 0.5, "angle": 20.0, "much": 0.6}}),
        Front::Star => json!({"star": {"rays": 4, "long": 0.4, "angle": 45.0, "much": 0.6}, "sparkle": 0.4}),
    }
}

fn frame(name: &str) -> Value {
    match name {
        "instant square" => json!({"kind": "square"}),
        "instant mini" => json!({"kind": "mini"}),
        "instant wide" => json!({"kind": "wide"}),
        "instant classic" => json!({"kind": "classic"}),
        "instant black" => json!({"kind": "square", "paper": "#17161a"}),
        "film holes" => json!({"kind": "holes"}),
        "deckle" => json!({"kind": "print", "edge": "deckle"}),
        "rounded gate" => json!({"kind": "gate"}),
        "grid 4" => json!({"kind": "grid"}),
        same => json!({"kind": same}),
    }
}

impl Recipe {
    /// A camera with all that belongs to it. `taken` is `2026-12-30T20:14`; without it there is no date.
    pub fn usual(camera: &Camera, seed: u32, taken: Option<&str>) -> Self {
        let mut r = Self::of(camera, seed);
        r.glass = camera.lens.and_then(|l| serde_json::from_value(glass(l)).ok());
        r.frame = camera.frame.as_deref().and_then(|f| serde_json::from_value(frame(f)).ok());
        if let (Some(style), Some(taken)) = (camera.stamp, taken) {
            r.stamp = serde_json::from_value(json!({"style": style, "date": taken})).ok();
        }
        r
    }
}

impl Camera {
    /// Width to height of its picture for a photo that is `lying` or not. `None` when it takes any shape.
    pub fn shape_for(&self, lying: bool) -> Option<f32> {
        let a = self.aspect?;
        let wide = a.wide / a.high;
        // Half of a frame stands upright in every camera.
        Some(if wide < 1.0 || lying { wide } else { 1.0 / wide })
    }
}

#[cfg(test)]
mod tests {
    use crate::{Recipe, cameras, parts::Kind};

    #[test]
    fn every_part_of_every_camera_is_known() {
        let all = cameras(include_str!("../../../assets/cameras.jsonl")).unwrap();
        for c in &all {
            let r = Recipe::usual(c, 1, Some("2026-12-30T20:14"));
            assert_eq!(r.glass.is_some(), c.lens.is_some(), "{}", c.id);
            assert_eq!(r.stamp.is_some(), c.stamp.is_some(), "{}", c.id);
            assert_eq!(r.frame.map(|f| f.kind != Kind::None), c.frame.as_ref().map(|_| true), "{}", c.id);
        }
    }

    #[test]
    fn a_shape_turns_with_the_photo() {
        let all = cameras(include_str!("../../../assets/cameras.jsonl")).unwrap();
        let film = all.iter().find(|c| c.aspect.is_some_and(|a| a.wide == 3.0 && a.high == 2.0)).unwrap();
        assert_eq!((film.shape_for(true), film.shape_for(false)), (Some(1.5), Some(2.0 / 3.0)));
        let half = all.iter().find(|c| c.aspect.is_some_and(|a| a.count == 2)).unwrap();
        assert_eq!((half.shape_for(true), half.shape_for(false)), (Some(0.75), Some(0.75)));
    }
}
