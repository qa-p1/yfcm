//! Pages with several photos, drawn at any size from their small document.
use yfcm_core::{
    page::{Align, Cell, CellShape, Film, Hand, Line, Page},
    parts::Pattern,
};

use super::{
    Layer, ROWS,
    board::{Board, Cutout, Ink, dots, ink, shade, thin, waves},
    frames::{Gate, Layout, film_edge_dark, pattern_on, pen, sheet, strip_of_tape},
    letters::{Font, words},
    path::{Path, Point, hand},
    stickers::sticker,
};
use crate::{EngineError, Picture, Pixels};

/// What of a page is drawn.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Part {
    /// The ground and the film, under all photos.
    Ground,
    /// Words, stickers, tape and pens, over them.
    Over,
}

/// A photo for a cell, ready to be put on a page.
pub type Shown = std::sync::Arc<Cutout>;

pub fn shown(p: Picture) -> Option<Shown> {
    let Pixels::Eight(mut rgba) = p.pixels else { return None };
    rgba.as_chunks_mut::<4>().0.iter_mut().for_each(|p| p[3] = 255);
    Some(std::sync::Arc::new(Cutout { wide: p.wide, high: p.high, rgba }))
}

/// Everything in parts of the width of the page.
struct Window {
    middle: Point,
    /// Of the photo itself.
    half: Point,
    turn: f32,
    path: Path,
    /// The paper around it.
    paper: Option<Path>,
}

fn window(c: &Cell, tall: f32) -> Window {
    let [x, y, w, h] = c.at;
    let (x, y, w, h) = (x, y * tall, w.max(1e-4), (h * tall).max(1e-4));
    let whole = [x + w / 2.0, y + h / 2.0];
    // The rim belongs to the cell, so the photo is smaller by it.
    let (rim, foot) = if c.edge.is_some() { (c.rim.max(0.0), c.foot.max(0.0)) } else { (0.0, 0.0) };
    let inner = [x + rim, y + rim, (w - 2.0 * rim).max(1e-4), (h - 2.0 * rim - foot).max(1e-4)];
    let turn = c.turn.to_radians();
    let turned = |p: Path| if turn == 0.0 { p } else { p.map(|q| about(q, whole, turn)) };
    let shape = |[x, y, w, h]: [f32; 4], round: f32| match c.shape {
        CellShape::Box => Path::round_rect(x, y, w, h, round),
        CellShape::Oval => Path::oval([x + w / 2.0, y + h / 2.0], w / 2.0, h / 2.0),
        CellShape::Heart => Path::read(
            "M50 96C18 70 2 50 2 29C2 12 14 3 28 3C39 3 46 9 50 17C54 9 61 3 72 3C86 3 98 12 98 29C98 50 82 70 50 96Z",
        )
        .map(|p| [x + (p[0] - 2.0) / 96.0 * w, y + (p[1] - 3.0) / 93.0 * h]),
        CellShape::Arch => {
            let r = (w / 2.0).min(h);
            let mut p = vec![[x, y + h], [x, y + r]];
            p.extend((0..=48).map(|i| {
                let (s, c) = (std::f32::consts::PI * (1.0 + i as f32 / 48.0)).sin_cos();
                [x + w / 2.0 + c * w / 2.0, y + r + s * r]
            }));
            p.push([x + w, y + h]);
            Path(vec![p])
        }
        CellShape::Points => {
            let p: Vec<Point> = c.points.as_chunks::<2>().0.iter().map(|p| [x + p[0] * w, y + p[1] * h]).collect();
            rounded(&p, round)
        }
    };
    let path = turned(shape(inner, c.round));
    let paper = c.edge.map(|_| {
        turned(if rim + foot > 0.0 { shape([x, y, w, h], c.round + rim * 0.4) } else { shape(inner, c.round) })
    });
    let middle = about([inner[0] + inner[2] / 2.0, inner[1] + inner[3] / 2.0], whole, turn);
    Window { middle, half: [inner[2] / 2.0, inner[3] / 2.0], turn, path, paper }
}

fn about(p: Point, c: Point, turn: f32) -> Point {
    let (s, co) = turn.sin_cos();
    let d = [p[0] - c[0], p[1] - c[1]];
    [c[0] + d[0] * co - d[1] * s, c[1] + d[0] * s + d[1] * co]
}

/// Corners made round, each by its own room.
fn rounded(p: &[Point], r: f32) -> Path {
    let n = p.len();
    if r <= 0.0 || n < 3 {
        return Path::poly(p);
    }
    let mut out = Vec::new();
    for i in 0..n {
        let (a, b, c) = (p[(i + n - 1) % n], p[i], p[(i + 1) % n]);
        let to = |q: Point| {
            let d = [q[0] - b[0], q[1] - b[1]];
            let l = d[0].hypot(d[1]).max(1e-6);
            ([d[0] / l, d[1] / l], l)
        };
        let ((u, lu), (v, lv)) = (to(a), to(c));
        let cos = (u[0] * v[0] + u[1] * v[1]).clamp(-1.0, 1.0);
        let half = (cos.acos() / 2.0).max(0.05);
        let cut = (r / half.tan()).min(lu * 0.5).min(lv * 0.5);
        let (s, e) = ([b[0] + u[0] * cut, b[1] + u[1] * cut], [b[0] + v[0] * cut, b[1] + v[1] * cut]);
        for k in 0..=10 {
            let t = k as f32 / 10.0;
            let w = [(1.0 - t) * (1.0 - t), 2.0 * t * (1.0 - t), t * t];
            out.push([0, 1].map(|j| s[j] * w[0] + b[j] * w[1] + e[j] * w[2]));
        }
    }
    Path::poly(&out)
}

/// How large the photo of a cell has to be to be sharp on a page `wide` pixels across.
pub fn wanted(c: &Cell, ratio: f32, wide: u32) -> (u32, u32) {
    let w = window(c, 1.0 / ratio);
    let k = wide as f32 * c.zoom.max(1.0) * 2.0;
    ((w.half[0] * k).ceil().max(1.0) as u32, (w.half[1] * k).ceil().max(1.0) as u32)
}

fn ground(p: &Page, b: &mut Board, photos: &[Option<Shown>]) {
    let tall = 1.0 / p.ratio;
    let g = &p.ground;
    let base = ink(g.colour.0);
    let tooth = sheet(base, 1.0, g.paper.clamp(0.0, 1.0) * 1.4, p.seed);
    let soft = g.blur.and_then(|i| photos.get(i as usize)?.as_ref()).map(|s| small_blur(s));
    match (&soft, g.to) {
        (Some(s), _) => {
            let ratio = s.wide as f32 / s.high as f32;
            let k = if ratio > p.ratio { tall * ratio } else { 1.0 } * 1.08;
            b.flood(|x, y| {
                let q = [((x - 0.5) / k + 0.5) * s.wide as f32, ((y - tall / 2.0) / k * ratio + 0.5) * s.high as f32];
                shade(s.at(q[0], q[1], 1.0), -0.12)
            });
        }
        (None, Some(to)) => {
            let to = ink(to.0);
            b.flood(|x, y| {
                let (c, t) = (tooth(x, y), (y / tall).clamp(0.0, 1.0));
                std::array::from_fn(|i| (c[i] + (to[i] - base[i]) * t).clamp(0.0, 1.0))
            });
        }
        _ if g.paper <= 0.0 => b.flood(|_, _| base),
        _ => b.flood(tooth),
    }
    if g.pattern != Pattern::None {
        let l = Layout {
            ratio: p.ratio,
            gates: Vec::new(),
            paper: Gate { x: 0.0, y: 0.0, w: 1.0, h: tall },
            unit: 0.9f32.min(0.9 * tall),
        };
        pattern_on(g.pattern, g.second, &l, b, base, &Path::rect(-0.1, -0.1, 1.2, tall + 0.2));
    }
    p.films.iter().for_each(|f| film(f, tall, b, p.seed));
}

fn small_blur(s: &Cutout) -> Cutout {
    let wide = 48usize.min(s.wide as usize).max(1);
    let k = s.wide as f32 / wide as f32;
    let high = ((s.high as f32 / k).round() as usize).max(1);
    let mut v: Vec<[f32; 3]> = (0..wide * high)
        .map(|i| {
            let c = s.at(((i % wide) as f32 + 0.5) * k, ((i / wide) as f32 + 0.5) * k, k);
            [c[0], c[1], c[2]]
        })
        .collect();
    for _ in 0..3 {
        for along in [true, false] {
            let old = v.clone();
            for (i, o) in v.iter_mut().enumerate() {
                let (x, y) = ((i % wide) as i32, (i / wide) as i32);
                let mut sum = [0.0; 3];
                for d in -3..=3 {
                    let (u, w) = if along { (x + d, y) } else { (x, y + d) };
                    let (u, w) = (u.clamp(0, wide as i32 - 1) as usize, w.clamp(0, high as i32 - 1) as usize);
                    (0..3).for_each(|n| sum[n] += old[w * wide + u][n] / 7.0);
                }
                *o = sum;
            }
        }
    }
    let rgba = v.iter().flat_map(|c| [c[0], c[1], c[2], 1.0].map(|v| (v * 255.0 + 0.5) as u8)).collect();
    Cutout { wide: wide as u32, high: high as u32, rgba }
}

/// The length of a picture on film, and what is between two, in parts of the width of a strip.
const FILM: (f32, f32, f32) = (0.232, 0.085, 1.464);

/// Where the pictures of a strip are: left, top, wide, high in parts of the width of the page. The same rule is in
/// `lib/booth/contact.dart`.
pub fn film_gates(f: &Film, tall: f32) -> Vec<[f32; 4]> {
    let [x, y, w, h] = [f.at[0], f.at[1] * tall, f.at[2], f.at[3] * tall];
    let unit = h / FILM.2;
    let gap = FILM.1 * unit;
    let n = f.count.max(1) as f32;
    let each = (w - gap * n) / n;
    (0..f.count.max(1)).map(|i| [x + gap / 2.0 + i as f32 * (each + gap), y + FILM.0 * unit, each, unit]).collect()
}

fn film(f: &Film, tall: f32, b: &mut Board, salt: u32) {
    let unit = f.at[3] * tall / FILM.2;
    let p = Path::rect(f.at[0], f.at[1] * tall, f.at[2], f.at[3] * tall);
    b.outline(&p, 0.008 * unit, [0.62, 0.62, 0.60, 0.5]);
    b.fill_by(&p, |x, y| {
        let v = waves(x / unit * 3.0, y / unit * 3.0, salt + 30);
        shade([0.055, 0.053, 0.052, 1.0], 0.02 + 0.008 * v)
    });
    for (i, g) in film_gates(f, tall).into_iter().enumerate() {
        let gate = Gate { x: g[0], y: g[1], w: g[2], h: g[3] };
        film_edge_dark(b, &gate, FILM.0 * unit, true, unit, f.first + i as u32);
        // Where a picture was not taken yet, the film is a little lighter.
        b.fill(&Path::round_rect(g[0], g[1], g[2], g[3], 0.02 * unit), [0.10, 0.10, 0.105, 1.0]);
    }
}

fn cell(c: &Cell, photo: Option<&Shown>, tall: f32, b: &mut Board, salt: u32) {
    let w = window(c, tall);
    let outer = w.paper.as_ref().unwrap_or(&w.path);
    // Most cells lie in few of the bands.
    if let Some(a) = outer.around() {
        let far = 0.12;
        let (top, bottom) = (b.window[1] as f32 / b.scale, b.window[3] as f32 / b.scale);
        if a[3] + far < top || a[1] - far > bottom {
            return;
        }
    }
    if c.shadow > 0.0 {
        let s = c.shadow.clamp(0.0, 1.0);
        for (dy, sigma, a) in [(0.0022, 0.0028, 0.30), (0.0070, 0.0100, 0.26)] {
            let moved = outer.map(|p| [p[0] + dy * 0.4, p[1] + dy]);
            b.soft(&moved, sigma, |_, _| [0.05, 0.04, 0.05, a * s]);
        }
    }
    if let (Some(paper), Some(colour)) = (&w.paper, c.edge) {
        b.fill_by(paper, sheet(ink(colour.0), 1.0, 0.5, salt));
    }
    let Some(p) = photo else {
        // An empty window: a calm grey that says where a photo goes.
        b.fill(&w.path, [0.5, 0.5, 0.52, 0.22]);
        return;
    };
    let (pw, ph) = (p.wide as f32, p.high as f32);
    // Pixels of the photo for a part of the width.
    let k = (pw / (2.0 * w.half[0])).min(ph / (2.0 * w.half[1])) / c.zoom.max(1.0);
    let room = [(pw - 2.0 * w.half[0] * k) / 2.0, (ph - 2.0 * w.half[1] * k) / 2.0];
    let middle = [0, 1].map(|i| [pw, ph][i] / 2.0 + c.shift[i].clamp(-1.0, 1.0) * room[i]);
    let (s, co) = (-w.turn).sin_cos();
    let step = (k / b.scale).max(1.0);
    b.fill_by(&w.path, |x, y| {
        let d = [x - w.middle[0], y - w.middle[1]];
        let q = [d[0] * co - d[1] * s, d[0] * s + d[1] * co];
        p.at(middle[0] + q[0] * k, middle[1] + q[1] * k, step)
    });
}

fn over(p: &Page, b: &mut Board) {
    let tall = 1.0 / p.ratio;
    for (i, c) in p.cells.iter().enumerate().filter(|(_, c)| c.tape) {
        let w = window(c, tall);
        let [_, _, _, h] = c.at;
        let top = about([c.at[0] + c.at[2] / 2.0, c.at[1] * tall], [w.middle[0], (c.at[1] + h / 2.0) * tall], w.turn);
        let lean = (dots(i as i32, 5, p.seed) - 0.5) * 0.24;
        let long = (c.at[2] * 0.36).clamp(0.05, 0.16);
        strip_of_tape(b, top, long, long * 0.32, w.turn + lean, p.seed + i as u32);
    }
    for s in &p.stickers {
        let at = [s.at[0], s.at[1] * tall];
        sticker(b, &s.name, at, s.size.clamp(0.01, 2.0), s.angle.to_radians(), s.colour.map(|c| c.0));
    }
    p.words.iter().for_each(|l| line(l, tall, b, p.seed));
    for (i, m) in p.strokes.iter().enumerate() {
        let st = &m.stroke;
        let points: Vec<Point> = st.points.as_chunks::<2>().0.iter().map(|p| [p[0], p[1] * tall]).collect();
        let (points, wide) = (hand(&points), st.wide.clamp(0.0005, 0.2));
        let salt = p.seed.wrapping_add(i as u32 * 7);
        if m.soft {
            // Wax on glossy paper: it breaks where it is thin.
            let c = ink(st.ink.0);
            let k = 1.0 / wide;
            b.pen(&points, wide, move |x, y| {
                let v = waves(x * k * 2.7, y * k * 2.7, salt + 94) * 0.6 + waves(x * k * 0.7, y * k * 0.7, salt) * 0.5;
                thin(c, (0.86 + 0.45 * v).clamp(0.10, 0.96))
            });
        } else {
            b.pen(&points, wide, pen(st.ink, st.wide, salt));
        }
    }
}

/// How high the letters of a font stand in a line, and how far the lines are apart.
fn font(f: Hand) -> (Font, f32, f32) {
    match f {
        Hand::Hand => (Font::Hand, 1.15, 1.0),
        Hand::Plain => (Font::Plain, 0.82, 1.15),
        Hand::Bold => (Font::Bold, 0.92, 1.04),
    }
}

fn line(l: &Line, tall: f32, b: &mut Board, salt: u32) {
    let size = l.size.clamp(0.005, 1.0);
    let (f, k, apart) = font(l.font);
    let lines: Vec<(Path, f32)> = l.text.split('\n').map(|t| words(f, t, size * k)).collect();
    let widest = lines.iter().map(|l| l.1).fold(0.0, f32::max);
    if widest <= 0.0 {
        return;
    }
    let at = [l.at[0], l.at[1] * tall];
    let turn = l.turn.to_radians();
    let high = lines.len() as f32 * size * apart;
    let left = |w: f32| match l.align {
        Align::Left => 0.0,
        Align::Middle => -w / 2.0,
        Align::Right => -w,
    };
    if let Some(back) = l.back {
        let m = [size * 0.34, size * 0.14];
        let r = Path::round_rect(
            left(widest) - m[0],
            -high / 2.0 - m[1],
            widest + 2.0 * m[0],
            high + 2.0 * m[1],
            size * 0.24,
        );
        b.fill(&r.placed(at, 1.0, turn), ink(back.0));
    }
    for (i, (p, w)) in lines.iter().enumerate() {
        let y = -high / 2.0 + (i as f32 + 0.5) * size * apart + size * 0.29;
        let p = p.map(|q| [q[0] + left(*w), q[1] + y]).placed(at, 1.0, turn);
        match l.font {
            Hand::Hand => b.fill_by(&p, pen(l.ink, size * 0.09, salt)),
            _ => {
                let c: Ink = ink(l.ink.0);
                b.fill(&p, c);
            }
        }
    }
}

/// One layer of a page for a preview, `wide` pixels across.
pub fn page_layer(p: &Page, part: Part, wide: u32, photos: &[Option<Shown>]) -> Layer {
    let high = ((wide as f32 / p.ratio).round() as usize).max(1);
    let mut b = Board::new(wide as f32, [0, 0, wide as usize, high]);
    match part {
        Part::Ground => ground(p, &mut b, photos),
        Part::Over => over(p, &mut b),
    }
    Layer::of(&b, 1.0)
}

/// The whole page. `photos` stand in the order of the cells.
pub fn page_picture(p: &Page, photos: &[Option<Shown>], wide: u32) -> Result<Picture, EngineError> {
    let high = ((wide as f32 / p.ratio).round() as u32).max(1);
    if wide == 0 || u64::from(wide) * u64::from(high) > 120_000_000 {
        return Err(EngineError::Size(format!("a page of {wide} by {high}")));
    }
    let tall = 1.0 / p.ratio;
    let (w, h) = (wide as usize, high as usize);
    let mut all = vec![255u8; w * h * 4];
    let threads = std::thread::available_parallelism().map_or(2, |n| n.get()).clamp(1, 4);
    let bands = std::sync::Mutex::new(all.chunks_mut(w * 4 * ROWS).enumerate());
    std::thread::scope(|s| {
        for _ in 0..threads {
            s.spawn(|| {
                loop {
                    let next = bands.lock().ok().and_then(|mut b| b.next());
                    let Some((i, rows)) = next else { break };
                    let top = i * ROWS;
                    let mut b = Board::new(wide as f32, [0, top, w, (top + ROWS).min(h)]);
                    ground(p, &mut b, photos);
                    for (n, c) in p.cells.iter().enumerate() {
                        cell(c, photos.get(n).and_then(Option::as_ref), tall, &mut b, p.seed + n as u32);
                    }
                    over(p, &mut b);
                    for (i, (o, s)) in rows.as_chunks_mut::<4>().0.iter_mut().zip(&b.px).enumerate() {
                        // Half a step, so that soft shadows have no edges.
                        let d = dots((i % w) as i32, (top + i / w) as i32, 77) - 0.5;
                        (0..3).for_each(|n| o[n] = (s[n] * 255.0 + 0.5 + d * 0.6).clamp(0.0, 255.0) as u8);
                    }
                }
            });
        }
    });
    Ok(Picture { wide, high, pixels: Pixels::Eight(all) })
}
