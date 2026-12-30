use std::sync::Arc;

use yfcm_core::{Params, Table};

use crate::{Engine, EngineError, Gpu, Light, Look, Picture, Shot, Source, View};

/// How the camera that is not there is set.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FakeSettings {
    pub scene: usize,
    /// 0.5 sees everything, 1 is the usual lens, 5 is far away.
    pub lens: f32,
    /// 0 to 1, near to far. The scenes are sharp at 1.
    pub focus: f32,
    /// Steps of light on top.
    pub ev: f32,
    pub flash: bool,
}
impl Default for FakeSettings {
    fn default() -> Self {
        Self { scene: 0, lens: 1.0, focus: 1.0, ev: 0.0, flash: false }
    }
}

/// A camera for machines that have none. It looks around in a few scenes and gives what a phone gives: a finished picture
/// of 8 bits, with noise in the dark.
pub struct Fake {
    engine: Engine,
    scenes: Vec<(Source, f32)>,
    plain: Table,
    feed: Option<(wgpu::Texture, Source)>,
}

/// The shape and size of its feed, as a sensor lies in a phone: wide.
const FEED: (u32, u32) = (960, 720);
const PHOTO: (u32, u32) = (2016, 1512);

impl Fake {
    pub fn new(gpu: Arc<Gpu>, scenes: &[Light]) -> Result<Self, EngineError> {
        let scenes = scenes
            .iter()
            .map(|(w, h, light)| {
                let grey = light.as_chunks::<4>().0.iter().map(|p| (p[1].to_f32() + 1e-4).ln()).sum::<f32>()
                    / (light.len() / 4).max(1) as f32;
                Ok((Source::linear(&gpu, *w, *h, light)?, grey.exp()))
            })
            .collect::<Result<Vec<_>, EngineError>>()?;
        if scenes.is_empty() {
            return Err(EngineError::Size("the camera for tests needs a scene".into()));
        }
        Ok(Self { engine: Engine::with(gpu), scenes, plain: Table::plain(2), feed: None })
    }

    /// Noise as from a sensor that had to make `dark` steps of light out of nothing.
    fn look(&self, s: &FakeSettings) -> (Source, Look) {
        let (mut source, grey) = self.scenes[s.scene % self.scenes.len()].clone();
        // The meter of the camera: a dark place is made lighter, but not as light as the day.
        let missing = (0.16 / grey).log2().clamp(-3.0, 3.0);
        source.ev = missing * 0.55 + s.ev + if s.flash { 0.7 } else { 0.0 };
        let p = Params {
            cn: (missing.max(0.0) * 9.0).min(40.0),
            soft: (1.0 - s.focus.clamp(0.0, 1.0)) * 120.0,
            vig: if s.flash { 45.0 } else { 0.0 },
            ..Params::default()
        };
        (source, Look::with(&self.engine.gpu, &p, &self.plain, 0.0))
    }

    fn view(s: &FakeSettings, seconds: f32) -> View {
        // A hand is never still.
        let part = 0.5 / s.lens.max(0.5) * 0.94;
        let room = 0.5 - part / 2.0;
        let x = room + ((seconds * 0.31).sin() * 0.02 + (seconds * 1.7).sin() * 0.002).clamp(-room, room);
        let y = room + ((seconds * 0.23).cos() * 0.012).clamp(-room, room);
        View::part(x, y, part, part)
    }

    /// One frame of the feed at a time.
    pub fn frame(&mut self, s: &FakeSettings, seconds: f32) -> Result<Source, EngineError> {
        let gpu = self.engine.gpu.clone();
        if self.feed.is_none() {
            let texture = gpu.device.create_texture(&wgpu::TextureDescriptor {
                label: Some("feed"),
                size: wgpu::Extent3d { width: FEED.0, height: FEED.1, depth_or_array_layers: 1 },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format: wgpu::TextureFormat::Rgba8Unorm,
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
                view_formats: &[],
                texture_binding_view_dimension: None,
            });
            let source = Source::from_screen_texture(&texture);
            self.feed = Some((texture, source));
        }
        let (light, look) = self.look(s);
        let shot =
            Shot { size: FEED, view: Self::view(s, seconds), frame: (seconds * 30.0) as u32, ..Shot::new(1, 1, 1) };
        let Some((texture, feed)) = &self.feed else { return Err(EngineError::Lost("no feed".into())) };
        let into = texture.create_view(&Default::default());
        self.engine.paint(&light, &look, &shot, &into, wgpu::TextureFormat::Rgba8Unorm)?;
        Ok(feed.clone())
    }

    /// A photo at full size, as the phone would save it.
    pub fn photo(&mut self, s: &FakeSettings, seconds: f32) -> Result<Picture, EngineError> {
        let (light, look) = self.look(s);
        let shot = Shot { size: PHOTO, view: Self::view(s, seconds), ..Shot::new(1, 1, seconds.to_bits()) };
        self.engine.develop(&light, &look, &shot)
    }
}
