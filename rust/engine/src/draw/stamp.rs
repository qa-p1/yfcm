//! The date in the corner, the text of a recorder, and a line of words at the edge.
use yfcm_core::{
    Stamp,
    parts::{Corner, DateStamp, Side, When},
};

use crate::Screen;

use super::{
    Layer,
    board::{Board, Ink, blend, ink, thin},
    letters::{Font, segments, words},
    path::{Cover, Path, Point},
};

/// Larger dates than this are drawn smaller and stretched. Light on film is soft anyway.
const MOST: f32 = 6_000_000.0;

/// Light of the numbers: the middle, and what it does to the film around it.
fn colours(s: &DateStamp) -> (Ink, Ink) {
    let rim = match (s.colour, s.style) {
        (Some(c), _) => ink(c.0),
        (None, Stamp::Orange) => [1.0, 0.40, 0.08, 1.0],
        (None, Stamp::White | Stamp::Tape) => [0.90, 0.95, 1.0, 1.0],
        (None, Stamp::Green) => [0.36, 1.0, 0.30, 1.0],
        (None, Stamp::Pink) => [1.0, 0.36, 0.62, 1.0],
    };
    // What shines strongly is nearly white in its middle.
    (blend(rim, [1.0, 0.97, 0.86, 1.0], 0.36), rim)
}

/// Big square dots, as the chip of a recorder draws its letters. 1 high, standing on 0.
fn blocks(text: &str) -> (Path, f32) {
    const ROWS: f32 = 15.0;
    let (p, wide) = words(Font::Plain, text, ROWS * 1.36);
    let base = ROWS + 6.0;
    let window = [0, 0, wide.ceil() as usize + 2, base as usize + 8];
    let mut out = Path::default();
    if let Some(c) = Cover::fill(&p.map(|p| [p[0], p[1] + base]), window) {
        for y in 0..c.high {
            // One long piece for each run of dots.
            let mut from = None;
            for x in 0..=c.wide {
                let on = x < c.wide && c.v[y * c.wide + x] > 0.42;
                match (on, from) {
                    (true, None) => from = Some(x),
                    (false, Some(f)) => {
                        let (x0, y0) = ((c.left + f) as f32, (c.top + y) as f32 - base);
                        out = out.with(Path::rect(x0, y0, (x - f) as f32, 1.0));
                        from = None;
                    }
                    _ => {}
                }
            }
        }
    }
    (out.map(|p| [p[0] / ROWS, p[1] / ROWS]), wide / ROWS)
}

struct Piece {
    path: Path,
    /// Height of the letters.
    high: f32,
    shines: bool,
}

/// The date as it stands on a picture, or nothing when there is nothing to say.
pub fn stamp_layer(s: &DateStamp, size: (u32, u32)) -> Option<Layer> {
    let (w, h) = (size.0 as f32, size.1 as f32);
    let tall = h / w;
    let short = tall.min(1.0);
    let size_ = s.size.clamp(0.3, 4.0);
    let mut pieces = Vec::new();
    let edge = 0.058 * short;
    if let Some(d) = s.date {
        if s.style == Stamp::Tape {
            tape(s, d, tall, short * size_, &mut pieces);
        } else {
            let high = 0.045 * short * size_;
            let (p, wide) = segments(&s.written.say(d));
            let wide = wide * high;
            let low = tall - edge;
            let at: Point = match (s.at, s.place) {
                (Some([x, y]), _) => [x - wide / 2.0, y * tall + high / 2.0],
                (None, Corner::Right) => [1.0 - edge - wide, low],
                (None, Corner::Left) => [edge, low],
                (None, Corner::Middle) => [(1.0 - wide) / 2.0, low],
                (None, Corner::TopRight) => [1.0 - edge - wide, edge + high],
                (None, Corner::TopLeft) => [edge, edge + high],
            };
            // It stays on the picture, wherever a finger went.
            let at = [at[0].clamp(0.01, (0.99 - wide).max(0.01)), at[1].clamp(high * 1.1, tall - high * 0.2)];
            pieces.push(Piece { path: p.placed(at, high, 0.0), high, shines: true });
        }
    }
    let mut line = None;
    if let Some(l) = s.line.as_ref().filter(|l| !l.text.trim().is_empty()) {
        let high = 0.030 * short * size_.min(2.0);
        let (p, wide) = words(Font::Plain, l.text.trim(), high);
        let room = match l.side {
            Side::Top | Side::Bottom => 1.0,
            Side::Left | Side::Right => tall,
        } - edge * 1.2;
        // Long lines get smaller, so that all of it is there.
        let k = (room / wide.max(1e-6)).min(1.0);
        let up = high * k * 0.72;
        let free = |all: f32| (all - wide * k) / 2.0;
        let date_low = s.date.is_some() && s.at.is_none() && !matches!(s.place, Corner::TopLeft | Corner::TopRight);
        let (at, turn) = match l.side {
            Side::Bottom if date_low && s.place == Corner::Right && s.style != Stamp::Tape => {
                ([edge, tall - edge], 0.0)
            }
            Side::Bottom => ([free(1.0), tall - edge * 0.42], 0.0),
            Side::Top => ([free(1.0), edge * 0.42 + up], 0.0),
            Side::Left => ([edge * 0.42 + up, tall - free(tall)], -std::f32::consts::FRAC_PI_2),
            Side::Right => ([1.0 - edge * 0.42 - up, free(tall)], std::f32::consts::FRAC_PI_2),
        };
        line = Some((Piece { path: p.placed(at, k, turn), high: high * k, shines: false }, l.colour.map(|c| ink(c.0))));
    }

    // Only the part with something on it is made.
    let mut b: Option<[f32; 4]> = None;
    for p in pieces.iter().chain(line.iter().map(|l| &l.0)) {
        let Some(a) = p.path.around() else { continue };
        let m = p.high * if p.shines { 0.6 + 2.2 * s.glow.clamp(0.0, 1.0) } else { 0.6 };
        let a = [a[0] - m, a[1] - m, a[2] + m, a[3] + m];
        b = Some(b.map_or(a, |b| [b[0].min(a[0]), b[1].min(a[1]), b[2].max(a[2]), b[3].max(a[3])]));
    }
    let b = b?;
    let b = [b[0].max(0.0), b[1].max(0.0), b[2].min(1.0), b[3].min(tall)];
    if b[0] >= b[2] || b[1] >= b[3] {
        return None;
    }
    let area = (b[2] - b[0]) * (b[3] - b[1]) * w * w;
    let k = if area > MOST { (MOST / area).sqrt() } else { 1.0 };
    let scale = w * k;
    let window = [
        (b[0] * scale).floor() as usize,
        (b[1] * scale).floor() as usize,
        (b[2] * scale).ceil() as usize,
        (b[3] * scale).ceil() as usize,
    ];
    let mut board = Board::new(scale, window);
    let (core, rim) = colours(s);
    let glow = s.glow.clamp(0.0, 1.0);
    for p in &pieces {
        if s.style == Stamp::Tape {
            // The chip draws a dark rim, so that white is seen on white, and the tape makes it soft along the line.
            board.soft(&p.path.map(|q| [q[0] + p.high * 0.03, q[1] + p.high * 0.03]), p.high * 0.055, |_, _| {
                [0.0, 0.0, 0.0, 0.62]
            });
            board.soft(&p.path, p.high * 0.022, |_, _| thin(core, 0.97));
            continue;
        }
        if glow > 0.0 {
            board.shine(&p.path, p.high * 0.62, thin(rim, 0.62 * glow));
            board.shine(&p.path, p.high * 0.18, thin(rim, 0.85 * glow));
        }
        // The film spreads the light a little, so the segments have no hard edge.
        board.soft(&p.path, p.high * 0.030, |_, _| rim);
        if p.high * scale < 30.0 {
            // Too few pixels for a middle and a rim: all of it shines.
            board.fill(&p.path, thin(blend(rim, core, 0.6), 0.9));
            continue;
        }
        let mut bright = Board::new(scale, window);
        bright.soft(&p.path, p.high * 0.045, |_, _| [1.0; 4]);
        for (o, m) in board.px.iter_mut().zip(&bright.px) {
            let t = (m[3] - 0.55).max(0.0) / 0.45 * o[3];
            (0..3).for_each(|n| o[n] += (core[n] - o[n]) * t);
        }
    }
    if let Some((p, colour)) = &line {
        let c = colour.unwrap_or(if s.style == Stamp::Tape { core } else { rim });
        board.soft(&p.path, p.high * 0.16, |_, _| [0.0, 0.0, 0.0, 0.30]);
        board.soft(&p.path, (p.high * 0.018).max(0.3 / scale), |_, _| thin(c, 0.94));
    }
    Some(Layer::of(&board, w / scale))
}

/// What a recorder writes on its picture.
fn tape(s: &DateStamp, d: When, tall: f32, short: f32, out: &mut Vec<Piece>) {
    let screen = Screen { date: Some(d), counter: s.counter.clone(), battery: 3, records: true };
    recorder(&screen, tall, short, out);
}

fn recorder(s: &Screen, tall: f32, short: f32, out: &mut Vec<Piece>) {
    let high = 0.050 * short;
    let (x, top, low) = (0.075, 0.062 * tall.max(0.75) + high, tall - 0.070 * tall.max(0.75));
    let mut say = |text: &str, at: Point, right: bool| {
        let (p, wide) = blocks(text);
        let at = if right { [at[0] - wide * high, at[1]] } else { at };
        out.push(Piece { path: p.placed(at, high, 0.0), high, shines: false });
    };
    if let Some(d) = s.date {
        let half = if d.hour < 12 { "AM" } else { "PM" };
        let hour = (d.hour + 11) % 12 + 1;
        say(&format!("{half} {hour:>2}:{:02}", d.minute), [x, low - high * 1.55], false);
        say(&yfcm_core::parts::Written::Word.say(d), [x, low], false);
    }
    let counter = if s.counter.is_empty() { "0:00:00" } else { &s.counter };
    say(&format!("SP {counter}"), [1.0 - x, low], true);
    if s.records {
        say("REC", [x + high * 1.05, top], false);
        out.push(Piece { path: Path::circle([x + high * 0.36, top - high * 0.44], high * 0.31), high, shines: false });
    } else {
        say("STBY", [x, top], false);
    }
    let (bw, bh) = (high * 1.75, high * 0.80);
    let (l, t, k) = (1.0 - x - bw, top - bh, high * 0.09);
    let mut b = Path::rect(l, t, bw, k)
        .with(Path::rect(l, t + bh - k, bw, k))
        .with(Path::rect(l, t + k, k, bh - 2.0 * k))
        .with(Path::rect(l + bw - k, t + k, k, bh - 2.0 * k))
        .with(Path::rect(l - high * 0.14, t + bh * 0.3, high * 0.14, bh * 0.4));
    // It empties from the side of its knob.
    for i in 4 - i32::from(s.battery.min(4))..4 {
        let w = (bw - 5.0 * k * 1.4) / 4.0;
        b = b.with(Path::rect(l + k * 1.8 + (w + k * 1.1) * i as f32, t + k * 1.9, w, bh - k * 3.8));
    }
    out.push(Piece { path: b, high, shines: false });
}

/// The words of a recorder alone, for a film whose counter runs. The part it covers goes from 0 to 1.
pub fn recorder_layer(s: &Screen, size: (u32, u32)) -> Option<Layer> {
    let (w, h) = (size.0.max(16) as f32, size.1.max(16) as f32);
    let tall = h / w;
    let mut pieces = Vec::new();
    recorder(s, tall, tall.min(1.0), &mut pieces);
    let mut board = Board::new(w, [0, 0, w as usize, h as usize]);
    for p in &pieces {
        board.soft(&p.path.map(|q| [q[0] + p.high * 0.03, q[1] + p.high * 0.03]), p.high * 0.055, |_, _| {
            [0.0, 0.0, 0.0, 0.62]
        });
        board.soft(&p.path, p.high * 0.022, |_, _| [0.94, 0.96, 0.95, 0.97]);
    }
    let mut out = Layer::of(&board, 1.0);
    out.part = [0.0, 0.0, 1.0, 1.0];
    Some(out)
}
