//! Draws the frames of a cut film, for the screen and for the file, with the same numbers.
use std::{
    path::{Path, PathBuf},
    sync::Arc,
};

use yfcm_core::{
    Recipe,
    cut::{Cutting, JoinKind, Line, Moment, Piece, Seen},
    parts::{Moment as When, Moved, Reel},
};
use yfcm_engine::{
    Look, Planes, Source,
    cutting::{Composer, Lay, Mixer, RATE, Samples, Voices},
    wgpu,
};
use yfcm_film::{Voice, Voicing};

use super::read::{FilmFacts, FilmFrame, FilmReader, open_film, open_sound};
use crate::rooms;

/// A film may be open twice, because a join can show two places of it at once.
const TWICE: usize = 2;
const OPEN: usize = 4;

struct Open {
    name: String,
    reader: FilmReader,
    planes: Planes,
    /// The picture that is on the card.
    now: Option<(Arc<FilmFrame>, Source)>,
    /// Where it was read last, and when that was.
    at: f64,
    used: u64,
}

struct Worn {
    /// The recipe as text, to see when it changes.
    text: String,
    look: Look,
}

pub struct Stage {
    folder: PathBuf,
    /// How the shot is developed, for pieces that say nothing.
    base: Recipe,
    cut: Cutting,
    line: Line,
    films: Vec<Open>,
    looks: Vec<Worn>,
    composer: Composer,
    turn: u64,
    /// The span that was made ready before it was seen.
    ready: Option<usize>,
}

impl Stage {
    pub fn new(folder: &Path, cut: Cutting, base: Recipe) -> Result<Self, String> {
        let gpu = rooms::gpu().map_err(|e| e.to_string())?;
        let line = cut.line();
        Ok(Self {
            folder: folder.to_owned(),
            base,
            line,
            cut,
            films: Vec::new(),
            looks: Vec::new(),
            composer: Composer::new(gpu),
            turn: 0,
            ready: None,
        })
    }

    pub fn change(&mut self, cut: Cutting) {
        self.line = cut.line();
        self.cut = cut;
        self.ready = None;
    }

    pub fn long(&self) -> f64 {
        self.line.long
    }

    /// Closes all films. They are opened again when they are needed.
    pub fn forget(&mut self) {
        self.films.clear();
    }

    fn open(&mut self, name: &str, at: f64, other: Option<usize>) -> Result<usize, String> {
        self.turn += 1;
        // The one that is nearest goes on, unless the other half of a join has it.
        let near = |o: &Open| if at >= o.at - 1e-3 { at - o.at } else { 1.0 + o.at - at };
        let own: Vec<usize> = (0..self.films.len()).filter(|i| self.films[*i].name == name).collect();
        let free = own.iter().copied().filter(|i| Some(*i) != other);
        let best = free.min_by(|a, b| near(&self.films[*a]).total_cmp(&near(&self.films[*b])));
        if let Some(i) = best.filter(|i| own.len() >= TWICE || near(&self.films[*i]) < 1.5) {
            return Ok(i);
        }
        if self.films.len() >= OPEN
            && let Some(i) = (0..self.films.len()).filter(|i| Some(*i) != other).min_by_key(|i| self.films[*i].used)
        {
            let new = open_film(&self.folder.join(name))?;
            self.films[i] = Open { name: name.into(), reader: new, planes: Planes::default(), now: None, at, used: 0 };
            return Ok(i);
        }
        let reader = open_film(&self.folder.join(name))?;
        self.films.push(Open { name: name.into(), reader, planes: Planes::default(), now: None, at, used: 0 });
        Ok(self.films.len() - 1)
    }

    /// Reads the picture that belongs to `seen` onto the card, and says which film has it.
    fn read(&mut self, seen: &Seen, other: Option<usize>) -> Result<usize, String> {
        let piece = &self.cut.pieces[seen.piece];
        let (name, back) = (piece.film.clone(), seen.fast < 0.0);
        // The very end belongs to the picture before it.
        let at = seen.film.min(piece.to - 1e-3).max(piece.from).max(0.0);
        let i = self.open(&name, at, other)?;
        let turn = self.turn;
        let o = &mut self.films[i];
        let frame = o.reader.at(at, back)?;
        (o.at, o.used) = (at, turn);
        if o.now.as_ref().is_none_or(|(f, _)| !Arc::ptr_eq(f, &frame)) {
            let source = frame.source(&self.composer.gpu(), &mut o.planes).map_err(|e| e.to_string())?;
            o.now = Some((frame, source));
        }
        Ok(i)
    }

    /// The recipe of a piece, without what belongs to a photo alone.
    pub fn recipe(&self, piece: usize) -> Recipe {
        let mut r = self.cut.pieces.get(piece).and_then(|p| p.recipe.clone()).unwrap_or_else(|| self.base.clone());
        if let Some(e) = &mut r.edit {
            e.crop = None;
        }
        r.layers = None;
        r
    }

    /// What moves in the camera of a piece, if anything does.
    fn reel(&self, piece: usize) -> Option<Reel> {
        let own = self.cut.pieces.get(piece).and_then(|p| p.recipe.as_ref()).unwrap_or(&self.base);
        own.reel.clone().filter(|r| r.fps > 0.0 || !r.is_nothing())
    }

    fn look(&mut self, piece: usize) -> (Look, u32) {
        let recipe = self.recipe(piece);
        let text = recipe.write();
        if let Some(i) = self.looks.iter().position(|w| w.text == text) {
            // The newest stand at the end.
            let w = self.looks.remove(i);
            self.looks.push(w);
        } else {
            if self.looks.len() >= 6 {
                self.looks.remove(0);
            }
            let look = Look::at_home(&self.composer.gpu(), &recipe, &rooms::home());
            self.looks.push(Worn { text, look });
        }
        let look = self.looks.last().map(|w| w.look.clone());
        (look.unwrap_or_else(|| Look::of(&self.composer.gpu(), &recipe)), recipe.seed)
    }

    /// Facts of the first film.
    pub fn facts(&mut self) -> Result<FilmFacts, String> {
        let p = self.cut.pieces.first().cloned().ok_or("there is nothing in this film")?;
        let i = self.open(&p.film, p.from, None)?;
        Ok(self.films[i].reader.facts().clone())
    }

    /// Width to height of the whole.
    pub fn ratio(&mut self) -> Result<f32, String> {
        if self.cut.ratio > 0.0 {
            return Ok(self.cut.ratio.clamp(0.1, 10.0));
        }
        let f = self.facts()?;
        let quarters = f.quarters + self.cut.pieces.first().map_or(0, |p| p.quarters);
        let r = f.wide.max(1) as f32 / f.high.max(1) as f32;
        Ok(if quarters % 2 == 1 { 1.0 / r } else { r })
    }

    /// Pictures in a second.
    pub fn pace(&mut self) -> Result<f64, String> {
        if self.cut.pace > 0.0 {
            return Ok(f64::from(self.cut.pace).clamp(1.0, 240.0));
        }
        let fps = self.facts()?.fps;
        // What was filmed for slow motion is seen like other films.
        Ok(if fps > 61.0 { if (fps / 25.0).fract() < 0.01 { 25.0 } else { 30.0 } } else { fps.max(1.0) })
    }

    /// The size with a longest side of `longest`, or that of the first film. Films have even sizes.
    pub fn size(&mut self, longest: u32) -> Result<(u32, u32), String> {
        let ratio = self.ratio()?;
        let longest = if longest > 0 {
            longest
        } else {
            let f = self.facts()?;
            // As many pixels as the cut of the first piece has.
            let quarters = f.quarters % 2 == 1;
            let (w, h) = if quarters { (f.high, f.wide) } else { (f.wide, f.high) };
            let c = self.cut.pieces[0].crop(0.0, (w as f32, h as f32), ratio);
            let (w, h) = c.size((w as f32, h as f32));
            w.max(h).round() as u32
        };
        let (w, h) = if ratio >= 1.0 {
            (longest as f32, longest as f32 / ratio)
        } else {
            (longest as f32 * ratio, longest as f32)
        };
        let even = |v: f32| ((v / 2.0).round() as u32 * 2).max(2);
        Ok((even(w), even(h)))
    }

    /// Draws what is seen at `t` and leaves it on the card.
    pub fn draw(&mut self, t: f64, size: (u32, u32)) -> Result<wgpu::Texture, String> {
        let pace = self.pace()?;
        let ratio = size.0 as f32 / size.1 as f32;
        let m: Moment = self.cut.at(&self.line, t);
        let mut two = Vec::new();
        let mut other = None;
        for seen in [m.first, m.second] {
            two.push(match seen {
                Some(s) => {
                    let reel = self.reel(s.piece);
                    let (s, moved) = moving(&self.line, &self.cut, s, t, reel.as_ref());
                    let film = self.read(&s, other)?;
                    other = Some(film);
                    Some((s, film, self.look(s.piece), moved))
                }
                None => None,
            });
        }
        let lays: Vec<Option<Lay<'_>>> = two
            .iter()
            .map(|t| {
                let (s, film, (look, seed), moved) = t.as_ref()?;
                let open = &self.films[*film];
                let (_, source) = open.now.as_ref()?;
                let piece = &self.cut.pieces[s.piece];
                let mut lay = Lay {
                    source,
                    look,
                    quarters: open.reader.facts().quarters,
                    mirror: false,
                    crop: Default::default(),
                    whole: piece.whole,
                    seed: *seed,
                    // Grain and dust belong to the picture of the film, and a slower film has slower ones.
                    frame: (s.film * open.reader.facts().fps.min(pace.max(24.0))) as u32,
                    moved: *moved,
                };
                lay.crop = piece.crop(s.part, lay.upright(), ratio);
                Some(lay)
            })
            .collect();
        let dice = m.second.or(m.first).map_or(0, |s| self.cut.pieces[s.piece].id.wrapping_mul(7919).wrapping_add(13));
        let how = (m.join, m.part, dice);
        self.composer.draw(size, lays[0].as_ref(), lays[1].as_ref(), how).map_err(|e| e.to_string())
    }

    /// Makes the piece ready that begins soon, so that its first picture does not come late. It costs one picture.
    pub fn prepare(&mut self, t: f64) {
        const SOON: f64 = 0.6;
        let next = self.line.spans.iter().position(|s| s.begins > t && s.begins < t + SOON);
        let Some(i) = next.filter(|i| self.ready != Some(*i)) else { return };
        self.ready = Some(i);
        let span = self.line.spans[i];
        let seen = self.cut.seen(&span, span.begins);
        let goes_on = i > 0 && {
            let before = self.cut.seen(&self.line.spans[i - 1], span.begins);
            let (a, b) = (&self.cut.pieces[before.piece], &self.cut.pieces[seen.piece]);
            a.film == b.film && span.join == JoinKind::Cut && (before.film - seen.film).abs() < 0.2
        };
        if !goes_on {
            let busy = self.films.iter().enumerate().max_by_key(|(_, o)| o.used).map(|(i, _)| i);
            // When it cannot be read, that is said when it is seen.
            let _ = self.read(&seen, busy);
        }
        let _ = self.look(seen.piece);
    }

    pub fn composer(&mut self) -> &mut Composer {
        &mut self.composer
    }

    pub fn cut(&self) -> &Cutting {
        &self.cut
    }

    /// The upright picture of a piece at a moment, as it is in the film: no look, no cut.
    pub fn bare(&mut self, t: f64) -> Result<(Arc<FilmFrame>, u8, Seen, Piece), String> {
        let m = self.cut.at(&self.line, t);
        let seen = if m.part > 0.5 { m.second.or(m.first) } else { m.first.or(m.second) };
        let seen = seen.ok_or("there is nothing in this film")?;
        let i = self.read(&seen, None)?;
        let o = &self.films[i];
        let frame = o.now.as_ref().map(|n| n.0.clone()).ok_or("no picture")?;
        Ok((frame, o.reader.facts().quarters, seen, self.cut.pieces[seen.piece].clone()))
    }
}

/// What the camera of a piece does at the moment `t`: which picture of the film stands in its gate, and how it stands there.
fn moving(line: &Line, cut: &Cutting, mut seen: Seen, t: f64, reel: Option<&Reel>) -> (Seen, Option<Moved>) {
    let Some(reel) = reel else { return (seen, None) };
    let Some(span) = line.spans.iter().find(|s| s.piece == seen.piece) else { return (seen, None) };
    let since = (t - span.begins).max(0.0);
    let piece = &cut.pieces[seen.piece];
    let pace = if reel.fps > 0.0 { f64::from(reel.fps) } else { 24.0 };
    let frame = (since * pace + 1e-6) as u32;
    // A slow camera shows each picture for longer, and a slide stands until the next one falls.
    let stands = match reel.slide(since as f32) {
        Some(slide) => Some(f64::from(slide) * f64::from(reel.hold.max(0.5))),
        None => (reel.fps > 0.0).then(|| f64::from(frame) / pace),
    };
    if let Some(at) = stands {
        seen.film = cut.seen(span, span.begins + at).film;
    }
    let (first, last) = (std::ptr::eq(span, &line.spans[0]), line.spans.last().is_some_and(|s| std::ptr::eq(s, span)));
    let left = (span.ends() - t).max(0.0) as f32;
    let ends = (last && left < reel.end.long()).then(|| reel.end.long() - left);
    let seed = piece.id.wrapping_mul(7919).wrapping_add(29);
    (seen, Some(reel.at(When { time: since as f32, frame, begun: first, ends }, seed)))
}

/// The sound of the cameras, for the pieces that were filmed with one that has its own.
fn voices(cut: &Cutting, base: &Recipe) -> Voices {
    let all: Vec<Option<(Voice, f32, f32, u32)>> = cut
        .pieces
        .iter()
        .map(|p| {
            let reel = p.recipe.as_ref().unwrap_or(base).reel.as_ref()?;
            let voice = Voice::of(&reel.voice);
            (voice != Voice::Clean && p.voice).then_some((voice, reel.fps, reel.hold, p.id))
        })
        .collect();
    Box::new(move |i| {
        let (voice, fps, hold, seed) = all.get(i).copied().flatten()?;
        let mut v = Voicing::new(voice, RATE, 2, fps, hold, seed);
        Some(Box::new(move |s: &mut [f32]| v.go(s)))
    })
}

/// The sound of a cut film whose files lie in `folder`.
pub fn mixer(folder: &Path, cut: &Cutting, base: &Recipe) -> Mixer {
    let open = |name: &str| -> Option<Box<dyn Samples>> { open_sound(&folder.join(name)) };
    let mut mixer = Mixer::new(cut, open, open);
    mixer.set_voices(voices(cut, base));
    mixer
}

pub fn remix(mixer: &mut Mixer, folder: &Path, cut: &Cutting, base: &Recipe) {
    let open = |name: &str| -> Option<Box<dyn Samples>> { open_sound(&folder.join(name)) };
    mixer.change(cut, open, open);
    mixer.set_voices(voices(cut, base));
}
