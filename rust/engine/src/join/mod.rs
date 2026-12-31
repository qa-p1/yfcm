//! Several originals become one light, before the camera develops it: double exposures, long pictures, clones, and the
//! views of a picture that moves. All of it is done by the processor from the files, so it can be done again years later.
mod bracket;
mod clone;
mod focus;
mod mix;
mod photo;
mod sweep;
mod track;
mod wide;
mod wiggle;

pub use bracket::bracket;
pub use clone::clone;
pub use focus::focus;
pub use mix::{Mixed, Under};
pub use photo::Photo;
pub use sweep::{Slit, Sweep, Swept};
#[cfg(test)]
pub(crate) use track::world;
pub use track::{Grey, Similar, fit, shift};
pub use wide::{Stitched, stitch};
pub use wiggle::{hold_still, order, still};

/// Runs `work` for rows that lie side by side, on all cores. The rows are cut out of `all`, `line` numbers each.
pub(crate) fn rows<T: Send>(all: &mut [T], line: usize, work: impl Fn(usize, &mut [T]) + Sync) {
    let threads = std::thread::available_parallelism().map_or(2, |n| n.get()).clamp(1, 8);
    let rows = std::sync::Mutex::new(all.chunks_mut(line * 16).enumerate());
    std::thread::scope(|s| {
        for _ in 0..threads {
            s.spawn(|| {
                loop {
                    let next = rows.lock().ok().and_then(|mut r| r.next());
                    let Some((i, some)) = next else { break };
                    some.chunks_mut(line).enumerate().for_each(|(k, row)| work(i * 16 + k, row));
                }
            });
        }
    });
}
