#![allow(dead_code)]
use std::path::{Path, PathBuf};

use yfcm_engine::{Engine, Source};

pub fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

pub fn cameras() -> Vec<yfcm_core::Camera> {
    yfcm_core::cameras(include_str!("../../../../assets/cameras.jsonl")).unwrap()
}

/// Light of a test scene.
pub fn scene(name: &str) -> yfcm_engine::Light {
    let data = std::fs::read(root().join(format!("test/scenes/{name}.hdr"))).unwrap();
    yfcm_engine::read_hdr(&data).unwrap()
}

pub fn source(e: &Engine, name: &str) -> Source {
    let (w, h, light) = scene(name);
    Source::linear(&e.gpu, w, h, &light).unwrap()
}
