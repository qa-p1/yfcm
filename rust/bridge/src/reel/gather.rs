//! Long light for a time lapse: each picture of the film holds what the camera saw over some seconds, so that cars become
//! lines and noise goes away. Nothing but the pictures of the feed is needed for it.
use yfcm_engine::Grab;

/// The light of the last seconds. What is older fades.
#[derive(Default)]
pub struct Gather {
    size: (u32, u32),
    y: Vec<f32>,
    c: Vec<f32>,
    last: f64,
}

impl Gather {
    /// Takes a picture of the camera in. `long` is over how many seconds light is gathered, `at` its time.
    pub fn add(&mut self, g: &Grab, at: f64, long: f64) {
        let fresh = self.size != (g.wide, g.high) || self.y.is_empty();
        let part = if fresh { 1.0 } else { 1.0 - (-(at - self.last).max(0.0) * 2.0 / long.max(0.01)).exp() };
        self.last = at;
        if fresh {
            self.size = (g.wide, g.high);
            self.y = vec![0.0; g.y.len()];
            self.c = vec![0.0; g.c.len()];
        }
        let part = part as f32;
        for (sum, new) in [(&mut self.y, &g.y), (&mut self.c, &g.c)] {
            for (s, n) in sum.iter_mut().zip(new) {
                // On squares, because light adds up and its numbers in a file do not.
                let n = f32::from(*n);
                *s += (n * n - *s) * part;
            }
        }
    }

    /// The picture of all that light.
    pub fn give(&self, into: &mut Grab) {
        (into.wide, into.high) = self.size;
        let out = |from: &[f32], to: &mut Vec<u8>| {
            to.clear();
            to.extend(from.iter().map(|v| (v.max(0.0).sqrt() + 0.5).min(255.0) as u8));
        };
        out(&self.y, &mut into.y);
        out(&self.c, &mut into.c);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn grey(v: u8) -> Grab {
        Grab { wide: 4, high: 2, y: vec![v; 8], c: vec![128; 4] }
    }

    #[test]
    fn something_quick_becomes_a_line_and_what_stands_stays() {
        let mut g = Gather::default();
        let mut out = Grab::default();
        g.add(&grey(100), 0.0, 1.0);
        g.give(&mut out);
        assert_eq!(out, grey(100));
        // A light goes by for a tenth of a second.
        for i in 1..=30 {
            let v = if (10..13).contains(&i) { 250 } else { 100 };
            g.add(&grey(v), f64::from(i) / 30.0, 1.0);
        }
        g.give(&mut out);
        assert!((103..150).contains(&out.y[0]), "{}", out.y[0]);
        assert!(out.c.iter().all(|c| *c == 128));
        for i in 31..200 {
            g.add(&grey(100), f64::from(i) / 30.0, 1.0);
        }
        g.give(&mut out);
        assert!((99..=101).contains(&out.y[0]), "it is gone after a while");
    }
}
