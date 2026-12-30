//! Shapes made of straight pieces, and how much of each pixel they cover.
use std::f32::consts::TAU;

pub type Point = [f32; 2];

/// Closed outlines. A hole runs the other way round than the shape it is in.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Path(pub Vec<Vec<Point>>);

fn mix(a: Point, b: Point, t: f32) -> Point {
    [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]
}

impl Path {
    pub fn poly(points: &[Point]) -> Self {
        Self(vec![points.to_vec()])
    }

    pub fn rect(x: f32, y: f32, w: f32, h: f32) -> Self {
        Self::poly(&[[x, y], [x + w, y], [x + w, y + h], [x, y + h]])
    }

    pub fn round_rect(x: f32, y: f32, w: f32, h: f32, r: f32) -> Self {
        let r = r.clamp(0.0, w.min(h) / 2.0);
        if r <= 0.0 {
            return Self::rect(x, y, w, h);
        }
        let mut p = Vec::with_capacity(68);
        for (i, c) in
            [[x + w - r, y + h - r], [x + r, y + h - r], [x + r, y + r], [x + w - r, y + r]].iter().enumerate()
        {
            for k in 0..=16 {
                let (s, co) = ((i as f32 + k as f32 / 16.0) * TAU / 4.0).sin_cos();
                p.push([c[0] + co * r, c[1] + s * r]);
            }
        }
        Self(vec![p])
    }

    pub fn oval(c: Point, rx: f32, ry: f32) -> Self {
        const N: usize = 96;
        Self(vec![
            (0..N)
                .map(|i| {
                    let (s, co) = (i as f32 / N as f32 * TAU).sin_cos();
                    [c[0] + co * rx, c[1] + s * ry]
                })
                .collect(),
        ])
    }

    pub fn circle(c: Point, r: f32) -> Self {
        Self::oval(c, r, r)
    }

    /// A star with `n` points, or a wheel with teeth.
    pub fn star(c: Point, n: usize, out: f32, inner: f32, turn: f32) -> Self {
        Self(vec![
            (0..n * 2)
                .map(|i| {
                    let (s, co) = (turn + i as f32 / (n * 2) as f32 * TAU).sin_cos();
                    let r = if i % 2 == 0 { out } else { inner };
                    [c[0] + co * r, c[1] + s * r]
                })
                .collect(),
        ])
    }

    /// The path language of SVG with M, L, H, V, C, S, Q, Z in both cases. What it does not know ends the path.
    pub fn read(d: &str) -> Self {
        let mut words = Vec::new();
        let mut number = String::new();
        let flush = |n: &mut String, words: &mut Vec<Result<f32, char>>| {
            if let Ok(v) = n.parse() {
                words.push(Ok(v));
            }
            n.clear();
        };
        for ch in d.chars() {
            match ch {
                '0'..='9' => number.push(ch),
                '.' if !number.contains('.') => number.push(ch),
                '-' if number.is_empty() => number.push(ch),
                '.' | '-' => {
                    flush(&mut number, &mut words);
                    number.push(ch);
                }
                c if c.is_ascii_alphabetic() => {
                    flush(&mut number, &mut words);
                    words.push(Err(c));
                }
                _ => flush(&mut number, &mut words),
            }
        }
        flush(&mut number, &mut words);

        let mut out: Vec<Vec<Point>> = Vec::new();
        let (mut now, mut last, mut start) = ([0.0f32; 2], [0.0f32; 2], [0.0f32; 2]);
        let mut verb = 'M';
        let mut at = words.into_iter().peekable();
        loop {
            match at.peek() {
                None => break,
                Some(Err(c)) => {
                    verb = *c;
                    at.next();
                    if verb.eq_ignore_ascii_case(&'z') {
                        now = start;
                        continue;
                    }
                }
                Some(Ok(_)) => {}
            }
            let base = if verb.is_lowercase() { now } else { [0.0; 2] };
            let mut one = |b: f32| match at.next() {
                Some(Ok(v)) => Some(v + b),
                _ => None,
            };
            let mut point = || Some([one(base[0])?, one(base[1])?]);
            match verb.to_ascii_uppercase() {
                'M' => {
                    let Some(p) = point() else { break };
                    (now, start, last) = (p, p, p);
                    out.push(vec![p]);
                    verb = if verb == 'm' { 'l' } else { 'L' };
                }
                'L' | 'H' | 'V' => {
                    let p = match verb.to_ascii_uppercase() {
                        'L' => point(),
                        'H' => one(base[0]).map(|x| [x, now[1]]),
                        _ => one(base[1]).map(|y| [now[0], y]),
                    };
                    let Some(p) = p else { break };
                    (now, last) = (p, p);
                    if let Some(o) = out.last_mut() {
                        o.push(p);
                    }
                }
                v @ ('C' | 'S' | 'Q') => {
                    let first = if v == 'S' { Some([2.0 * now[0] - last[0], 2.0 * now[1] - last[1]]) } else { point() };
                    let (Some(a), Some(b)) = (first, point()) else { break };
                    let (a, b, c) = if v == 'Q' {
                        (mix(now, a, 2.0 / 3.0), mix(b, a, 2.0 / 3.0), b)
                    } else {
                        let Some(c) = point() else { break };
                        (a, b, c)
                    };
                    if let Some(o) = out.last_mut() {
                        curve(o, now, a, b, c);
                    }
                    (now, last) = (c, b);
                }
                _ => break,
            }
        }
        Self(out)
    }

    pub fn with(mut self, more: Self) -> Self {
        self.0.extend(more.0);
        self
    }

    pub fn map(&self, f: impl Fn(Point) -> Point) -> Self {
        Self(self.0.iter().map(|o| o.iter().map(|p| f(*p)).collect()).collect())
    }

    /// Turned by `angle` (radians) around nothing, made larger, then moved.
    pub fn placed(&self, at: Point, scale: f32, angle: f32) -> Self {
        let (s, c) = angle.sin_cos();
        self.map(|p| [at[0] + (p[0] * c - p[1] * s) * scale, at[1] + (p[0] * s + p[1] * c) * scale])
    }

    /// Left, top, right, bottom.
    pub fn around(&self) -> Option<[f32; 4]> {
        let mut b = [f32::MAX, f32::MAX, f32::MIN, f32::MIN];
        for p in self.0.iter().flatten() {
            b = [b[0].min(p[0]), b[1].min(p[1]), b[2].max(p[0]), b[3].max(p[1])];
        }
        (b[0] <= b[2]).then_some(b)
    }
}

/// A curve as straight pieces, without its first point.
pub fn curve(out: &mut Vec<Point>, p0: Point, p1: Point, p2: Point, p3: Point) {
    const N: usize = 14;
    for i in 1..=N {
        let t = i as f32 / N as f32;
        let (a, b, c) = (mix(p0, p1, t), mix(p1, p2, t), mix(p2, p3, t));
        out.push(mix(mix(a, b, t), mix(b, c, t), t));
    }
}

/// A line through points as a hand would draw it: round between them, thinner where it was quick.
pub fn hand(points: &[Point]) -> Vec<(Point, f32)> {
    let n = points.len();
    if n < 2 {
        return points.iter().map(|p| (*p, 1.0)).collect();
    }
    let at = |i: isize| points[i.clamp(0, n as isize - 1) as usize];
    let long = |a: Point, b: Point| (a[0] - b[0]).hypot(a[1] - b[1]);
    let mean = (1..n).map(|i| long(points[i - 1], points[i])).sum::<f32>() / (n - 1) as f32;
    let mut out = Vec::with_capacity(n * 5);
    let mut wide = 0.9;
    for i in 0..n as isize - 1 {
        let [a, b, c, d] = [at(i - 1), at(i), at(i + 1), at(i + 2)];
        let quick = (long(b, c) / mean.max(1e-6)).min(3.0);
        let to = (1.16 - 0.16 * quick).clamp(0.72, 1.12);
        for k in 0..5 {
            let t = k as f32 / 5.0;
            wide += (to - wide) * 0.12;
            let p = [0, 1].map(|j| {
                0.5 * (2.0 * b[j]
                    + (c[j] - a[j]) * t
                    + (2.0 * a[j] - 5.0 * b[j] + 4.0 * c[j] - d[j]) * t * t
                    + (3.0 * b[j] - a[j] - 3.0 * c[j] + d[j]) * t * t * t)
            });
            out.push((p, wide));
        }
    }
    out.push((points[n - 1], wide * 0.8));
    out
}

/// How much of each pixel of a window is covered, 0 to 1.
#[derive(Clone, Debug)]
pub struct Cover {
    pub left: usize,
    pub top: usize,
    pub wide: usize,
    pub high: usize,
    pub v: Vec<f32>,
}

/// A window of pixels: left, top, right, bottom.
pub type Window = [usize; 4];

impl Cover {
    fn empty(b: [f32; 4], w: Window) -> Option<Self> {
        let left = (b[0].floor().max(w[0] as f32)) as usize;
        let top = (b[1].floor().max(w[1] as f32)) as usize;
        let right = (b[2].ceil() + 1.0).clamp(0.0, w[2] as f32) as usize;
        let bottom = (b[3].ceil() + 1.0).clamp(0.0, w[3] as f32) as usize;
        if left >= right || top >= bottom {
            return None;
        }
        let (wide, high) = (right - left, bottom - top);
        Some(Self { left, top, wide, high, v: vec![0.0; wide * high] })
    }

    /// Fills outlines given in pixels.
    pub fn fill(path: &Path, window: Window) -> Option<Self> {
        let mut c = Self::empty(path.around()?, window)?;
        // Each edge adds its area to the right of it. Summing up a row gives how much is covered.
        let line = c.wide + 2;
        let mut sum = vec![0.0f32; line * c.high];
        for o in &path.0 {
            for i in 0..o.len() {
                let (a, b) = (o[i], o[(i + 1) % o.len()]);
                let shift = |p: Point| [p[0] - c.left as f32, p[1] - c.top as f32];
                edges(&mut sum, line, c.high, shift(a), shift(b));
            }
        }
        for (row, out) in sum.chunks_exact(line).zip(c.v.chunks_exact_mut(c.wide)) {
            let mut all = 0.0;
            for (s, o) in row.iter().zip(out) {
                all += s;
                *o = all.abs().min(1.0);
            }
        }
        Some(c)
    }

    /// Round lines through points, each with its own width.
    pub fn lines(points: &[(Point, f32)], window: Window) -> Option<Self> {
        let mut b = [f32::MAX, f32::MAX, f32::MIN, f32::MIN];
        for (p, w) in points {
            let r = w / 2.0 + 1.0;
            b = [b[0].min(p[0] - r), b[1].min(p[1] - r), b[2].max(p[0] + r), b[3].max(p[1] + r)];
        }
        if b[0] > b[2] {
            return None;
        }
        let mut c = Self::empty(b, window)?;
        for i in 0..points.len().max(2) - 1 {
            let ((a, wa), (d, wd)) = (points[i], points[(i + 1).min(points.len() - 1)]);
            c.piece(a, d, wa / 2.0, wd / 2.0);
        }
        Some(c)
    }

    fn piece(&mut self, a: Point, b: Point, ra: f32, rb: f32) {
        let r = ra.max(rb) + 1.0;
        let span = |lo: f32, hi: f32, from: usize, n: usize| {
            let lo = (lo - r - from as f32).floor().max(0.0) as usize;
            let hi = ((hi + r - from as f32).ceil() + 1.0).clamp(0.0, n as f32) as usize;
            lo.min(n)..hi
        };
        let d = [b[0] - a[0], b[1] - a[1]];
        let long = d[0] * d[0] + d[1] * d[1];
        // A line thinner than a pixel is a pale line.
        let pale = |r: f32| (r * 2.0).min(1.0);
        for y in span(a[1].min(b[1]), a[1].max(b[1]), self.top, self.high) {
            for x in span(a[0].min(b[0]), a[0].max(b[0]), self.left, self.wide) {
                let p = [(self.left + x) as f32 + 0.5 - a[0], (self.top + y) as f32 + 0.5 - a[1]];
                let t = if long > 0.0 { ((p[0] * d[0] + p[1] * d[1]) / long).clamp(0.0, 1.0) } else { 0.0 };
                let far = (p[0] - d[0] * t).hypot(p[1] - d[1] * t);
                let r = ra + (rb - ra) * t;
                let v = (r.max(0.5) - far + 0.5).clamp(0.0, 1.0) * pale(r);
                let o = &mut self.v[y * self.wide + x];
                *o = o.max(v);
            }
        }
    }

    /// The shape made wider by `r` on all sides.
    pub fn grown(path: &Path, r: f32, window: Window) -> Option<Self> {
        let b = path.around()?;
        let mut c = Self::empty([b[0] - r - 1.0, b[1] - r - 1.0, b[2] + r + 1.0, b[3] + r + 1.0], window)?;
        if let Some(f) = Self::fill(path, window) {
            for y in 0..f.high {
                for x in 0..f.wide {
                    let i = (f.top + y - c.top) * c.wide + f.left + x - c.left;
                    c.v[i] = c.v[i].max(f.v[y * f.wide + x]);
                }
            }
        }
        for o in &path.0 {
            for i in 0..o.len() {
                c.piece(o[i], o[(i + 1) % o.len()], r, r);
            }
        }
        Some(c)
    }

    #[cfg(test)]
    fn at(&self, x: usize, y: usize) -> f32 {
        if x < self.left || y < self.top || x >= self.left + self.wide || y >= self.top + self.high {
            return 0.0;
        }
        self.v[(y - self.top) * self.wide + x - self.left]
    }
}

/// An edge may leave the window to the left or right. What is outside counts at the rim, so it is cut there first.
fn edges(sum: &mut [f32], line: usize, high: usize, a: Point, b: Point) {
    let most = (line - 2) as f32;
    let inside = |p: Point| (0.0..=most).contains(&p[0]);
    if inside(a) && inside(b) {
        return edge(sum, line, high, a, b);
    }
    let mut cuts = [0.0, 1.0, 1.0, 1.0];
    let mut n = 1;
    for x in [0.0, most] {
        let t = (x - a[0]) / (b[0] - a[0]);
        if t > 0.0 && t < 1.0 {
            cuts[n] = t;
            n += 1;
        }
    }
    if cuts[1] > cuts[2] {
        cuts.swap(1, 2);
    }
    let at = |t: f32| [(a[0] + (b[0] - a[0]) * t).clamp(0.0, most), a[1] + (b[1] - a[1]) * t];
    for w in cuts.windows(2) {
        if w[0] < w[1] {
            edge(sum, line, high, at(w[0]), at(w[1]));
        }
    }
}

fn edge(sum: &mut [f32], line: usize, high: usize, a: Point, b: Point) {
    if a[1] == b[1] || !(a[0] + a[1] + b[0] + b[1]).is_finite() {
        return;
    }
    let (dir, a, b) = if a[1] < b[1] { (1.0, a, b) } else { (-1.0, b, a) };
    let slope = (b[0] - a[0]) / (b[1] - a[1]);
    let mut x = if a[1] < 0.0 { a[0] - a[1] * slope } else { a[0] };
    let most = (line - 2) as f32;
    let last = (b[1].ceil().max(0.0) as usize).min(high);
    for y in a[1].max(0.0) as usize..last {
        let row = &mut sum[y * line..(y + 1) * line];
        let dy = ((y + 1) as f32).min(b[1]) - (y as f32).max(a[1]);
        let next = x + slope * dy;
        let d = dy * dir;
        let (x0, x1) = (x.min(next).clamp(0.0, most), x.max(next).clamp(0.0, most));
        let first = x0.floor();
        let (i, end) = (first as usize, x1.ceil());
        if end <= first + 1.0 {
            // In one pixel.
            let part = d * (1.0 - (0.5 * (x0 + x1) - first));
            row[i] += part;
            row[i + 1] += d - part;
        } else {
            let s = 1.0 / (x1 - x0);
            let in_first = 1.0 - (x0 - first);
            let a0 = 0.5 * s * in_first * in_first;
            let in_last = x1 - end + 1.0;
            let am = 0.5 * s * in_last * in_last;
            row[i] += d * a0;
            let n = end as usize;
            if n == i + 2 {
                row[i + 1] += d * (1.0 - a0 - am);
            } else {
                let a1 = s * (1.5 - (x0 - first));
                row[i + 1] += d * (a1 - a0);
                for r in &mut row[i + 2..n - 1] {
                    *r += d * s;
                }
                let a2 = a1 + (n - i - 3) as f32 * s;
                row[n - 1] += d * (1.0 - a2 - am);
            }
            row[n] += d * am;
        }
        x = next;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ALL: Window = [0, 0, 100, 100];

    fn area(c: &Cover) -> f32 {
        c.v.iter().sum()
    }

    #[test]
    fn shapes_cover_their_area() {
        let r = Cover::fill(&Path::rect(10.25, 20.5, 30.5, 11.25), ALL).unwrap();
        assert!((area(&r) - 30.5 * 11.25).abs() < 0.01);
        assert_eq!(r.at(20, 25), 1.0);
        assert!((r.at(10, 25) - 0.75).abs() < 1e-4 && (r.at(20, 20) - 0.5).abs() < 1e-4);
        let c = Cover::fill(&Path::circle([50.0, 50.0], 20.0), ALL).unwrap();
        assert!((area(&c) - 1256.6).abs() < 3.0, "{}", area(&c));
        let t = Cover::fill(&Path::poly(&[[3.0, 90.0], [97.0, 80.3], [40.7, 5.0]]), ALL).unwrap();
        let want = ((97.0 - 3.0) * (5.0 - 90.0) - (40.7 - 3.0) * (80.3 - 90.0f32)).abs() / 2.0;
        assert!((area(&t) - want).abs() < 0.5, "{} {want}", area(&t));
    }

    #[test]
    fn a_window_shows_the_same_as_the_whole() {
        let p = Path::star([48.0, 52.0], 5, 40.0, 17.0, 0.3);
        let whole = Cover::fill(&p, ALL).unwrap();
        for w in [[0, 30, 100, 60], [40, 0, 60, 100], [20, 20, 90, 41]] {
            let part = Cover::fill(&p, w).unwrap();
            for y in w[1]..w[3] {
                for x in w[0]..w[2] {
                    assert!((whole.at(x, y) - part.at(x, y)).abs() < 1e-3, "{x} {y} {w:?}");
                }
            }
        }
        assert!(Cover::fill(&p, [0, 0, 100, 5]).is_none());
        assert!(Cover::fill(&Path::default(), ALL).is_none());
    }

    #[test]
    fn a_hole_stays_open_and_lines_are_round() {
        let ring = Path::circle([50.0, 50.0], 30.0)
            .with(Path(vec![Path::circle([50.0, 50.0], 10.0).0[0].iter().rev().copied().collect()]));
        let c = Cover::fill(&ring, ALL).unwrap();
        assert!(c.at(50, 50) < 1e-3 && c.at(50, 30) == 1.0);
        let l = Cover::lines(&[([20.0, 50.0], 10.0), ([80.0, 50.0], 10.0)], ALL).unwrap();
        assert!((area(&l) - (600.0 + 78.5)).abs() < 8.0);
        assert!(l.at(15, 46) < 0.3 && l.at(50, 46) == 1.0);
    }

    #[test]
    fn a_drawn_path_is_read() {
        let p = Path::read("M10 10h20v20H10zM50,50 c0-5 10-5 10 0s-10 5-10 0z");
        assert_eq!(p.0.len(), 2);
        assert_eq!(p.0[0], vec![[10.0, 10.0], [30.0, 10.0], [30.0, 30.0], [10.0, 30.0]]);
        assert_eq!(*p.0[1].last().unwrap(), [50.0, 50.0]);
        assert_eq!(Path::read("M1 1 X"), Path(vec![vec![[1.0, 1.0]]]));
    }
}
