//! Long light: frames of the feed become one picture while they come. It grows on the graphics card, in 32 bits for each
//! number, and what comes out is light again, so any camera can develop it.
mod align;
mod card;
mod stars;

use std::{sync::Arc, time::Duration};

use align::{Aligner, window};
pub use align::{Mat, STILL, flipped, matrix, mul, on, turn_of};
pub(crate) use card::Card;
use card::{Go, Pile, Step, Tex};

use crate::{
    Engine, EngineError, Gpu, Shot, Source,
    join::{Grey, Photo},
};

/// How frames become one.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum LongWay {
    /// Their mean: water like silk, and sharp ground.
    #[default]
    Smooth,
    /// Only what is brighter is added: the way of a lamp.
    Lights,
    /// What was there most of the time. Who walks by is not there.
    Empty,
    /// Turned with the sky, so that stars stay points while the ground stays where it is.
    Stars,
    /// The way of the stars around their pole.
    Trails,
    /// The mean by hand, with more light, and without ghosts of what moves.
    Night,
    /// Waits, and adds only frames with a sudden light.
    Storm,
    /// Means of some seconds each, one after the other, for a film.
    Frames,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LongPlan {
    pub way: LongWay,
    /// All of the time, or for `Frames` the time of each.
    pub seconds: f32,
    /// Length of the lens in parts of the long side of a frame.
    pub focal: f32,
}

/// How it goes.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct LongNow {
    /// Frames that came, and those that were used.
    pub frames: u32,
    pub used: u32,
    /// Seconds since the first one.
    pub time: f32,
    pub over: bool,
    /// The hand went too far away, or too quickly.
    pub lost: bool,
    pub quick: bool,
    /// Lights that were caught.
    pub caught: u32,
    /// Stars that are followed, and by how many degrees they have turned.
    pub stars: u32,
    pub turned: f32,
    /// Where the pole of the sky is, 0 to 1 in the frame as the sensor sees it.
    pub pole: Option<[f32; 2]>,
    /// Steps of light that were added by itself.
    pub more: f32,
    /// Counts up with each finished picture of `Frames`.
    pub turn: u32,
}

/// Long side of the grey copy that the hand is followed with.
const GREY: u32 = 480;
/// Not more pixels along the long side than this. A feed is seldom larger, and the memory of a phone is small.
const LONGEST: u32 = 2560;
/// Seconds that become one picture before the stars in it are looked for.
const CHUNK: f32 = 3.0;

pub struct Long {
    pub plan: LongPlan,
    engine: Engine,
    card: Arc<Card>,
    pub now: LongNow,
    began: Option<Duration>,
    size: (u32, u32),
    light: Option<Tex>,
    /// Frames as they come.
    pile: Option<Pile>,
    aligner: Option<Aligner>,
    last: Mat,
    /// Steps of light that night adds in the end.
    wish: f32,
    /// The picture as it is now, and whether something was added since.
    out: Option<Tex>,
    stale: bool,
    sky: Option<Sky>,
    storm: Option<Storm>,
    /// Seconds in the window that is open.
    from: f32,
    in_window: u32,
}

/// What stars need on top of the frames.
struct Sky {
    first: Vec<stars::Star>,
    turn: Mat,
    /// When the last turn was found, in chunks.
    known: f32,
    chunks: u32,
    still: Pile,
    turned: Option<Pile>,
}

/// What it looks like without a flash, and the last two frames, because a light begins before it is noticed.
struct Storm {
    calm: Vec<f32>,
    /// Counts the frames with a light, and those since.
    lit: bool,
    since: u32,
    before: Vec<Tex>,
}

impl Long {
    pub fn new(gpu: Arc<Gpu>, plan: LongPlan) -> Result<Self, EngineError> {
        let card = Card::of(&gpu)?;
        Ok(Self {
            plan: LongPlan { seconds: plan.seconds.clamp(0.1, 7200.0), ..plan },
            engine: Engine::with(gpu),
            card,
            now: LongNow::default(),
            began: None,
            size: (0, 0),
            light: None,
            pile: None,
            aligner: None,
            last: STILL,
            wish: 0.0,
            out: None,
            stale: false,
            sky: None,
            storm: None,
            from: 0.0,
            in_window: 0,
        })
    }

    /// 0 to 1.
    pub fn done(&self) -> f32 {
        if self.now.over { 1.0 } else { (self.now.time / self.plan.seconds).min(1.0) }
    }

    /// Nothing more is added.
    pub fn end(&mut self) {
        self.now.over = true;
    }

    fn follows_hand(&self) -> bool {
        // Nobody holds a phone for the stars, and lightning is no movement.
        !matches!(self.plan.way, LongWay::Stars | LongWay::Trails | LongWay::Storm | LongWay::Frames)
    }

    /// The next frame of the feed, which came at `at`. `hint` is how the camera has turned since the first one, by the
    /// motion sensors, as the picture lies on the sensor.
    pub fn see(&mut self, source: &Source, at: Duration, hint: Option<Mat>) -> Result<(), EngineError> {
        if self.now.over {
            return Ok(());
        }
        let began = *self.began.get_or_insert(at);
        self.now.time = at.saturating_sub(began).as_secs_f32();
        let frames = self.plan.way == LongWay::Frames;
        // One frame is always there, however slow the feed is.
        if self.now.used > 0 && self.now.time >= self.plan.seconds && !frames {
            if self.sky.is_some() || matches!(self.plan.way, LongWay::Stars | LongWay::Trails) {
                self.close_chunk()?;
            }
            self.now.over = true;
            return Ok(());
        }
        self.now.frames += 1;
        // Without 32 bits only so many frames can be added up.
        if !self.card.deep && self.now.time < self.plan.seconds * self.now.used as f32 / 400.0 {
            return Ok(());
        }
        if self.size == (0, 0) {
            let k = (LONGEST as f32 / source.size.0.max(source.size.1) as f32).min(1.0);
            let side = |v: u32| ((v as f32 * k).round() as u32).max(16);
            self.size = (side(source.size.0), side(source.size.1));
        }
        let light = match self.light.take() {
            Some(l) => l,
            None => self.card.half(self.size),
        };
        let shot = Shot::new(self.size.0, self.size.1, 0);
        self.engine.light_into(source, &shot, &light.view)?;
        let done = self.add(&light, hint);
        self.light = Some(light);
        done
    }

    fn add(&mut self, light: &Tex, hint: Option<Mat>) -> Result<(), EngineError> {
        let way = self.plan.way;
        let mut go = Go::new(self.size);
        let hand = self.follows_hand();
        if hand || way == LongWay::Storm || self.now.used == 0 {
            let g = self.grey(light)?;
            if self.now.used == 0 && way == LongWay::Night {
                self.wish = missing(&g);
            }
            if way == LongWay::Storm {
                return self.storm(light, &g);
            }
            if hand && !self.lay(g, hint, &mut go) {
                return Ok(());
            }
        }
        let pile = self
            .pile
            .get_or_insert_with(|| Pile::new(&self.card, self.size, matches!(way, LongWay::Lights | LongWay::Empty)));
        let step = match way {
            LongWay::Lights => Step::Lights,
            LongWay::Empty => {
                go.a = [0.075, 90.0, 0.0, 0.0];
                Step::Empty
            }
            _ => {
                if way == LongWay::Night {
                    go.a[0] = 0.07;
                }
                Step::Mean
            }
        };
        self.card.gather(step, light, pile, &go);
        self.now.used += 1;
        self.in_window += 1;
        self.stale = true;
        match way {
            LongWay::Stars | LongWay::Trails if self.now.time - self.from >= CHUNK => self.close_chunk()?,
            LongWay::Frames if self.now.time - self.from >= self.plan.seconds => self.close_window()?,
            _ => {}
        }
        // The first frame is full of noise. A joined one is a better ground to lay others on.
        if hand && matches!(self.now.used, 8 | 40 | 200) {
            let joined = self.resolved()?;
            let g = self.grey(&joined)?;
            self.out = Some(joined);
            if let Some(a) = &mut self.aligner {
                a.anew(g);
            }
        }
        Ok(())
    }

    /// Finds where the frame lies. False when it is of no use.
    fn lay(&mut self, g: Grey, hint: Option<Mat>, go: &mut Go) -> bool {
        let Some(a) = &mut self.aligner else {
            self.aligner = Some(Aligner::new(g, self.plan.focal));
            return true;
        };
        let found = a.see(g, hint);
        // Of a dark wall nothing can be said. Then the sensors are believed, and without them the hand.
        self.now.lost = found.sure < 0.35;
        let turn = if self.now.lost { hint.unwrap_or(self.last) } else { found.turn };
        let long = self.size.0.max(self.size.1) as f32;
        let to = window(&turn, self.plan.focal);
        let far = |m: &Mat| {
            [[0.5, 0.35], [-0.5, 0.35], [0.5, -0.35], [-0.5, -0.35]]
                .map(|p| {
                    let q = align::through(m, p);
                    (p[0] - q[0]).hypot(p[1] - q[1]) * long
                })
                .into_iter()
                .fold(0.0, f32::max)
        };
        let went = far(&window(&mul(&flipped(&self.last), &turn), self.plan.focal));
        self.last = turn;
        self.now.quick = went > 9.0;
        let off = far(&to);
        if self.now.lost && hint.is_none() && self.now.used > 0 {
            return false;
        }
        if off > long * 0.35 {
            self.now.lost = true;
            return false;
        }
        go.turned(&to, off > 0.2);
        // A frame that was taken while the hand moved is not sharp.
        go.much = 1.0 / (1.0 + (went / 5.0).powi(2));
        true
    }

    fn grey(&self, of: &Tex) -> Result<Grey, EngineError> {
        let k = GREY as f32 / self.size.0.max(self.size.1) as f32;
        let side = |v: u32| ((v as f32 * k).round() as u32).max(16);
        self.card.grey(of, (side(self.size.0), side(self.size.1)))
    }

    // ---- lightning ----

    fn storm(&mut self, light: &Tex, g: &Grey) -> Result<(), EngineError> {
        let mut go = Go::new(self.size);
        let pile = self.pile.get_or_insert_with(|| Pile::new(&self.card, self.size, true));
        let s = self.storm.get_or_insert_with(|| Storm {
            calm: g.v.clone(),
            lit: false,
            since: 99,
            before: vec![self.card.half(self.size), self.card.half(self.size)],
        });
        // More light in some place, and not as much less in another: then something only moved.
        let (mut more, mut less) = (0.0f32, 0.0f32);
        for (v, c) in g.v.iter().zip(&s.calm) {
            let d = v - c;
            more += (d - 0.05).max(0.0);
            less += (-d - 0.05).max(0.0);
        }
        let n = g.v.len() as f32;
        let lit = self.now.used > 0 && (more - 2.0 * less) / n > 0.0012;
        if lit {
            self.now.caught += u32::from(!s.lit && s.since > 3);
            s.since = 0;
        } else {
            s.since = s.since.saturating_add(1);
        }
        go.a[0] = 2.0;
        if lit && !s.lit {
            for t in &s.before {
                self.card.gather(Step::Lights, t, pile, &go);
            }
        }
        // The last glow goes with it.
        if lit || s.since < 3 {
            self.card.gather(Step::Lights, light, pile, &go);
        }
        if !lit && s.since >= 3 || self.now.used == 0 {
            go.a[0] = -1.0;
            self.card.gather(Step::Lights, light, pile, &go);
            let k = if self.now.used < 12 { 0.3 } else { 0.06 };
            for (c, v) in s.calm.iter_mut().zip(&g.v) {
                *c += (v - *c) * k;
            }
        }
        s.lit = lit;
        s.before.swap(0, 1);
        self.card.copy(light, &s.before[1], 1.0);
        self.now.used += 1;
        self.stale = true;
        Ok(())
    }

    // ---- windows of time ----

    fn close_window(&mut self) -> Result<(), EngineError> {
        if self.in_window == 0 {
            return Ok(());
        }
        self.stale = true;
        self.out = Some(self.resolved()?);
        self.stale = false;
        if let Some(p) = &mut self.pile {
            p.clear();
        }
        (self.in_window, self.from) = (0, self.now.time);
        self.now.turn += 1;
        Ok(())
    }

    /// Some seconds of sky are together. The stars in it are found, and it is laid on what was there before.
    fn close_chunk(&mut self) -> Result<(), EngineError> {
        if self.in_window == 0 {
            return Ok(());
        }
        let Some(pile) = &mut self.pile else { return Ok(()) };
        let mut go = Go::new(self.size);
        let part = self.card.resolve(Step::ShowMean, pile, &go);
        pile.clear();
        self.in_window = 0;
        self.from = self.now.time;
        let points = self.plan.way == LongWay::Stars;
        let k = (1920.0 / self.size.0.max(self.size.1) as f32).min(1.0);
        let small = ((self.size.0 as f32 * k) as u32, (self.size.1 as f32 * k) as u32);
        let g = self.card.grey(&part, small)?;
        let found = stars::stars(&g, 90);
        let f = self.plan.focal * small.0.max(small.1) as f32;
        let sky = self.sky.get_or_insert_with(|| Sky {
            first: Vec::new(),
            turn: STILL,
            known: 0.0,
            chunks: 0,
            still: Pile::new(&self.card, self.size, !points),
            turned: points.then(|| Pile::new(&self.card, self.size, false)),
        });
        let mut sure = sky.chunks == 0;
        if sky.first.len() < 6 && sky.chunks < 4 {
            // The first seconds may have been shaken by the finger on the shutter.
            sky.first.clone_from(&found);
            (sky.turn, sky.known, sure) = (STILL, sky.chunks as f32, true);
        } else {
            let n = sky.chunks as f32;
            let start = if sky.known > 0.0 { stars::goes_on(&sky.turn, n / sky.known) } else { sky.turn };
            if let Some((turn, count)) = stars::turned(&sky.first, &found, f, start) {
                (sky.turn, sky.known, sure) = (turn, n, true);
                self.now.stars = count as u32;
            }
        }
        if sky.chunks == 0 {
            self.now.stars = sky.first.len() as u32;
        }
        let t = turn_of(&sky.turn);
        self.now.turned = (t[0] * t[0] + t[1] * t[1] + t[2] * t[2]).sqrt().to_degrees();
        let (w, h) = (self.size.0 as f32, self.size.1 as f32);
        self.now.pole =
            stars::pole(&sky.turn, self.plan.focal).map(|p| [0.5 + p[0] * w.max(h) / w, 0.5 + p[1] * w.max(h) / h]);
        sky.chunks += 1;
        self.card.gather(if points { Step::Mean } else { Step::Lights }, &part, &mut sky.still, &go);
        if let Some(pile) = &mut sky.turned
            && sure
        {
            go.turned(&window(&sky.turn, self.plan.focal), self.now.turned > 0.0);
            self.card.gather(Step::Mean, &part, pile, &go);
        }
        self.stale = true;
        Ok(())
    }

    // ---- what comes out ----

    fn more(&self) -> f32 {
        // It gets lighter while the noise goes, not at once.
        self.wish * (self.now.used as f32 / 10.0).min(1.0)
    }

    fn resolved(&mut self) -> Result<Tex, EngineError> {
        let mut go = Go::new(self.size);
        self.now.more = self.more();
        go.b[0] = self.now.more.exp2();
        let nothing = || EngineError::Lost("no frame came".into());
        if let Some(s) = &self.sky {
            return Ok(match &s.turned {
                Some(t) => {
                    let still = self.card.resolve(Step::ShowMean, &s.still, &go);
                    let sky = self.card.resolve(Step::ShowMean, t, &go);
                    self.card.fuse(&sky, &still)
                }
                None => {
                    go.a = [1.12, 1.5, 0.004, 0.0];
                    self.card.resolve(Step::ShowLights, &s.still, &go)
                }
            });
        }
        let pile = self.pile.as_ref().ok_or_else(nothing)?;
        let step = match self.plan.way {
            LongWay::Lights => {
                go.a = [1.7, 3.0, 0.03, 0.0];
                Step::ShowLights
            }
            LongWay::Storm => {
                go.a = [1.08, 1.35, 0.01, 0.0];
                Step::ShowLights
            }
            LongWay::Empty => Step::ShowEmpty,
            _ => Step::ShowMean,
        };
        Ok(self.card.resolve(step, pile, &go))
    }

    /// The light as it is now, for the live picture. It lies as the feed does.
    pub fn picture(&mut self) -> Result<Option<Source>, EngineError> {
        if self.plan.way == LongWay::Frames {
            return Ok(self.out.as_ref().map(|t| Source::from_light(&t.texture)));
        }
        if self.now.used == 0 {
            return Ok(None);
        }
        if self.stale || self.out.is_none() {
            self.out = Some(self.resolved()?);
            self.stale = false;
        }
        Ok(self.out.as_ref().map(|t| Source::from_light(&t.texture)))
    }

    /// The light as it is now, in memory. A part of the sky that is not whole yet goes with it.
    pub fn photo(&mut self) -> Result<Photo, EngineError> {
        if self.now.over && self.in_window > 0 && matches!(self.plan.way, LongWay::Stars | LongWay::Trails) {
            self.close_chunk()?;
        }
        self.picture()?;
        let t = self.out.as_ref().ok_or_else(|| EngineError::Lost("no frame came".into()))?;
        Ok(Photo::light(self.size.0, self.size.1, self.card.read(t)?))
    }
}

/// Steps of light that a dark place is missing, from its grey copy. Not all of them: a night stays a night.
fn missing(g: &Grey) -> f32 {
    let mean = g.v.iter().map(|v| (v.powi(3) + 1e-4).ln()).sum::<f32>() / g.v.len().max(1) as f32;
    ((0.16 / mean.exp()).log2() * 0.6).clamp(0.0, 2.5)
}
