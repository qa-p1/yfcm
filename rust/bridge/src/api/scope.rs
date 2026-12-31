//! What a photographer measures on the live picture.
use yfcm_engine::{Loupe, Marks};

use crate::rooms;

/// Counts of points in a frame. See `Scope` in the engine.
pub struct ScopeNow {
    /// 256 steps each.
    pub red: Vec<u32>,
    pub green: Vec<u32>,
    pub blue: Vec<u32>,
    pub bright: Vec<u32>,
    /// 64 rows of 128, the darkest first.
    pub wave: Vec<u32>,
    pub blown: f32,
    pub drowned: f32,
    /// Mean light of the middle.
    pub middle: Vec<f32>,
}

/// What lies on the live picture for the person who sets the light by hand. See `Marks` in the engine.
pub struct MarksShape {
    pub blown: bool,
    pub drowned: bool,
    pub bands: bool,
    /// 0 none, 1 red, 2 yellow, 3 green, 4 blue, 5 white.
    pub edges: u8,
    pub fine: f32,
    pub loupe: Option<LoupeShape>,
}
pub struct LoupeShape {
    pub of_x: f32,
    pub of_y: f32,
    pub at_x: f32,
    pub at_y: f32,
    pub round: f32,
    pub times: f32,
}

/// The last count, or nothing yet. It goes on being counted while somebody asks.
#[flutter_rust_bridge::frb(sync)]
pub fn live_scope(id: u32) -> Option<ScopeNow> {
    let s = rooms::room(id)?.scope.ask()?;
    Some(ScopeNow {
        red: s.red,
        green: s.green,
        blue: s.blue,
        bright: s.bright,
        wave: s.wave,
        blown: s.blown,
        drowned: s.drowned,
        middle: s.middle.to_vec(),
    })
}

/// Puts marks on the live picture, or takes them away. They are never in a photo.
#[flutter_rust_bridge::frb(sync)]
pub fn live_marks(id: u32, marks: Option<MarksShape>) {
    let Some(r) = rooms::room(id) else { return };
    r.scope.mark(marks.map(|m| Marks {
        blown: m.blown,
        drowned: m.drowned,
        bands: m.bands,
        edges: m.edges,
        fine: m.fine,
        loupe: m.loupe.map(|l| Loupe { of: [l.of_x, l.of_y], at: [l.at_x, l.at_y], round: l.round, times: l.times }),
    }));
}
