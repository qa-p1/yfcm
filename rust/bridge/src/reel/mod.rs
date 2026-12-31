//! A film that the camera makes: pictures come from the stage of the live picture, sound from the microphone, and both go to
//! threads that pack and write them. The camera never waits for the disk. A picture that cannot be taken along is counted.
mod gather;
mod lane;
pub mod mic;
mod player;
mod ring;

use std::{path::PathBuf, time::Duration};

use yfcm_engine::{FileMix, Grab, Live, Source};
use yfcm_film::{FilmError, Fit, Mix, Spec, Voice, Voicing, Written};

pub use lane::Lane;
pub use player::{Player, Plays};
pub use ring::{Ring, RingPlan, Save};

/// One film and where it goes.
#[derive(Clone, Debug)]
pub struct Order {
    pub path: PathBuf,
    pub spec: Spec,
}

/// What a person asked for when they pressed the red button.
#[derive(Clone, Debug)]
pub struct Plan {
    /// With the look on it.
    pub looked: Option<Order>,
    /// As the camera saw it, for another look later. `longest` is its longer side.
    pub plain: Option<(Order, u32)>,
    pub fps: f64,
    /// How much quicker it runs when it is shown. 1 is as it was.
    pub lapse: f64,
    /// Seconds over which each picture of a time lapse gathers light. 0 is a picture as it came.
    pub long: f64,
    pub voice: Voice,
    /// For the claw of a projector and the slides of a tray.
    pub claw: (f32, f32),
}

/// How a film is getting on.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Now {
    /// Length of the film, and not of the time that went by.
    pub seconds: f64,
    pub frames: u32,
    /// Pictures of the camera that are not in the film, because the device was too slow.
    pub lost: u32,
    pub paused: bool,
    pub bytes: u64,
    /// It cannot go on: `full` when the disk is full.
    pub trouble: Option<String>,
}

/// What came out.
#[derive(Clone, Debug, Default)]
pub struct Done {
    pub looked: Option<Written>,
    pub plain: Option<Written>,
    pub lost: u32,
    pub trouble: Option<String>,
}

pub fn file_mix(m: Mix) -> FileMix {
    match m {
        Mix::Photo => FileMix::Photo,
        Mix::Film => FileMix::Film,
    }
}

pub struct Recorder {
    looked: Option<Lane>,
    plain: Option<(Lane, u32)>,
    fps: f64,
    lapse: f64,
    long: f64,
    gathered: [gather::Gather; 2],
    /// Pictures from before the red button do not count.
    from: Duration,
    /// The moment of the first picture, and how long it stood still since.
    began: Option<Duration>,
    stood: Duration,
    paused: Option<Duration>,
    /// Number of the last picture in the film.
    last: i64,
    frames: u32,
    lost: u32,
    fit: Option<Fit>,
    /// Sound that waits for its picture, and how many numbers of it were handed on.
    early: Vec<f32>,
    handed: u64,
    voicing: Option<Voicing>,
    failed: Option<FilmError>,
}

impl Recorder {
    pub fn new(plan: &Plan, seed: u32) -> Result<Self, FilmError> {
        let sound = plan.looked.as_ref().or(plan.plain.as_ref().map(|p| &p.0)).and_then(|o| o.spec.sound);
        // Sound cannot run a hundred times as fast.
        let sound = sound.filter(|_| plan.lapse == 1.0);
        let open = |o: &Order| Lane::open(&o.path, &Spec { sound, ..o.spec.clone() });
        let looked = plan.looked.as_ref().map(open).transpose()?;
        let plain = match &plan.plain {
            Some((o, longest)) => match open(o) {
                Ok(l) => Some((l, *longest)),
                Err(e) => {
                    if let Some(l) = looked {
                        l.drop_file();
                    }
                    return Err(e);
                }
            },
            None => None,
        };
        Ok(Self {
            looked,
            plain,
            fps: plan.fps.clamp(1.0, 240.0),
            lapse: plan.lapse.max(1.0),
            long: if plan.lapse > 1.0 { plan.long.max(0.0) } else { 0.0 },
            gathered: Default::default(),
            from: Duration::ZERO,
            began: None,
            stood: Duration::ZERO,
            paused: None,
            last: -1,
            frames: 0,
            lost: 0,
            early: Vec::new(),
            handed: 0,
            fit: sound.map(|s| Fit::new(s.rate, s.channels)),
            voicing: sound.map(|s| Voicing::new(plan.voice, s.rate, s.channels, plan.claw.0, plan.claw.1, seed)),
            failed: None,
        })
    }

    pub fn from(self, from: Duration) -> Self {
        Self { from, ..self }
    }

    /// Seconds in the film at a moment of the live picture. Nothing before the first picture.
    fn time(&self, at: Duration) -> Option<f64> {
        let began = self.began?;
        Some((at.as_secs_f64() - began.as_secs_f64() - self.stood.as_secs_f64()) / self.lapse)
    }

    /// A picture stands on the stage. It is taken along when the film wants one now.
    pub fn picture(&mut self, live: &mut Live, source: &Source, at: Duration) {
        if self.paused.is_some() || self.failed.is_some() || at < self.from {
            return;
        }
        self.began.get_or_insert(at);
        let time = self.time(at).unwrap_or(0.0);
        let slot = (time * self.fps).round() as i64;
        if self.long > 0.0 && self.gather(live, source, at).is_err() {
            return;
        }
        let next = if self.lapse > 1.0 {
            if slot <= self.last {
                return;
            }
            slot
        } else {
            // The stage picked the pictures already. One that is a little early gets the next place.
            slot.max(self.last + 1)
        };
        // Places that no picture came for are missing in the film, whoever was too slow.
        if self.lapse == 1.0 {
            self.lost += u32::try_from(next - self.last - 1).unwrap_or(0);
        }
        let time = next as f64 / self.fps;
        let mut lost = false;
        let mut took = Ok(());
        if let Some(l) = &mut self.looked {
            if l.has_room() {
                let mut g = l.free();
                if self.long > 0.0 {
                    self.gathered[0].give(&mut g);
                } else {
                    took = live.grab(file_mix(l.mix), &mut g);
                }
                if took.is_ok() {
                    l.frame(g, time);
                }
            } else {
                lost = true;
            }
        }
        if let (Some((l, longest)), Ok(())) = (&mut self.plain, &took) {
            if l.has_room() {
                let mut g = l.free();
                if self.long > 0.0 {
                    self.gathered[1].give(&mut g);
                } else {
                    took = live.grab_plain(source, *longest, file_mix(l.mix), &mut g);
                }
                if took.is_ok() {
                    l.frame(g, time);
                }
            } else {
                lost = true;
            }
        }
        if took.is_err() || lost {
            self.lost += 1;
        } else {
            self.frames += 1;
        }
        self.last = next;
        self.hand_sound();
    }

    /// Takes the light of a picture along, also when the film has no place for it now.
    fn gather(&mut self, live: &mut Live, source: &Source, at: Duration) -> Result<(), yfcm_engine::EngineError> {
        let mut g = Grab::default();
        if let Some(l) = &self.looked {
            live.grab(file_mix(l.mix), &mut g)?;
            self.gathered[0].add(&g, at.as_secs_f64(), self.long);
        }
        if let Some((l, longest)) = &self.plain {
            live.grab_plain(source, *longest, file_mix(l.mix), &mut g)?;
            self.gathered[1].add(&g, at.as_secs_f64(), self.long);
        }
        Ok(())
    }

    /// Sound of the microphone with the speed and channels of the film. It began `at` a moment of the live picture.
    pub fn sound(&mut self, samples: &[f32], at: f64) {
        if self.paused.is_some() || self.failed.is_some() {
            return;
        }
        let (Some(began), Some(fit)) = (self.began, &mut self.fit) else { return };
        let laid = fit.lay(samples, at - began.as_secs_f64() - self.stood.as_secs_f64());
        self.early.extend(laid);
        self.hand_sound();
    }

    /// Hands sound on as far as there are pictures, so that a film never ends with a voice over nothing.
    fn hand_sound(&mut self) {
        let numbers = u64::from(mic::CHANNELS);
        let until = (self.seconds() * f64::from(mic::RATE)).round() as u64 * numbers;
        let n = (until.saturating_sub(self.handed) as usize).min(self.early.len());
        if n == 0 {
            return;
        }
        let rest = self.early.split_off(n);
        let mut mine = std::mem::replace(&mut self.early, rest);
        self.handed += n as u64;
        if let Some((l, _)) = &self.plain {
            l.sound(mine.clone());
        }
        if let Some(l) = &self.looked {
            if let Some(v) = &mut self.voicing {
                v.go(&mut mine);
            }
            l.sound(mine);
        }
    }

    /// Stops for a while, or goes on in the same film.
    pub fn pause(&mut self, on: bool, at: Duration) {
        match (on, self.paused) {
            (true, None) => self.paused = Some(at),
            (false, Some(since)) => {
                // Before the first picture there is no time that stands.
                if self.began.is_some() {
                    self.stood += at.saturating_sub(since);
                }
                self.paused = None;
            }
            _ => {}
        }
    }

    pub fn seconds(&self) -> f64 {
        (self.last + 1) as f64 / self.fps
    }

    pub fn now(&mut self) -> Now {
        for l in self.looked.iter().chain(self.plain.as_ref().map(|p| &p.0)) {
            if let Some(e) = l.failed() {
                self.failed.get_or_insert(e);
            }
        }
        Now {
            seconds: self.seconds(),
            frames: self.frames,
            lost: self.lost,
            paused: self.paused.is_some(),
            bytes: self.looked.iter().chain(self.plain.as_ref().map(|p| &p.0)).map(Lane::bytes).sum(),
            trouble: self.failed.as_ref().map(ToString::to_string),
        }
    }

    /// The end: the rim of the reel, the rest of the sound, and then both files are closed. It takes a moment.
    pub fn end(mut self, live: Option<&mut Live>) -> Done {
        if let (Some(live), Some(l), true) = (live, &mut self.looked, self.last >= 0 && self.failed.is_none()) {
            let mix = file_mix(l.mix);
            for i in 1..240i64 {
                let mut g = Grab::default();
                if !live.grab_end((i as f64 / self.fps) as f32, mix, &mut g).unwrap_or(false) {
                    break;
                }
                self.last += 1;
                l.frame_waiting(g, self.last as f64 / self.fps);
            }
        }
        let seconds = self.seconds();
        if let Some(rest) = self.fit.as_mut().map(|f| f.fill(seconds)) {
            self.early.extend(rest);
            self.hand_sound();
        }
        let mut done = Done { lost: self.lost, ..Done::default() };
        let mut close = |l: Lane| match l.end() {
            Ok(w) => Some(w),
            Err(e) => {
                done.trouble.get_or_insert(e.to_string());
                None
            }
        };
        let looked = self.looked.take().and_then(&mut close);
        let plain = self.plain.take().and_then(|p| close(p.0));
        Done { looked, plain, ..done }
    }
}
