use crate::colour::Rgb;

/// A cube of colours. Red runs fastest, then green, then blue, as in a `.cube` file.
#[derive(Clone, Debug, PartialEq)]
pub struct Table {
    size: usize,
    cells: Vec<Rgb>,
}

impl Table {
    pub fn of(size: usize, look: impl Fn(Rgb) -> Rgb) -> Self {
        let size = size.max(2);
        let step = 1.0 / (size - 1) as f32;
        let mut cells = Vec::with_capacity(size * size * size);
        for b in 0..size {
            for g in 0..size {
                for r in 0..size {
                    cells.push(look([r as f32 * step, g as f32 * step, b as f32 * step]));
                }
            }
        }
        Self { size, cells }
    }

    /// Changes nothing.
    pub fn plain(size: usize) -> Self {
        Self::of(size, |c| c)
    }

    /// `None` when the number of cells does not make a cube.
    pub fn from_cells(size: usize, cells: Vec<Rgb>) -> Option<Self> {
        (size >= 2 && size.checked_pow(3) == Some(cells.len())).then_some(Self { size, cells })
    }

    pub fn size(&self) -> usize {
        self.size
    }

    pub fn cells(&self) -> &[Rgb] {
        &self.cells
    }

    /// The colour between the eight nearest cells, as graphics hardware mixes it.
    pub fn at(&self, c: Rgb) -> Rgb {
        let top = (self.size - 1) as f32;
        let p = c.map(|v| v.clamp(0.0, 1.0) * top);
        let low = p.map(|v| (v as usize).min(self.size - 2));
        let part = [0, 1, 2].map(|i| p[i] - low[i] as f32);
        let mut out = [0.0; 3];
        for corner in 0..8 {
            let on = [corner & 1, corner >> 1 & 1, corner >> 2 & 1];
            let w: f32 = (0..3).map(|i| if on[i] == 1 { part[i] } else { 1.0 - part[i] }).product();
            let cell = self.cells[((low[2] + on[2]) * self.size + low[1] + on[1]) * self.size + low[0] + on[0]];
            for i in 0..3 {
                out[i] += w * cell[i];
            }
        }
        out
    }

    /// The same look in another size.
    pub fn resized(&self, size: usize) -> Self {
        if size == self.size { self.clone() } else { Self::of(size, |c| self.at(c)) }
    }

    /// First this one, then `next`.
    pub fn then(&self, next: &Self) -> Self {
        Self { size: self.size, cells: self.cells.iter().map(|c| next.at(*c)).collect() }
    }

    /// Between this one (0) and `other` (1).
    pub fn mix(&self, other: &Self, part: f32) -> Self {
        let other = other.resized(self.size);
        let cells =
            self.cells.iter().zip(&other.cells).map(|(a, b)| [0, 1, 2].map(|i| a[i] + (b[i] - a[i]) * part)).collect();
        Self { size: self.size, cells }
    }
}
