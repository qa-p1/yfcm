use std::{sync::Arc, time::Duration};

use crate::{Engine, EngineError, Gpu, Look, Negative, Shot, Source, View};

/// What the live picture shows. The look is set apart, because making one takes a moment.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LiveSettings {
    /// Pixels that are drawn.
    pub size: (u32, u32),
    /// Quarters clockwise that bring the picture of the sensor upright.
    pub quarters: u8,
    pub mirror: bool,
    /// Further than the lens itself: 1 is all that the lens sees, 2 is the middle half.
    pub zoom: f32,
    pub seed: u32,
    /// Frames for each second of a camera that is slower than the feed. 0 takes all.
    pub fps: f32,
    /// Dust and scratches jump with each frame, as in a film. In the live picture of a photo they lie still.
    pub film: bool,
}
impl Default for LiveSettings {
    fn default() -> Self {
        Self { size: (1080, 1440), quarters: 0, mirror: false, zoom: 1.0, seed: 1, fps: 0.0, film: false }
    }
}

/// Grain of a live photo changes this often. Every frame would flicker, never would look like dirt on the glass.
const GRAIN_FPS: f32 = 12.0;

/// A finished live picture in memory, four bytes for each pixel.
#[derive(Clone, Debug, Default)]
pub struct Frame {
    pub wide: u32,
    pub high: u32,
    pub rgba: Vec<u8>,
}

/// Turns the feed of a camera into the live picture, with a look on it.
pub struct Live {
    engine: Engine,
    look: Look,
    pub settings: LiveSettings,
    last: Option<u64>,
    out: Option<Out>,
}

struct Out {
    size: (u32, u32),
    texture: wgpu::Texture,
    buffer: wgpu::Buffer,
}

impl Live {
    pub fn new(gpu: Arc<Gpu>, look: Look, settings: LiveSettings) -> Self {
        Self { engine: Engine::with(gpu), look, settings, last: None, out: None }
    }

    pub fn gpu(&self) -> &Arc<Gpu> {
        &self.engine.gpu
    }

    pub fn set_look(&mut self, look: Look) {
        self.look = look;
        self.last = None;
    }

    fn frame(&self, at: Duration) -> u64 {
        let fps = if self.settings.fps > 0.0 { self.settings.fps } else { GRAIN_FPS };
        (at.as_secs_f64() * f64::from(fps)) as u64
    }

    /// False when a slow camera still shows the last frame. Ask this before a texture of a screen is taken: one that is
    /// given back unused is lost on some systems.
    pub fn is_due(&self, at: Duration) -> bool {
        self.settings.fps <= 0.0 || self.last != Some(self.frame(at))
    }

    /// The shot that belongs to a frame at `at`, or nothing when a slow camera still shows the last one.
    fn shot(&mut self, source: &Source, at: Duration) -> Option<Shot> {
        if !self.is_due(at) {
            return None;
        }
        let s = self.settings;
        let frame = self.frame(at);
        self.last = Some(frame);
        let turned = View::turned(s.quarters, s.mirror);
        let (w, h) = (source.size.0 as f32, source.size.1 as f32);
        // A front lens that pressed the picture together did it along the long side of the sensor.
        let k = self.look.stretch();
        let (w, h) = if w >= h { (w * k, h) } else { (w, h * k) };
        let upright = if s.quarters % 2 == 1 { (h, w) } else { (w, h) };
        let shape = View::middle(upright, s.size.0 as f32 / s.size.1 as f32);
        let (part, off) = (1.0 / s.zoom.max(1.0), 0.5 - 0.5 / s.zoom.max(1.0));
        Some(Shot {
            size: s.size,
            negative: Negative::new(turned, upright),
            view: turned.of(shape).of(View::part(off, off, part, part)),
            seed: s.seed,
            frame: frame as u32,
            marks: if s.film { frame as u32 } else { 0 },
        })
    }

    /// Draws a frame of the feed into `target`. `false` when this frame is left out.
    pub fn draw_into(
        &mut self,
        source: &Source,
        at: Duration,
        target: &wgpu::TextureView,
        format: wgpu::TextureFormat,
    ) -> Result<bool, EngineError> {
        let Some(shot) = self.shot(source, at) else { return Ok(false) };
        self.engine.paint(source, &self.look, &shot, target, format)?;
        Ok(true)
    }

    /// Draws a frame of the feed into memory, for systems whose Flutter takes pixels.
    pub fn draw(&mut self, source: &Source, at: Duration, into: &mut Frame) -> Result<bool, EngineError> {
        let Some(shot) = self.shot(source, at) else { return Ok(false) };
        let (wide, high) = shot.size;
        let line = (wide * 4).next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT);
        let gpu = self.engine.gpu.clone();
        if self.out.as_ref().is_none_or(|o| o.size != shot.size) {
            self.out = Some(Out {
                size: shot.size,
                texture: gpu.device.create_texture(&wgpu::TextureDescriptor {
                    label: Some("live"),
                    size: wgpu::Extent3d { width: wide, height: high, depth_or_array_layers: 1 },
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
                buffer: gpu.device.create_buffer(&wgpu::BufferDescriptor {
                    label: Some("live"),
                    size: u64::from(line) * u64::from(high),
                    usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
                    mapped_at_creation: false,
                }),
            });
        }
        let Some(out) = &self.out else { return Ok(false) };
        let view = out.texture.create_view(&Default::default());
        self.engine.paint(source, &self.look, &shot, &view, wgpu::TextureFormat::Rgba8Unorm)?;
        (into.wide, into.high) = (wide, high);
        into.rgba.clear();
        gpu.read(&out.texture, &out.buffer, line, (wide * 4, high), |row| into.rgba.extend_from_slice(row))?;
        Ok(true)
    }
}

/// A small copy of what the camera sees, for measuring its curve against a RAW photo.
impl Live {
    /// The brightness of the whole feed without any look, `longest` pixels large: how wide it is, and a byte for each pixel.
    pub fn grey(&mut self, source: &Source, longest: u32) -> Result<(u32, Vec<u8>), EngineError> {
        let plain = Look::with(self.gpu(), &yfcm_core::Params::default(), &yfcm_core::Table::plain(2), 0.0);
        let (w, h) = source.size;
        let k = (longest as f32 / w.max(h).max(1) as f32).min(1.0);
        let shot = Shot::new(((w as f32 * k) as u32).max(1), ((h as f32 * k) as u32).max(1), 0);
        let p = self.engine.develop(source, &plain, &shot)?;
        Ok((p.wide, brightness(&p).iter().map(|v| (v * 255.0) as u8).collect()))
    }

    pub fn glance(&mut self, source: &Source) -> Result<Vec<f32>, EngineError> {
        let plain = Look::with(self.gpu(), &yfcm_core::Params::default(), &yfcm_core::Table::plain(2), 0.0);
        let shot = Shot::new(GLANCE.0, GLANCE.1, 0);
        // Without a measured curve, the numbers of the feed come out as they went in.
        let p = self.engine.develop(&source.clone().with_curve(None), &plain, &shot)?;
        Ok(brightness(&p))
    }
}

pub const GLANCE: (u32, u32) = (120, 90);

pub(crate) fn brightness(p: &crate::Picture) -> Vec<f32> {
    (0..p.wide * p.high)
        .map(|i| {
            let [r, g, b] = p.at(i % p.wide, i / p.wide);
            r * 0.2126 + g * 0.7152 + b * 0.0722
        })
        .collect()
}
