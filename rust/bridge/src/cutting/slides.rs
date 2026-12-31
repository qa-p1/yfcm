//! A show of photos as a film: each is developed once, and the projector shows one after the other.
use std::path::{Path, PathBuf};

use serde::Deserialize;
use yfcm_core::{
    Recipe,
    cut::{Cutting, Music, Piece},
};
use yfcm_engine::{
    Engine, Frame, Look, Pixels, Shot, Source,
    cutting::{Mixer, Projector, Rattle, soft, standing},
    wgpu,
};

use super::{export::Show, read::open_sound};
use crate::{api::photo::Develop, develop::develop_picture, rooms};

/// What a person chose. Dart writes it as JSON.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Slides {
    pub slides: Vec<SlideOf>,
    /// Seconds for each.
    pub each: f64,
    /// Width to height of the film.
    pub ratio: f32,
    /// The colours of the projector, as a recipe. Without them the photos stay as they are.
    pub look: Option<Recipe>,
    /// How loud fan and tray are, 0 to 1.
    pub projector: f32,
    pub music: Vec<Music>,
}

/// One photo and how it is developed.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct SlideOf {
    pub from: String,
    pub recipe: String,
    pub shape: f32,
    pub mirror: bool,
    pub zoom: f32,
}

impl Slides {
    pub fn long(&self) -> f64 {
        self.slides.len() as f64 * self.each.max(1.0)
    }

    pub fn size(&self, longest: u32) -> (u32, u32) {
        let ratio = if self.ratio > 0.0 { self.ratio.clamp(0.2, 5.0) } else { 1.5 };
        let longest = longest.max(64) as f32;
        let (w, h) = if ratio >= 1.0 { (longest, longest / ratio) } else { (longest * ratio, longest) };
        let even = |v: f32| ((v / 2.0).round() as u32 * 2).max(2);
        (even(w), even(h))
    }
}

pub struct SlideShow {
    slides: Slides,
    /// Where the music lies.
    folder: PathBuf,
    projector: Projector,
    engine: Engine,
    look: Option<(Look, u32)>,
    /// The photo that is on the card, and the next one while the old one still goes.
    held: Vec<(usize, (u32, u32), wgpu::Texture)>,
    rattle: Rattle,
    music: Option<Mixer>,
}

impl SlideShow {
    pub fn new(folder: &Path, slides: Slides) -> Result<Self, String> {
        if slides.slides.is_empty() {
            return Err("there is nothing in this film".into());
        }
        let gpu = rooms::gpu().map_err(|e| e.to_string())?;
        let look = slides.look.as_ref().map(|r| (Look::at_home(&gpu, r, &rooms::home()), r.seed));
        let mut show = Self {
            folder: folder.to_owned(),
            projector: Projector::new(gpu.clone()),
            engine: Engine::with(gpu),
            look,
            held: Vec::new(),
            rattle: Rattle::new(),
            music: None,
            slides,
        };
        show.tune();
        Ok(show)
    }

    fn tune(&mut self) {
        self.music = (!self.slides.music.is_empty()).then(|| {
            // Music under a silent piece as long as the show.
            let silence = Piece { to: self.slides.long(), mute: true, ..Piece::default() };
            let cut = Cutting { pieces: vec![silence], music: self.slides.music.clone(), ..Cutting::default() };
            Mixer::new(&cut, |_| None, |name| open_sound(&self.folder.join(name)))
        });
    }

    fn picture(&mut self, i: usize, size: (u32, u32)) -> Result<wgpu::Texture, String> {
        if let Some((.., t)) = self.held.iter().find(|(n, s, _)| *n == i && *s == size) {
            return Ok(t.clone());
        }
        let s = &self.slides.slides[i];
        let d = Develop {
            from: s.from.clone(),
            recipe: s.recipe.clone(),
            shape: s.shape,
            mirror: s.mirror,
            zoom: if s.zoom > 0.0 { s.zoom } else { 1.0 },
            longest: size.0.max(size.1),
        };
        let p = develop_picture(&d)?;
        let Pixels::Eight(rgba) = &p.pixels else { return Err("8 bits were asked for".into()) };
        let gpu = self.engine.gpu.clone();
        let source = Source::screen(&gpu, p.wide, p.high, rgba).map_err(|e| e.to_string())?;
        // No larger than it is seen.
        let [.., pw, ph] = Projector::place(size, p.wide as f32 / p.high.max(1) as f32);
        let side = |part: f32, whole: u32, own: u32| ((part * whole as f32).round() as u32).clamp(2, own.max(2));
        let (wide, high) = (side(pw, size.0, p.wide), side(ph, size.1, p.high));
        let texture = gpu.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("slide"),
            size: wgpu::Extent3d { width: wide, height: high, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: wgpu::TextureFormat::Rgba8Unorm,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
            texture_binding_view_dimension: None,
        });
        let plain = Look::of(&gpu, &Recipe::read(super::PLAIN).map_err(|e| e.to_string())?);
        let (look, seed) = self.look.as_ref().map_or((&plain, 1), |(l, s)| (l, *s));
        // Every slide has its own dust.
        let shot = Shot::new(wide, high, seed.wrapping_add(i as u32 * 101));
        let view = texture.create_view(&Default::default());
        self.engine.paint(&source, look, &shot, &view, wgpu::TextureFormat::Rgba8Unorm).map_err(|e| e.to_string())?;
        if self.held.len() >= 2 {
            self.held.remove(0);
        }
        self.held.push((i, size, texture.clone()));
        Ok(texture)
    }
}

impl Show for SlideShow {
    fn long(&self) -> f64 {
        self.slides.long()
    }
    fn draw(&mut self, t: f64, size: (u32, u32)) -> Result<wgpu::Texture, String> {
        let (i, how) = standing(t, self.slides.each, self.slides.slides.len());
        // While it is dark there is time to develop the next one.
        let picture = self.picture(i, size)?;
        Ok(self.projector.draw(&picture, how, size))
    }
    fn read(&mut self, texture: &wgpu::Texture, into: &mut Frame) -> Result<(), String> {
        yfcm_engine::cutting::read(&self.engine.gpu, texture, into).map_err(|e| e.to_string())
    }
    fn sound(&mut self, from: i64, into: &mut [f32]) {
        into.fill(0.0);
        if let Some(m) = &mut self.music {
            m.mix(from, into);
        }
        if self.slides.projector > 0.0 {
            let much = self.slides.projector.min(1.0);
            self.rattle.add(from, into, self.slides.each, self.slides.slides.len(), self.slides.long(), much);
            into.iter_mut().for_each(|v| *v = soft(*v));
        }
    }
    fn is_silent(&self) -> bool {
        self.slides.projector <= 0.0 && self.music.is_none()
    }
}

/// Pictures one after the other that are made already, and nothing to hear: a line that slides over a photo, a look that
/// comes onto it.
pub struct Row {
    pictures: Vec<yfcm_engine::Picture>,
    /// Which one, and when it ends, in seconds.
    order: Vec<(usize, f64)>,
    gpu: std::sync::Arc<yfcm_engine::Gpu>,
    engine: Engine,
    plain: Look,
    out: Option<(usize, (u32, u32), wgpu::Texture)>,
}
impl Row {
    /// `show` has hundredths of a second for each picture.
    pub fn new(pictures: Vec<yfcm_engine::Picture>, show: &[(usize, u16)]) -> Result<Self, String> {
        let gpu = rooms::gpu().map_err(|e| e.to_string())?;
        let mut t = 0.0;
        let order = show
            .iter()
            .map(|(i, long)| {
                t += f64::from(*long) / 100.0;
                (*i, t)
            })
            .collect();
        let plain = Look::of(&gpu, &Recipe::read(super::PLAIN).map_err(|e| e.to_string())?);
        Ok(Self { pictures, order, engine: Engine::with(gpu.clone()), gpu, plain, out: None })
    }
    pub fn size(&self) -> (u32, u32) {
        self.pictures.first().map_or((2, 2), |p| (p.wide / 2 * 2, p.high / 2 * 2))
    }
}
impl Show for Row {
    fn long(&self) -> f64 {
        self.order.last().map_or(0.0, |o| o.1)
    }
    fn draw(&mut self, t: f64, size: (u32, u32)) -> Result<wgpu::Texture, String> {
        let i = self.order.iter().find(|o| t < o.1).or(self.order.last()).map_or(0, |o| o.0);
        if let Some((n, s, t)) = &self.out
            && (*n, *s) == (i, size)
        {
            return Ok(t.clone());
        }
        let p = self.pictures.get(i).ok_or("no picture")?;
        let Pixels::Eight(rgba) = &p.pixels else { return Err("8 bits were asked for".into()) };
        let source = Source::screen(&self.gpu, p.wide, p.high, rgba).map_err(|e| e.to_string())?;
        let texture = self.gpu.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("row"),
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
        });
        let view = texture.create_view(&Default::default());
        self.engine
            .paint(&source, &self.plain, &Shot::new(size.0, size.1, 1), &view, wgpu::TextureFormat::Rgba8Unorm)
            .map_err(|e| e.to_string())?;
        self.out = Some((i, size, texture.clone()));
        Ok(texture)
    }
    fn read(&mut self, texture: &wgpu::Texture, into: &mut Frame) -> Result<(), String> {
        yfcm_engine::cutting::read(&self.gpu, texture, into).map_err(|e| e.to_string())
    }
    fn sound(&mut self, _: i64, into: &mut [f32]) {
        into.fill(0.0);
    }
    fn is_silent(&self) -> bool {
        true
    }
}
