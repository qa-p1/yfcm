use std::{sync::Arc, time::Duration};

use crate::{
    Beside, Engine, EngineError, Gpu, Look, Marker, Marks, Negative, Picture, Shot, Source, View, gpu::Pass,
    join::Under,
};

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

/// What a frame of `size` shows with these settings. A front lens that pressed the picture together did it along the long
/// side of the sensor, by `k`.
pub(crate) fn shot_of(s: &LiveSettings, size: (u32, u32), k: f32) -> Shot {
    let turned = View::turned(s.quarters, s.mirror);
    let (w, h) = (size.0 as f32, size.1 as f32);
    let (w, h) = if w >= h { (w * k, h) } else { (w, h * k) };
    let upright = if s.quarters % 2 == 1 { (h, w) } else { (w, h) };
    let shape = View::middle(upright, s.size.0 as f32 / s.size.1 as f32);
    let (part, off) = (1.0 / s.zoom.max(1.0), 0.5 - 0.5 / s.zoom.max(1.0));
    Shot {
        size: s.size,
        negative: Negative::new(turned, upright),
        view: turned.of(shape).of(View::part(off, off, part, part)),
        ..Shot::new(1, 1, s.seed)
    }
}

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
    leaves: Option<Leaves>,
    /// Another look on the right of a line, for comparing.
    beside: Option<(Look, f32)>,
    /// What a photographer wants to see on top of it.
    marks: Option<(Marks, Marker)>,
}

/// How a new look comes over the live picture.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Way {
    /// From the right edge to the left one, as when one goes on to the next.
    ToLeft,
    ToRight,
    /// Everywhere at once, for people who asked for calm.
    Fade,
}

/// The look that was there before, while the new one runs over it.
struct Leaves {
    look: Look,
    way: Way,
    long: Duration,
    /// Set with the first frame, so that a slow start leaves nothing out.
    since: Option<Duration>,
}
impl Leaves {
    /// 0 to 1, quick at first and slow at the end.
    fn part(&mut self, at: Duration) -> f32 {
        let since = *self.since.get_or_insert(at);
        let t = at.saturating_sub(since).as_secs_f32() / self.long.as_secs_f32().max(1e-3);
        1.0 - (1.0 - t.clamp(0.0, 1.0)).powi(3)
    }
}

struct Out {
    size: (u32, u32),
    texture: wgpu::Texture,
    buffer: wgpu::Buffer,
}

impl Live {
    pub fn new(gpu: Arc<Gpu>, look: Look, settings: LiveSettings) -> Self {
        Self {
            engine: Engine::with(gpu),
            look,
            settings,
            last: None,
            out: None,
            leaves: None,
            beside: None,
            marks: None,
        }
    }

    pub fn gpu(&self) -> &Arc<Gpu> {
        &self.engine.gpu
    }

    pub fn set_look(&mut self, look: Look) {
        let under = self.look.under.take();
        self.look = look;
        self.look.under = under;
        self.last = None;
    }

    pub fn look(&self) -> &Look {
        &self.look
    }

    /// Shows the next exposure on top of others, or alone. It stays when the camera is changed.
    pub fn set_under(&mut self, under: Option<Under>) {
        let gpu = self.engine.gpu.clone();
        self.look = self.look.clone().with_under(&gpu, under);
    }

    /// Lets a new look run over the one that is there. It costs a second look for this moment and nothing afterwards.
    pub fn run_look(&mut self, look: Look, way: Way, long: Duration) {
        let _ = self.gpu().warm(&[Pass::Beside]);
        let look = std::mem::replace(&mut self.look, look);
        // The exposures below stay when the camera is changed.
        self.look.under = look.under.clone();
        self.leaves = Some(Leaves { look, way, long, since: None });
        self.last = None;
    }

    /// Shows another look on the right of a line at `at`, 0 to 1 across. The own look stays on its left.
    pub fn compare(&mut self, other: Option<(Look, f32)>) {
        if other.is_some() {
            let _ = self.gpu().warm(&[Pass::Beside]);
        }
        self.beside = other;
        self.last = None;
    }

    /// Shows stripes, colours of sharpness or of light, and a loupe on top of the live picture, or none of it.
    pub fn set_marks(&mut self, marks: Option<Marks>) {
        self.marks = marks.filter(Marks::any).map(|m| (m, self.marks.take().map(|(_, d)| d).unwrap_or_default()));
        self.last = None;
    }

    /// Moves the line. Nothing when there is none.
    pub fn move_line(&mut self, to: f32) {
        if let Some((_, at)) = &mut self.beside {
            *at = to;
        }
    }

    fn paint(
        &mut self,
        source: &Source,
        shot: &Shot,
        at: Duration,
        target: &wgpu::TextureView,
        format: wgpu::TextureFormat,
    ) -> Result<(), EngineError> {
        self.paint_plain(source, shot, at, target, format)?;
        if let Some((m, marker)) = &mut self.marks {
            marker.draw(&self.engine.gpu, &self.look, source, shot, m, (target, format));
        }
        Ok(())
    }

    fn paint_plain(
        &mut self,
        source: &Source,
        shot: &Shot,
        at: Duration,
        target: &wgpu::TextureView,
        format: wgpu::TextureFormat,
    ) -> Result<(), EngineError> {
        const SOFT: f32 = 0.16;
        if let Some((other, line)) = &self.beside {
            let how = Beside::Line { at: *line, soft: 0.0 };
            self.engine.paint_beside(source, (&self.look, other), how, shot, target, format)?;
            return Ok(());
        }
        if let Some(l) = &mut self.leaves {
            let part = l.part(at);
            if part < 1.0 {
                let line = |p: f32| Beside::Line { at: p * (1.0 + SOFT) - SOFT / 2.0, soft: SOFT };
                let (looks, how) = match l.way {
                    Way::ToLeft => ((&l.look, &self.look), line(1.0 - part)),
                    Way::ToRight => ((&self.look, &l.look), line(part)),
                    Way::Fade => ((&l.look, &self.look), Beside::Mix(part)),
                };
                self.engine.paint_beside(source, looks, how, shot, target, format)?;
                return Ok(());
            }
            self.leaves = None;
        }
        self.engine.paint(source, &self.look, shot, target, format)?;
        Ok(())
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
        Some(Shot {
            frame: frame as u32,
            marks: if s.film { frame as u32 } else { 0 },
            ..shot_of(&s, source.size, self.look.stretch())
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
        self.paint(source, &shot, at, target, format)?;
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
        let Some(view) = self.out.as_ref().map(|o| o.texture.create_view(&Default::default())) else {
            return Ok(false);
        };
        self.paint(source, &shot, at, &view, wgpu::TextureFormat::Rgba8Unorm)?;
        let Some(out) = &self.out else { return Ok(false) };
        (into.wide, into.high) = (wide, high);
        into.rgba.clear();
        gpu.read(&out.texture, &out.buffer, line, (wide * 4, high), |row| into.rgba.extend_from_slice(row))?;
        Ok(true)
    }
}

impl Live {
    /// What the camera sees now without any look, as a photo of the phone would show it. `longest` is its longer side.
    pub fn still(&mut self, source: &Source, longest: u32) -> Result<Picture, EngineError> {
        let plain = Look::with(self.gpu(), &yfcm_core::Params::default(), &yfcm_core::Table::plain(2), 0.0);
        self.held(source, longest, &plain)
    }

    /// The same with the look, small, for the screen of another device.
    pub fn glimpse(&mut self, source: &Source, longest: u32) -> Result<Picture, EngineError> {
        let look = self.look.clone();
        self.held(source, longest, &look)
    }

    fn held(&mut self, source: &Source, longest: u32, look: &Look) -> Result<Picture, EngineError> {
        let settings = self.settings;
        let (w, h) = (settings.size.0.max(1) as f32, settings.size.1.max(1) as f32);
        let k = longest as f32 / w.max(h);
        self.settings.size = (((w * k).round() as u32).max(1), ((h * k).round() as u32).max(1));
        let last = self.last.take();
        let shot = self.shot(source, Duration::ZERO);
        (self.settings, self.last) = (settings, last);
        let shot = shot.ok_or_else(|| EngineError::Lost("no frame".into()))?;
        self.engine.develop(source, look, &shot)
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
