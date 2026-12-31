//! Papers, film edges, mounts and borders. Everything is measured in parts of the width of the whole, and grows with the
//! picture in it.
use yfcm_core::parts::{Fill, Frame, Hex, Hold, Kind, Pattern, Shape, Typeface};

use super::{
    Sheet,
    board::{Board, Cutout, Ink, blend, cloud, dots, ink, light_of, shade, step, thin, waves},
    letters::{Font, words},
    path::{Path, Point, hand},
    stickers::sticker,
};
use crate::Picture;

/// A hole for a picture. All parts of the width of the whole.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Gate {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Layout {
    /// Width to height of the whole.
    pub ratio: f32,
    /// At least one.
    pub gates: Vec<Gate>,
    /// The paper itself, when it lies on something larger.
    pub paper: Gate,
    /// The short side of a picture: what papers and film are measured by.
    pub unit: f32,
}

/// Paper around one picture: left, top, right, bottom, in parts of its short side.
fn margins(f: &Frame, lying: bool) -> [f32; 4] {
    match f.kind {
        Kind::None | Kind::Own | Kind::Grid | Kind::Contact | Kind::Half | Kind::Slide => [0.0; 4],
        Kind::Square => [0.081, 0.105, 0.081, 0.285],
        Kind::Mini => [0.087, 0.150, 0.087, 0.370],
        Kind::Wide => [0.073, 0.113, 0.073, 0.280],
        Kind::Classic => [0.066, 0.080, 0.066, 0.280],
        Kind::Peel => [0.085, 0.100, 0.085, 0.110],
        // Film runs along the long side.
        Kind::Film if lying => [0.075, 0.232, 0.075, 0.232],
        Kind::Film => [0.232, 0.075, 0.232, 0.075],
        Kind::Medium => [0.095, 0.070, 0.095, 0.070],
        Kind::Holes => [0.022; 4],
        Kind::Gate => [0.050; 4],
        Kind::Border => {
            let w = f.wide.clamp(0.0, 0.6);
            [w, w, w, w + if f.data.is_some() { 0.155 } else { 0.0 }]
        }
        Kind::Print => [0.048, 0.048, 0.048, 0.048 + if f.data.is_some() { 0.125 } else { 0.0 }],
        Kind::Circle => [0.075, 0.075, 0.075, 0.075 + if f.data.is_some() { 0.125 } else { 0.0 }],
        Kind::Plate => [0.055; 4],
    }
}

/// Room around the paper for a table and what holds it there.
fn table(f: &Frame) -> f32 {
    let paper = matches!(
        f.kind,
        Kind::Square | Kind::Mini | Kind::Wide | Kind::Classic | Kind::Peel | Kind::Slide | Kind::Print | Kind::Plate
    );
    if paper && (f.table.is_some() || f.hold != Hold::None) { 0.17 } else { 0.0 }
}

/// Where everything is, for a picture of `ratio` (width to height).
pub fn layout(f: &Frame, ratio: f32, own: Option<&Cutout>) -> Layout {
    let ratio = if ratio.is_finite() { ratio.clamp(0.05, 20.0) } else { 1.0 };
    // The picture with its short side as 1.
    let (w, h) = if ratio >= 1.0 { (ratio, 1.0) } else { (1.0, 1.0 / ratio) };
    let lying = ratio >= 1.0;
    let (mut wide, mut high, gates): (f32, f32, Vec<[f32; 4]>) = match f.kind {
        Kind::Half => {
            // Two upright halves of one frame, or two lying ones above each other.
            let (gap, side, edge) = (0.055, 0.075, 0.150);
            if lying && ratio > 1.01 {
                (w + 2.0 * edge, h * 2.0 + gap + 2.0 * side, vec![[edge, side, w, h], [edge, side + h + gap, w, h]])
            } else {
                (w * 2.0 + gap + 2.0 * side, h + 2.0 * edge, vec![[side, edge, w, h], [side + w + gap, edge, w, h]])
            }
        }
        Kind::Contact => {
            // Three strips with three pictures each.
            let (gap, edge, between, out) = (0.085, 0.232, 0.11, 0.16);
            let mut g = Vec::new();
            for i in 0..9 {
                let (strip, n) = ((i / 3) as f32, (i % 3) as f32);
                if lying {
                    let y = out + strip * (h + 2.0 * edge + between) + edge;
                    g.push([out + gap / 2.0 + n * (w + gap), y, w, h]);
                } else {
                    let x = out + strip * (w + 2.0 * edge + between) + edge;
                    g.push([x, out + gap / 2.0 + n * (h + gap), w, h]);
                }
            }
            let along = |v: f32| 3.0 * (v + gap) + 2.0 * out;
            let across = |v: f32| 3.0 * (v + 2.0 * edge) + 2.0 * between + 2.0 * out;
            if lying { (along(w), across(h), g) } else { (across(w), along(h), g) }
        }
        Kind::Grid => {
            let (m, gap) = (0.09, 0.05);
            let n = f.across.clamp(2, 3);
            let g =
                (0..n * n).map(|i| [m + (i % n) as f32 * (w + gap), m + (i / n) as f32 * (h + gap), w, h]).collect();
            let n = n as f32;
            (n * w + (n - 1.0) * gap + 2.0 * m, n * h + (n - 1.0) * gap + 2.0 * m, g)
        }
        Kind::Slide => {
            // Mounts are square, and the hole is as wide as 36 of its 50 mm.
            let side = w.max(h) * 50.0 / 35.4;
            (side, side, vec![[(side - w) / 2.0, (side - h) / 2.0, w, h]])
        }
        Kind::Own => {
            let (r, hole) = own.map_or((ratio, [0.0, 0.0, 1.0, 1.0]), |c| (c.wide as f32 / c.high as f32, hole(c)));
            // The hole says how large the picture is.
            let wide = w / hole[2].max(0.01);
            let high = wide / r;
            (wide, high, vec![[hole[0] * wide, hole[1] * high, w, hole[3] * high]])
        }
        _ => {
            let [l, t, r, b] = margins(f, lying);
            (l + w + r, t + h + b, vec![[l, t, w, h]])
        }
    };
    let paper = [wide, high];
    let m = table(f) * paper[0].min(paper[1]).min(1.6);
    (wide, high) = (wide + 2.0 * m, high + 2.0 * m);
    let k = 1.0 / wide;
    Layout {
        ratio: wide / high,
        gates: gates
            .into_iter()
            .map(|g| Gate { x: (g[0] + m) * k, y: (g[1] + m) * k, w: g[2] * k, h: g[3] * k })
            .collect(),
        paper: Gate { x: m * k, y: m * k, w: paper[0] * k, h: paper[1] * k },
        unit: k,
    }
}

/// The box around the largest hole of a frame, in parts of its width and height. All of it when there is none.
fn hole(c: &Cutout) -> [f32; 4] {
    // A coarse net is enough to find it, then its edges are looked for in the file.
    const N: usize = 96;
    let clear = |x: usize, y: usize| c.rgba[(y * c.wide as usize + x) * 4 + 3] < 128;
    let at = |i: usize, n: u32| ((i as f32 + 0.5) / N as f32 * n as f32) as usize;
    let mut open: Vec<bool> = (0..N * N).map(|i| clear(at(i % N, c.wide), at(i / N, c.high))).collect();
    let mut best: Option<(usize, [usize; 4])> = None;
    for start in 0..N * N {
        if !open[start] {
            continue;
        }
        let (mut todo, mut count, mut b) = (vec![start], 0, [N, N, 0, 0]);
        open[start] = false;
        let mut edge = false;
        while let Some(i) = todo.pop() {
            let (x, y) = (i % N, i / N);
            count += 1;
            b = [b[0].min(x), b[1].min(y), b[2].max(x), b[3].max(y)];
            edge |= x == 0 || y == 0 || x == N - 1 || y == N - 1;
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let (x, y) = (x as isize + dx, y as isize + dy);
                if x < 0 || y < 0 || x >= N as isize || y >= N as isize {
                    continue;
                }
                let j = y as usize * N + x as usize;
                if open[j] {
                    open[j] = false;
                    todo.push(j);
                }
            }
        }
        // What is open to the outside is the shape of the frame, not its hole.
        if !edge && best.is_none_or(|(n, _)| count > n) {
            best = Some((count, b));
        }
    }
    let Some((_, b)) = best else { return [0.0, 0.0, 1.0, 1.0] };
    // One field more on each side: a hole must never show anything but the picture.
    let n = N as f32;
    let (l, t) = ((b[0] as f32 - 0.7).max(0.0) / n, (b[1] as f32 - 0.7).max(0.0) / n);
    let (r, d) = ((b[2] as f32 + 1.7).min(n) / n, (b[3] as f32 + 1.7).min(n) / n);
    [l, t, r - l, d - t]
}

/// The usual paper of a kind.
fn paper(f: &Frame) -> Ink {
    let usual = match f.kind {
        Kind::Square | Kind::Mini | Kind::Wide => [246, 245, 241],
        Kind::Classic => [243, 240, 231],
        Kind::Peel => [240, 236, 226],
        Kind::Film | Kind::Half | Kind::Medium | Kind::Gate | Kind::Holes => [16, 13, 12],
        Kind::Contact => [12, 12, 13],
        Kind::Slide if f.plastic => [226, 228, 230],
        Kind::Slide => [239, 234, 222],
        Kind::Print => [245, 241, 230],
        Kind::Circle | Kind::Grid | Kind::Border | Kind::None | Kind::Own => [250, 249, 246],
        Kind::Plate => [18, 16, 15],
    };
    ink(f.paper.map_or(usual, |h| h.0))
}

fn over(c: Ink) -> Ink {
    // A colour to write with, that is seen on this one.
    if light_of(c) > 0.42 { [0.13, 0.12, 0.13, 1.0] } else { [0.95, 0.94, 0.91, 1.0] }
}

/// Everything around and on a picture. The holes stay open.
pub fn draw(s: &Sheet, l: &Layout, b: &mut Board, small: Option<&Picture>) {
    let f = &*s.frame;
    let tall = 1.0 / l.ratio;
    let salt = s.seed;
    if s.lies() && table(f) > 0.0 {
        on_table(f, l, b, salt);
    }
    match f.kind {
        Kind::None => plain_corners(f, l, b),
        Kind::Square | Kind::Mini | Kind::Wide | Kind::Classic => instant(f, l, b, salt),
        Kind::Peel => peel(f, l, b, salt),
        Kind::Film | Kind::Half | Kind::Contact => strip(f, l, b, salt),
        Kind::Medium => medium(f, l, b, salt),
        Kind::Holes => holes(f, l, b, salt),
        Kind::Gate => gate(f, l, b, salt),
        Kind::Slide => slide(f, l, b, salt),
        Kind::Border | Kind::Circle | Kind::Grid => border(f, l, b, small, salt),
        Kind::Print => print(f, l, b, salt),
        Kind::Plate => plate(f, l, b, salt),
        Kind::Own => {
            if let Some(c) = &s.own {
                b.picture(c, [0.5, tall / 2.0], 1.0, 0.0);
            }
        }
    }
    held(f, l, b, salt);
    for (i, st) in f.stickers.iter().enumerate() {
        let at = [st.at[0], st.at[1] * tall];
        let size = st.size.clamp(0.01, 2.0);
        match s.cutouts.get(i).and_then(Option::as_ref) {
            Some(c) => b.picture(c, at, size, st.angle.to_radians()),
            None => {
                sticker(b, &st.name, at, size, st.angle.to_radians(), st.colour.map(|c| c.0));
            }
        }
    }
    for w in &f.words {
        let hand = w.font == Typeface::Hand;
        let size = w.size.clamp(0.005, 1.0) * if hand { 1.15 } else { 0.86 };
        let lines: Vec<&str> = w.text.split('\n').collect();
        let at = [w.at[0], w.at[1] * tall];
        for (i, line) in lines.iter().enumerate() {
            let (p, wide) = words(Font::Own(w.font), line, size);
            let down = w.size * (0.28 + i as f32 * 1.12 - (lines.len() - 1) as f32 * 0.56);
            let p = p.map(|q| [q[0] - wide / 2.0, q[1] + down]).placed(at, 1.0, w.angle.to_radians());
            if hand {
                b.fill_by(&p, pen(w.ink, w.size * 0.09, salt));
            } else {
                b.fill(&p, ink(w.ink.0));
            }
        }
    }
    for (i, st) in f.strokes.iter().enumerate() {
        let points: Vec<Point> = st.points.as_chunks::<2>().0.iter().map(|p| [p[0], p[1] * tall]).collect();
        b.pen(&hand(&points), st.wide.clamp(0.0005, 0.2), pen(st.ink, st.wide, salt.wrapping_add(i as u32)));
    }
}

/// Ink of a pen: a little uneven, as paper takes it. Light inks are thick and cover all.
pub(super) fn pen(c: Hex, wide: f32, salt: u32) -> impl Fn(f32, f32) -> Ink {
    let c = ink(c.0);
    let k = 1.0 / wide.max(0.001);
    let thick = light_of(c) > 0.55;
    move |x, y| {
        let v = waves(x * k * 0.35, y * k * 0.35, salt + 40) * 0.5 + waves(x * k * 1.8, y * k * 1.8, salt + 41) * 0.35;
        thin(shade(c, 0.05 * v), if thick { 0.97 } else { (0.92 + 0.10 * v).min(1.0) })
    }
}

/// The surface of paper: a fine tooth, and light that comes from the upper left.
pub(super) fn sheet(c: Ink, unit: f32, rough: f32, salt: u32) -> impl Fn(f32, f32) -> Ink + Copy {
    let k = 1.0 / unit;
    move |x, y| {
        let (u, v) = (x * k * 230.0, y * k * 230.0);
        let fine = waves(u, v, salt) * 0.5
            + (waves(u * 0.42, v * 0.42, salt + 1) - waves(u * 0.42 + 0.35, v * 0.42 + 0.35, salt + 1)) * 0.9;
        let slow = cloud(x * k * 2.3, y * k * 2.3, salt + 2);
        shade(c, rough * (0.016 * fine + 0.010 * slow) - 0.012 * (x + y - 0.9) * k * 0.5)
    }
}

/// A picture lies in a hole of the paper: a thin shadow under the upper left rim, light on the lower right one.
fn recessed(b: &mut Board, g: &Path, unit: f32, deep: f32) {
    let mut m = Board::new(b.scale, b.window);
    m.outline(g, 0.0050 * unit, [0.0, 0.0, 0.0, 0.16 * deep]);
    for (o, i) in g.0.iter().zip(0..) {
        let _ = i;
        let moved = Path(vec![o.iter().map(|p| [p[0] + 0.0036 * unit, p[1] + 0.0036 * unit]).collect()]);
        m.outline(&moved, 0.0026 * unit, [1.0, 1.0, 1.0, 0.45 * deep]);
    }
    for (o, s) in b.px.iter_mut().zip(&m.px) {
        // Only on the paper. The hole stays clear.
        let k = o[3];
        (0..3).for_each(|n| o[n] = o[n] * (1.0 - s[3] * k) + s[n] * k);
    }
}

fn whole(l: &Layout) -> Path {
    Path::rect(-0.1, -0.1, 1.2, 1.0 / l.ratio + 0.2)
}
fn body(l: &Layout, r: f32) -> Path {
    let p = l.paper;
    if p.x > 0.0 { Path::round_rect(p.x, p.y, p.w, p.h, r * l.unit) } else { whole(l) }
}
fn window(g: &Gate, r: f32, unit: f32) -> Path {
    Path::round_rect(g.x, g.y, g.w, g.h, r * unit)
}

fn on_table(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let c = ink(f.table.map_or([196, 184, 168], |h| h.0));
    let tall = 1.0 / l.ratio;
    // A calm surface with light from the upper left.
    b.flood(|x, y| {
        let v = cloud(x * 3.0, y * 3.0, salt + 60) * 0.018
            + waves(x * 420.0, y * 420.0, salt + 61) * 0.014
            + waves(x * 90.0, y * 640.0, salt + 62) * 0.012;
        shade(c, v + 0.10 - 0.20 * (x + y / tall) * 0.5 - 0.05 * ((x - 0.5).powi(2) + (y / tall - 0.5).powi(2)))
    });
    let shape = print_shape(f, l, salt);
    let u = l.unit;
    for (dy, sigma, a) in [(0.006, 0.006, 0.34), (0.020, 0.022, 0.26), (0.045, 0.060, 0.20)] {
        let moved = shape.map(|p| [p[0] + dy * 0.6 * u, p[1] + dy * u]);
        b.soft(&moved, sigma * u, |_, _| [0.06, 0.04, 0.03, a]);
    }
}

/// The outline of the paper. A deckle edge is torn by a machine: small bites, no two alike.
fn print_shape(f: &Frame, l: &Layout, salt: u32) -> Path {
    if f.edge != Shape::Deckle {
        let r = match f.kind {
            Kind::Slide => 0.035,
            Kind::Square | Kind::Mini | Kind::Wide | Kind::Classic => 0.020,
            _ => 0.004,
        };
        return body(l, r);
    }
    let (p, u) = (l.paper, l.unit);
    let bite = 0.026 * u;
    let mut o = Vec::new();
    let mut side = |from: Point, to: Point, n: u32| {
        let long = (to[0] - from[0]).hypot(to[1] - from[1]);
        let d = [(to[0] - from[0]) / long, (to[1] - from[1]) / long];
        let count = ((long / bite).round() as usize).max(2);
        for i in 0..count * 6 {
            let t = i as f32 / (count * 6) as f32;
            let k = t * count as f32;
            // Soft scallops with a little chance in them.
            let wave = (k * std::f32::consts::TAU).sin() * 0.5 + 0.5;
            let deep = (0.0045
                + 0.0055 * wave * (0.7 + 0.6 * dots(k as i32, n as i32, salt + 70))
                + 0.0022 * waves(k * 2.7, n as f32, salt + 71))
                * u;
            let at = t * long;
            o.push([from[0] + d[0] * at - d[1] * deep, from[1] + d[1] * at + d[0] * deep]);
        }
    };
    side([p.x, p.y], [p.x + p.w, p.y], 0);
    side([p.x + p.w, p.y], [p.x + p.w, p.y + p.h], 1);
    side([p.x + p.w, p.y + p.h], [p.x, p.y + p.h], 2);
    side([p.x, p.y + p.h], [p.x, p.y], 3);
    Path(vec![o])
}

fn pattern(f: &Frame, l: &Layout, b: &mut Board, base: Ink, inside: &Path) {
    if f.pattern != Pattern::None {
        pattern_on(f.pattern, f.second, l, b, base, inside);
    }
}

pub(super) fn pattern_on(pattern: Pattern, second: Option<Hex>, l: &Layout, b: &mut Board, base: Ink, inside: &Path) {
    let u = l.unit;
    let c = second.map_or_else(|| shade(base, if light_of(base) > 0.5 { -0.16 } else { 0.22 }), |h| ink(h.0));
    let field = 0.062 * u;
    let mut m = Board::new(b.scale, b.window);
    let (x0, y0) = (l.paper.x, l.paper.y);
    let (nx, ny) = ((l.paper.w / field) as i32 + 2, (l.paper.h / field / 0.80) as i32 + 2);
    match pattern {
        Pattern::Stripes => m.fill_by(inside, |x, y| {
            let t = ((x - y) / (field * 0.72)).rem_euclid(1.0);
            let e = 1.0 / (field * 0.72 * b.scale);
            thin(c, step(0.0, e, t) * (1.0 - step(0.5, 0.5 + e, t)))
        }),
        Pattern::Checks => m.fill_by(inside, |x, y| {
            let on = |v: f32| {
                let t = (v / (field * 1.1)).rem_euclid(1.0);
                let e = 1.0 / (field * 1.1 * b.scale);
                step(0.0, e, t) * (1.0 - step(0.5, 0.5 + e, t))
            };
            thin(c, 0.42 * (on(x - x0) + on(y - y0)))
        }),
        Pattern::Waves => {
            for j in -1..=ny {
                let y = y0 + j as f32 * field * 0.8;
                let p: Vec<Point> = (0..=nx * 6)
                    .map(|i| {
                        let x = x0 - field + i as f32 * field / 6.0;
                        [x, y + (x / field * std::f32::consts::TAU).sin() * field * 0.16]
                    })
                    .collect();
                m.line(&p, field * 0.13, c);
            }
        }
        _ => {
            for j in -1..=ny {
                for i in -1..=nx {
                    let odd = if j % 2 == 0 { 0.0 } else { 0.5 };
                    let at = [x0 + (i as f32 + odd) * field, y0 + (j as f32 * 0.87) * field];
                    let r = field * 0.21;
                    let any = |n| dots(i, j, n);
                    match pattern {
                        Pattern::Dots => m.fill(&Path::circle(at, r * 0.82), c),
                        Pattern::Stars => {
                            m.fill(&Path::star(at, 5, r * 1.25, r * 0.55, -1.57 + (any(3) - 0.5) * 0.9), c);
                        }
                        Pattern::Hearts => {
                            let h = Path::read(
                                "M50 88C20 66 7 49 8 31C9 15 22 8 33 10C42 11 48 18 50 24C52 18 58 11 67 10C78 8 91 15 92 31C93 49 80 66 50 88Z",
                            );
                            m.fill(
                                &h.map(|p| [p[0] - 50.0, p[1] - 50.0]).placed(at, r / 42.0, (any(4) - 0.5) * 0.5),
                                c,
                            );
                        }
                        // Paper of many colours, thrown.
                        _ => {
                            let colours =
                                [[238, 92, 84], [250, 190, 70], [84, 172, 214], [116, 190, 122], [186, 132, 220]];
                            let c = if second.is_some() { c } else { ink(colours[(any(5) * 4.99) as usize]) };
                            let at = [at[0] + (any(6) - 0.5) * field * 0.6, at[1] + (any(7) - 0.5) * field * 0.6];
                            m.fill(&Path::rect(-r * 0.8, -r * 0.3, r * 1.6, r * 0.6).placed(at, 1.0, any(8) * 3.1), c);
                        }
                    }
                }
            }
        }
    }
    for (o, s) in b.px.iter_mut().zip(&m.px) {
        let k = o[3];
        (0..3).for_each(|n| o[n] = o[n] * (1.0 - s[3] * k) + s[n] * k);
    }
}

fn instant(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let c = paper(f);
    let shape = print_shape(f, l, salt);
    let classic = f.kind == Kind::Classic;
    b.fill_by(&shape, sheet(c, l.unit, if classic { 1.05 } else { 0.7 }, salt));
    pattern(f, l, b, c, &shape);
    rim(b, &shape, l.unit);
    let hole = window(&l.gates[0], if classic { 0.006 } else { 0.010 } + f.round * 0.4, l.unit);
    b.cut(&hole);
    recessed(b, &hole, l.unit, if classic { 1.0 } else { 0.7 });
}

/// The edge of a thick paper: light above, shade below.
fn rim(b: &mut Board, shape: &Path, unit: f32) {
    let mut m = Board::new(b.scale, b.window);
    m.outline(&shape.map(|p| [p[0] - 0.0016 * unit, p[1] - 0.0016 * unit]), 0.0040 * unit, [0.10, 0.08, 0.06, 0.20]);
    m.outline(&shape.map(|p| [p[0] + 0.0030 * unit, p[1] + 0.0030 * unit]), 0.0030 * unit, [1.0, 1.0, 1.0, 0.0]);
    for (o, s) in b.px.iter_mut().zip(&m.px) {
        let k = if o[3] > 0.5 { 1.0 } else { 0.0 };
        (0..3).for_each(|n| o[n] = o[n] * (1.0 - s[3] * k) + s[n] * k);
    }
}

/// Peeled paper: the picture ends where the chemistry ended, with a brown and ragged rim.
fn peel(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let (g, u) = (l.gates[0], l.unit);
    let c = paper(f);
    let shape = print_shape(f, l, salt);
    b.fill_by(&shape, sheet(c, u, 1.3, salt));
    rim(b, &shape, u);
    // How far the paste ran at a place along the edge.
    let ragged = |grow: f32, rough: f32, n: u32| {
        let mut o = Vec::new();
        for (from, to) in [
            ([g.x, g.y], [g.x + g.w, g.y]),
            ([g.x + g.w, g.y], [g.x + g.w, g.y + g.h]),
            ([g.x + g.w, g.y + g.h], [g.x, g.y + g.h]),
            ([g.x, g.y + g.h], [g.x, g.y]),
        ] {
            let long = f32::hypot(to[0] - from[0], to[1] - from[1]);
            let d = [(to[0] - from[0]) / long, (to[1] - from[1]) / long];
            for i in 0..160 {
                let at = i as f32 / 160.0 * long;
                let (x, y) = (from[0] + d[0] * at, from[1] + d[1] * at);
                let k = 1.0 / u;
                let v = cloud(x * k * 5.0, y * k * 5.0, salt + n) * 0.7
                    + waves(x * k * 26.0, y * k * 26.0, salt + n + 4) * 0.3;
                let out = (grow + rough * v) * u;
                o.push([x + d[1] * out, y - d[0] * out]);
            }
        }
        Path(vec![o])
    };
    b.soft(&ragged(0.022, 0.016, 80), 0.006 * u, |x, y| {
        thin([0.55, 0.36, 0.16, 1.0], 0.55 + 0.35 * cloud(x / u * 7.0, y / u * 7.0, salt + 81))
    });
    let dark = ragged(0.006, 0.020, 85);
    let paste = move |x: f32, y: f32| {
        let v = cloud(x / u * 9.0, y / u * 9.0, salt + 86);
        thin(
            blend([0.13, 0.09, 0.07, 1.0], [0.40, 0.25, 0.13, 1.0], (0.5 + v).clamp(0.0, 1.0)),
            (0.86 + 0.35 * v).min(1.0),
        )
    };
    b.soft(&dark, 0.0022 * u, paste);
    // Never past the picture: there is nothing behind it.
    b.cut(&ragged(-0.017, 0.015, 90));
}

/// From the picture to the middle of the holes, in mm. Outside of them there is room for the print of the factory.
const HOLES: f32 = 2.35;
const EDGE_PRINT: Ink = [1.0, 0.62, 0.16, 1.0];

/// Letters that were lit into the film: they glow a little.
fn lit(b: &mut Board, text: &str, at: Point, size: f32, turn: f32, c: Ink) {
    let (p, _) = words(Font::Plain, text, size);
    let p = p.placed(at, 1.0, turn);
    b.soft(&p, size * 0.20, |_, _| thin(c, 0.40));
    b.soft(&p, size * 0.03, |_, _| thin(c, 0.94));
}

/// One frame of film along its edges: holes, numbers, a bar code of the factory.
fn film_edge(b: &mut Board, g: &Gate, edge: f32, unit: f32, n: u32, note: &str, light: Ink) {
    let lying = g.w >= g.h;
    // Film is 35 mm wide with a picture of 24, and has eight holes for 38 mm.
    let mm = unit / 24.0;
    let long = if lying { g.w } else { g.h };
    let count = ((long + 2.0 * mm) / (4.75 * mm)).round().max(1.0);
    let pitch = (long + 2.0 * mm) / count;
    let place = |along: f32, across: f32| {
        // `across` goes from the picture outwards, on the first side or the other.
        let a = -mm + along;
        if lying { [g.x + a, across] } else { [across, g.y + a] }
    };
    let (near, far) = if lying { (g.y, g.y + g.h) } else { (g.x, g.x + g.w) };
    for i in 0..count as u32 {
        let along = (i as f32 + 0.5) * pitch;
        for side in [near - HOLES * mm, far + HOLES * mm] {
            let c = place(along, side);
            let (w, h) = if lying { (2.0 * mm, 2.75 * mm) } else { (2.75 * mm, 2.0 * mm) };
            let p = Path::round_rect(c[0] - w / 2.0, c[1] - h / 2.0, w, h, 0.5 * mm);
            b.soft(&p, 0.45 * mm, |_, _| thin(light, 0.20));
            b.fill(&p, light);
            // The film has a thickness.
            b.outline(&p, 0.16 * mm, [0.0, 0.0, 0.0, 0.30]);
        }
    }
    let size = 1.75 * mm;
    // Letters are 0.7 of their size high. On an upright film they run down and look to the right.
    let up = size * 0.70;
    let (low, top) = if lying {
        (far + edge - 0.35 * mm, near - edge + 0.35 * mm + up)
    } else {
        (far + edge - 0.35 * mm - up, near - edge + 0.35 * mm)
    };
    let turn = if lying { 0.0 } else { std::f32::consts::FRAC_PI_2 };
    let at = |along: f32, line: f32| if lying { [g.x + along, line] } else { [line, g.y + along] };
    let arrow = |along: f32| Path::poly(&[[0.0, -0.62], [0.72, -0.31], [0.0, 0.0]]).placed(at(along, low), size, turn);
    for (part, text) in [(0.06, format!("{n}")), (0.56, format!("{n}A"))] {
        lit(b, &text, at(long * part, low), size, turn, EDGE_PRINT);
        b.fill(&arrow(long * part + size * (0.54 * text.len() as f32 + 0.35)), EDGE_PRINT);
    }
    lit(b, note, at(long * 0.10, top), size * 0.95, turn, thin(EDGE_PRINT, 0.92));
    // The bar code tells machines which film it is.
    for i in 0..13 {
        if dots(i, n as i32, 91) > 0.42 {
            let a = at(long * 0.80 + i as f32 * 0.42 * mm, low);
            let w = 0.30 * mm;
            let p = if lying { Path::rect(a[0], a[1] - up, w, up) } else { Path::rect(a[0], a[1], up, w) };
            b.fill(&p, thin(EDGE_PRINT, 0.85));
        }
    }
}

fn note_of(f: &Frame, usual: &str) -> String {
    let mut s = if f.note.trim().is_empty() { usual.to_owned() } else { f.note.trim().to_owned() };
    if let Some(d) = f.date {
        s.push_str(&format!("   {:02}.{:02}.{:02}", d.day, d.month, d.year % 100));
    }
    s
}

fn strip(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let c = paper(f);
    let u = l.unit;
    let g0 = l.gates[0];
    let lying = g0.w >= g0.h;
    let light = f.second.map_or([0.97, 0.95, 0.91, 1.0], |h| ink(h.0));
    let base = move |x: f32, y: f32| shade(c, 0.012 * cloud(x / u * 3.0, y / u * 3.0, salt + 30) + 0.012);
    let first = 1 + (dots(salt as i32, 7, 92) * 23.0) as u32;
    match f.kind {
        Kind::Contact => {
            // Strips lie on black paper with a thin line of light around them.
            b.flood(|x, y| shade([0.028, 0.028, 0.032, 1.0], 0.012 * waves(x * 400.0, y * 400.0, salt + 31)));
            for s in 0..3 {
                let (a, z) = (l.gates[s * 3], l.gates[s * 3 + 2]);
                let e = 0.232 * u;
                let m = 0.055 * u;
                let off = (dots(s as i32, 3, salt) - 0.5) * 0.05 * u;
                let p = if lying {
                    Path::rect(a.x - m, a.y - e, z.x + z.w - a.x + 2.0 * m, a.h + 2.0 * e)
                } else {
                    Path::rect(a.x - e, a.y - m, a.w + 2.0 * e, z.y + z.h - a.y + 2.0 * m)
                };
                let _ = off;
                b.outline(&p, 0.008 * u, [0.62, 0.62, 0.60, 0.55]);
                b.fill_by(&p, move |x, y| shade(c, 0.05 + 0.012 * cloud(x / u * 3.0, y / u * 3.0, salt + 30)));
                for k in 0..3 {
                    let g = l.gates[s * 3 + k];
                    let n = first + (s * 3 + k) as u32;
                    // On photo paper what was light in the film is dark: the holes are black, the numbers white.
                    film_edge_dark(b, &g, e, lying, u, n);
                }
            }
        }
        Kind::Film => {
            b.fill_by(&whole(l), base);
            let edge = if lying { g0.y } else { g0.x };
            film_edge(b, &g0, edge, u, first, &note_of(f, "SAFETY FILM"), light);
        }
        _ => {
            b.fill_by(&whole(l), base);
            let upright = l.gates[1].x > g0.x;
            for (i, g) in l.gates.iter().enumerate() {
                let n = format!("{}{}", first, if i == 0 { "" } else { "A" });
                let size = 0.062 * u;
                let at = if upright {
                    [g.x + g.w * 0.08, g.y + g.h + 0.105 * u]
                } else {
                    [g.x - 0.105 * u, g.y + g.h * 0.08]
                };
                let turn = if upright { 0.0 } else { std::f32::consts::FRAC_PI_2 };
                lit(b, &n, at, size, turn, EDGE_PRINT);
                let p = Path::poly(&[[0.0, -0.62], [0.72, -0.31], [0.0, 0.0]]);
                let step_ = size * 0.55 * n.len() as f32 + size * 0.35;
                let at = if upright { [at[0] + step_, at[1]] } else { [at[0], at[1] + step_] };
                b.fill(&p.placed(at, size, turn), EDGE_PRINT);
            }
            let text = note_of(f, "SAFETY FILM");
            let at = if upright {
                [g0.x + g0.w * 0.45, g0.y - 0.062 * u]
            } else {
                [g0.x + g0.w + 0.062 * u, g0.y + g0.h * 0.45]
            };
            lit(
                b,
                &text,
                at,
                0.054 * u,
                if upright { 0.0 } else { std::f32::consts::FRAC_PI_2 },
                thin(EDGE_PRINT, 0.9),
            );
        }
    }
    for g in &l.gates {
        // The mask in a camera is not quite sharp and not quite straight.
        let hole = window(g, 0.022, u);
        b.soft(&hole, 0.0035 * u, |_, _| [0.0, 0.0, 0.0, 0.6]);
        b.cut(&hole);
    }
    if f.kind == Kind::Contact {
        // The one that was chosen, marked with a soft red pencil.
        let i = (dots(salt as i32, 11, 93) * 8.99) as usize;
        let g = l.gates[i];
        let (cx, cy) = (g.x + g.w / 2.0, g.y + g.h / 2.0);
        let p: Vec<(Point, f32)> = (0..=110)
            .map(|k| {
                let t = k as f32 / 100.0;
                let (s, co) = (-2.2 + t * std::f32::consts::TAU).sin_cos();
                let r = 1.0 + 0.045 * (t * 9.0).sin() * 0.6 + 0.05 * t;
                // Rounder than a box, squarer than a ring.
                let q = |v: f32| v.signum() * v.abs().powf(0.72);
                ([cx + q(co) * g.w * 0.545 * r, cy + q(s) * g.h * 0.56 * r], 0.8 + 0.35 * (t * 5.0).sin())
            })
            .collect();
        b.pen(&p, 0.030 * u, |x, y| {
            let v =
                waves(x / u * 90.0, y / u * 90.0, salt + 94) * 0.6 + waves(x / u * 22.0, y / u * 22.0, salt + 95) * 0.5;
            [0.90, 0.16, 0.12, (0.86 + 0.45 * v).clamp(0.10, 0.96)]
        });
    }
}

/// Film edges as they come out on a contact sheet.
pub(super) fn film_edge_dark(b: &mut Board, g: &Gate, edge: f32, lying: bool, unit: f32, n: u32) {
    let mm = unit / 24.0;
    let long = if lying { g.w } else { g.h };
    let count = ((long + 2.0 * mm) / (4.75 * mm)).round().max(1.0);
    let pitch = (long + 2.0 * mm) / count;
    let (near, far) = if lying { (g.y, g.y + g.h) } else { (g.x, g.x + g.w) };
    for i in 0..count as u32 {
        let a = -mm + (i as f32 + 0.5) * pitch;
        for side in [near - HOLES * mm, far + HOLES * mm] {
            let c = if lying { [g.x + a, side] } else { [side, g.y + a] };
            let (w, h) = if lying { (2.0 * mm, 2.75 * mm) } else { (2.75 * mm, 2.0 * mm) };
            b.fill(&Path::round_rect(c[0] - w / 2.0, c[1] - h / 2.0, w, h, 0.5 * mm), [0.0, 0.0, 0.0, 1.0]);
        }
    }
    let size = 1.75 * mm;
    let turn = if lying { 0.0 } else { std::f32::consts::FRAC_PI_2 };
    let low = far + edge - 0.35 * mm - if lying { 0.0 } else { size * 0.70 };
    for (part, text) in [(0.06, format!("{n}")), (0.56, format!("{n}A"))] {
        let at = if lying { [g.x + long * part, low] } else { [low, g.y + long * part] };
        lit(b, &text, at, size, turn, [0.93, 0.93, 0.91, 1.0]);
    }
}

fn medium(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let (g, u, c) = (l.gates[0], l.unit, paper(f));
    b.fill_by(&whole(l), move |x, y| shade(c, 0.012 * cloud(x / u * 3.0, y / u * 3.0, salt + 30) + 0.010));
    let n = 1 + (dots(salt as i32, 7, 92) * 11.0) as u32;
    let size = 0.046 * u;
    let down = std::f32::consts::FRAC_PI_2;
    let c = [0.98, 0.78, 0.40, 1.0];
    let left = g.x * 0.36;
    let right = g.x + g.w + g.x * 0.40;
    lit(b, &format!("{n}"), [left, g.y + g.h * 0.10], size * 1.15, down, c);
    b.fill(
        &Path::poly(&[[0.0, -0.62], [0.72, -0.31], [0.0, 0.0]]).placed(
            [left, g.y + g.h * 0.10 + size * 1.6],
            size,
            down,
        ),
        c,
    );
    lit(b, &note_of(f, "SAFETY FILM"), [left, g.y + g.h * 0.44], size, down, thin(c, 0.9));
    lit(b, &format!("{n}"), [right, g.y + g.h * 0.62], size * 1.15, down, c);
    let hole = window(&g, 0.007, u);
    let mut o = Vec::new();
    for (i, p) in hole.0.iter().flatten().enumerate() {
        // The mask has small burrs of metal.
        let v = waves(i as f32 * 1.7, 1.0, salt + 33) * 0.0016 * u;
        o.push([p[0] + v, p[1] - v]);
    }
    let shape = Path(vec![o]);
    b.soft(&shape, 0.004 * u, |_, _| [0.0, 0.0, 0.0, 0.7]);
    b.cut(&shape);
}

/// The picture goes on under the holes of the film.
fn holes(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let (g, u) = (l.gates[0], l.unit);
    let c = paper(f);
    b.fill_by(&whole(l), move |_, _| c);
    b.cut(&window(&g, 0.004, u));
    let lying = g.w >= g.h;
    let light = f.second.map_or([0.985, 0.975, 0.95, 1.0], |h| ink(h.0));
    // Film of 35 mm fills the short side.
    let mm = u / 35.0;
    let long = if lying { g.w } else { g.h };
    let count = (long / (4.75 * mm)).round().max(1.0);
    let pitch = long / count;
    let (near, far) = if lying { (g.y, g.y + g.h) } else { (g.x, g.x + g.w) };
    for i in 0..count as u32 {
        let a = (i as f32 + 0.5) * pitch;
        for side in [near + 3.4 * mm, far - 3.4 * mm] {
            let c = if lying { [g.x + a, side] } else { [side, g.y + a] };
            let (w, h) = if lying { (2.0 * mm, 2.8 * mm) } else { (2.8 * mm, 2.0 * mm) };
            let p = Path::round_rect(c[0] - w / 2.0, c[1] - h / 2.0, w, h, 0.5 * mm);
            // Light crept around the edge of each hole.
            b.soft(&p, 0.55 * mm, |_, _| [1.0, 0.70, 0.42, 0.30]);
            b.fill(&p, light);
            b.outline(&p, 0.14 * mm, [0.10, 0.05, 0.02, 0.45]);
        }
    }
    let n = 1 + (dots(salt as i32, 7, 92) * 23.0) as u32;
    let size = 1.75 * mm;
    let turn = if lying { 0.0 } else { std::f32::consts::FRAC_PI_2 };
    let c = [1.0, 0.66, 0.22, 1.0];
    let at = |along: f32, line: f32| if lying { [g.x + long * along, line] } else { [line, g.y + long * along] };
    let low = far - 0.55 * mm;
    lit(b, &format!("{n}"), at(0.05, low), size, turn, c);
    lit(b, &format!("{n}A"), at(0.56, low), size, turn, c);
    let top = near + if lying { 1.70 * mm } else { 0.62 * mm };
    lit(b, &note_of(f, "SAFETY FILM"), at(0.16, top), size * 0.92, turn, c);
}

/// The mask of a small film camera, seen when it is thrown on a wall: round corners, soft, with lint at one side.
fn gate(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let (g, u, c) = (l.gates[0], l.unit, paper(f));
    b.fill(&whole(l), c);
    let hole = window(&g, 0.095 + f.round * 0.2, u);
    let rough = Path(
        hole.0
            .iter()
            .map(|o| {
                o.iter()
                    .enumerate()
                    .map(|(i, p)| {
                        let v = waves(i as f32 * 0.6, 2.0, salt + 34) * 0.0016 * u;
                        [p[0] + v, p[1] + v]
                    })
                    .collect()
            })
            .collect(),
    );
    b.cut(&rough);
    // Light bends around the edge of the mask.
    let mut m = Board::new(b.scale, b.window);
    m.outline(&rough, 0.012 * u, thin(c, 0.32));
    m.outline(&rough, 0.006 * u, thin(c, 0.45));
    lay_over(b, &m);
    for i in 0..5 {
        let h = |n| dots(i, n, salt + 35);
        if h(0) < 0.35 {
            continue;
        }
        let x = g.x + g.w * (0.12 + 0.76 * h(1));
        let (low, y) = (h(2) > 0.4, g.y + if h(2) > 0.4 { g.h } else { 0.0 });
        let up = if low { -1.0 } else { 1.0 };
        let long = (0.012 + 0.030 * h(3)) * u;
        let mut p = vec![[x, y - up * 0.004 * u]];
        let lean = (h(4) - 0.5) * 2.4;
        super::path::curve(
            &mut p,
            [x, y],
            [x + lean * long * 0.2, y + up * long * 0.5],
            [x + lean * long * 0.4, y + up * long],
            [x + lean * long, y + up * long * (0.4 + 0.6 * h(5))],
        );
        b.line(&p, 0.0022 * u, thin(c, 0.85));
    }
}

fn lay_over(b: &mut Board, m: &Board) {
    for (o, s) in b.px.iter_mut().zip(&m.px) {
        (0..4).for_each(|n| o[n] = o[n] * (1.0 - s[3]) + s[n]);
    }
}

fn slide(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let (g, p, u, c) = (l.gates[0], l.paper, l.unit, paper(f));
    // A mount is 50 mm wide.
    let mm = p.w / 50.0;
    let shape = body(l, if f.plastic { 1.6 } else { 1.1 } * mm / u);
    let dark = over(c);
    if f.plastic {
        b.fill_by(&shape, move |x, y| {
            // Smooth, with a broad shine from the upper left.
            let d = ((x - p.x) + (y - p.y)) / (2.0 * p.w);
            shade(
                c,
                0.045 * (1.0 - step(0.10, 0.75, d)) - 0.05 * step(0.55, 1.0, d)
                    + 0.004 * waves(x / mm * 9.0, y / mm * 9.0, salt),
            )
        });
        // Two frames pressed into the plastic, light above and shade below.
        for (m, deep) in [(1.4, 1.0), (4.6, 0.8)] {
            let r = Path::round_rect(p.x + m * mm, p.y + m * mm, p.w - 2.0 * m * mm, p.h - 2.0 * m * mm, 1.0 * mm);
            b.outline(&r.map(|q| [q[0] - 0.10 * mm, q[1] - 0.10 * mm]), 0.22 * mm, [0.0, 0.0, 0.0, 0.17 * deep]);
            b.outline(&r.map(|q| [q[0] + 0.12 * mm, q[1] + 0.12 * mm]), 0.20 * mm, [1.0, 1.0, 1.0, 0.75 * deep]);
        }
        for i in 0..14 {
            // Ridges to hold it by.
            for x in [p.x + 0.55 * p.w, p.x + 0.45 * p.w] {
                let _ = x;
            }
            let x = p.x + p.w * 0.5 + (i as f32 - 6.5) * 0.85 * mm;
            b.line(&[[x, p.y + 2.3 * mm], [x, p.y + 3.8 * mm]], 0.30 * mm, [0.0, 0.0, 0.0, 0.13]);
            b.line(
                &[[x + 0.28 * mm, p.y + 2.3 * mm], [x + 0.28 * mm, p.y + 3.8 * mm]],
                0.22 * mm,
                [1.0, 1.0, 1.0, 0.65],
            );
        }
    } else {
        b.fill_by(&shape, sheet(c, u, 2.0, salt));
        // Card is pressed flat around the hole.
        let r = Path::round_rect(g.x - 1.7 * mm, g.y - 1.7 * mm, g.w + 3.4 * mm, g.h + 3.4 * mm, 1.6 * mm);
        b.outline(&r, 0.26 * mm, [0.0, 0.0, 0.0, 0.10]);
        b.outline(&r.map(|q| [q[0] + 0.2 * mm, q[1] + 0.2 * mm]), 0.20 * mm, [1.0, 1.0, 1.0, 0.55]);
        // Print of the laboratory: a red line and small words.
        let red = [0.74, 0.20, 0.17, 0.85];
        let y = p.y + p.h - 4.1 * mm;
        if g.y + g.h < y - 2.0 * mm {
            b.fill(&Path::rect(p.x + 4.0 * mm, y - 2.1 * mm, p.w - 8.0 * mm, 0.42 * mm), red);
        }
        let (t, w) = words(Font::Plain, "COLOUR SLIDE", 2.0 * mm);
        let at = if g.y + g.h < y - 2.0 * mm {
            [p.x + p.w - 4.0 * mm - w, y + 1.0 * mm]
        } else {
            [p.x + 4.0 * mm, p.y + p.h - 1.9 * mm]
        };
        b.fill(&t.placed(at, 1.0, 0.0), red);
    }
    rim(b, &shape, u);
    let wide_hole = g.w >= g.h;
    if let Some(d) = f.date {
        const MONTHS: [&str; 12] = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"];
        // Stamped by a machine, never quite dark.
        let text = format!("{} {:02}", MONTHS[usize::from(d.month.max(1) - 1) % 12], d.year % 100);
        let (t, w) = words(Font::Plain, &text, 2.7 * mm);
        let (at, turn) = if wide_hole {
            ([p.x + p.w - 4.2 * mm - w, p.y + (g.y - p.y) * 0.62], 0.0)
        } else {
            ([p.x + p.w - 4.4 * mm, p.y + 6.0 * mm], std::f32::consts::FRAC_PI_2)
        };
        b.fill_by(&t.placed(at, 1.0, turn), move |x, y| {
            thin(dark, 0.62 + 0.25 * waves(x / mm * 3.0, y / mm * 3.0, salt + 36))
        });
    }
    if !f.note.trim().is_empty() {
        // Pencil: grey, with the tooth of the card in it.
        let (t, w) = words(Font::Hand, f.note.trim(), 5.4 * mm);
        let room =
            if wide_hole { p.w - 8.4 * mm - if f.date.is_some() { 12.0 * mm } else { 0.0 } } else { p.h - 10.0 * mm };
        let k = (room / w.max(1e-6)).min(1.0);
        let (at, turn) = if wide_hole {
            ([p.x + 4.2 * mm, p.y + (g.y - p.y) * 0.64], -0.012)
        } else {
            ([p.x + (g.x - p.x) * 0.66, p.y + p.h - 5.0 * mm], -std::f32::consts::FRAC_PI_2 + 0.012)
        };
        let lead = if f.plastic { [0.12, 0.13, 0.30, 1.0] } else { [0.25, 0.25, 0.27, 1.0] };
        b.fill_by(&t.placed(at, k, turn), move |x, y| {
            let v = waves(x / mm * 6.0, y / mm * 6.0, salt + 37);
            thin(lead, if f.plastic { 0.9 } else { (0.74 + 0.42 * v).clamp(0.12, 0.92) })
        });
    }
    let hole = Path::round_rect(g.x, g.y, g.w, g.h, if f.plastic { 1.7 } else { 2.0 } * mm);
    b.cut(&hole);
    recessed(b, &hole, u, 1.5);
}

/// Pictures small enough to look at every pixel of them.
fn colours_of(p: &Picture) -> [Ink; 2] {
    // The mean of the dark half and of the light half, each a little stronger than it was.
    let mut all: Vec<[f32; 3]> = Vec::new();
    let n = (p.wide * p.high / 3000).max(1);
    (0..p.wide * p.high).step_by(n as usize).for_each(|i| all.push(p.at(i % p.wide, i / p.wide)));
    all.sort_by(|a, b| light_of([a[0], a[1], a[2], 1.0]).total_cmp(&light_of([b[0], b[1], b[2], 1.0])));
    let mean = |v: &[[f32; 3]]| {
        let mut s = [0.0; 3];
        v.iter().for_each(|c| (0..3).for_each(|n| s[n] += c[n] / v.len().max(1) as f32));
        let l = light_of([s[0], s[1], s[2], 1.0]);
        let s = s.map(|v| (l + (v - l) * 1.35).clamp(0.0, 1.0));
        [s[0], s[1], s[2], 1.0]
    };
    let k = all.len() / 4;
    [mean(&all[..(k * 2).max(1).min(all.len())]), mean(&all[(k * 2).min(all.len() - 1)..])]
}

fn border(f: &Frame, l: &Layout, b: &mut Board, small: Option<&Picture>, salt: u32) {
    let (u, tall) = (l.unit, 1.0 / l.ratio);
    let mut c = paper(f);
    match (f.fill, small) {
        (Fill::Blur, Some(p)) => {
            // The picture again, larger than the border and out of focus.
            let soft = blurred(p, 40);
            let ratio = soft.wide as f32 / soft.high as f32;
            let k = if ratio > l.ratio { tall * ratio } else { 1.0 } * 1.06;
            let at = move |x: f32, y: f32| {
                let q =
                    [((x - 0.5) / k + 0.5) * soft.wide as f32, ((y - tall / 2.0) / k * ratio + 0.5) * soft.high as f32];
                shade(soft.at(q[0], q[1], 1.0), -0.10)
            };
            b.flood(at);
            c = colours_of(p)[1];
        }
        // In a preview the app shows the picture itself, large and soft, behind the paper.
        (Fill::Blur, None) => {}
        (Fill::Own, Some(p)) => {
            let [dark, light] = colours_of(p);
            let paper = f.paper.is_some();
            c = if paper { dark } else { light };
            b.flood(move |x, y| shade(c, 0.006 * waves(x * 300.0, y * 300.0, salt)));
        }
        _ => b.flood(sheet(c, u, if f.paper.is_some_and(|h| h == Hex::BLACK) { 0.0 } else { 0.35 }, salt)),
    }
    let all = whole(l);
    pattern(f, l, b, c, &all);
    let circle = f.kind == Kind::Circle;
    for g in &l.gates {
        let hole = if circle {
            Path::circle([g.x + g.w / 2.0, g.y + g.h / 2.0], g.w.min(g.h) / 2.0)
        } else {
            let r = f.round.clamp(0.0, 1.0) * g.w.min(g.h) / 2.0;
            Path::round_rect(g.x, g.y, g.w, g.h, r)
        };
        if f.fill == Fill::Blur {
            b.soft(&hole, 0.030 * u, |_, _| [0.0, 0.0, 0.0, 0.30]);
        }
        b.cut(&hole);
    }
    if let Some(d) = &f.data {
        data(d, l, b, over(c), c);
    }
}

fn data(d: &yfcm_core::parts::Data, l: &Layout, b: &mut Board, c: Ink, base: Ink) {
    let (g, u, tall) = (l.gates[0], l.unit, l.paper.y + l.paper.h);
    let from = g.y + g.h;
    let free = tall - from;
    let mid = from + free * 0.5;
    let (big, little) = ((free * 0.27).min(0.050 * u), (free * 0.215).min(0.038 * u));
    let soft = blend(base, c, 0.58);
    // Two rows on each side, a dot of lamp red between them.
    let room = g.w * 0.46;
    let mut put = |text: &str, size: f32, right: bool, y: f32, ink: Ink| {
        let (p, w) = words(Font::Plain, text.trim(), size);
        let k = (room / w.max(1e-6)).min(1.0);
        let x = if right { g.x + g.w - w * k } else { g.x };
        b.fill(&p.placed([x, y], k, 0.0), ink);
    };
    let two = |a: &str, b: &str| (!a.trim().is_empty() && !b.trim().is_empty(), mid + big * 0.34);
    for (a, z, right) in [(&d.name, &d.under, false), (&d.right, &d.right_under, true)] {
        let (both, alone) = two(a, z);
        if both {
            put(a, big, right, mid - free * 0.035, c);
            put(z, little, right, mid + little * 0.98, soft);
        } else {
            put(if a.trim().is_empty() { z } else { a }, big, right, alone, c);
        }
    }
}

/// A small and soft copy, `wide` pixels across.
fn blurred(p: &Picture, wide: u32) -> Cutout {
    let high = ((wide * p.high) as f32 / p.wide as f32).round().max(1.0) as u32;
    let mut v: Vec<[f32; 3]> = Vec::with_capacity((wide * high) as usize);
    for y in 0..high {
        for x in 0..wide {
            let (x0, x1) = (x * p.wide / wide, ((x + 1) * p.wide / wide).max(x * p.wide / wide + 1));
            let (y0, y1) = (y * p.high / high, ((y + 1) * p.high / high).max(y * p.high / high + 1));
            let (mut s, mut n) = ([0.0; 3], 0.0);
            for j in (y0..y1).step_by(((y1 - y0) / 6).max(1) as usize) {
                for i in (x0..x1).step_by(((x1 - x0) / 6).max(1) as usize) {
                    let c = p.at(i.min(p.wide - 1), j.min(p.high - 1));
                    (0..3).for_each(|k| s[k] += c[k]);
                    n += 1.0;
                }
            }
            v.push(s.map(|v| v / n));
        }
    }
    for _ in 0..3 {
        for across in [true, false] {
            let old = v.clone();
            let at = |x: i32, y: i32| {
                old[(y.clamp(0, high as i32 - 1) as u32 * wide + x.clamp(0, wide as i32 - 1) as u32) as usize]
            };
            for (i, o) in v.iter_mut().enumerate() {
                let (x, y) = ((i as u32 % wide) as i32, (i as u32 / wide) as i32);
                let k = [0.20, 0.23, 0.14, 0.03];
                *o = [0, 1, 2].map(|n| {
                    (1..4).fold(at(x, y)[n] * k[0], |s, d| {
                        let (a, b) = if across { (at(x + d, y), at(x - d, y)) } else { (at(x, y + d), at(x, y - d)) };
                        s + (a[n] + b[n]) * k[d as usize]
                    })
                });
            }
        }
    }
    let rgba =
        v.iter().flat_map(|c| [c[0], c[1], c[2], 1.0].map(|v| (v.clamp(0.0, 1.0) * 255.0 + 0.5) as u8)).collect();
    Cutout { wide, high, rgba }
}

fn print(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let c = paper(f);
    let shape = print_shape(f, l, salt);
    if table(f) == 0.0 && f.edge == Shape::Deckle {
        // Something has to be behind the bites.
        let behind = ink(f.table.map_or([52, 46, 42], |h| h.0));
        b.flood(|x, y| shade(behind, 0.012 * waves(x * 380.0, y * 380.0, salt + 3)));
    }
    b.fill_by(&shape, sheet(c, l.unit, 1.0, salt));
    pattern(f, l, b, c, &shape);
    if table(f) > 0.0 || f.edge == Shape::Deckle {
        rim(b, &shape, l.unit);
    }
    b.cut(&window(&l.gates[0], f.round * 0.5, l.unit));
    if let Some(d) = &f.data {
        data(d, l, b, over(c), c);
    }
}

/// A plate of glass or tin: poured by hand, so the edges are uneven, and the corners were held.
fn plate(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let (g, u, c) = (l.gates[0], l.unit, paper(f));
    if table(f) == 0.0 {
        b.flood(|x, y| shade(c, 0.02 * cloud(x * 5.0, y * 5.0, salt + 50)));
    } else {
        b.fill(&print_shape(f, l, salt), c);
    }
    let ragged = |inwards: f32, rough: f32, n: u32| {
        let hole = Path::round_rect(g.x, g.y, g.w, g.h, 0.030 * u);
        let c = [g.x + g.w / 2.0, g.y + g.h / 2.0];
        let mut o: Vec<Point> = Vec::new();
        for p in &hole.0 {
            for i in 0..p.len() {
                let (a, z) = (p[i], p[(i + 1) % p.len()]);
                let long = (z[0] - a[0]).hypot(z[1] - a[1]);
                let steps = ((long / (0.010 * u)) as usize).max(1);
                for k in 0..steps {
                    let t = k as f32 / steps as f32;
                    let q = [a[0] + (z[0] - a[0]) * t, a[1] + (z[1] - a[1]) * t];
                    let v = cloud(q[0] / u * 4.0, q[1] / u * 4.0, salt + n) * 0.75
                        + waves(q[0] / u * 34.0, q[1] / u * 34.0, salt + n + 3) * 0.25;
                    let d = (inwards + rough * v) * u;
                    // Corners got least of it.
                    let far = ((q[0] - c[0]).abs() / (g.w / 2.0)).min((q[1] - c[1]).abs() / (g.h / 2.0));
                    let d = d + 0.035
                        * u
                        * step(0.72, 1.0, far)
                        * dots((q[0] > c[0]) as i32, (q[1] > c[1]) as i32, salt + 55);
                    let dir = [c[0] - q[0], c[1] - q[1]];
                    let n = dir[0].hypot(dir[1]).max(1e-6);
                    o.push([q[0] + dir[0] / n * d, q[1] + dir[1] / n * d]);
                }
            }
        }
        Path(vec![o])
    };
    b.cut(&ragged(0.010, 0.022, 51));
    // Where the emulsion ended it is thick and brown.
    let mut m = Board::new(b.scale, b.window);
    let line = ragged(0.016, 0.022, 51);
    m.outline(&line, 0.016 * u, [0.10, 0.07, 0.05, 0.55]);
    m.outline(&line, 0.005 * u, [0.72, 0.62, 0.48, 0.42]);
    lay_over(b, &m);
}

fn held(f: &Frame, l: &Layout, b: &mut Board, salt: u32) {
    let (p, u) = (l.paper, l.unit);
    if table(f) == 0.0 {
        return;
    }
    let corners =
        [([p.x, p.y], 0.0f32), ([p.x + p.w, p.y], 90.0), ([p.x + p.w, p.y + p.h], 180.0), ([p.x, p.y + p.h], 270.0)];
    match f.hold {
        Hold::None => {}
        Hold::Corners => {
            for (at, turn) in corners {
                // A pocket of black paper, folded over the corner.
                let turn = turn.to_radians();
                let t = |d: &str| Path::read(d).placed(at, u / 100.0, turn);
                let shape = t("M-1.8 -1.8L15 -1.8L-1.8 15Z");
                b.soft(&shape.map(|q| [q[0] + 0.004 * u, q[1] + 0.007 * u]), 0.006 * u, |_, _| [0.0, 0.0, 0.0, 0.42]);
                b.fill_by(&shape, move |x, y| {
                    shade([0.11, 0.105, 0.11, 1.0], 0.05 * waves(x / u * 300.0, y / u * 300.0, salt + 20) + 0.03)
                });
                b.outline(&t("M-1.1 -1.1L13.2 -1.1L-1.1 13.2Z"), 0.0022 * u, [1.0, 1.0, 1.0, 0.16]);
                b.line(&t("M15 -1.8L-1.8 15").0[0], 0.0030 * u, [1.0, 1.0, 1.0, 0.22]);
            }
        }
        Hold::Tape => {
            for (i, x) in [0.0f32, 1.0].into_iter().enumerate() {
                let at = [p.x + p.w * (0.03 + 0.94 * x), p.y + p.h * 0.02];
                let turn = if i == 0 { -0.72 } else { 0.76 } + (dots(i as i32, 5, salt) - 0.5) * 0.2;
                strip_of_tape(b, at, 0.27 * u, 0.085 * u, turn, salt + i as u32);
            }
        }
        Hold::Clip => {
            // A wire clip over the upper edge, seen from the front.
            let at = [p.x + p.w * 0.80, p.y];
            let k = u / 100.0;
            let bend = |d: &str| Path::read(d).placed(at, k, 0.05);
            let front = bend("M-3.4 13L-3.4 -2.4C-3.4 -7.4 4.2 -7.4 4.2 -2.4L4.2 9.4C4.2 13 -1 13 -1 9.4L-1 0.2");
            let points = &front.0[0];
            let low: Vec<Point> = points.iter().map(|q| [q[0] + 0.7 * k, q[1] + 1.1 * k]).collect();
            b.line(&low, 1.5 * k, [0.0, 0.0, 0.0, 0.28]);
            b.line(points, 1.15 * k, [0.45, 0.47, 0.50, 1.0]);
            let shine: Vec<Point> = points.iter().map(|q| [q[0] - 0.16 * k, q[1] - 0.16 * k]).collect();
            b.line(&shine, 0.55 * k, [0.80, 0.82, 0.85, 1.0]);
            b.line(&shine, 0.18 * k, [1.0, 1.0, 1.0, 0.9]);
        }
    }
}

/// Clear tape gone a little yellow: torn ends, a dull shine, small folds.
pub(super) fn strip_of_tape(b: &mut Board, at: Point, long: f32, wide: f32, turn: f32, salt: u32) {
    let mut o: Vec<Point> = Vec::new();
    const TEETH: usize = 9;
    for i in 0..=TEETH * 2 {
        let x = if i % 2 == 0 { 0.0 } else { 0.028 } + 0.012 * dots(i as i32, 1, salt);
        o.push([-0.5 + x, -0.5 + i as f32 / (TEETH * 2) as f32]);
    }
    o.reverse();
    for i in 0..=TEETH * 2 {
        let x = if i % 2 == 0 { 0.0 } else { 0.028 } + 0.012 * dots(i as i32, 2, salt);
        o.push([0.5 - x, -0.5 + i as f32 / (TEETH * 2) as f32]);
    }
    let shape = Path(vec![o.iter().map(|p| [p[0] * long, p[1] * wide]).collect()]).placed(at, 1.0, turn);
    b.soft(&shape.map(|q| [q[0] + 0.02 * wide, q[1] + 0.05 * wide]), 0.05 * wide, |_, _| [0.0, 0.0, 0.0, 0.20]);
    let (s, c) = turn.sin_cos();
    b.fill_by(&shape, move |x, y| {
        let d = [x - at[0], y - at[1]];
        let q = [(d[0] * c + d[1] * s) / long, (d[1] * c - d[0] * s) / wide];
        let fold = waves(q[0] * 7.0 + q[1] * 0.8, 1.0, salt + 9);
        let shine = (-(q[1] + 0.22 + 0.05 * fold).powi(2) / 0.02).exp();
        let edge = step(0.43, 0.5, q[1].abs());
        let c = blend([0.93, 0.87, 0.70, 1.0], [1.0, 0.99, 0.95, 1.0], 0.5 * shine + 0.12 * fold);
        thin(c, 0.50 + 0.22 * shine + 0.12 * edge + 0.05 * fold)
    });
}

/// No paper, but round corners. What is behind them is white, or the colour of the paper.
fn plain_corners(f: &Frame, l: &Layout, b: &mut Board) {
    if f.round <= 0.0 {
        return;
    }
    b.fill(&whole(l), paper(f));
    let g = l.gates[0];
    b.cut(&Path::round_rect(g.x, g.y, g.w, g.h, f.round.min(1.0) * g.w.min(g.h) / 2.0));
}

#[cfg(test)]
mod tests {
    use super::*;

    const ALL: [Kind; 18] = [
        Kind::Square,
        Kind::Mini,
        Kind::Wide,
        Kind::Classic,
        Kind::Peel,
        Kind::Film,
        Kind::Half,
        Kind::Contact,
        Kind::Medium,
        Kind::Holes,
        Kind::Gate,
        Kind::Slide,
        Kind::Border,
        Kind::Print,
        Kind::Circle,
        Kind::Plate,
        Kind::Grid,
        Kind::None,
    ];

    #[test]
    fn a_picture_keeps_its_shape_in_every_frame() {
        for kind in ALL {
            for ratio in [0.75, 1.0, 4.0 / 3.0, 2.7] {
                let l = layout(&Frame { kind, ..Frame::default() }, ratio, None);
                for g in &l.gates {
                    assert!((g.w / g.h - ratio).abs() < 1e-3, "{kind:?} {ratio}: {g:?}");
                    assert!(g.x >= -1e-5 && g.y >= -1e-5 && g.x + g.w < 1.0001 && g.y + g.h < 1.0001 / l.ratio);
                }
            }
        }
        // Instant paper has more room below than above.
        let l = layout(&Frame { kind: Kind::Square, ..Frame::default() }, 1.0, None);
        let g = l.gates[0];
        assert!(1.0 / l.ratio - g.y - g.h > 2.0 * g.y);
    }

    #[test]
    fn a_hole_in_a_file_is_found() {
        let (w, h) = (300u32, 200u32);
        let mut rgba = vec![255u8; (w * h * 4) as usize];
        for y in 0..h {
            for x in 0..w {
                // The hole, and a corner that is open to the outside.
                if (60..240).contains(&x) && (50..150).contains(&y) || x + y < 40 {
                    rgba[((y * w + x) * 4 + 3) as usize] = 0;
                }
            }
        }
        let c = Cutout { wide: w, high: h, rgba };
        let got = hole(&c);
        for (g, want) in got.iter().zip([0.2, 0.25, 0.6, 0.5]) {
            assert!((g - want).abs() < 0.025, "{got:?}");
        }
        let l = layout(&Frame { kind: Kind::Own, ..Frame::default() }, 1.8, Some(&c));
        assert!((l.ratio - 1.5).abs() < 1e-4 && (l.gates[0].w - got[2]).abs() < 1e-4);
        assert_eq!(hole(&Cutout { wide: 4, high: 4, rgba: vec![255; 64] }), [0.0, 0.0, 1.0, 1.0]);
    }
}
