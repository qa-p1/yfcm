//! A page whose photos move, as a film: films with their sound, live photos, and photos that are several pictures.
use std::{
    collections::HashMap,
    path::{Path, PathBuf},
    sync::Arc,
};

use yfcm_core::{
    Recipe,
    cut::{Cutting, Music, Piece},
    page::Page,
};
use yfcm_engine::{
    Cutout, Engine, Frame, Gpu, Look, Pixels, Shot, Shown, Source,
    cutting::{Composer, Lay, Mixer},
    page_picture, wanted, wgpu,
};

use super::{
    PLAIN,
    export::Show,
    read::{FilmReader, open_film, open_sound},
};
use crate::rooms;

/// A page plays no longer than this.
const LONGEST: f64 = 60.0;

struct Reel {
    reader: FilmReader,
    planes: yfcm_engine::Planes,
}

pub struct Leaf {
    page: Page,
    folder: PathBuf,
    /// In the order of the cells.
    films: Vec<Option<Reel>>,
    known: HashMap<(usize, usize, u32), Option<Shown>>,
    /// Pictures in a second for photos that are several pictures.
    pace: f64,
    /// Which picture of those photos is shown when.
    order: Vec<usize>,
    long: f64,
    composer: Composer,
    plain: Look,
    engine: Engine,
    out: Option<((u32, u32), wgpu::Texture)>,
    music: Option<Mixer>,
}

impl Leaf {
    pub fn new(folder: &Path, page: Page, pace: f64, round: bool) -> Result<Self, String> {
        let gpu = rooms::gpu().map_err(|e| e.to_string())?;
        let mut films = Vec::with_capacity(page.cells.len());
        for c in &page.cells {
            films.push(match &c.film {
                Some(f) if !f.contains(['/', '\\']) => {
                    Some(Reel { reader: open_film(&folder.join(f))?, planes: Default::default() })
                }
                _ => None,
            });
        }
        let pace = pace.clamp(1.0, 30.0);
        let reel = films.iter().flatten().map(|f| f.reader.facts().seconds).fold(0.0, f64::max).min(LONGEST);
        // Alone on its page a photo may have as many pictures as it likes.
        let count = if let [one] = &page.cells[..] { one.files.len().max(1) } else { page.frames() };
        let order = yfcm_engine::join::order(count, round);
        // Photos that are over in a moment go round a few times.
        let short = order.len() as f64 / pace;
        let long = if reel > 0.0 { reel } else { short * (3.0 / short).ceil().clamp(1.0, 20.0) };
        let heard: Vec<Music> = (page.cells.iter())
            .filter_map(|c| c.film.clone())
            .map(|file| Music { file, again: true, fade_out: 0.0, ..Music::default() })
            .collect();
        let plain = Look::of(&gpu, &Recipe::read(PLAIN).map_err(|e| e.to_string())?);
        let mut leaf = Self {
            films,
            known: HashMap::new(),
            pace,
            order,
            long,
            composer: Composer::new(gpu.clone()),
            plain,
            engine: Engine::with(gpu),
            out: None,
            music: None,
            folder: folder.to_owned(),
            page,
        };
        leaf.tune(heard);
        Ok(leaf)
    }

    /// Several films are heard together, each a little less loud.
    fn tune(&mut self, mut heard: Vec<Music>) {
        heard.retain(|m| open_sound(&self.folder.join(&m.file)).is_some());
        if heard.is_empty() {
            return;
        }
        let loud = 1.0 / (heard.len() as f32).sqrt();
        heard.iter_mut().for_each(|m| m.volume = loud);
        let silence = Piece { to: self.long, mute: true, ..Piece::default() };
        let cut = Cutting { pieces: vec![silence], music: heard, ..Cutting::default() };
        self.music = Some(Mixer::new(&cut, |_| None, |name| open_sound(&self.folder.join(name))));
    }

    pub fn size(&self, longest: u32) -> (u32, u32) {
        let longest = if longest > 0 { longest } else { 1920 } as f32;
        let r = self.page.ratio;
        let (w, h) = if r >= 1.0 { (longest, longest / r) } else { (longest * r, longest) };
        let even = |v: f32| ((v / 2.0).round() as u32 * 2).max(2);
        (even(w), even(h))
    }

    /// Pictures in a second that a file wants.
    pub fn rate(&self) -> f64 {
        let own = self.films.iter().flatten().map(|f| f.reader.facts().fps).fold(0.0, f64::max);
        // Pages are drawn on the processor, and nobody sees more than this on them.
        if own > 0.0 { own.clamp(10.0, 24.0) } else { self.pace }
    }

    /// What film `i` shows at `t`, as large as its window.
    fn film(&mut self, i: usize, t: f64, wide: u32) -> Result<Option<Shown>, String> {
        let Some(reel) = self.films[i].as_mut() else { return Ok(None) };
        let facts = reel.reader.facts().clone();
        let at = if facts.seconds > 0.05 { t % facts.seconds } else { 0.0 };
        let frame = reel.reader.at(at.min(facts.seconds - 0.01), false)?;
        let gpu: Arc<Gpu> = self.composer.gpu();
        let source = frame.source(&gpu, &mut reel.planes).map_err(|e| e.to_string())?;
        let lay = Lay {
            source: &source,
            look: &self.plain,
            quarters: facts.quarters,
            mirror: false,
            crop: Default::default(),
            whole: false,
            seed: 1,
            frame: 0,
            moved: None,
        };
        let (w, h) = lay.upright();
        let (nw, nh) = wanted(&self.page.cells[i], self.page.ratio, wide);
        let k = (nw as f32 / w).max(nh as f32 / h).min(1.0);
        let size = (((w * k).ceil() as u32).max(1), ((h * k).ceil() as u32).max(1));
        let texture = self.composer.draw(size, Some(&lay), None, (Default::default(), 0.0, 0));
        let mut f = Frame::default();
        self.composer.read(&texture.map_err(|e| e.to_string())?, &mut f).map_err(|e| e.to_string())?;
        f.rgba.as_chunks_mut::<4>().0.iter_mut().for_each(|p| p[3] = 255);
        Ok(Some(Arc::new(Cutout { wide: f.wide, high: f.high, rgba: f.rgba })))
    }

    /// The whole page at a moment.
    pub fn picture(&mut self, t: f64, wide: u32) -> Result<yfcm_engine::Picture, String> {
        let step = (t * self.pace + 1e-6) as usize % self.order.len().max(1);
        let step = self.order.get(step).copied().unwrap_or(0);
        let mut all = Vec::with_capacity(self.films.len());
        for i in 0..self.films.len() {
            if self.films[i].is_some() {
                all.push(self.film(i, t, wide)?);
                continue;
            }
            let c = &self.page.cells[i];
            let which = step.checked_rem(c.files.len()).unwrap_or(0);
            let shown = self.known.entry((i, which, wide)).or_insert_with(|| {
                crate::api::page::cell_photo(c, &self.folder.to_string_lossy(), which, self.page.ratio, wide)
            });
            all.push(shown.clone());
        }
        page_picture(&self.page, &all, wide).map_err(|e| e.to_string())
    }
}

impl Show for Leaf {
    fn long(&self) -> f64 {
        self.long
    }
    fn draw(&mut self, t: f64, size: (u32, u32)) -> Result<wgpu::Texture, String> {
        let p = self.picture(t, size.0)?;
        let Pixels::Eight(rgba) = &p.pixels else { return Err("8 bits were asked for".into()) };
        let gpu = self.engine.gpu.clone();
        let source = Source::screen(&gpu, p.wide, p.high, rgba).map_err(|e| e.to_string())?;
        let texture = match self.out.take() {
            Some((s, t)) if s == size => t,
            _ => gpu.device.create_texture(&wgpu::TextureDescriptor {
                label: Some("page"),
                size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format: wgpu::TextureFormat::Rgba8Unorm,
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT
                    | wgpu::TextureUsages::COPY_SRC
                    | wgpu::TextureUsages::TEXTURE_BINDING,
                view_formats: &[],
                texture_binding_view_dimension: None,
            }),
        };
        let shot = Shot::new(size.0, size.1, 1);
        let view = texture.create_view(&Default::default());
        let format = wgpu::TextureFormat::Rgba8Unorm;
        self.engine.paint(&source, &self.plain, &shot, &view, format).map_err(|e| e.to_string())?;
        self.out = Some((size, texture.clone()));
        Ok(texture)
    }
    fn read(&mut self, texture: &wgpu::Texture, into: &mut Frame) -> Result<(), String> {
        yfcm_engine::cutting::read(&self.engine.gpu, texture, into).map_err(|e| e.to_string())
    }
    fn sound(&mut self, from: i64, into: &mut [f32]) {
        into.fill(0.0);
        if let Some(m) = &mut self.music {
            m.mix(from, into);
        }
    }
    fn is_silent(&self) -> bool {
        self.music.is_none()
    }
}
