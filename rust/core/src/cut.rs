//! How a film is cut: a list of pieces of films, how one goes over into the next, and music under them. The films
//! themselves are never touched. No pictures and no files here, only times.
use serde::{Deserialize, Serialize};

use crate::{
    Recipe,
    parts::{Crop, kindly},
};

pub const CUT_VERSION: u32 = 1;

/// The shortest piece, in seconds as they are seen.
pub const SHORTEST: f64 = 0.04;
pub const SLOWEST: f32 = 0.1;
pub const FASTEST: f32 = 8.0;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Cutting {
    pub version: u32,
    /// Width to height. 0 is the shape of the first piece.
    pub ratio: f32,
    /// Pictures in a second. 0 takes those of the first film.
    pub pace: f32,
    pub pieces: Vec<Piece>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub music: Vec<Music>,
    /// How the first piece comes and how the last one goes.
    #[serde(skip_serializing_if = "Join::is_none")]
    pub open: Join,
    #[serde(skip_serializing_if = "Join::is_none")]
    pub close: Join,
    /// What a newer yfcm wrote.
    #[serde(flatten)]
    pub rest: serde_json::Map<String, serde_json::Value>,
}
impl Default for Cutting {
    fn default() -> Self {
        Self {
            version: CUT_VERSION,
            ratio: 0.0,
            pace: 0.0,
            pieces: Vec::new(),
            music: Vec::new(),
            open: Join::default(),
            close: Join::default(),
            rest: Default::default(),
        }
    }
}

/// A part of one film.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Piece {
    /// For the page, so that a piece stays itself while others move.
    pub id: u32,
    /// Its name in the folder of the shot.
    pub film: String,
    /// Seconds of the film.
    pub from: f64,
    pub to: f64,
    pub speed: f32,
    /// Speeds along the piece in place of the one above: where in the piece (0 to 1), and how fast.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub ramp: Vec<[f32; 2]>,
    /// From its end to its beginning.
    #[serde(skip_serializing_if = "no")]
    pub back: bool,
    /// How it is developed. Without one it is developed like the shot.
    #[serde(deserialize_with = "kindly", skip_serializing_if = "Option::is_none")]
    pub recipe: Option<Recipe>,
    /// Where the picture is cut out of the film. One place stands still, several are a movement.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub places: Vec<Place>,
    /// Nothing is cut away, and the rest of the picture is filled with a soft copy.
    #[serde(skip_serializing_if = "no")]
    pub whole: bool,
    #[serde(skip_serializing_if = "none")]
    pub quarters: u8,
    #[serde(skip_serializing_if = "no")]
    pub mirror: bool,
    pub volume: f32,
    #[serde(skip_serializing_if = "no")]
    pub mute: bool,
    /// Voices stay as high as they are when the speed is another one. Without it they go up and down as on a tape.
    #[serde(skip_serializing_if = "is")]
    pub voice: bool,
    /// How the piece before goes over into this one.
    #[serde(skip_serializing_if = "Join::is_none")]
    pub join: Join,
    #[serde(flatten)]
    pub rest: serde_json::Map<String, serde_json::Value>,
}
impl Default for Piece {
    fn default() -> Self {
        Self {
            id: 0,
            film: String::new(),
            from: 0.0,
            to: 0.0,
            speed: 1.0,
            ramp: Vec::new(),
            back: false,
            recipe: None,
            places: Vec::new(),
            whole: false,
            quarters: 0,
            mirror: false,
            volume: 1.0,
            mute: false,
            voice: true,
            join: Join::default(),
            rest: Default::default(),
        }
    }
}
fn no(v: &bool) -> bool {
    !*v
}
fn is(v: &bool) -> bool {
    *v
}
fn none(v: &u8) -> bool {
    *v == 0
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum JoinKind {
    /// One picture after the other.
    #[default]
    Cut,
    /// One becomes the other.
    Fade,
    /// Through black.
    Dip,
    /// Through white, as when a lamp goes on.
    Flash,
    /// Light falls onto the film: from one side,
    Burn,
    /// from holes that grow,
    Holes,
    /// and in one hot flare over all of it.
    Flare,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Join {
    #[serde(deserialize_with = "known_kind")]
    pub kind: JoinKind,
    /// Seconds.
    pub long: f32,
}
impl Default for Join {
    fn default() -> Self {
        Self { kind: JoinKind::Cut, long: 0.5 }
    }
}
impl Join {
    fn is_none(&self) -> bool {
        *self == Self::default()
    }
}
/// A kind that a newer yfcm knows is a plain cut here.
fn known_kind<'de, D: serde::Deserializer<'de>>(d: D) -> Result<JoinKind, D::Error> {
    let v = serde_json::Value::deserialize(d)?;
    Ok(serde_json::from_value(v).unwrap_or_default())
}

/// A cut of the picture at a moment of the piece.
#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Place {
    /// 0 is the beginning of the piece as it is seen, 1 its end.
    pub at: f32,
    /// The middle, in parts of the upright film.
    pub x: f32,
    pub y: f32,
    /// 1 is the largest cut of this shape, 0.5 is half as wide.
    pub size: f32,
    /// Degrees.
    pub turn: f32,
}
impl Default for Place {
    fn default() -> Self {
        Self { at: 0.0, x: 0.5, y: 0.5, size: 1.0, turn: 0.0 }
    }
}

/// Sound from a file of the person.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Music {
    pub id: u32,
    pub file: String,
    /// What it was called before it was copied.
    #[serde(skip_serializing_if = "String::is_empty")]
    pub name: String,
    /// Seconds of the file that are left out at its beginning.
    pub from: f64,
    /// When it begins in the film.
    pub at: f64,
    /// How long it plays. 0 is until the film or the music ends.
    pub long: f64,
    pub volume: f32,
    pub fade_in: f32,
    pub fade_out: f32,
    /// Begins again when it is over.
    pub again: bool,
}
impl Default for Music {
    fn default() -> Self {
        Self {
            id: 0,
            file: String::new(),
            name: String::new(),
            from: 0.0,
            at: 0.0,
            long: 0.0,
            volume: 1.0,
            fade_in: 0.0,
            fade_out: 1.0,
            again: false,
        }
    }
}
impl Music {
    /// How loud it is at `t` of a film that is `film` seconds long. `file` is the length of the file, 0 when not known.
    pub fn loud(&self, t: f64, film: f64, file: f64) -> f32 {
        let end = self.ends(film, file);
        if t < self.at || t >= end {
            return 0.0;
        }
        let up = if self.fade_in > 0.0 { ((t - self.at) as f32 / self.fade_in).min(1.0) } else { 1.0 };
        let down = if self.fade_out > 0.0 { ((end - t) as f32 / self.fade_out).min(1.0) } else { 1.0 };
        // Even to the ear, not to the numbers.
        self.volume.clamp(0.0, 2.0) * (up * down).powi(2)
    }

    pub fn ends(&self, film: f64, file: f64) -> f64 {
        let left = if file > 0.0 && !self.again { (file - self.from).max(0.0) } else { f64::MAX };
        let long = if self.long > 0.0 { self.long.min(left) } else { left };
        (self.at + long).min(film)
    }
}

impl Piece {
    /// Seconds of the film.
    pub fn film_long(&self) -> f64 {
        (self.to - self.from).max(0.0)
    }

    /// The stretches of the piece: how much of the film each has, its speed at the beginning and at the end. In between
    /// the speed changes evenly with the time that is seen.
    fn stretches(&self) -> Vec<(f64, f64, f64)> {
        let sane = |v: f32| if v.is_finite() { f64::from(v.clamp(SLOWEST, FASTEST)) } else { 1.0 };
        let all = self.film_long();
        let mut points: Vec<(f64, f64)> = self
            .ramp
            .iter()
            .filter(|p| p[0].is_finite())
            .map(|p| (f64::from(p[0].clamp(0.0, 1.0)), sane(p[1])))
            .collect();
        points.sort_by(|a, b| a.0.total_cmp(&b.0));
        let (Some(first), Some(last)) = (points.first().copied(), points.last().copied()) else {
            let v = sane(self.speed);
            return vec![(all, v, v)];
        };
        points.insert(0, (0.0, first.1));
        points.push((1.0, last.1));
        points.windows(2).filter(|w| w[1].0 > w[0].0).map(|w| ((w[1].0 - w[0].0) * all, w[0].1, w[1].1)).collect()
    }

    /// Seconds that it is seen.
    pub fn long(&self) -> f64 {
        self.stretches().iter().map(|(l, a, b)| 2.0 * l / (a + b)).sum()
    }

    /// The moment of the film that is seen `t` seconds after the piece began, and how fast it goes there. Backwards the
    /// speed is negative.
    pub fn at(&self, t: f64) -> (f64, f64) {
        let mut left = t.max(0.0);
        let (mut gone, mut fast) = (0.0, 1.0);
        for (l, a, b) in self.stretches() {
            let long = 2.0 * l / (a + b);
            if left <= long && long > 0.0 {
                gone += a * left + (b - a) * left * left / (2.0 * long);
                fast = a + (b - a) * left / long;
                left = 0.0;
                break;
            }
            left -= long;
            gone += l;
            fast = b;
        }
        if left > 0.0 {
            gone = self.film_long();
        }
        let gone = gone.clamp(0.0, self.film_long());
        if self.back { (self.to - gone, -fast) } else { (self.from + gone, fast) }
    }

    /// The other way: when a moment of the film is seen, in seconds after the piece began.
    pub fn when(&self, film: f64) -> f64 {
        let mut left = if self.back { self.to - film } else { film - self.from }.clamp(0.0, self.film_long());
        let mut gone = 0.0;
        for (l, a, b) in self.stretches() {
            let long = 2.0 * l / (a + b);
            if left <= l && l > 0.0 {
                // a t + (b - a) t^2 / 2 long = left
                let k = (b - a) / (2.0 * long);
                let t =
                    if k.abs() < 1e-9 { left / a } else { 2.0 * left / (a + (a * a + 4.0 * k * left).max(0.0).sqrt()) };
                return gone + t;
            }
            left -= l;
            gone += long;
        }
        gone
    }

    /// Where the picture is cut at a part of the piece from 0 to 1.
    pub fn place(&self, part: f32) -> Place {
        let mut all = self.places.clone();
        all.sort_by(|a, b| a.at.total_cmp(&b.at));
        let part = part.clamp(0.0, 1.0);
        let next = all.iter().position(|p| p.at > part);
        match (next, all.first(), all.last()) {
            (_, None, _) | (_, _, None) => Place::default(),
            (Some(0), Some(first), _) => *first,
            (None, _, Some(last)) => *last,
            (Some(i), ..) => {
                let (a, b) = (all[i - 1], all[i]);
                let t = (part - a.at) / (b.at - a.at).max(1e-6);
                // It starts and stops gently.
                let t = t * t * (3.0 - 2.0 * t);
                let mix = |a: f32, b: f32| a + (b - a) * t;
                // Even to the eye: from 1 to 0.5 is as far as from 0.5 to 0.25.
                let size = mix(a.size.max(0.01).ln(), b.size.max(0.01).ln()).exp();
                Place { at: part, x: mix(a.x, b.x), y: mix(a.y, b.y), size, turn: mix(a.turn, b.turn) }
            }
        }
    }

    /// The cut of a film of `size` (upright, before the quarters of the piece) that has the shape `ratio`.
    pub fn crop(&self, part: f32, size: (f32, f32), ratio: f32) -> Crop {
        let p = self.place(part);
        let turned = self.quarters % 2 == 1;
        // A cut that is turned afterwards has to be cut lying.
        let ratio = if turned { 1.0 / ratio } else { ratio };
        let (w, h) = size;
        let (wide, high) = if w / h > ratio { (h * ratio / w, 1.0) } else { (1.0, w / ratio / h) };
        let k = p.size.clamp(0.05, 1.0);
        let c = Crop {
            x: p.x,
            y: p.y,
            wide: wide * k,
            high: high * k,
            angle: p.turn,
            quarters: self.quarters % 4,
            mirror: self.mirror,
            ..Crop::default()
        };
        c.fitted(size)
    }
}

/// A piece and when it is seen.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Span {
    pub piece: usize,
    pub begins: f64,
    pub long: f64,
    /// How long it is seen together with the piece before.
    pub lead: f64,
    pub join: JoinKind,
}
impl Span {
    pub fn ends(&self) -> f64 {
        self.begins + self.long
    }
}

/// One piece at one moment.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Seen {
    pub piece: usize,
    /// The moment of its film.
    pub film: f64,
    /// 0 to 1 through the piece.
    pub part: f32,
    /// How fast it goes, negative when backwards.
    pub fast: f64,
}

/// What is seen at one moment: one piece, or two and how far the second has come.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Moment {
    pub first: Option<Seen>,
    pub second: Option<Seen>,
    pub join: JoinKind,
    /// 0 is all of the first, 1 all of the second.
    pub part: f32,
}

/// All pieces on one line of time.
#[derive(Clone, Debug, PartialEq)]
pub struct Line {
    pub spans: Vec<Span>,
    pub long: f64,
    open: (JoinKind, f64),
    close: (JoinKind, f64),
}

impl Cutting {
    pub fn read(json: &str) -> Result<Self, serde_json::Error> {
        serde_json::from_str(json)
    }

    pub fn write(&self) -> String {
        serde_json::to_string_pretty(self).unwrap_or_default()
    }

    pub fn line(&self) -> Line {
        let mut spans: Vec<Span> = Vec::new();
        for (i, p) in self.pieces.iter().enumerate() {
            let long = p.long();
            if long < SHORTEST / 2.0 {
                continue;
            }
            let mut span = Span { piece: i, begins: 0.0, long, lead: 0.0, join: JoinKind::Cut };
            if let Some(last) = spans.last() {
                if p.join.kind != JoinKind::Cut && p.join.long.is_finite() {
                    // Never more than half of either, or three pieces would be seen at once.
                    span.lead = f64::from(p.join.long).clamp(0.0, last.long.min(long) / 2.0);
                    span.join = p.join.kind;
                }
                span.begins = last.ends() - span.lead;
            }
            spans.push(span);
        }
        let long = spans.last().map_or(0.0, Span::ends);
        let end = |j: &Join, piece: Option<&Span>| {
            let most = piece.map_or(0.0, |s| s.long / 2.0);
            let long = if j.long.is_finite() { f64::from(j.long).clamp(0.0, most) } else { 0.0 };
            if j.kind == JoinKind::Cut { (JoinKind::Cut, 0.0) } else { (j.kind, long) }
        };
        let (open, close) = (end(&self.open, spans.first()), end(&self.close, spans.last()));
        Line { spans, long, open, close }
    }

    pub fn seen(&self, span: &Span, t: f64) -> Seen {
        let (film, fast) = self.pieces[span.piece].at(t - span.begins);
        Seen { piece: span.piece, film, part: ((t - span.begins) / span.long).clamp(0.0, 1.0) as f32, fast }
    }

    /// What is seen at `t` seconds.
    pub fn at(&self, line: &Line, t: f64) -> Moment {
        let nothing = Moment { first: None, second: None, join: JoinKind::Cut, part: 0.0 };
        let t = t.clamp(0.0, line.long);
        // The last one that has begun.
        let Some(i) = line.spans.iter().rposition(|s| s.begins <= t) else { return nothing };
        let span = &line.spans[i];
        let now = Some(self.seen(span, t));
        if span.lead > 0.0 && t < span.begins + span.lead && i > 0 {
            let part = ((t - span.begins) / span.lead) as f32;
            return Moment { first: Some(self.seen(&line.spans[i - 1], t)), second: now, join: span.join, part };
        }
        if line.open.1 > 0.0 && t < line.open.1 {
            return Moment { first: None, second: now, join: line.open.0, part: (t / line.open.1) as f32 };
        }
        if line.close.1 > 0.0 && t > line.long - line.close.1 {
            let part = 1.0 - (line.long - t) / line.close.1;
            return Moment { first: now, second: None, join: line.close.0, part: part as f32 };
        }
        Moment { first: now, ..nothing }
    }

    /// How loud a piece is at `t`: its own volume, and the way in and out of a join.
    pub fn loud(&self, line: &Line, i: usize, t: f64) -> f32 {
        let s = &line.spans[i];
        let p = &self.pieces[s.piece];
        if p.mute || t < s.begins || t >= s.ends() {
            return 0.0;
        }
        let mut k = 1.0;
        let mut way = |part: f64| k *= (part.clamp(0.0, 1.0) as f32 * std::f32::consts::FRAC_PI_2).sin();
        if s.lead > 0.0 {
            way((t - s.begins) / s.lead);
        }
        if let Some(next) = line.spans.get(i + 1).filter(|n| n.lead > 0.0) {
            way((s.ends() - t) / next.lead);
        }
        if i == 0 && line.open.1 > 0.0 {
            way(t / line.open.1);
        }
        if i + 1 == line.spans.len() && line.close.1 > 0.0 {
            way((line.long - t) / line.close.1);
        }
        k * p.volume.clamp(0.0, 2.0)
    }

    /// Cuts the piece that is seen at `t` in two. The look, the speed and the place of the picture go on over the cut.
    /// Returns the number of the second one, or nothing when a part would be too short.
    pub fn split(&mut self, t: f64) -> Option<usize> {
        let line = self.line();
        let span = *line.spans.iter().rfind(|s| s.begins <= t)?;
        let inside = t - span.begins;
        if inside < SHORTEST || span.long - inside < SHORTEST {
            return None;
        }
        let i = span.piece;
        let (film, fast) = self.pieces[i].at(inside);
        let (seen, gone) = (inside / span.long, self.pieces[i].clone());
        let along = if gone.back { gone.to - film } else { film - gone.from } / gone.film_long();
        let (mut a, mut b) = (gone.clone(), gone.clone());
        if gone.back {
            (a.from, b.to) = (film, film);
        } else {
            (a.to, b.from) = (film, film);
        }
        if !gone.ramp.is_empty() {
            let (k, v) = (along as f32, fast.abs() as f32);
            a.ramp = gone.ramp.iter().filter(|p| p[0] < k).map(|p| [p[0] / k, p[1]]).chain([[1.0, v]]).collect();
            let after = gone.ramp.iter().filter(|p| p[0] > k).map(|p| [(p[0] - k) / (1.0 - k), p[1]]);
            b.ramp = [[0.0, v]].into_iter().chain(after).collect();
        }
        if gone.places.len() > 1 {
            let k = seen as f32;
            let cut = gone.place(k);
            let before = gone.places.iter().filter(|p| p.at < k).map(|p| Place { at: p.at / k, ..*p });
            a.places = before.chain([Place { at: 1.0, ..cut }]).collect();
            let after = gone.places.iter().filter(|p| p.at > k).map(|p| Place { at: (p.at - k) / (1.0 - k), ..*p });
            b.places = [Place { at: 0.0, ..cut }].into_iter().chain(after).collect();
        }
        b.join = Join::default();
        b.id = self.pieces.iter().map(|p| p.id).max().unwrap_or(0) + 1;
        self.pieces[i] = a;
        self.pieces.insert(i + 1, b);
        Some(i + 1)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn piece(from: f64, to: f64) -> Piece {
        Piece { film: "original.mp4".into(), from, to, ..Piece::default() }
    }
    fn cut(pieces: Vec<Piece>) -> Cutting {
        Cutting { pieces, ..Cutting::default() }
    }
    fn near(a: f64, b: f64) {
        assert!((a - b).abs() < 1e-6, "{a} is not {b}");
    }

    #[test]
    fn a_plain_piece_plays_as_it_was() {
        let c = cut(vec![piece(1.0, 3.0)]);
        let l = c.line();
        near(l.long, 2.0);
        let m = c.at(&l, 0.5);
        near(m.first.unwrap().film, 1.5);
        assert_eq!((m.second, m.join), (None, JoinKind::Cut));
    }

    #[test]
    fn speed_and_the_way_back() {
        let mut p = piece(2.0, 6.0);
        p.speed = 2.0;
        near(p.long(), 2.0);
        near(p.at(1.0).0, 4.0);
        p.back = true;
        near(p.at(0.5).0, 5.0);
        near(p.at(0.5).1, -2.0);
        near(p.when(5.0), 0.5);
        // Nobody gets out of what is allowed.
        p.speed = 100.0;
        near(p.long(), 0.5);
        p.speed = f32::NAN;
        near(p.long(), 4.0);
    }

    #[test]
    fn a_ramp_is_smooth_and_ends_at_its_end() {
        let mut p = piece(0.0, 6.0);
        p.ramp = vec![[0.25, 1.0], [0.5, 0.25], [0.75, 1.0]];
        // Two even ends of 1.5 s, and two stretches of 1.5 s of film at 0.625 on average.
        near(p.long(), 3.0 + 2.0 * 1.5 / 0.625);
        near(p.at(p.long()).0, 6.0);
        let (mut last, mut fast) = (0.0, 1.0);
        for i in 0..=1000 {
            let t = p.long() * f64::from(i) / 1000.0;
            let (at, v) = p.at(t);
            assert!(at >= last - 1e-9 && (v - fast).abs() < 0.02, "{at} {v}");
            assert!((p.when(at) - t).abs() < 1e-4);
            (last, fast) = (at, v);
        }
    }

    #[test]
    fn joins_lie_over_both_pieces() {
        let mut b = piece(10.0, 12.0);
        b.join = Join { kind: JoinKind::Fade, long: 0.5 };
        let mut c = cut(vec![piece(0.0, 2.0), b]);
        let l = c.line();
        near(l.long, 3.5);
        let m = c.at(&l, 1.75);
        near(m.first.unwrap().film, 1.75);
        near(m.second.unwrap().film, 10.25);
        assert_eq!((m.part, m.join), (0.5, JoinKind::Fade));
        // Both together are as loud as one.
        let (x, y) = (c.loud(&l, 0, 1.75), c.loud(&l, 1, 1.75));
        assert!((x * x + y * y - 1.0).abs() < 1e-4);
        assert_eq!((c.loud(&l, 0, 1.0), c.loud(&l, 1, 1.0)), (1.0, 0.0));
        // A long one is made shorter than the pieces.
        c.pieces[1].join.long = 9.0;
        near(c.line().spans[1].lead, 1.0);
    }

    #[test]
    fn a_film_comes_out_of_the_dark_and_goes_back() {
        let mut c = cut(vec![piece(0.0, 4.0)]);
        c.open = Join { kind: JoinKind::Fade, long: 1.0 };
        c.close = Join { kind: JoinKind::Dip, long: 1.0 };
        let l = c.line();
        near(l.long, 4.0);
        let m = c.at(&l, 0.25);
        assert_eq!((m.first, m.part, m.join), (None, 0.25, JoinKind::Fade));
        assert!(m.second.is_some());
        let m = c.at(&l, 3.75);
        assert_eq!((m.second, m.part, m.join), (None, 0.75, JoinKind::Dip));
        assert!(c.loud(&l, 0, 0.01) < 0.05 && c.loud(&l, 0, 2.0) == 1.0);
    }

    #[test]
    fn a_split_changes_nothing_that_is_seen() {
        for back in [false, true] {
            let mut p = piece(1.0, 7.0);
            p.back = back;
            p.ramp = vec![[0.0, 1.0], [0.5, 0.2], [1.0, 2.0]];
            p.places = vec![Place { size: 0.5, x: 0.3, ..Place::default() }, Place { at: 1.0, ..Place::default() }];
            let before = cut(vec![p]);
            let mut after = before.clone();
            let (l, t) = (before.line(), 3.1);
            assert_eq!(after.split(t), Some(1));
            assert_ne!(after.pieces[0].id, after.pieces[1].id);
            let m = after.line();
            assert!((m.long - l.long).abs() < 1e-3);
            for i in 0..200 {
                let t = l.long * f64::from(i) / 200.0;
                let (a, b) = (before.at(&l, t).first.unwrap(), after.at(&m, t).first.unwrap());
                assert!((a.film - b.film).abs() < 0.01, "{t}: {} and {}", a.film, b.film);
            }
        }
        // At the very edge there is nothing to split.
        let mut c = cut(vec![piece(0.0, 1.0)]);
        assert_eq!((c.split(0.01), c.split(0.99), c.pieces.len()), (None, None, 1));
    }

    #[test]
    fn a_place_moves_gently_and_never_leaves_the_film() {
        let mut p = piece(0.0, 2.0);
        p.places =
            vec![Place { size: 1.0, ..Place::default() }, Place { at: 1.0, x: 1.0, y: 0.0, size: 0.25, turn: 8.0 }];
        assert!((p.place(0.5).size - 0.5).abs() < 1e-4);
        for i in 0..=20 {
            let c = p.crop(i as f32 / 20.0, (1920.0, 1080.0), 1.0);
            let (w, h) = c.size((1920.0, 1080.0));
            assert!((w / h - 1.0).abs() < 1e-3, "{w} {h}");
            let m = c.map((1920.0, 1080.0));
            for (x, y) in [(0.0, 0.0), (1.0, 0.0), (0.0, 1.0), (1.0, 1.0)] {
                let to = |r: [f32; 3]| r[0] * x + r[1] * y + r[2];
                assert!((-1e-3..=1.001).contains(&to(m[0])) && (-1e-3..=1.001).contains(&to(m[1])));
            }
        }
        // Upright out of a film that lies.
        p.places.clear();
        p.quarters = 1;
        let c = p.crop(0.0, (1920.0, 1080.0), 9.0 / 16.0);
        assert_eq!(c.size((1920.0, 1080.0)), (1080.0, 1920.0));
    }

    #[test]
    fn music_comes_and_goes() {
        let m = Music { at: 1.0, fade_in: 1.0, fade_out: 2.0, volume: 0.5, ..Music::default() };
        assert_eq!((m.loud(0.5, 10.0, 0.0), m.loud(5.0, 10.0, 0.0), m.loud(10.0, 10.0, 0.0)), (0.0, 0.5, 0.0));
        assert!(m.loud(1.5, 10.0, 0.0) < 0.2 && m.loud(9.0, 10.0, 0.0) < 0.2);
        // A short file ends earlier, unless it begins again.
        near(m.ends(10.0, 4.0), 5.0);
        near(Music { again: true, ..m }.ends(10.0, 4.0), 10.0);
    }

    #[test]
    fn what_is_not_known_is_kept_or_plain() {
        let c = Cutting::read(
            r#"{"version":9,"later":1,"pieces":[{"film":"a.mov","to":2,"join":{"kind":"wormhole","long":1},"recipe":7,"new":true}]}"#,
        )
        .unwrap();
        assert_eq!(
            (c.pieces[0].join.kind, c.pieces[0].recipe.is_none(), c.pieces[0].speed),
            (JoinKind::Cut, true, 1.0)
        );
        let again = c.write();
        assert!(again.contains("later") && again.contains("\"new\""));
        assert_eq!(Cutting::read(&again).unwrap(), c);
        assert_eq!(Cutting::default().line().long, 0.0);
        let d = Cutting::default();
        assert_eq!(d.at(&d.line(), 0.0).first, None);
    }
}
