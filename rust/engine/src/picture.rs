/// A finished picture in memory.
#[derive(Clone, Debug, PartialEq)]
pub struct Picture {
    pub wide: u32,
    pub high: u32,
    pub pixels: Pixels,
}

/// Red, green, blue and an unused fourth for each pixel, in the colours of sRGB.
#[derive(Clone, Debug, PartialEq)]
pub enum Pixels {
    Eight(Vec<u8>),
    /// 0 to 1 as half floats, for files with more than 8 bits.
    Deep(Vec<half::f16>),
}

impl Picture {
    /// Red, green and blue from 0 to 1.
    pub fn at(&self, x: u32, y: u32) -> [f32; 3] {
        let i = (y as usize * self.wide as usize + x as usize) * 4;
        match &self.pixels {
            Pixels::Eight(v) => [0, 1, 2].map(|c| f32::from(v[i + c]) / 255.0),
            Pixels::Deep(v) => [0, 1, 2].map(|c| v[i + c].to_f32()),
        }
    }
}
