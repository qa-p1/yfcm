//! Which code opens a film on this system.
use std::path::Path;

use yfcm_engine::cutting::{RATE, Samples};

use super::read::Frames;

/// The word for a film of a kind that this device does not know. The app has the sentence for it.
pub const STRANGE: &str = "strange";

pub fn film(path: &Path) -> Result<Box<dyn Frames>, String> {
    if let Some(own) = super::own::film(path) {
        return own;
    }
    #[cfg(target_vendor = "apple")]
    return super::apple::film(path);
    #[cfg(target_os = "android")]
    return super::android::film(path);
    #[cfg(windows)]
    return super::windows::film(path);
    #[cfg(not(any(target_vendor = "apple", target_os = "android", windows)))]
    Err(STRANGE.into())
}

pub fn sound(path: &Path) -> Option<Box<dyn Samples>> {
    if let Some(own) = super::own::sound(path) {
        return Some(own);
    }
    #[cfg(target_vendor = "apple")]
    return super::apple::sound(path);
    #[cfg(target_os = "android")]
    return super::android::sound(path);
    #[cfg(windows)]
    return super::windows::sound(path);
    #[cfg(not(any(target_vendor = "apple", target_os = "android", windows)))]
    None
}

/// Sound that a system unpacks part after part, at 48000 pairs in a second.
pub trait Stream {
    /// Pairs in all of it, 0 when nobody knows.
    fn long(&self) -> u64;
    /// The pairs that were unpacked and are still here, and the place of the first one.
    fn held(&mut self) -> (&mut Vec<f32>, &mut i64);
    /// Nothing comes any more.
    fn over(&self) -> bool;
    /// Unpacks the next part behind the others.
    fn more(&mut self);
    /// Begins again a little before `to`.
    fn jump(&mut self, to: i64);
}

/// Fills `into` from any place of a stream.
pub fn stream(s: &mut impl Stream, from: i64, into: &mut [f32]) {
    into.fill(0.0);
    let to = from + into.len() as i64 / 2;
    let long = s.long() as i64;
    if to <= 0 || (long > 0 && from >= long) {
        return;
    }
    let begin = from.max(0);
    let (first, last) = {
        let (pairs, at) = s.held();
        (*at, *at + pairs.len() as i64 / 2)
    };
    if begin < first || begin > last + i64::from(RATE) {
        s.jump(begin);
    }
    loop {
        let (pairs, at) = s.held();
        let last = *at + pairs.len() as i64 / 2;
        // What lies far behind is not needed.
        let old = (begin - *at).min(pairs.len() as i64 / 2);
        if old > i64::from(RATE) {
            pairs.drain(..old as usize * 2);
            *at += old;
        }
        if last >= to || s.over() {
            break;
        }
        s.more();
    }
    let (pairs, at) = s.held();
    for (i, o) in (from..).zip(into.as_chunks_mut::<2>().0) {
        let k = i - *at;
        if k >= 0 && k < pairs.len() as i64 / 2 {
            *o = [pairs[k as usize * 2], pairs[k as usize * 2 + 1]];
        }
    }
}
