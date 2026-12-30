#![allow(dead_code)]
use std::path::{Path, PathBuf};

use yfcm_engine::{Engine, Source};

pub fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

pub fn cameras() -> Vec<yfcm_core::Camera> {
    yfcm_core::cameras(include_str!("../../../../assets/cameras.jsonl")).unwrap()
}

/// Light of a test scene: width, height, and four half floats for each pixel.
pub fn scene(name: &str) -> (u32, u32, Vec<half::f16>) {
    let data = std::fs::read(root().join(format!("test/scenes/{name}.hdr"))).unwrap();
    let head = data.windows(2).position(|w| w == b"\n\n").unwrap() + 2;
    let end = head + data[head..].iter().position(|b| *b == b'\n').unwrap();
    let size: Vec<usize> =
        std::str::from_utf8(&data[head..end]).unwrap().split(' ').filter_map(|w| w.parse().ok()).collect();
    let (h, w) = (size[0], size[1]);
    let mut b = data[end + 1..].iter().copied();
    let mut out = vec![half::f16::ONE; w * h * 4];
    for y in 0..h {
        b.by_ref().take(4).for_each(drop);
        let mut line = vec![0u8; w * 4];
        let mut i = 0;
        while i < w * 4 {
            let n = b.next().unwrap() as usize;
            if n > 128 {
                line[i..i + n - 128].fill(b.next().unwrap());
                i += n - 128;
            } else {
                line[i..i + n].iter_mut().for_each(|v| *v = b.next().unwrap());
                i += n;
            }
        }
        for x in 0..w {
            let e = 2f32.powi(i32::from(line[3 * w + x]) - 136);
            for c in 0..3 {
                out[(y * w + x) * 4 + c] = half::f16::from_f32(f32::from(line[c * w + x]) * e);
            }
        }
    }
    (w as u32, h as u32, out)
}

pub fn source(e: &Engine, name: &str) -> Source {
    let (w, h, light) = scene(name);
    Source::linear(&e.gpu, w, h, &light).unwrap()
}
