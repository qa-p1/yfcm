//! Long light on a live picture: frames are joined before they are drawn, so the screen shows what the photo will be. What
//! is there is written beside the shot again and again, so nothing is lost when the app dies in the middle.
use std::{
    path::{Path, PathBuf},
    sync::{Arc, Mutex, mpsc},
    time::Duration,
};

use yfcm_core::Exif;
use yfcm_engine::{
    EngineError, Gpu, Source,
    join::Photo,
    light_file,
    long::{Long, LongNow, LongPlan, LongWay, Mat, flipped, mul},
    save,
};

use crate::rooms::hold;

/// How the camera lies: what is needed to understand the motion sensors and to turn the photo upright.
#[derive(Clone, Copy, Debug, Default)]
pub struct Lies {
    /// Quarters clockwise that bring the frame upright.
    pub quarters: u8,
    /// It looks at the person.
    pub front: bool,
}

/// Why nothing more can be written.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Wrong {
    Full,
    Disk,
}

type Written = (PathBuf, Photo, Exif);

pub struct Keeper {
    long: Long,
    lies: Lies,
    exif: Exif,
    /// Where the light goes, or nowhere when a film takes the frames.
    to: Option<PathBuf>,
    /// How the device stood with the first frame.
    first: Option<Mat>,
    writer: Option<mpsc::SyncSender<Written>>,
    written: Option<std::thread::JoinHandle<()>>,
    wrong: Arc<Mutex<Option<Wrong>>>,
    /// Seconds until it is written again.
    next: f32,
    failed: u32,
}

/// The name of the light of a shot.
pub const FILE: &str = "original.dng";

fn write((to, photo, exif): &Written) -> Result<(), Wrong> {
    save(to, &light_file(photo, exif)).map_err(|e| match e.kind() {
        std::io::ErrorKind::StorageFull | std::io::ErrorKind::QuotaExceeded => Wrong::Full,
        _ => Wrong::Disk,
    })
}

/// A matrix out of a quaternion (x, y, z, w).
fn stands([x, y, z, w]: [f32; 4]) -> Mat {
    let n = (x * x + y * y + z * z + w * w).sqrt().max(1e-9);
    let [x, y, z, w] = [x, y, z, w].map(|v| v / n);
    [
        [1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y - z * w), 2.0 * (x * z + y * w)],
        [2.0 * (x * y + z * w), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z - x * w)],
        [2.0 * (x * z - y * w), 2.0 * (y * z + x * w), 1.0 - 2.0 * (x * x + y * y)],
    ]
}

/// How the picture on the sensor has turned, when the device stood as `first` and stands as `now`. Both bring what the
/// device sees (right, up, out of the screen) to the world.
fn seen_turn(first: &Mat, now: &Mat, lies: Lies) -> Mat {
    // The camera counts right, down, ahead. The one in front looks out of the screen.
    let c = if lies.front {
        [[-1.0, 0.0, 0.0], [0.0, -1.0, 0.0], [0.0, 0.0, 1.0]]
    } else {
        [[1.0, 0.0, 0.0], [0.0, -1.0, 0.0], [0.0, 0.0, -1.0]]
    };
    let upright = mul(&flipped(&c), &mul(&flipped(now), &mul(first, &c)));
    let z = match lies.quarters % 4 {
        0 => return upright,
        1 => [[0.0, 1.0, 0.0], [-1.0, 0.0, 0.0], [0.0, 0.0, 1.0]],
        2 => [[-1.0, 0.0, 0.0], [0.0, -1.0, 0.0], [0.0, 0.0, 1.0]],
        _ => [[0.0, -1.0, 0.0], [1.0, 0.0, 0.0], [0.0, 0.0, 1.0]],
    };
    mul(&z, &mul(&upright, &flipped(&z)))
}

impl Keeper {
    pub fn new(
        gpu: Arc<Gpu>,
        plan: LongPlan,
        lies: Lies,
        folder: Option<&Path>,
        exif: Exif,
    ) -> Result<Self, EngineError> {
        let wrong = Arc::new(Mutex::new(None));
        let (writer, waiting) = mpsc::sync_channel::<Written>(1);
        let said = wrong.clone();
        let written = std::thread::spawn(move || {
            for one in waiting {
                if let Err(e) = write(&one) {
                    *hold(&said) = Some(e);
                }
            }
        });
        Ok(Self {
            long: Long::new(gpu, plan)?,
            lies,
            exif,
            to: folder.map(|f| f.join(FILE)),
            first: None,
            writer: Some(writer),
            written: Some(written),
            wrong,
            next: 0.0,
            failed: 0,
        })
    }

    pub fn way(&self) -> LongWay {
        self.long.plan.way
    }
    pub fn now(&self) -> LongNow {
        self.long.now
    }
    pub fn done(&self) -> f32 {
        self.long.done()
    }
    pub fn wrong(&self) -> Option<Wrong> {
        *hold(&self.wrong)
    }

    /// From a place in the frame to the same one in the upright picture.
    pub fn upright(&self, [x, y]: [f32; 2]) -> [f32; 2] {
        let (x, y) = yfcm_engine::View::turned(self.lies.quarters, false).back().at(x, y);
        [x, y]
    }

    fn photo(&mut self) -> Result<Photo, EngineError> {
        Ok(self.long.photo()?.turned(self.lies.quarters, false))
    }

    fn facts(&self) -> Exif {
        Exif { shutter: Some(f64::from(self.long.now.time.max(0.001))), ..self.exif.clone() }
    }

    /// Takes a frame, and gives the joined ones to show in its place. `motion` is how the device stands.
    pub fn see(&mut self, source: &Source, at: Duration, motion: Option<[f32; 4]>) -> Option<Source> {
        let now = motion.map(stands);
        let hint = now.map(|n| {
            let first = self.first.get_or_insert(n);
            seen_turn(first, &n, self.lies)
        });
        if self.long.see(source, at, hint).is_err() {
            // One frame can fail. When none works any more, the picture so far is kept.
            self.failed += 1;
            if self.failed > 5 {
                self.long.end();
            }
        } else {
            self.failed = 0;
        }
        self.keep();
        let mut s = self.long.picture().ok().flatten()?;
        // The rest of the way is the one of light, whatever the feed was.
        s.ev = 0.0;
        Some(s)
    }

    /// Writes what is there: at once, and then less and less often.
    fn keep(&mut self) {
        let time = self.long.now.time;
        if self.to.is_none() || self.long.now.over || self.long.now.used == 0 || time < self.next {
            return;
        }
        self.next = time + (time * 1.5).clamp(3.0, 30.0);
        let (Some(to), Ok(photo)) = (self.to.clone(), self.photo()) else { return };
        if let Some(w) = &self.writer {
            // One that is still being written is as good.
            let _ = w.try_send((to, photo, self.facts()));
        }
    }

    /// The end. The photo is whole on the disk after this. An error still leaves what was written before.
    pub fn finish(mut self) -> Result<((u32, u32), LongNow), String> {
        self.long.end();
        let photo = self.photo().map_err(|e| e.to_string())?;
        self.writer.take();
        if let Some(w) = self.written.take() {
            let _ = w.join();
        }
        let size = (photo.wide, photo.high);
        if let Some(to) = self.to.clone() {
            write(&(to, photo, self.facts())).map_err(|e| match e {
                Wrong::Full => "the disk is full".to_owned(),
                Wrong::Disk => "the light cannot be saved".to_owned(),
            })?;
        }
        Ok((size, self.long.now))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use yfcm_engine::long::{matrix, on, turn_of};

    /// The quaternion of a turn around an axis of the device.
    fn q(axis: [f32; 3], a: f32) -> [f32; 4] {
        let s = (a / 2.0).sin();
        [axis[0] * s, axis[1] * s, axis[2] * s, (a / 2.0).cos()]
    }

    #[test]
    fn a_quaternion_is_a_turn() {
        let m = stands(q([0.0, 0.0, 1.0], 0.5));
        let t = turn_of(&m);
        assert!((t[2] - 0.5).abs() < 1e-5 && t[0].abs() < 1e-6, "{t:?}");
        assert!((0..3).all(|i| (0..3).all(|j| (m[i][j] - matrix([0.0, 0.0, 0.5])[i][j]).abs() < 1e-6)));
    }

    #[test]
    fn a_phone_that_turns_moves_its_picture_the_other_way() {
        let first = stands([0.0, 0.0, 0.0, 1.0]);
        let back = Lies { quarters: 0, front: false };
        let sees = |now: &Mat, lies| on(&seen_turn(&first, now, lies), [0.0, 0.0, 1.0]);
        // The device turns to the left, seen from above: around its own way up. What was in the middle goes right.
        let left = stands(q([0.0, 1.0, 0.0], 0.1));
        let p = sees(&left, back);
        assert!(p[0] > 0.09 && p[1].abs() < 1e-6, "{p:?}");
        // Its upper edge leans to the person who holds it, so the camera looks up: what was in the middle goes down.
        let up = stands(q([1.0, 0.0, 0.0], 0.1));
        let p = sees(&up, back);
        assert!(p[1] > 0.09 && p[0].abs() < 1e-6, "{p:?}");
        // On a sensor that lies on its side, down is to the right, because a quarter clockwise brings it upright.
        let p = sees(&up, Lies { quarters: 1, front: false });
        assert!(p[0] > 0.09 && p[1].abs() < 1e-6, "{p:?}");
        // The camera at the front looks the other way.
        let p = sees(&left, Lies { quarters: 0, front: true });
        assert!(p[0] > 0.09, "{p:?}");
    }
}
