//! Follows a camera that goes by: when to keep a picture, how far it has gone, and whether the hand is steady. And the
//! slit, through which time falls onto a picture.
use super::track::{Grey, shift};

/// What the last picture of the feed said.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Swept {
    /// This one is needed.
    pub keep: bool,
    /// Pictures that were kept so far.
    pub kept: u32,
    /// How far it went from the first one, along and across, in parts of a picture. Along is to the right, or upwards.
    pub along: f32,
    pub across: f32,
    /// Parts of a picture in a second.
    pub speed: f32,
    /// Too fast: pictures would be blurred or miss each other.
    pub fast: bool,
    /// Nothing is recognised any more.
    pub lost: bool,
}

/// One pull of the camera to a side.
pub struct Sweep {
    upright: bool,
    /// Part of a picture between two that are kept.
    step: f32,
    key: Option<Grey>,
    /// Where the last kept one lies, along and across.
    at: [f32; 2],
    last: ([f32; 2], f32),
    now: Swept,
    misses: u32,
}

/// Faster than this, in pictures per second, is too fast.
const FAST: f32 = 0.55;

impl Sweep {
    pub fn new(upright: bool, step: f32) -> Self {
        Self {
            upright,
            step: step.clamp(0.005, 0.5),
            key: None,
            at: [0.0; 2],
            last: ([0.0; 2], 0.0),
            now: Swept::default(),
            misses: 0,
        }
    }

    /// Looks at the next picture of the feed, a small one that stands upright, taken at `seconds`.
    pub fn see(&mut self, g: Grey, seconds: f32) -> Swept {
        let Some(key) = &self.key else {
            self.key = Some(g);
            self.last = ([0.0; 2], seconds);
            self.now = Swept { keep: true, kept: 1, ..Swept::default() };
            return self.now;
        };
        self.now.keep = false;
        let (dx, dy, sure) = shift(key, &g);
        if sure < 0.4 {
            self.misses += 1;
            self.now.lost = self.misses > 8;
            return self.now;
        }
        self.misses = 0;
        // Things that go left in the picture mean that the camera went right, and down means up.
        let (w, h) = (g.wide as f32, g.high as f32);
        let to = if self.upright { [dy / h, dx / w] } else { [-dx / w, dy / h] };
        let at = [self.at[0] + to[0], self.at[1] + to[1]];
        let took = (seconds - self.last.1).max(1e-3);
        let speed = (at[0] - self.last.0[0]).hypot(at[1] - self.last.0[1]) / took;
        self.last = (at, seconds);
        self.now.speed += (speed - self.now.speed) * 0.4;
        self.now.fast = self.now.speed > FAST;
        self.now.lost = false;
        (self.now.along, self.now.across) = (at[0], at[1]);
        // Also when it only went up or down: else the next one may not find this one.
        if to[0].abs() >= self.step || to[1].abs() > 0.2 {
            self.now.keep = to[0].abs() >= self.step;
            if self.now.keep {
                self.now.kept += 1;
            }
            self.key = Some(g);
            self.at = at;
        }
        self.now
    }

    pub fn now(&self) -> Swept {
        self.now
    }
}

/// A slit in front of the film. Either the picture grows behind a slit that stands still in the middle, or the slit runs
/// over the picture and what it has passed stays as it was.
pub struct Slit {
    pub wide: u32,
    pub high: u32,
    /// Runs over the picture.
    pub runs: bool,
    /// Runs from top to bottom, or grows downwards.
    pub down: bool,
    rgba: Vec<u8>,
    /// Columns, or rows, that are done.
    pub done: u32,
}

impl Slit {
    pub fn new(wide: u32, high: u32, runs: bool, down: bool) -> Self {
        Self { wide, high, runs, down, rgba: vec![0; (wide * high * 4) as usize], done: 0 }
    }

    fn end(&self) -> u32 {
        if self.down { self.high } else { self.wide }
    }

    pub fn is_full(&self) -> bool {
        self.done >= self.end()
    }

    /// How many columns (or rows) are due when `to` (0 to 1) of the time is over, and which part of what the camera sees they
    /// show: left, top, wide, high. Nothing is due when no whole one is.
    pub fn due(&self, to: f32) -> Option<(u32, [f32; 4])> {
        let end = self.end();
        let until = ((to.clamp(0.0, 1.0) * end as f32).round() as u32).min(end);
        let n = until.checked_sub(self.done).filter(|n| *n > 0)?;
        // The slit is where it runs, or in the middle. There, a wide step takes a wide strip, so nothing is doubled.
        let (wide, from) = (n as f32 / end as f32, self.done as f32 / end as f32);
        let from = if self.runs { from } else { 0.5 - wide / 2.0 };
        Some((n, if self.down { [0.0, from, 1.0, wide] } else { [from, 0.0, wide, 1.0] }))
    }

    /// Puts the strip onto the picture that was due: `n` columns or rows, four bytes for each pixel.
    pub fn put(&mut self, strip: &[u8], n: u32) {
        let n = n.min(self.end() - self.done);
        if self.down {
            let (from, len) = ((self.done * self.wide * 4) as usize, (n * self.wide * 4) as usize);
            if strip.len() >= len {
                self.rgba[from..from + len].copy_from_slice(&strip[..len]);
            }
        } else if strip.len() >= (n * self.high * 4) as usize {
            for (row, s) in self.rgba.chunks_exact_mut(self.wide as usize * 4).zip(strip.chunks_exact(n as usize * 4)) {
                let from = self.done as usize * 4;
                row[from..from + n as usize * 4].copy_from_slice(s);
            }
        }
        self.done += n;
    }

    /// All of it. What is not done yet is clear, so the live picture is seen through it.
    pub fn picture(&self) -> &[u8] {
        &self.rgba
    }

    /// What is done, cut off where time ended.
    pub fn cut(&self) -> (u32, u32, Vec<u8>) {
        let n = self.done.max(1);
        if self.down {
            return (self.wide, n, self.rgba[..(self.wide * n * 4) as usize].to_vec());
        }
        let rows = self.rgba.chunks_exact(self.wide as usize * 4);
        (n, self.high, rows.flat_map(|r| &r[..n as usize * 4]).copied().collect())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn seen(x: f32, y: f32) -> Grey {
        let v = (0..96 * 72).map(|i| crate::join::track::world((i % 96) as f32 + x, (i / 96) as f32 + y)).collect();
        Grey::new(96, 72, v)
    }

    #[test]
    fn a_pull_to_the_right_keeps_pictures_at_even_steps() {
        let mut s = Sweep::new(false, 0.15);
        let mut kept = 0;
        for i in 0..60 {
            let t = i as f32 / 30.0;
            // 0.3 of a picture in a second, and a hand that sinks a little.
            let now = s.see(seen(96.0 * 0.3 * t, 72.0 * 0.05 * t), t);
            kept += u32::from(now.keep);
            assert!(!now.fast && !now.lost, "{i} {now:?}");
        }
        let now = s.now();
        assert!((now.along - 0.59).abs() < 0.03 && (now.across + 0.098).abs() < 0.03, "{now:?}");
        assert_eq!((kept, now.kept), (4, 4));
    }

    #[test]
    fn a_pull_upwards_counts_upwards() {
        let mut s = Sweep::new(true, 0.1);
        for i in 0..30 {
            s.see(seen(0.0, -72.0 * 0.01 * i as f32), i as f32 / 30.0);
        }
        assert!((s.now().along - 0.29).abs() < 0.03, "{:?}", s.now());
    }

    #[test]
    fn a_hurry_is_noticed() {
        let mut s = Sweep::new(false, 0.15);
        for i in 0..12 {
            s.see(seen(9.0 * i as f32, 0.0), i as f32 / 30.0);
        }
        assert!(s.now().fast);
    }

    #[test]
    fn time_runs_across_the_picture() {
        // Each strip has one colour, so each column says when it was seen.
        for (runs, down) in [(false, false), (true, false), (false, true), (true, true)] {
            let mut s = Slit::new(20, 10, runs, down);
            for t in 1..=10u8 {
                let Some((n, part)) = s.due(f32::from(t) / 10.0) else { continue };
                let along = if down { part[1] } else { part[0] };
                let want = if runs { f32::from(t - 1) / 10.0 } else { 0.45 };
                assert!((along - want).abs() < 1e-4, "{along} {want}");
                let v = t * 20;
                s.put(&[v, v, v, 255].repeat((n * if down { 20 } else { 10 }) as usize), n);
            }
            assert!(s.is_full() && s.due(1.0).is_none());
            let p = s.picture();
            let at = |x: usize, y: usize| p[(y * 20 + x) * 4];
            if down {
                assert_eq!((at(3, 0), at(3, 9), at(19, 4)), (20, 200, 100));
            } else {
                assert_eq!((at(0, 3), at(19, 3), at(9, 9)), (20, 200, 100));
            }
        }
    }

    #[test]
    fn what_ended_early_is_cut() {
        let mut s = Slit::new(20, 10, false, false);
        let (n, _) = s.due(0.4).unwrap();
        s.put(&[9; 8 * 10 * 4], n);
        assert_eq!(s.picture()[8 * 4 + 3], 0);
        let (w, h, px) = s.cut();
        assert_eq!((w, h, px.len()), (8, 10, 320));
        assert!(px.iter().all(|v| *v == 9));
    }
}
