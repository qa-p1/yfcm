//! Many photos of the same moment, and which one is the best.
use std::{path::Path, sync::Mutex};

use yfcm_core::sharpness as sharp;
use yfcm_engine::open_photo;

use crate::rooms::hold;

/// Photos larger than this are looked at in half their size.
const ENOUGH: u32 = 2400;

/// How sharp each photo is, to be compared with each other and with nothing else. One that cannot be read is 0.
pub fn sharpness(paths: Vec<String>) -> Vec<f32> {
    let next = Mutex::new(0usize);
    let out = Mutex::new(vec![0.0f32; paths.len()]);
    // Each photo takes some memory, so there are never more than three open.
    std::thread::scope(|s| {
        for _ in 0..3 {
            s.spawn(|| {
                loop {
                    let i = {
                        let mut n = hold(&next);
                        *n += 1;
                        *n - 1
                    };
                    let Some(p) = paths.get(i) else { break };
                    let how = one(Path::new(p)).unwrap_or(0.0);
                    if let Some(o) = hold(&out).get_mut(i) {
                        *o = how;
                    }
                }
            });
        }
    });
    let all = hold(&out).clone();
    all
}

fn one(path: &Path) -> Option<f32> {
    let o = open_photo(&std::fs::read(path).ok()?).ok()??;
    let (px, _) = o.rgba.as_chunks::<4>();
    let wide = o.wide as usize;
    let light = |p: &[u8; 4]| (u32::from(p[0]) * 54 + u32::from(p[1]) * 183 + u32::from(p[2]) * 19) / 256;
    if o.wide.max(o.high) <= ENOUGH {
        return Some(sharp(&px.iter().map(|p| light(p) as u8).collect::<Vec<_>>(), wide));
    }
    let half: Vec<u8> = (0..o.high as usize / 2)
        .flat_map(|y| (0..wide / 2).map(move |x| (x * 2, y * 2)))
        .map(|(x, y)| {
            let at = |x: usize, y: usize| px.get(y * wide + x).map_or(0, light);
            ((at(x, y) + at(x + 1, y) + at(x, y + 1) + at(x + 1, y + 1)) / 4) as u8
        })
        .collect();
    Some(sharp(&half, wide / 2))
}
