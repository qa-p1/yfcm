//! One frame of a cut film: one piece or two that go over into each other, each with its look and its place.
use std::sync::Arc;

use yfcm_core::{
    cut::JoinKind,
    parts::{Crop, Moved},
};

use crate::{Engine, EngineError, Frame, Gpu, Look, Negative, Shot, Source, StageSettings, View, reel::Stage};

const EIGHT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8Unorm;
/// The longer side of the small picture that fills what is around a whole one.
const SMALL: f32 = 96.0;

/// A piece as it goes into a frame.
pub struct Lay<'a> {
    pub source: &'a Source,
    pub look: &'a Look,
    /// Quarters clockwise and mirror that bring the film upright. Those of the person are in `crop`.
    pub quarters: u8,
    pub mirror: bool,
    /// Where the picture is cut out of the upright film.
    pub crop: Crop,
    /// Nothing is cut away. The rest of the frame is a soft copy.
    pub whole: bool,
    pub seed: u32,
    /// Counts up with each picture of the camera.
    pub frame: u32,
    /// What moves in the camera at this moment: the gate, the lamp, the tape.
    pub moved: Option<Moved>,
}
impl Lay<'_> {
    /// The size of the upright film, with what a front lens pressed together pulled apart.
    pub fn upright(&self) -> (f32, f32) {
        let (w, h) = (self.source.size.0 as f32, self.source.size.1 as f32);
        let k = self.look.stretch();
        let (w, h) = if w >= h { (w * k, h) } else { (w, h * k) };
        if self.quarters % 2 == 1 { (h, w) } else { (w, h) }
    }

    fn shot(&self, crop: &Crop, size: (u32, u32)) -> Shot {
        let negative = Negative::new(View::turned(self.quarters, self.mirror), self.upright());
        let (negative, view, _) = negative.with_crop(crop);
        Shot { size, negative, view, seed: self.seed, frame: self.frame, marks: self.frame }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, bytemuck::Pod, bytemuck::Zeroable)]
struct Numbers {
    a: [f32; 4],
    b: [f32; 4],
    kind: f32,
    part: f32,
    seed: f32,
    ratio: f32,
    has_a: f32,
    has_b: f32,
    soft_a: f32,
    soft_b: f32,
}

struct Pass {
    layout: wgpu::BindGroupLayout,
    pipeline: wgpu::RenderPipeline,
    numbers: wgpu::Buffer,
    sampler: wgpu::Sampler,
}

/// One texture for each use, made anew when its size changes.
#[derive(Default)]
struct Kept(Option<wgpu::Texture>);
impl Kept {
    fn of(&mut self, gpu: &Gpu, (wide, high): (u32, u32)) -> wgpu::Texture {
        if let Some(t) = self.0.as_ref().filter(|t| (t.width(), t.height()) == (wide, high)) {
            return t.clone();
        }
        let t = gpu.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("cutting"),
            size: wgpu::Extent3d { width: wide.max(1), height: high.max(1), depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: EIGHT,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT
                | wgpu::TextureUsages::COPY_SRC
                | wgpu::TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
            texture_binding_view_dimension: None,
        });
        self.0 = Some(t.clone());
        t
    }
}

/// Puts the frames of a cut film together.
pub struct Composer {
    engine: Engine,
    pass: Option<Pass>,
    out: Kept,
    pictures: [Kept; 2],
    fills: [Kept; 2],
    nothing: Kept,
    buffer: Option<(u64, wgpu::Buffer)>,
    /// For pieces that were filmed with a camera that shakes.
    stages: [Option<Stage>; 2],
}

struct Laid {
    picture: wgpu::Texture,
    fill: Option<wgpu::Texture>,
    rect: [f32; 4],
}

impl Composer {
    pub fn new(gpu: Arc<Gpu>) -> Self {
        Self {
            engine: Engine::with(gpu),
            pass: None,
            out: Kept::default(),
            pictures: Default::default(),
            fills: Default::default(),
            nothing: Kept::default(),
            buffer: None,
            stages: Default::default(),
        }
    }

    pub fn gpu(&self) -> Arc<Gpu> {
        self.engine.gpu.clone()
    }

    /// Develops a piece in one size, with what moves in its camera.
    fn paint(
        &mut self,
        which: usize,
        lay: &Lay<'_>,
        crop: &Crop,
        size: (u32, u32),
    ) -> Result<wgpu::Texture, EngineError> {
        let gpu = self.gpu();
        let shot = lay.shot(crop, size);
        let Some(m) = lay.moved.as_ref().filter(|m| !m.is_still()) else {
            let picture = self.pictures[which].of(&gpu, size);
            self.engine.paint(lay.source, lay.look, &shot, &picture.create_view(&Default::default()), EIGHT)?;
            return Ok(picture);
        };
        let stage = match self.stages[which].take() {
            Some(s) if s.settings.size == size => s,
            _ => Stage::new(&gpu, StageSettings { size, turned: 0, front: false, reel: Default::default() }),
        };
        let stage = self.stages[which].insert(stage);
        self.engine.paint(lay.source, lay.look, &shot, &stage.look, EIGHT)?;
        stage.act_as(m);
        Ok(stage.finished())
    }

    fn lay(&mut self, which: usize, lay: &Lay<'_>, size: (u32, u32)) -> Result<Laid, EngineError> {
        let gpu = self.gpu();
        if !lay.whole {
            let picture = self.paint(which, lay, &lay.crop, size)?;
            return Ok(Laid { picture, fill: None, rect: [0.0, 0.0, 1.0, 1.0] });
        }
        // All of the film in the middle of the frame.
        let all = Crop { quarters: lay.crop.quarters, mirror: lay.crop.mirror, ..Crop::default() };
        let (w, h) = all.size(lay.upright());
        let (fw, fh) = (size.0 as f32, size.1 as f32);
        let k = (fw / w).min(fh / h);
        let own = (((w * k).round() as u32).clamp(1, size.0), ((h * k).round() as u32).clamp(1, size.1));
        let picture = self.paint(which, lay, &all, own)?;
        let (rw, rh) = (own.0 as f32 / fw, own.1 as f32 / fh);
        let rect = [((1.0 - rw) / 2.0 * fw).floor() / fw, ((1.0 - rh) / 2.0 * fh).floor() / fh, rw, rh];
        if rw > 0.999 && rh > 0.999 {
            return Ok(Laid { picture, fill: None, rect: [0.0, 0.0, 1.0, 1.0] });
        }
        let k = SMALL / fw.max(fh);
        let small = (((fw * k) as u32).max(1), ((fh * k) as u32).max(1));
        let fill = self.fills[which].of(&gpu, small);
        self.engine.paint(
            lay.source,
            lay.look,
            &lay.shot(&lay.crop, small),
            &fill.create_view(&Default::default()),
            EIGHT,
        )?;
        Ok(Laid { picture, fill: Some(fill), rect })
    }

    /// Draws a frame and leaves it on the card. `part` is how far the second has come. Where one of the two is missing the
    /// film comes out of the dark or goes there.
    pub fn draw(
        &mut self,
        size: (u32, u32),
        first: Option<&Lay<'_>>,
        second: Option<&Lay<'_>>,
        (join, part, seed): (JoinKind, f32, u32),
    ) -> Result<wgpu::Texture, EngineError> {
        let gpu = self.gpu();
        let alone = match (first, second) {
            (Some(l), None) | (None, Some(l)) if join == JoinKind::Cut => Some(l),
            (Some(a), Some(b)) if join == JoinKind::Cut => Some(if part < 0.5 { a } else { b }),
            _ => None,
        };
        if let Some(l) = alone.filter(|l| !l.whole) {
            return Ok(self.lay(0, l, size)?.picture);
        }
        let (first, second) = if alone.is_some() { (alone, None) } else { (first, second) };
        let a = first.map(|l| self.lay(0, l, size)).transpose()?;
        let b = second.map(|l| self.lay(1, l, size)).transpose()?;
        let empty = self.nothing.of(&gpu, (1, 1));
        let kind = match join {
            JoinKind::Cut => 0.0,
            JoinKind::Fade => 1.0,
            JoinKind::Dip => 2.0,
            JoinKind::Flash => 3.0,
            JoinKind::Burn => 4.0,
            JoinKind::Holes => 5.0,
            JoinKind::Flare => 6.0,
        };
        let has = |l: &Option<Laid>| f32::from(u8::from(l.is_some()));
        let soft = |l: &Option<Laid>| f32::from(u8::from(l.as_ref().is_some_and(|l| l.fill.is_some())));
        let rect = |l: &Option<Laid>| l.as_ref().map_or([0.0, 0.0, 1.0, 1.0], |l| l.rect);
        let numbers = Numbers {
            a: rect(&a),
            b: rect(&b),
            kind,
            part,
            seed: (seed % 997) as f32 / 997.0,
            ratio: size.0 as f32 / size.1.max(1) as f32,
            has_a: has(&a),
            has_b: has(&b),
            soft_a: soft(&a),
            soft_b: soft(&b),
        };
        let out = self.out.of(&gpu, size);
        let pass = self.pass.get_or_insert_with(|| pass(&gpu));
        gpu.queue.write_buffer(&pass.numbers, 0, bytemuck::bytes_of(&numbers));
        let view = |t: Option<&wgpu::Texture>| t.unwrap_or(&empty).create_view(&Default::default());
        let views = [
            view(a.as_ref().map(|l| &l.picture)),
            view(b.as_ref().map(|l| &l.picture)),
            view(a.as_ref().and_then(|l| l.fill.as_ref())),
            view(b.as_ref().and_then(|l| l.fill.as_ref())),
        ];
        let mut entries = vec![
            wgpu::BindGroupEntry { binding: 0, resource: pass.numbers.as_entire_binding() },
            wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&pass.sampler) },
        ];
        entries.extend(
            (2..)
                .zip(&views)
                .map(|(binding, v)| wgpu::BindGroupEntry { binding, resource: wgpu::BindingResource::TextureView(v) }),
        );
        let group = gpu.device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("join"),
            layout: &pass.layout,
            entries: &entries,
        });
        let mut encoder = gpu.device.create_command_encoder(&Default::default());
        {
            let mut p = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("join"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &out.create_view(&Default::default()),
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations {
                        load: wgpu::LoadOp::Clear(wgpu::Color::BLACK),
                        store: wgpu::StoreOp::Store,
                    },
                })],
                ..Default::default()
            });
            p.set_pipeline(&pass.pipeline);
            p.set_bind_group(0, &group, &[]);
            p.draw(0..3, 0..1);
        }
        gpu.queue.submit([encoder.finish()]);
        Ok(out)
    }

    /// Copies a frame that was drawn into memory.
    pub fn read(&mut self, texture: &wgpu::Texture, into: &mut Frame) -> Result<(), EngineError> {
        let gpu = self.gpu();
        let (wide, high) = (texture.width(), texture.height());
        let line = (wide * 4).next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT);
        let need = u64::from(line) * u64::from(high);
        let buffer = match &self.buffer {
            Some((n, b)) if *n >= need => b.clone(),
            _ => {
                let b = gpu.device.create_buffer(&wgpu::BufferDescriptor {
                    label: Some("cutting"),
                    size: need,
                    usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
                    mapped_at_creation: false,
                });
                self.buffer = Some((need, b.clone()));
                b
            }
        };
        (into.wide, into.high) = (wide, high);
        into.rgba.clear();
        gpu.read(texture, &buffer, line, (wide * 4, high), |row| into.rgba.extend_from_slice(row))
    }
}

fn pass(gpu: &Gpu) -> Pass {
    let shader = gpu.device.create_shader_module(wgpu::include_wgsl!("join.wgsl"));
    let entry =
        |binding, ty| wgpu::BindGroupLayoutEntry { binding, visibility: wgpu::ShaderStages::FRAGMENT, ty, count: None };
    let texture = wgpu::BindingType::Texture {
        sample_type: wgpu::TextureSampleType::Float { filterable: true },
        view_dimension: wgpu::TextureViewDimension::D2,
        multisampled: false,
    };
    let uniform = wgpu::BindingType::Buffer {
        ty: wgpu::BufferBindingType::Uniform,
        has_dynamic_offset: false,
        min_binding_size: None,
    };
    let layout = gpu.device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
        label: Some("join"),
        entries: &[
            entry(0, uniform),
            entry(1, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering)),
            entry(2, texture),
            entry(3, texture),
            entry(4, texture),
            entry(5, texture),
        ],
    });
    let pipeline = gpu.device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
        label: Some("join"),
        layout: Some(&gpu.device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("join"),
            bind_group_layouts: &[Some(&layout)],
            ..Default::default()
        })),
        vertex: wgpu::VertexState {
            module: &shader,
            entry_point: Some("whole"),
            compilation_options: Default::default(),
            buffers: &[],
        },
        primitive: Default::default(),
        depth_stencil: None,
        multisample: Default::default(),
        fragment: Some(wgpu::FragmentState {
            module: &shader,
            entry_point: Some("joined"),
            compilation_options: Default::default(),
            targets: &[Some(EIGHT.into())],
        }),
        multiview_mask: None,
        cache: None,
    });
    Pass {
        layout,
        pipeline,
        numbers: gpu.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("join"),
            size: size_of::<Numbers>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        }),
        sampler: gpu.device.create_sampler(&wgpu::SamplerDescriptor {
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            ..Default::default()
        }),
    }
}
