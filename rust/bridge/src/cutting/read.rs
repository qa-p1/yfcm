//! Films as files, whoever opens them: which frame is seen at a moment, forwards, backwards and in jumps.
use std::{collections::VecDeque, path::Path, sync::Arc};

use yfcm_engine::{EngineError, Gpu, Mix, Plane, Planes, Source, cutting::Samples};

/// What a film says about itself.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct FilmFacts {
    /// As the pictures lie in the file.
    pub wide: u32,
    pub high: u32,
    /// Quarters clockwise that bring them upright.
    pub quarters: u8,
    pub fps: f64,
    pub seconds: f64,
    pub sound: bool,
    pub codec: String,
}

/// One picture of a film.
pub struct FilmFrame {
    /// Seconds from the beginning of the film.
    pub time: f64,
    pub wide: u32,
    pub high: u32,
    pub pixels: FilmPixels,
}
pub enum FilmPixels {
    /// Four bytes for each pixel.
    Screen(Vec<u8>),
    /// Brightness, and colour in half size with blue and red beside each other. `deep` has 16 bits for each number.
    Feed { y: Vec<u8>, y_line: u32, c: Vec<u8>, c_line: u32, mix: Mix, deep: bool },
}
impl FilmFrame {
    fn bytes(&self) -> usize {
        match &self.pixels {
            FilmPixels::Screen(v) => v.len(),
            FilmPixels::Feed { y, c, .. } => y.len() + c.len(),
        }
    }

    /// Brings it onto the graphics card. `planes` are used again for the next one.
    pub fn source(&self, gpu: &Arc<Gpu>, planes: &mut Planes) -> Result<Source, EngineError> {
        match &self.pixels {
            FilmPixels::Screen(rgba) => Source::screen(gpu, self.wide, self.high, rgba),
            FilmPixels::Feed { y, y_line, c, c_line, mix, deep } => {
                let (y, c) = (Plane { data: y, line: *y_line }, Plane { data: c, line: *c_line });
                planes.feed_of(gpu, (self.wide, self.high), y, c, *mix, *deep)
            }
        }
    }
}

/// What the code of a system has to give.
pub trait Frames: Send {
    fn facts(&self) -> &FilmFacts;
    /// The next picture of [`Self::next`] is the one that is seen at `time`, or one before it.
    fn seek(&mut self, time: f64) -> Result<(), String>;
    /// The next picture in the order in which they are seen. Nothing at the end.
    fn next(&mut self) -> Result<Option<FilmFrame>, String>;
    /// A picture near `time`, as quick as it can be had. `longest` pixels are enough.
    fn near(&mut self, time: f64, longest: u32) -> Option<FilmFrame>;
    /// Each picture stands alone, so a jump costs nothing.
    fn jumps(&self) -> bool {
        false
    }
}

/// So much further it is quicker to jump than to go on.
const JUMP: f64 = 1.5;
/// Memory for the pictures of a way back.
const BACK: usize = 120 << 20;

/// Knows which picture of a film is seen at a moment.
pub struct FilmReader {
    inner: Box<dyn Frames>,
    /// Pictures one after the other. The last one only says until when the one before it is seen.
    kept: VecDeque<Arc<FilmFrame>>,
    over: bool,
}

impl FilmReader {
    pub fn new(inner: Box<dyn Frames>) -> Self {
        Self { inner, kept: VecDeque::new(), over: false }
    }

    pub fn facts(&self) -> &FilmFacts {
        self.inner.facts()
    }

    pub fn near(&mut self, time: f64, longest: u32) -> Option<FilmFrame> {
        self.inner.near(time, longest)
    }

    fn known(&self, time: f64) -> Option<Arc<FilmFrame>> {
        let i = self.kept.iter().rposition(|f| f.time <= time)?;
        // After the last one nobody knows, unless the film is over.
        (i + 1 < self.kept.len() || self.over).then(|| self.kept[i].clone())
    }

    fn jump(&mut self, to: f64) -> Result<(), String> {
        self.kept.clear();
        self.over = false;
        self.inner.seek(to.max(0.0))
    }

    /// The picture that is seen at `time`. `back` when the next one that is asked for will be an earlier one.
    pub fn at(&mut self, time: f64, back: bool) -> Result<Arc<FilmFrame>, String> {
        let time = time.max(0.0);
        // A hair before the next picture it is the next one: times of files are rounded.
        let time = time + 1e-4;
        if let Some(f) = self.known(time) {
            return Ok(f);
        }
        let step = 1.0 / self.facts().fps.clamp(1.0, 1000.0);
        let last = self.kept.back().map(|f| f.time);
        let goes_on = last.is_some_and(|l| time >= l && time - l < if self.inner.jumps() { step * 1.5 } else { JUMP });
        if back && !goes_on {
            // The pictures before it are wanted next, so a stretch is read forwards and kept.
            let each = self.kept.front().map_or(4 << 20, |f| f.bytes().max(1));
            let many = (BACK / each).clamp(4, 60) as f64;
            let from = if self.inner.jumps() { time } else { (time - many * step).max(0.0) };
            self.jump(from)?;
        } else if !goes_on {
            self.jump(time)?;
        }
        let most = if back { BACK } else { 0 };
        while !self.over {
            match self.inner.next()? {
                Some(f) => {
                    let end = f.time > time;
                    // The first picture of a film may begin a little late.
                    self.kept.push_back(Arc::new(f));
                    if end && self.kept.len() > 1 {
                        break;
                    }
                }
                None => self.over = true,
            }
            while self.kept.len() > 2 && self.kept.iter().map(|f| f.bytes()).sum::<usize>() > most {
                self.kept.pop_front();
            }
        }
        while !back && self.kept.len() > 2 {
            self.kept.pop_front();
        }
        self.known(time).or_else(|| self.kept.front().cloned()).ok_or_else(|| "this film has no picture there".into())
    }
}

/// Opens a film with our own reader or with the system.
pub fn open_film(path: &Path) -> Result<FilmReader, String> {
    super::system::film(path).map(FilmReader::new)
}

/// Opens the sound of a film or of a file with music.
pub fn open_sound(path: &Path) -> Option<Box<dyn Samples>> {
    // What the system reads it reads well. Our own readers know the rest.
    super::tunes::open(path).or_else(|| super::system::sound(path))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A film whose pictures hold only their number, and that counts what it is asked for.
    struct Test {
        facts: FilmFacts,
        count: u32,
        at: u32,
        jumps: Arc<std::sync::atomic::AtomicU32>,
        read: Arc<std::sync::atomic::AtomicU32>,
    }
    impl Frames for Test {
        fn facts(&self) -> &FilmFacts {
            &self.facts
        }
        fn seek(&mut self, time: f64) -> Result<(), String> {
            self.jumps.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
            // Only every tenth picture stands alone.
            self.at = (time * self.facts.fps) as u32 / 10 * 10;
            Ok(())
        }
        fn next(&mut self) -> Result<Option<FilmFrame>, String> {
            if self.at >= self.count {
                return Ok(None);
            }
            self.read.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
            let n = self.at;
            self.at += 1;
            let time = f64::from(n) / self.facts.fps;
            Ok(Some(FilmFrame { time, wide: 1, high: 1, pixels: FilmPixels::Screen(vec![n as u8; 4]) }))
        }
        fn near(&mut self, _: f64, _: u32) -> Option<FilmFrame> {
            None
        }
    }
    fn film(count: u32) -> (FilmReader, Arc<std::sync::atomic::AtomicU32>, Arc<std::sync::atomic::AtomicU32>) {
        let (jumps, read) = (Arc::default(), Arc::default());
        let facts = FilmFacts { fps: 30.0, seconds: f64::from(count) / 30.0, ..FilmFacts::default() };
        let t = Test { facts, count, at: 0, jumps: Arc::clone(&jumps), read: Arc::clone(&read) };
        (FilmReader::new(Box::new(t)), jumps, read)
    }
    fn number(f: &FilmFrame) -> u8 {
        match &f.pixels {
            FilmPixels::Screen(v) => v[0],
            FilmPixels::Feed { .. } => 255,
        }
    }

    #[test]
    fn forwards_each_picture_is_read_once() {
        let (mut f, jumps, read) = film(60);
        for i in 0..240 {
            let t = f64::from(i) / 120.0;
            assert_eq!(number(&f.at(t, false).unwrap()), (i / 4) as u8, "{t}");
        }
        // After the end the last one stays.
        assert_eq!(number(&f.at(9.0, false).unwrap()), 59);
        let n = |a: &std::sync::atomic::AtomicU32| a.load(std::sync::atomic::Ordering::Relaxed);
        assert_eq!((n(&jumps), n(&read)), (1, 60));
    }

    #[test]
    fn backwards_few_are_read_twice() {
        let (mut f, _, read) = film(200);
        for i in (0..200).rev() {
            assert_eq!(number(&f.at((f64::from(i) + 0.5) / 30.0, true).unwrap()), i as u8);
        }
        assert!(read.load(std::sync::atomic::Ordering::Relaxed) < 500);
    }

    #[test]
    fn jumps_land_where_they_should() {
        let (mut f, ..) = film(200);
        for i in [150, 3, 77, 78, 76, 199, 0, 45] {
            assert_eq!(number(&f.at(f64::from(i) / 30.0, false).unwrap()), i as u8);
        }
    }
}
