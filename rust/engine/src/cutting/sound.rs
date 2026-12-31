//! The sound of a cut film: pieces at their speed, forwards and backwards, going over into each other, and music under
//! them. Everything has 48000 pairs of numbers in a second, left and right beside each other.
use std::collections::{HashMap, VecDeque};

use yfcm_core::cut::{Cutting, Line};

pub const RATE: u32 = 48_000;

/// Sound that can be read from any place.
pub trait Samples: Send {
    /// Pairs in a second.
    fn rate(&self) -> u32;
    /// Pairs in all of it. 0 when nobody knows.
    fn long(&self) -> u64;
    /// Fills `into` with pairs, beginning at `from`. What is not there is silent.
    fn read(&mut self, from: i64, into: &mut [f32]);
}

/// Sound in memory.
pub struct Held {
    pub rate: u32,
    pub pairs: Vec<f32>,
}
impl Samples for Held {
    fn rate(&self) -> u32 {
        self.rate
    }
    fn long(&self) -> u64 {
        self.pairs.len() as u64 / 2
    }
    fn read(&mut self, from: i64, into: &mut [f32]) {
        let n = self.pairs.len() as i64 / 2;
        for (i, o) in (from..).zip(into.as_chunks_mut::<2>().0) {
            *o = if (0..n).contains(&i) {
                [self.pairs[i as usize * 2], self.pairs[i as usize * 2 + 1]]
            } else {
                [0.0; 2]
            };
        }
    }
}

const BLOCK: i64 = 8192;
const KEEP: usize = 24;
const TAPS: i64 = 16;
const PHASES: usize = 256;

/// Any sound at 48000 pairs in a second. It keeps what was read last, because grains and joins look at a place twice.
pub struct Reading {
    inner: Box<dyn Samples>,
    blocks: VecDeque<(i64, Vec<f32>)>,
    /// Weights for places between two numbers, when the rate is another one.
    sinc: Vec<[f32; TAPS as usize]>,
}

impl Reading {
    pub fn new(inner: Box<dyn Samples>) -> Self {
        let sinc =
            if inner.rate() == RATE { Vec::new() } else { sinc((RATE as f32 / inner.rate().max(1) as f32).min(1.0)) };
        Self { inner, blocks: VecDeque::new(), sinc }
    }

    /// Seconds, 0 when nobody knows.
    pub fn seconds(&self) -> f64 {
        self.inner.long() as f64 / f64::from(self.inner.rate().max(1))
    }

    fn own(&mut self, from: i64, into: &mut [f32]) {
        let mut at = from;
        let mut left = into;
        while !left.is_empty() {
            let (b, off) = (at.div_euclid(BLOCK), at.rem_euclid(BLOCK));
            let n = ((BLOCK - off) as usize * 2).min(left.len());
            let i = match self.blocks.iter().position(|(k, _)| *k == b) {
                Some(i) => i,
                None => {
                    let mut v = vec![0.0; BLOCK as usize * 2];
                    self.inner.read(b * BLOCK, &mut v);
                    if self.blocks.len() >= KEEP {
                        self.blocks.pop_front();
                    }
                    self.blocks.push_back((b, v));
                    self.blocks.len() - 1
                }
            };
            let (now, rest) = left.split_at_mut(n);
            now.copy_from_slice(&self.blocks[i].1[off as usize * 2..off as usize * 2 + n]);
            left = rest;
            at += n as i64 / 2;
        }
    }

    /// Pairs at 48000 in a second, beginning at the pair `from`.
    pub fn read(&mut self, from: i64, into: &mut [f32]) {
        if self.sinc.is_empty() {
            return self.own(from, into);
        }
        let step = f64::from(self.inner.rate()) / f64::from(RATE);
        let n = into.len() as i64 / 2;
        let first = (from as f64 * step).floor() as i64 - TAPS / 2;
        let last = ((from + n) as f64 * step).ceil() as i64 + TAPS;
        let mut some = vec![0.0; (last - first) as usize * 2];
        self.own(first, &mut some);
        for (i, o) in (from..).zip(into.as_chunks_mut::<2>().0) {
            let at = i as f64 * step;
            let whole = at.floor();
            let w = &self.sinc[((at - whole) * PHASES as f64) as usize % PHASES];
            let start = (whole as i64 - TAPS / 2 + 1 - first) as usize;
            *o = [0.0; 2];
            for (k, w) in w.iter().enumerate() {
                o[0] += some[(start + k) * 2] * w;
                o[1] += some[(start + k) * 2 + 1] * w;
            }
        }
    }
}

/// Weights of a soft low pass, for each place between two numbers.
fn sinc(cut: f32) -> Vec<[f32; TAPS as usize]> {
    (0..PHASES)
        .map(|p| {
            let off = p as f32 / PHASES as f32;
            let mut w = [0.0f32; TAPS as usize];
            for (k, w) in w.iter_mut().enumerate() {
                let x = k as f32 - (TAPS / 2 - 1) as f32 - off;
                let s = if x.abs() < 1e-5 {
                    cut
                } else {
                    (std::f32::consts::PI * x * cut).sin() / (std::f32::consts::PI * x)
                };
                let t = (x / (TAPS / 2) as f32).clamp(-1.0, 1.0);
                *w = s * (std::f32::consts::FRAC_PI_2 * t).cos().powi(2);
            }
            let sum: f32 = w.iter().sum();
            w.map(|v| v / sum)
        })
        .collect()
}

/// Half of a grain, 20 ms.
const HOP: i64 = 960;
/// How far a grain is moved to fit to the one before, 10 ms.
const NEAR: i64 = 480;

/// Where the last grain of a piece came from.
#[derive(Clone, Copy)]
struct Grain {
    number: i64,
    from: i64,
}

/// What the sound of a camera makes of a voice, part after part.
pub type Voice = Box<dyn FnMut(&mut [f32]) + Send>;
/// Gives the voice of a piece, or nothing when it stays as it was recorded.
pub type Voices = Box<dyn Fn(usize) -> Option<Voice> + Send>;

/// Puts the sound of a cut film together.
pub struct Mixer {
    cut: Cutting,
    line: Line,
    films: HashMap<String, Reading>,
    music: HashMap<String, Reading>,
    grains: HashMap<usize, Grain>,
    voices: Option<Voices>,
    /// Voices of the pieces that are heard now, and where each was last.
    speaking: HashMap<usize, (i64, Option<Voice>)>,
}

impl Mixer {
    /// `films` and `music` are asked for each name once. What cannot be read stays silent.
    pub fn new(
        cut: &Cutting,
        mut films: impl FnMut(&str) -> Option<Box<dyn Samples>>,
        mut music: impl FnMut(&str) -> Option<Box<dyn Samples>>,
    ) -> Self {
        let mut open = HashMap::new();
        for p in cut.pieces.iter().filter(|p| !p.mute && p.volume > 0.0) {
            if !open.contains_key(&p.film)
                && let Some(s) = films(&p.film)
            {
                open.insert(p.film.clone(), Reading::new(s));
            }
        }
        let mut tunes = HashMap::new();
        for m in &cut.music {
            if !tunes.contains_key(&m.file)
                && let Some(s) = music(&m.file)
            {
                tunes.insert(m.file.clone(), Reading::new(s));
            }
        }
        Self {
            cut: cut.clone(),
            line: cut.line(),
            films: open,
            music: tunes,
            grains: HashMap::new(),
            voices: None,
            speaking: HashMap::new(),
        }
    }

    /// Gives pieces the sound of their camera.
    pub fn set_voices(&mut self, voices: Voices) {
        self.voices = Some(voices);
        self.speaking.clear();
    }

    pub fn is_silent(&self) -> bool {
        self.films.is_empty() && self.music.is_empty()
    }

    /// Changes the plan. Files that are open already stay open, new ones are asked for.
    pub fn change(
        &mut self,
        cut: &Cutting,
        mut films: impl FnMut(&str) -> Option<Box<dyn Samples>>,
        mut music: impl FnMut(&str) -> Option<Box<dyn Samples>>,
    ) {
        let (mut old, mut tunes) = (std::mem::take(&mut self.films), std::mem::take(&mut self.music));
        let mut next = Self::new(cut, |_| None, |_| None);
        for p in cut.pieces.iter().filter(|p| !p.mute && p.volume > 0.0) {
            if next.films.contains_key(&p.film) {
                continue;
            }
            if let Some(r) = old.remove(&p.film).or_else(|| films(&p.film).map(Reading::new)) {
                next.films.insert(p.film.clone(), r);
            }
        }
        for m in &cut.music {
            if next.music.contains_key(&m.file) {
                continue;
            }
            if let Some(r) = tunes.remove(&m.file).or_else(|| music(&m.file).map(Reading::new)) {
                next.music.insert(m.file.clone(), r);
            }
        }
        *self = next;
    }

    /// Fills `out` with pairs, beginning at the pair `from` of the film.
    pub fn mix(&mut self, from: i64, out: &mut [f32]) {
        out.fill(0.0);
        let n = out.len() as i64 / 2;
        let time = |i: i64| i as f64 / f64::from(RATE);
        let mut own = vec![0.0; out.len()];
        for i in 0..self.line.spans.len() {
            let span = self.line.spans[i];
            if span.ends() <= time(from) || span.begins >= time(from + n) {
                self.grains.remove(&i);
                self.speaking.remove(&i);
                continue;
            }
            let piece = &self.cut.pieces[span.piece];
            let Some(film) = self.films.get_mut(&piece.film).filter(|_| !piece.mute) else { continue };
            // The first pair of the piece, and what comes before it is left silent.
            let zero = (span.begins * f64::from(RATE)).round() as i64;
            let begin = from - zero;
            let plain = piece.ramp.is_empty() && !piece.back && (piece.speed - 1.0).abs() < 1e-4;
            if plain {
                film.read((piece.from * f64::from(RATE)).round() as i64 + begin, &mut own);
            } else if piece.voice {
                let mut last = self.grains.get(&i).copied();
                grains(film, begin, &mut own, &mut last, |t| piece.at(t));
                if let Some(g) = last {
                    self.grains.insert(i, g);
                }
            } else {
                slide(film, begin, &mut own, |t| piece.at(t).0);
            }
            if let Some(voices) = &self.voices {
                let new = || (from, voices(span.piece));
                let s = self.speaking.entry(i).or_insert_with(new);
                if s.0 != from {
                    *s = new();
                }
                if let Some(v) = &mut s.1 {
                    v(&mut own);
                }
                s.0 = from + n;
            }
            // The loudness changes slowly, so it is enough to ask for it now and then.
            const STEP: usize = 64;
            for (k, part) in own.chunks(STEP * 2).enumerate() {
                let at = from + (k * STEP) as i64;
                let (a, b) =
                    (self.cut.loud(&self.line, i, time(at)), self.cut.loud(&self.line, i, time(at + STEP as i64)));
                for (j, v) in part.iter().enumerate() {
                    out[k * STEP * 2 + j] += v * (a + (b - a) * (j / 2) as f32 / STEP as f32);
                }
            }
        }
        for m in &self.cut.music {
            let Some(tune) = self.music.get_mut(&m.file) else { continue };
            let file = tune.seconds();
            if m.at >= time(from + n) || m.ends(self.line.long, file) <= time(from) {
                continue;
            }
            let long = ((file - m.from) * f64::from(RATE)) as i64;
            let start = (m.from * f64::from(RATE)).round() as i64;
            let begin = from - (m.at * f64::from(RATE)).round() as i64;
            if m.again && long > i64::from(RATE) / 10 {
                // Around the end of the file it is read in two parts.
                let mut done = 0;
                while done < n {
                    let at = begin + done;
                    let k = if at < 0 { (-at).min(n - done) } else { (long - at % long).min(n - done) };
                    let part = &mut own[done as usize * 2..(done + k) as usize * 2];
                    if at < 0 {
                        part.fill(0.0)
                    } else {
                        tune.read(start + at % long, part)
                    }
                    done += k;
                }
            } else {
                tune.read(start + begin, &mut own);
            }
            for (i, (o, v)) in out.as_chunks_mut::<2>().0.iter_mut().zip(own.as_chunks::<2>().0).enumerate() {
                let k = m.loud(time(from + i as i64), self.line.long, file);
                *o = [o[0] + v[0] * k, o[1] + v[1] * k];
            }
        }
        out.iter_mut().for_each(|v| *v = soft(*v));
    }

    /// The loudest number of `parts` even stretches of a file, for a drawing.
    pub fn peaks(reading: &mut Reading, from: f64, to: f64, parts: usize) -> Vec<f32> {
        let mut some = vec![0.0; 2048];
        (0..parts)
            .map(|i| {
                let at = from + (to - from) * i as f64 / parts.max(1) as f64;
                let long = ((to - from) / parts.max(1) as f64 * f64::from(RATE)) as i64;
                // Four looks into each stretch say enough.
                (0..4)
                    .map(|k| {
                        reading.read((at * f64::from(RATE)) as i64 + long * k / 4, &mut some);
                        some.iter().fold(0.0f32, |a, v| a.max(v.abs()))
                    })
                    .fold(0.0, f32::max)
            })
            .collect()
    }
}

/// Loud places bend and do not break.
pub fn soft(v: f32) -> f32 {
    const FROM: f32 = 0.85;
    let a = v.abs();
    if a <= FROM { v } else { v.signum() * (FROM + (1.0 - FROM) * ((a - FROM) / (1.0 - FROM)).tanh()) }
}

/// As on a tape: quicker is higher, slower is lower.
fn slide(film: &mut Reading, begin: i64, out: &mut [f32], at: impl Fn(f64) -> f64) {
    let place = |i: i64| if i < 0 { -1.0 } else { at(i as f64 / f64::from(RATE)) * f64::from(RATE) };
    let n = out.len() as i64 / 2;
    let (a, b) = (place(begin.max(0)), place(begin + n));
    let first = a.min(b).floor() as i64 - 2;
    let mut some = vec![0.0; ((a.max(b).ceil() as i64 + 4 - first).max(8)) as usize * 2];
    film.read(first, &mut some);
    for (i, o) in (begin..).zip(out.as_chunks_mut::<2>().0) {
        *o = [0.0; 2];
        let p = place(i) - first as f64;
        if i < 0 || p < 1.0 || (p as usize + 2) * 2 + 1 >= some.len() {
            continue;
        }
        let (k, t) = (p as usize, p.fract() as f32);
        for (c, o) in o.iter_mut().enumerate() {
            let v = |d: usize| some[(k + d) * 2 + c - 2];
            let (p0, p1, p2, p3) = (v(0), v(1), v(2), v(3));
            // A line through four neighbours without corners.
            *o = p1 + 0.5 * t * (p2 - p0 + t * (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3 + t * (3.0 * (p1 - p2) + p3 - p0)));
        }
    }
}

/// Voices keep their height: short pieces of the sound are laid over each other, each moved a little until its waves lie
/// on those of the one before.
fn grains(film: &mut Reading, begin: i64, out: &mut [f32], last: &mut Option<Grain>, at: impl Fn(f64) -> (f64, f64)) {
    out.fill(0.0);
    let n = out.len() as i64 / 2;
    // Grain k begins at k * HOP and is two HOP long.
    let first = (begin - 2 * HOP + 1).div_euclid(HOP).max(-1);
    let end = (begin + n - 1).div_euclid(HOP);
    let mut buffer = vec![0.0; HOP as usize * 4];
    for k in first..=end {
        let start = k * HOP;
        let (t, fast) = at((start.max(0)) as f64 / f64::from(RATE));
        let dir = if fast < 0.0 { -1 } else { 1 };
        let mut wish = (t * f64::from(RATE)) as i64;
        if k < 0 {
            wish -= dir * HOP;
        }
        let from = match *last {
            Some(g) if g.number == k => g.from,
            Some(g) if g.number + 1 == k => fit(film, g.from + dir * HOP, wish, dir),
            // The one before the last is needed again at the seam of two calls.
            Some(g) if g.number == k + 1 => g.from - dir * HOP,
            _ => wish,
        };
        if last.is_none_or(|g| g.number < k || g.number > k + 1) {
            *last = Some(Grain { number: k, from });
        }
        let low = if dir > 0 { from } else { from - 2 * HOP + 1 };
        film.read(low, &mut buffer);
        for i in 0..2 * HOP {
            let o = start + i - begin;
            if o < 0 || o >= n || start + i < 0 {
                continue;
            }
            let w = (std::f32::consts::PI * (i as f32 + 0.5) / (2 * HOP) as f32).sin().powi(2);
            let s = if dir > 0 { i } else { 2 * HOP - 1 - i } as usize;
            out[o as usize * 2] += buffer[s * 2] * w;
            out[o as usize * 2 + 1] += buffer[s * 2 + 1] * w;
        }
    }
}

/// The place near `wish` that sounds most like what would come at `next`.
fn fit(film: &mut Reading, next: i64, wish: i64, dir: i64) -> i64 {
    // Every fourth number is enough to find waves of a voice.
    const EVERY: usize = 4;
    let mut a = vec![0.0; HOP as usize * 2];
    let mut b = vec![0.0; (HOP + 2 * NEAR) as usize * 2];
    let low = |from: i64, n: i64| if dir > 0 { from } else { from - n + 1 };
    film.read(low(next, HOP), &mut a);
    film.read(low(wish, HOP) - NEAR, &mut b);
    let mono = |v: &[f32]| -> Vec<f32> { v.chunks(2 * EVERY).map(|p| p[0] + p[1]).collect() };
    let (a, b) = (mono(&a), mono(&b));
    let score = |d: usize| {
        let part = &b[d..d + a.len()];
        let same: f32 = a.iter().zip(part).map(|(x, y)| x * y).sum();
        let loud: f32 = part.iter().map(|v| v * v).sum();
        same / (loud + 1e-6).sqrt()
    };
    let most = b.len() - a.len();
    let middle = most / 2;
    let mut best = (middle, score(middle) + 1e-4);
    for d in 0..=most {
        let s = score(d);
        if s > best.1 {
            best = (d, s);
        }
    }
    wish + (best.0 as i64 * EVERY as i64) - NEAR
}

#[cfg(test)]
mod tests {
    use yfcm_core::cut::{Join, JoinKind, Music, Piece};

    use super::*;

    fn tone(rate: u32, hz: f32, seconds: f32) -> Box<dyn Samples> {
        let n = (rate as f32 * seconds) as usize;
        let v = |i: usize| (std::f32::consts::TAU * hz * i as f32 / rate as f32).sin() * 0.5;
        Box::new(Held { rate, pairs: (0..n).flat_map(|i| [v(i), v(i)]).collect() })
    }
    /// The height of a tone, from how often it goes through zero upwards.
    fn height(v: &[f32]) -> f32 {
        let l: Vec<f32> = v.chunks(2).map(|p| p[0]).collect();
        let n = l.windows(2).filter(|w| w[0] < 0.0 && w[1] >= 0.0).count();
        n as f32 * RATE as f32 / l.len() as f32
    }
    fn loud(v: &[f32]) -> f32 {
        (v.iter().map(|v| v * v).sum::<f32>() / v.len() as f32).sqrt()
    }
    fn piece(from: f64, to: f64) -> Piece {
        Piece { film: "a".into(), from, to, ..Piece::default() }
    }
    fn all(cut: &Cutting, hz: f32) -> Vec<f32> {
        let mut m = Mixer::new(cut, |_| Some(tone(RATE, hz, 4.0)), |_| Some(tone(44_100, 220.0, 1.0)));
        let long = (cut.line().long * f64::from(RATE)) as usize;
        let mut out = Vec::new();
        // In small parts, as a player asks for it.
        for at in (0..long).step_by(1000) {
            let mut some = vec![0.0; 1000.min(long - at) * 2];
            m.mix(at as i64, &mut some);
            out.extend(some);
        }
        out
    }

    #[test]
    fn a_plain_piece_is_not_changed() {
        let cut = Cutting { pieces: vec![piece(1.0, 2.0)], ..Cutting::default() };
        let out = all(&cut, 440.0);
        let mut want = vec![0.0; out.len()];
        tone(RATE, 440.0, 4.0).read(48_000, &mut want);
        // The last millisecond goes down, so that no cut clicks.
        let far = out.iter().zip(&want).take(95_800).fold(0.0f32, |m, (a, b)| m.max((a - b).abs()));
        assert!(far == 0.0 && out[95_999].abs() < 0.02, "{far}");
    }

    #[test]
    fn another_rate_keeps_its_height() {
        let mut r = Reading::new(tone(44_100, 1000.0, 2.0));
        let mut v = vec![0.0; 96_000];
        r.read(9_600, &mut v);
        assert!((height(&v) - 1000.0).abs() < 3.0 && (loud(&v) - 0.3535).abs() < 0.004, "{} {}", height(&v), loud(&v));
        // Two reads have no seam.
        let mut one = vec![0.0; 2000];
        r.read(9_600 + 500, &mut one);
        assert!(one.iter().zip(&v[1000..]).all(|(a, b)| (a - b).abs() < 1e-5));
    }

    #[test]
    fn a_tape_goes_up_and_a_voice_stays() {
        for (speed, back) in [(2.0, false), (0.5, false), (1.5, true), (4.0, false)] {
            let mut p = piece(0.5, 3.5);
            p.speed = speed;
            p.back = back;
            p.voice = false;
            let tape = all(&Cutting { pieces: vec![p.clone()], ..Cutting::default() }, 300.0);
            assert!((height(&tape) - 300.0 * speed).abs() < 6.0 * speed, "{speed}: {}", height(&tape));
            p.voice = true;
            let voice = all(&Cutting { pieces: vec![p], ..Cutting::default() }, 300.0);
            assert!((height(&voice) - 300.0).abs() < 12.0, "{speed} {back}: {}", height(&voice));
            // Grains that fit take nothing away from each other.
            assert!((loud(&voice[4000..voice.len() - 4000]) - 0.3535).abs() < 0.03, "{speed}: {}", loud(&voice));
            assert_eq!(tape.len(), voice.len());
        }
    }

    #[test]
    fn joins_are_even_and_a_mute_piece_is_silent() {
        let mut b = piece(2.0, 4.0);
        b.join = Join { kind: JoinKind::Fade, long: 1.0 };
        let mut cut = Cutting { pieces: vec![piece(0.0, 2.0), b], ..Cutting::default() };
        let out = all(&cut, 440.0);
        assert_eq!(out.len(), 3 * 96_000);
        let part = |v: &[f32], s: f32| loud(&v[(s * 96_000.0) as usize..][..9_600]);
        assert!((part(&out, 0.3) - 0.3535).abs() < 0.01);
        assert!(part(&out, 1.45) > 0.25 && part(&out, 1.45) < 0.55);
        cut.pieces[1].mute = true;
        let out = all(&cut, 440.0);
        assert!(part(&out, 2.3) == 0.0 && part(&out, 0.3) > 0.3);
    }

    #[test]
    fn music_lies_under_it_and_begins_again() {
        let mut p = piece(0.0, 3.0);
        p.mute = true;
        let m = Music { file: "m".into(), at: 0.5, volume: 0.5, fade_out: 0.0, ..Music::default() };
        let mut cut = Cutting { pieces: vec![p], music: vec![m], ..Cutting::default() };
        let part = |v: &[f32], s: f32| loud(&v[(s * 96_000.0) as usize..][..9_600]);
        let out = all(&cut, 1.0);
        assert!(part(&out, 0.1) == 0.0 && (part(&out, 0.8) - 0.1768).abs() < 0.01 && part(&out, 2.0) == 0.0);
        cut.music[0].again = true;
        let out = all(&cut, 1.0);
        assert!((part(&out, 2.0) - 0.1768).abs() < 0.01 && (part(&out, 1.45) - 0.1768).abs() < 0.02);
    }

    #[test]
    fn a_camera_has_its_own_voice_for_its_pieces_alone() {
        let mut cut = Cutting { pieces: vec![piece(0.0, 1.0), piece(1.0, 2.0)], ..Cutting::default() };
        cut.pieces[1].volume = 0.5;
        let half: Voices = Box::new(|i| (i == 1).then(|| -> Voice { Box::new(|v| v.fill(0.25)) }));
        let mut m = Mixer::new(&cut, |_| Some(tone(RATE, 440.0, 4.0)), |_| None);
        m.set_voices(half);
        let mut v = vec![0.0; 2 * 48_000 * 2];
        m.mix(0, &mut v);
        assert!((loud(&v[..90_000]) - 0.3535).abs() < 0.01 && (v[140_000] - 0.125).abs() < 1e-3);
    }

    #[test]
    fn loud_places_bend() {
        assert_eq!((soft(0.5), soft(-0.8)), (0.5, -0.8));
        assert!(soft(3.0) <= 1.0 && soft(0.9) < 0.9 && soft(-2.0) >= -1.0);
        let mut r = Reading::new(tone(RATE, 100.0, 1.0));
        let p = Mixer::peaks(&mut r, 0.0, 2.0, 4);
        assert!(p[0] > 0.49 && p[3] == 0.0);
    }
}
