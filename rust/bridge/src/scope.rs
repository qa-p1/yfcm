//! Histogram and waveform of a live picture, made only while somebody asks for them.
use std::{
    sync::Mutex,
    time::{Duration, Instant},
};

use yfcm_engine::{Live, Marks, Scope, Scopes, Source};

use crate::rooms::{self, hold};

/// Fifteen times a second is enough for an eye, and leaves the card to the picture.
const EACH: Duration = Duration::from_millis(66);
/// Nobody asked for so long: the page with the scopes is closed.
const PATIENCE: Duration = Duration::from_millis(1500);

#[derive(Default)]
struct Now {
    asked: Option<Instant>,
    made: Option<Instant>,
    scopes: Option<Scopes>,
    last: Option<Scope>,
}

#[derive(Default)]
pub struct Scoped(Mutex<Now>, Mutex<Option<Option<Marks>>>);

impl Scoped {
    /// What was counted last. Asking keeps the counting going.
    pub fn ask(&self) -> Option<Scope> {
        let mut now = hold(&self.0);
        now.asked = Some(Instant::now());
        now.last.clone()
    }

    /// Marks for the next frame. They wait here, because the live picture itself is busy nearly all the time.
    pub fn mark(&self, marks: Option<Marks>) {
        *hold(&self.1) = Some(marks);
    }

    pub fn see(&self, source: &Source, live: &Mutex<Live>) {
        if let Some(marks) = hold(&self.1).take() {
            hold(live).set_marks(marks);
        }
        let mut now = hold(&self.0);
        if now.asked.is_none_or(|a| a.elapsed() > PATIENCE) {
            // What is old would be shown for a moment when it is opened again.
            now.last = None;
            return;
        }
        if now.made.is_some_and(|m| m.elapsed() < EACH) {
            return;
        }
        now.made = Some(Instant::now());
        let (settings, stretch) = {
            let l = hold(live);
            (l.settings, l.look().stretch())
        };
        let Ok(gpu) = rooms::gpu() else { return };
        let scopes = now.scopes.get_or_insert_with(|| Scopes::new(gpu, true));
        // One that failed is followed by another.
        if let Ok(s) = scopes.measure(source, settings, stretch) {
            now.last = Some(s);
        }
    }
}
