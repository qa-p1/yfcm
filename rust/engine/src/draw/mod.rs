//! Everything around and on a picture that is drawn and not photographed: paper, film edges, dates, stickers, writing.
//! It is made of shapes by the processor, at any size, and lies on the picture as one layer.
mod board;
mod frames;
mod letters;
mod page;
mod path;
mod stamp;
mod stickers;

use std::{path::Path, sync::Arc};

use yfcm_core::{
    Recipe,
    parts::{Fill, Frame, Hold},
};

pub use board::Cutout;
pub use frames::{Gate, Layout, layout};
pub use page::{Part, Shown, film_gates, page_layer, page_picture, shown, wanted};
pub(crate) use stamp::{recorder_layer, stamp_layer};
pub use stickers::NAMES as STICKERS;

use crate::{EngineError, Picture, Pixels};
use board::Board;

/// Pixels to lay on a picture, multiplied by how much there is of them, and the part they cover: left, top, wide, high.
#[derive(Clone, Debug, PartialEq)]
pub struct Layer {
    pub part: [f32; 4],
    pub wide: u32,
    pub high: u32,
    pub rgba: Vec<u8>,
}
impl Layer {
    /// `k` pixels of the picture for each one of the board.
    fn of(b: &Board, k: f32) -> Self {
        let [l, t, r, d] = b.window;
        Self {
            part: [l, t, r - l, d - t].map(|v| v as f32 * k),
            wide: (r - l) as u32,
            high: (d - t) as u32,
            rgba: b.bytes(),
        }
    }
}

/// The frame of a shot, ready to be drawn.
#[derive(Clone, Debug)]
pub struct Sheet {
    pub frame: Arc<Frame>,
    pub(crate) seed: u32,
    /// The file of an own frame, and cut out stickers in the order of the recipe.
    pub own: Option<Cutout>,
    pub cutouts: Vec<Option<Cutout>>,
    /// Finished pictures for the other places of a pair, a sheet or a grid.
    pub others: Vec<Picture>,
}

/// A photo made larger by its paper: the size of the whole, and where the picture is in it.
#[derive(Clone, Debug, PartialEq)]
pub struct Room {
    pub wide: u32,
    pub high: u32,
    pub places: Vec<[u32; 4]>,
}

/// Rows that are drawn at once by one thread.
const ROWS: usize = 192;

impl Sheet {
    /// `None` when nothing of it would be seen.
    pub fn of(r: &Recipe) -> Option<Self> {
        let frame = r.frame.clone().filter(Frame::draws)?;
        Some(Self { frame: Arc::new(frame), seed: r.seed, own: None, cutouts: Vec::new(), others: Vec::new() })
    }

    /// Reads the files that the recipe names, inside of `home`. One that is gone is left out.
    pub fn load(mut self, home: &Path) -> Self {
        let read = |path: &str| {
            let o = crate::open_photo(&std::fs::read(home.join(path)).ok()?).ok()??;
            Some(Cutout { wide: o.wide, high: o.high, rgba: o.rgba })
        };
        self.own = self.frame.file.as_deref().and_then(read);
        self.cutouts = self.frame.stickers.iter().map(|s| s.file.as_deref().and_then(read)).collect();
        self.others = (self.frame.others.iter().filter_map(|p| read(p)))
            .map(|c| Picture { wide: c.wide, high: c.high, pixels: Pixels::Eight(c.rgba) })
            .collect();
        self
    }

    pub fn layout(&self, ratio: f32) -> Layout {
        layout(&self.frame, ratio, self.own.as_ref())
    }

    /// Sizes in pixels for a picture of `size`. One picture among many is smaller, so that the whole does not grow.
    pub fn room(&self, size: (u32, u32), longest: u32, most: u32) -> Room {
        let l = self.layout(size.0 as f32 / size.1 as f32);
        let tall = 1.0 / l.ratio;
        let first = l.gates[0];
        let mut wide = size.0 as f32 / first.w;
        if l.gates.len() > 1 {
            // The whole is about as large as the photo alone would be.
            let area = size.0 as f32 * size.1 as f32 * 1.6;
            wide = wide.min((area / tall).sqrt());
        }
        let limit = if longest > 0 { longest.min(most) } else { most } as f32;
        wide = wide.min(limit / tall.max(1.0));
        let whole = ((wide.round() as u32).max(8), ((wide * tall).round() as u32).max(8));
        let k = whole.0 as f32;
        let places = (l.gates.iter())
            .map(|g| {
                let (x, y) = ((g.x * k).floor(), (g.y * k).floor());
                let (r, b) = (((g.x + g.w) * k).ceil().min(k), ((g.y + g.h) * k).ceil().min(whole.1 as f32));
                [x as u32, y as u32, ((r - x) as u32).max(1), ((b - y) as u32).max(1)]
            })
            .collect();
        Room { wide: whole.0, high: whole.1, places }
    }

    /// The whole sheet for a preview: the picture belongs under its holes. `small` is a small copy of the picture for
    /// borders that are made of it.
    pub fn layer(&self, ratio: f32, wide: u32, small: Option<&Picture>) -> Layer {
        let l = self.layout(ratio);
        let high = ((wide as f32 / l.ratio).round() as usize).max(1);
        let mut b = Board::new(wide as f32, [0, 0, wide as usize, high]);
        frames::draw(self, &l, &mut b, small);
        Layer::of(&b, 1.0)
    }

    /// What lies on the picture itself, for the live picture, or nothing.
    pub(crate) fn over_picture(&self, size: (u32, u32)) -> Option<Layer> {
        let l = self.layout(size.0 as f32 / size.1 as f32);
        let g = l.gates[0];
        let scale = size.0 as f32 / g.w;
        let (x, y) = ((g.x * scale).round() as usize, (g.y * scale).round() as usize);
        let mut b = Board::new(scale, [x, y, x + size.0 as usize, y + size.1 as usize]);
        frames::draw(self, &l, &mut b, None);
        if b.px.iter().all(|p| p[3] < 0.004) {
            return None;
        }
        // A picture among others stands alone in the finder.
        Some(Layer { part: [0.0, 0.0, size.0 as f32, size.1 as f32], ..Layer::of(&b, 1.0) })
    }

    /// Whether the border is made of the picture.
    pub(crate) fn wants_colours(&self) -> bool {
        self.frame.fill != Fill::Colour
    }

    /// Whether something reaches over the edge of the paper.
    pub(crate) fn lies(&self) -> bool {
        self.frame.table.is_some() || self.frame.hold != Hold::None
    }

    /// Lays the sheet on a picture that already has its photos in their places. Bands are drawn side by side.
    pub(crate) fn finish(&self, p: &mut Picture, ratio: f32, small: Option<&Picture>) -> Result<(), EngineError> {
        let l = self.layout(ratio);
        let (wide, high) = (p.wide as usize, p.high as usize);
        let Pixels::Eight(px) = &mut p.pixels else { return Err(EngineError::Size("a sheet needs 8 bits".into())) };
        let threads = std::thread::available_parallelism().map_or(2, |n| n.get()).clamp(1, 4);
        let bands = std::sync::Mutex::new(px.chunks_mut(wide * 4 * ROWS).enumerate());
        std::thread::scope(|s| {
            for _ in 0..threads {
                s.spawn(|| {
                    loop {
                        // A band is taken, the lock is gone, and the others go on.
                        let next = bands.lock().ok().and_then(|mut b| b.next());
                        let Some((i, rows)) = next else { break };
                        let top = i * ROWS;
                        let mut b = Board::new(wide as f32, [0, top, wide, (top + ROWS).min(high)]);
                        frames::draw(self, &l, &mut b, small);
                        for (i, (o, s)) in rows.as_chunks_mut::<4>().0.iter_mut().zip(&b.px).enumerate() {
                            if s[3] <= 0.0 {
                                continue;
                            }
                            // Half a step of the screen, so that soft shadows have no edges.
                            let d = board::dots((i % wide) as i32, (top + i / wide) as i32, 77) - 0.5;
                            for n in 0..3 {
                                let v = f32::from(o[n]) * (1.0 - s[3]) + s[n] * 255.0;
                                o[n] = (v + d * s[3] + 0.5).clamp(0.0, 255.0) as u8;
                            }
                        }
                    }
                });
            }
        });
        Ok(())
    }
}

/// One sticker alone, for the list of them.
pub fn sticker_picture(name: &str, side: u32) -> Option<Layer> {
    let mut b = Board::new(side as f32, [0, 0, side as usize, side as usize]);
    stickers::sticker(&mut b, name, [0.5, 0.49], 0.88, 0.0, None).then(|| Layer::of(&b, 1.0))
}
