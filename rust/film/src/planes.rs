//! Pictures as brightness and colour, the way codecs take them.

/// How brightness and colour were mixed.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mix {
    /// BT.601 with all steps from 0 to 255, as in a JPEG.
    Photo,
    /// BT.709 with the 16 to 235 of television, as in films.
    Film,
}
impl Mix {
    /// Weights of red and blue in brightness.
    fn weights(self) -> (f32, f32) {
        match self {
            Self::Photo => (0.299, 0.114),
            Self::Film => (0.2126, 0.0722),
        }
    }
    /// Black, and how many steps brightness and colour have.
    fn steps(self) -> (f32, f32, f32) {
        match self {
            Self::Photo => (0.0, 255.0, 255.0),
            Self::Film => (16.0, 219.0, 224.0),
        }
    }
}

/// Brightness in full size, colour in half with blue and red beside each other (NV12). Rows may have space at their end.
#[derive(Clone, Copy, Debug)]
pub struct Planes<'a> {
    pub wide: u32,
    pub high: u32,
    pub y: &'a [u8],
    pub y_line: usize,
    pub c: &'a [u8],
    pub c_line: usize,
    pub mix: Mix,
}
impl Planes<'_> {
    /// Whether the memory holds what the numbers say.
    pub fn is_whole(&self) -> bool {
        let (w, h) = (self.wide as usize, self.high as usize);
        let half = (w.div_ceil(2) * 2, h.div_ceil(2));
        w > 0
            && h > 0
            && self.y_line >= w
            && self.c_line >= half.0
            && self.y.len() >= self.y_line * (h - 1) + w
            && self.c.len() >= self.c_line * (half.1 - 1) + half.0
    }
}

/// The same with memory of its own and no space between rows.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Nv12 {
    pub wide: u32,
    pub high: u32,
    pub y: Vec<u8>,
    pub c: Vec<u8>,
    pub mix: Mix,
}
impl Nv12 {
    pub fn new(wide: u32, high: u32, mix: Mix) -> Self {
        let half = wide.div_ceil(2) as usize * 2 * high.div_ceil(2) as usize;
        Self { wide, high, y: vec![0; wide as usize * high as usize], c: vec![128; half], mix }
    }
    pub fn planes(&self) -> Planes<'_> {
        Planes {
            wide: self.wide,
            high: self.high,
            y: &self.y,
            y_line: self.wide as usize,
            c: &self.c,
            c_line: self.wide.div_ceil(2) as usize * 2,
            mix: self.mix,
        }
    }
    pub fn copy(p: &Planes<'_>) -> Self {
        let mut out = Self::new(p.wide, p.high, p.mix);
        let w = p.wide as usize;
        for (to, from) in out.y.chunks_exact_mut(w).zip(p.y.chunks(p.y_line)) {
            to.copy_from_slice(&from[..w]);
        }
        let w = p.wide.div_ceil(2) as usize * 2;
        for (to, from) in out.c.chunks_exact_mut(w).zip(p.c.chunks(p.c_line)) {
            to.copy_from_slice(&from[..w]);
        }
        out
    }
}

/// Where a codec wants its pictures: places in its own memory, rows with space at their end, and colours any steps apart.
#[derive(Clone, Copy, Debug)]
pub struct Lies {
    pub y: (*mut u8, usize),
    pub blue: (*mut u8, usize),
    pub red: (*mut u8, usize),
    pub y_line: usize,
    pub c_line: usize,
    pub c_step: usize,
}
impl Lies {
    /// Lays a picture there. `false`, and nothing is written, when it has no room.
    ///
    /// # Safety
    /// Each place must have as many bytes as it says, and nobody else may use them now. Blue and red may lie in each other.
    pub unsafe fn lay(&self, p: &Planes<'_>) -> bool {
        let (w, h) = (p.wide as usize, p.high as usize);
        let half = (w.div_ceil(2), h.div_ceil(2));
        if !p.is_whole()
            || self.c_step == 0
            || self.y_line < w
            || self.c_line < (half.0 - 1) * self.c_step + 1
            || self.y.1 < self.y_line * (h - 1) + w
            || self.blue.1.min(self.red.1) < self.c_line * (half.1 - 1) + (half.0 - 1) * self.c_step + 1
        {
            return false;
        }
        for row in 0..h {
            // SAFETY: the sizes were looked at above.
            unsafe {
                std::ptr::copy_nonoverlapping(p.y[row * p.y_line..].as_ptr(), self.y.0.add(row * self.y_line), w)
            };
        }
        // Blue, then red, as we have it ourselves.
        let same = self.c_step == 2 && self.red.0 as usize == self.blue.0 as usize + 1;
        for row in 0..half.1 {
            let from = &p.c[row * p.c_line..][..half.0 * 2];
            // SAFETY: the sizes were looked at above, and the last red lies inside of its own place.
            unsafe {
                let (blue, red) = (self.blue.0.add(row * self.c_line), self.red.0.add(row * self.c_line));
                if same {
                    std::ptr::copy_nonoverlapping(from.as_ptr(), blue, half.0 * 2 - 1);
                    *red.add((half.0 - 1) * 2) = from[half.0 * 2 - 1];
                } else {
                    for (x, c) in from.as_chunks::<2>().0.iter().enumerate() {
                        *blue.add(x * self.c_step) = c[0];
                        *red.add(x * self.c_step) = c[1];
                    }
                }
            }
        }
        true
    }
}

/// From four bytes for each pixel. Colour is the mean of four neighbours.
pub fn from_rgba(rgba: &[u8], wide: u32, high: u32, mix: Mix) -> Nv12 {
    let mut out = Nv12::new(wide, high, mix);
    let (w, h) = (wide as usize, high as usize);
    if rgba.len() < w * h * 4 || w == 0 || h == 0 {
        return out;
    }
    let (kr, kb) = mix.weights();
    let kg = 1.0 - kr - kb;
    let (black, light, colour) = mix.steps();
    // Whole numbers with 16 bits behind the point are four times as quick here as fractions.
    let fix = |v: f32| (v * 65536.0).round() as i32;
    let (yr, yg, yb) = (fix(kr * light / 255.0), fix(kg * light / 255.0), fix(kb * light / 255.0));
    let y0 = fix(black) + 32768;
    for (to, from) in out.y.chunks_exact_mut(w).zip(rgba.chunks_exact(w * 4)) {
        for (to, p) in to.iter_mut().zip(from.as_chunks::<4>().0) {
            *to = ((i32::from(p[0]) * yr + i32::from(p[1]) * yg + i32::from(p[2]) * yb + y0) >> 16) as u8;
        }
    }
    let (ku, kv) = (colour / 255.0 / (2.0 * (1.0 - kb)), colour / 255.0 / (2.0 * (1.0 - kr)));
    // Four pixels are added up, so each weight counts a quarter.
    let quarter = |v: f32| fix(v / 4.0);
    let u = [quarter(-kr * ku), quarter(-kg * ku), quarter((1.0 - kb) * ku)];
    let v = [quarter((1.0 - kr) * kv), quarter(-kg * kv), quarter(-kb * kv)];
    let c0 = (128 << 16) + 32768;
    for (row, to) in out.c.chunks_exact_mut(w.div_ceil(2) * 2).enumerate() {
        let one = &rgba[row * 2 * w * 4..][..w * 4];
        let two = &rgba[(row * 2 + 1).min(h - 1) * w * 4..][..w * 4];
        let pairs = one.chunks(8).zip(two.chunks(8));
        for (to, (a, b)) in to.as_chunks_mut::<2>().0.iter_mut().zip(pairs) {
            // The last pixel of an odd row stands for two.
            let o = if a.len() == 8 { 4 } else { 0 };
            let sum = |i: usize| i32::from(a[i]) + i32::from(a[i + o]) + i32::from(b[i]) + i32::from(b[i + o]);
            let (r, g, bl) = (sum(0), sum(1), sum(2));
            let byte = |k: [i32; 3]| ((r * k[0] + g * k[1] + bl * k[2] + c0) >> 16).clamp(0, 255) as u8;
            *to = [byte(u), byte(v)];
        }
    }
    out
}

/// Four bytes for each pixel out of brightness and colour.
pub fn to_rgba(p: &Planes<'_>) -> Vec<u8> {
    let (w, h) = (p.wide as usize, p.high as usize);
    let mut out = vec![255; w * h * 4];
    if !p.is_whole() {
        return out;
    }
    let (kr, kb) = p.mix.weights();
    let kg = 1.0 - kr - kb;
    let (black, light, colour) = p.mix.steps();
    let (kl, kc) = (255.0 / light, 255.0 / colour);
    for (row, to) in out.chunks_exact_mut(w * 4).enumerate() {
        let ys = &p.y[row * p.y_line..][..w];
        let cs = &p.c[row / 2 * p.c_line..][..w.div_ceil(2) * 2];
        for (x, to) in to.as_chunks_mut::<4>().0.iter_mut().enumerate() {
            let l = (f32::from(ys[x]) - black) * kl;
            let u = (f32::from(cs[x / 2 * 2]) - 128.0) * kc * 2.0 * (1.0 - kb);
            let v = (f32::from(cs[x / 2 * 2 + 1]) - 128.0) * kc * 2.0 * (1.0 - kr);
            let byte = |v: f32| (v + 0.5).clamp(0.0, 255.0) as u8;
            *to = [byte(l + v), byte(l - (kb * u + kr * v) / kg), byte(l + u), 255];
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn colours_come_back() {
        let some = [[200, 40, 30, 255], [30, 90, 210, 255], [250, 250, 250, 255], [0, 0, 0, 255], [90, 200, 60, 255]];
        for mix in [Mix::Photo, Mix::Film] {
            for c in some {
                let rgba: Vec<u8> = c.repeat(6 * 4);
                let p = from_rgba(&rgba, 6, 4, mix);
                let back = to_rgba(&p.planes());
                assert!(
                    back[..3].iter().zip(&c[..3]).all(|(a, b)| a.abs_diff(*b) <= 3),
                    "{c:?} came back as {:?}",
                    &back[..4]
                );
            }
        }
        let white = from_rgba(&[255; 16], 2, 2, Mix::Film);
        assert_eq!((white.y[0], white.c[0], white.c[1]), (235, 128, 128));
    }

    #[test]
    fn odd_sizes_and_space_between_rows() {
        let rgba: Vec<u8> = (0..5 * 3).flat_map(|i| [i as u8 * 10, 60, 90, 255]).collect();
        let p = from_rgba(&rgba, 5, 3, Mix::Photo);
        assert_eq!((p.y.len(), p.c.len()), (15, 12));
        assert!(p.planes().is_whole());
        let mut y = Vec::new();
        for r in p.y.chunks(5) {
            y.extend_from_slice(r);
            y.extend([9; 3]);
        }
        let wide = Planes { y: &y, y_line: 8, ..p.planes() };
        assert_eq!(Nv12::copy(&wide), p);
        assert!(!Planes { y: &y[..20], ..wide }.is_whole());
    }

    #[test]
    fn a_picture_is_laid_where_a_codec_wants_it() {
        let rgba: Vec<u8> = (0..6 * 4u32).flat_map(|i| [i as u8 * 9, 60, 200 - i as u8 * 8, 255]).collect();
        let p = from_rgba(&rgba, 6, 4, Mix::Film);
        for (blue, red, step) in [(0, 1, 2), (1, 0, 2), (0, 8, 1)] {
            let (mut y, mut c) = (vec![0u8; 8 * 4], vec![0u8; 8 * 2 + 8]);
            let line = if step == 2 { 8 } else { 4 };
            let need = line + 2 * step + 1;
            let at = c.as_mut_ptr();
            let lies = Lies {
                y: (y.as_mut_ptr(), 32),
                // SAFETY: both stay inside of `c`.
                blue: (unsafe { at.add(blue) }, need),
                // SAFETY: as above.
                red: (unsafe { at.add(red) }, need),
                y_line: 8,
                c_line: line,
                c_step: step,
            };
            // SAFETY: the places are as large as they say.
            assert!(unsafe { lies.lay(&p.planes()) });
            assert_eq!(&y[8..14], &p.y[6..12]);
            for (x, row) in [(0, 0), (2, 1)] {
                assert_eq!(
                    [c[blue + row * line + x * step], c[red + row * line + x * step]],
                    p.c[(row * 3 + x) * 2..][..2]
                );
            }
            // SAFETY: nothing is written.
            assert!(!unsafe { Lies { y: (lies.y.0, 20), ..lies }.lay(&p.planes()) });
        }
    }
}
