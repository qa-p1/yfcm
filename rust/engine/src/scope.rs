//! What a photographer measures: histogram, waveform, what is blown and drowned, and the marks on the live picture. All of
//! it is worked out on the graphics card from the light of the camera, before any look.
use std::sync::{Arc, OnceLock};

use wgpu::util::DeviceExt as _;

use crate::{
    Engine, EngineError, Gpu, LiveSettings, Look, Pixels, Shot, Source,
    live::shot_of,
    plan::{LookNumbers, StepNumbers},
    source::film_back,
};

/// Columns and rows of the waveform.
pub const SCOPE_ACROSS: usize = 128;
pub const SCOPE_LEVELS: usize = 64;
const WAVE: usize = 1024;
const SUMS: usize = WAVE + SCOPE_ACROSS * SCOPE_LEVELS;
const ALL: usize = SUMS + 8;
/// Points of the picture that are looked at, along its longer side.
const LOOKS: f32 = 256.0;

/// What is in a frame. All counts are points of the picture.
#[derive(Clone, Debug, Default)]
pub struct Scope {
    /// 256 steps each.
    pub red: Vec<u32>,
    pub green: Vec<u32>,
    pub blue: Vec<u32>,
    pub bright: Vec<u32>,
    /// `SCOPE_LEVELS` rows of `SCOPE_ACROSS`, the darkest first.
    pub wave: Vec<u32>,
    /// Parts of the picture that are white or black for good.
    pub blown: f32,
    pub drowned: f32,
    /// Mean light in the middle, where a grey card is held.
    pub middle: [f32; 3],
}
impl Scope {
    fn read(n: &[u32]) -> Self {
        let row = |i: usize| n[i * 256..(i + 1) * 256].to_vec();
        let s = &n[SUMS..];
        let all = n[..256].iter().sum::<u32>().max(1) as f32;
        Self {
            red: row(0),
            green: row(1),
            blue: row(2),
            bright: row(3),
            wave: n[WAVE..SUMS].to_vec(),
            blown: s[4] as f32 / all,
            drowned: s[5] as f32 / all,
            middle: [0, 1, 2].map(|i| s[i] as f32 / 16384.0 / s[3].max(1) as f32),
        }
    }
}

fn card_counts(gpu: &Gpu) -> bool {
    let can = gpu.adapter.get_downlevel_capabilities().flags;
    can.contains(wgpu::DownlevelFlags::COMPUTE_SHADERS)
}

struct Counter {
    layout: wgpu::BindGroupLayout,
    pipeline: wgpu::ComputePipeline,
    zeros: wgpu::Buffer,
    counted: wgpu::Buffer,
    out: wgpu::Buffer,
}

/// Counts frames.
pub struct Scopes {
    gpu: Arc<Gpu>,
    engine: Engine,
    counter: Option<Counter>,
}

fn shader(gpu: &Gpu) -> wgpu::ShaderModule {
    gpu.device.create_shader_module(wgpu::ShaderModuleDescriptor {
        label: Some("scope"),
        source: wgpu::ShaderSource::Wgsl(concat!(include_str!("yfcm.wgsl"), include_str!("scope.wgsl")).into()),
    })
}

/// Only what reading the light needs: how it lies and how it was mixed.
fn numbers(source: &Source, shot: &Shot) -> LookNumbers {
    let (w, h) = (shot.size.0 as f32, shot.size.1 as f32);
    LookNumbers {
        work: [w, h],
        out: [w, h],
        k: 1.0,
        gain: [1.0; 3],
        kind: source.kind as u32 as f32,
        turn: shot.view.turn,
        move_by: shot.view.move_by,
        feed: source.feed,
        ..bytemuck::Zeroable::zeroed()
    }
}

fn uniform<T: bytemuck::Pod>(gpu: &Gpu, v: &T) -> wgpu::Buffer {
    gpu.device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("scope"),
        contents: bytemuck::bytes_of(v),
        usage: wgpu::BufferUsages::UNIFORM,
    })
}

impl Scopes {
    /// `on_card` can only be switched off, for a test. Old cards count nothing, then the processor does.
    pub fn new(gpu: Arc<Gpu>, on_card: bool) -> Self {
        let counter = (on_card && card_counts(&gpu)).then(|| Counter::new(&gpu));
        Self { engine: Engine::with(gpu.clone()), gpu, counter }
    }

    /// Counts what the live picture shows of a frame, `stretch` for a front lens that pressed it together.
    pub fn measure(&mut self, source: &Source, settings: LiveSettings, stretch: f32) -> Result<Scope, EngineError> {
        let (w, h) = (settings.size.0.max(1) as f32, settings.size.1.max(1) as f32);
        let k = LOOKS / w.max(h);
        let size = (((w * k) as u32).max(8), ((h * k) as u32).max(8));
        let shot = shot_of(&LiveSettings { size, ..settings }, source.size, stretch);
        match &self.counter {
            Some(c) => c.count(&self.gpu, source, &shot),
            None => self.by_processor(source, &shot),
        }
    }

    fn by_processor(&mut self, source: &Source, shot: &Shot) -> Result<Scope, EngineError> {
        let plain = Look::with(&self.gpu, &yfcm_core::Params::default(), &yfcm_core::Table::plain(2), 0.0);
        let p = self.engine.develop(source, &plain, shot)?;
        let Pixels::Eight(px) = &p.pixels else { return Err(EngineError::Lost("no pixels".into())) };
        let mut n = vec![0u32; ALL];
        for (i, c) in px.as_chunks::<4>().0.iter().enumerate() {
            let (x, y) = (i % p.wide as usize, i / p.wide as usize);
            let v = [c[0], c[1], c[2]].map(|v| f32::from(v) / 255.0);
            let bright = v[0] * 0.2126 + v[1] * 0.7152 + v[2] * 0.0722;
            (0..3).for_each(|k| n[k * 256 + c[k] as usize] += 1);
            n[768 + (bright * 255.0 + 0.5) as usize] += 1;
            let row = ((bright * SCOPE_LEVELS as f32) as usize).min(SCOPE_LEVELS - 1);
            n[WAVE + row * SCOPE_ACROSS + x * SCOPE_ACROSS / p.wide as usize] += 1;
            let most = v[0].max(v[1]).max(v[2]);
            n[SUMS + 4] += u32::from(most >= 0.988);
            n[SUMS + 5] += u32::from(most <= 0.012);
            let away = |at: usize, of: u32| ((at as f32 + 0.5) / of as f32 - 0.5).abs();
            if away(x, p.wide) < 0.08 && away(y, p.high) < 0.08 {
                (0..3).for_each(|k| n[SUMS + k] += (film_back(v[k]).min(8.0) * 16384.0) as u32);
                n[SUMS + 3] += 1;
            }
        }
        Ok(Scope::read(&n))
    }
}

impl Counter {
    fn new(gpu: &Gpu) -> Self {
        let d = &gpu.device;
        let seen = wgpu::ShaderStages::COMPUTE;
        let entry = |binding, ty| wgpu::BindGroupLayoutEntry { binding, visibility: seen, ty, count: None };
        let buffer = |ty| wgpu::BindingType::Buffer { ty, has_dynamic_offset: false, min_binding_size: None };
        let texture = wgpu::BindingType::Texture {
            sample_type: wgpu::TextureSampleType::Float { filterable: true },
            view_dimension: wgpu::TextureViewDimension::D2,
            multisampled: false,
        };
        let layout = d.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("scope"),
            entries: &[
                entry(0, buffer(wgpu::BufferBindingType::Uniform)),
                entry(2, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering)),
                entry(4, texture),
                entry(5, texture),
                entry(6, texture),
            ],
        });
        let counts = d.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("counts"),
            entries: &[entry(0, buffer(wgpu::BufferBindingType::Storage { read_only: false }))],
        });
        let pipeline = d.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
            label: Some("measured"),
            layout: Some(&d.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
                label: Some("scope"),
                bind_group_layouts: &[Some(&layout), Some(&counts)],
                ..Default::default()
            })),
            module: &shader(gpu),
            entry_point: Some("measured"),
            compilation_options: Default::default(),
            cache: None,
        });
        let make = |usage| {
            d.create_buffer(&wgpu::BufferDescriptor {
                label: Some("counts"),
                size: (ALL * 4) as u64,
                usage,
                mapped_at_creation: false,
            })
        };
        use wgpu::BufferUsages as U;
        Self {
            layout,
            pipeline,
            zeros: make(U::COPY_SRC),
            counted: make(U::STORAGE | U::COPY_SRC | U::COPY_DST),
            out: make(U::MAP_READ | U::COPY_DST),
        }
    }

    fn count(&self, gpu: &Gpu, source: &Source, shot: &Shot) -> Result<Scope, EngineError> {
        let lost = |e: &dyn std::fmt::Display| EngineError::Lost(e.to_string());
        let view = |binding, v| wgpu::BindGroupEntry { binding, resource: wgpu::BindingResource::TextureView(v) };
        let look = uniform(gpu, &numbers(source, shot));
        let light = gpu.device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: None,
            layout: &self.layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: look.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(&gpu.smooth) },
                view(4, &source.first),
                view(5, source.second.as_ref().unwrap_or(&gpu.nothing)),
                view(6, source.curve.as_ref().unwrap_or(&gpu.nothing)),
            ],
        });
        let counts = gpu.device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: None,
            layout: &self.pipeline.get_bind_group_layout(1),
            entries: &[wgpu::BindGroupEntry { binding: 0, resource: self.counted.as_entire_binding() }],
        });
        let mut e = gpu.device.create_command_encoder(&Default::default());
        let size = (ALL * 4) as u64;
        e.copy_buffer_to_buffer(&self.zeros, 0, &self.counted, 0, size);
        {
            let mut p = e.begin_compute_pass(&Default::default());
            p.set_pipeline(&self.pipeline);
            p.set_bind_group(0, &light, &[]);
            p.set_bind_group(1, &counts, &[]);
            p.dispatch_workgroups(shot.size.0.div_ceil(8), shot.size.1.div_ceil(8), 1);
        }
        e.copy_buffer_to_buffer(&self.counted, 0, &self.out, 0, size);
        gpu.queue.submit([e.finish()]);
        let slice = self.out.slice(..);
        let (tell, told) = std::sync::mpsc::channel();
        slice.map_async(wgpu::MapMode::Read, move |r| {
            let _ = tell.send(r);
        });
        gpu.device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| lost(&e))?;
        told.recv().map_err(|e| lost(&e))?.map_err(|e| lost(&e))?;
        let scope = {
            let seen = slice.get_mapped_range().map_err(|e| lost(&e))?;
            Scope::read(bytemuck::cast_slice(&seen))
        };
        self.out.unmap();
        Ok(scope)
    }
}

// ---- marks ----

/// A round piece of the live picture, larger. Places are 0 to 1 in the picture.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Loupe {
    /// What it shows, and where it stands.
    pub of: [f32; 2],
    pub at: [f32; 2],
    /// Half its size in parts of the width.
    pub round: f32,
    pub times: f32,
}

/// What lies on the live picture for the person who sets the light by hand. It is never in a photo.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Marks {
    /// Stripes on what is white for good, and on what is black for good.
    pub blown: bool,
    pub drowned: bool,
    /// The whole picture in steps of light.
    pub bands: bool,
    /// Colour on what is sharp: 0 none, 1 red, 2 yellow, 3 green, 4 blue, 5 white.
    pub edges: u8,
    /// How little is enough, 0 to 1.
    pub fine: f32,
    pub loupe: Option<Loupe>,
}
impl Marks {
    pub fn any(&self) -> bool {
        self.blown || self.drowned || self.bands || self.edges > 0 || self.loupe.is_some()
    }
}

/// Draws the marks over a finished picture.
#[derive(Default)]
pub struct Marker {
    made: Vec<(wgpu::TextureFormat, wgpu::RenderPipeline)>,
    shader: OnceLock<wgpu::ShaderModule>,
}

impl Marker {
    fn pipeline(&mut self, gpu: &Gpu, format: wgpu::TextureFormat) -> wgpu::RenderPipeline {
        if let Some((_, p)) = self.made.iter().find(|(f, _)| *f == format) {
            return p.clone();
        }
        let shader = self.shader.get_or_init(|| shader(gpu));
        let layout = gpu.device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("marks"),
            bind_group_layouts: &[Some(&gpu.layout)],
            ..Default::default()
        });
        let p = gpu.device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("marks"),
            layout: Some(&layout),
            vertex: wgpu::VertexState {
                module: shader,
                entry_point: Some("whole"),
                compilation_options: Default::default(),
                buffers: &[],
            },
            primitive: Default::default(),
            depth_stencil: None,
            multisample: Default::default(),
            fragment: Some(wgpu::FragmentState {
                module: shader,
                entry_point: Some("all_marks"),
                compilation_options: Default::default(),
                targets: &[Some(wgpu::ColorTargetState {
                    format,
                    blend: Some(wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING),
                    write_mask: wgpu::ColorWrites::ALL,
                })],
            }),
            multiview_mask: None,
            cache: None,
        });
        self.made.push((format, p.clone()));
        p
    }

    pub(crate) fn draw(
        &mut self,
        gpu: &Gpu,
        look: &Look,
        source: &Source,
        shot: &Shot,
        m: &Marks,
        (target, format): (&wgpu::TextureView, wgpu::TextureFormat),
    ) {
        let on = |b: bool| f32::from(u8::from(b));
        let l = m.loupe.unwrap_or(Loupe { of: [0.0; 2], at: [0.0; 2], round: 0.0, times: 1.0 });
        let step = StepNumbers {
            from0: [on(m.blown), on(m.drowned), on(m.bands), f32::from(m.edges)],
            from1: [l.of[0], l.of[1], l.at[0], l.at[1]],
            dir: [l.round * shot.size.0 as f32, l.times.max(1.0)],
            sigma: 0.16 - 0.12 * m.fine.clamp(0.0, 1.0),
            ..Default::default()
        };
        let (a, b) = (uniform(gpu, &numbers(source, shot)), uniform(gpu, &step));
        let slot = |buffer, size: usize| {
            wgpu::BindingResource::Buffer(wgpu::BufferBinding {
                buffer,
                offset: 0,
                size: wgpu::BufferSize::new(size as u64),
            })
        };
        let entry = |binding, resource| wgpu::BindGroupEntry { binding, resource };
        let mut entries = vec![
            entry(0, slot(&a, size_of::<LookNumbers>())),
            entry(1, slot(&b, size_of::<StepNumbers>())),
            entry(2, wgpu::BindingResource::Sampler(&gpu.smooth)),
            entry(3, wgpu::BindingResource::Sampler(&gpu.around)),
            entry(4, wgpu::BindingResource::TextureView(&source.first)),
            entry(5, wgpu::BindingResource::TextureView(source.second.as_ref().unwrap_or(&gpu.nothing))),
            entry(6, wgpu::BindingResource::TextureView(source.curve.as_ref().unwrap_or(&gpu.nothing))),
            entry(10, wgpu::BindingResource::TextureView(&look.table)),
            entry(11, gpu.no_extras.as_entire_binding()),
            entry(15, gpu.no_edit.as_entire_binding()),
        ];
        entries.extend([7, 8, 9, 12, 13, 14].map(|n| entry(n, wgpu::BindingResource::TextureView(&gpu.nothing))));
        let group = gpu.device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: None,
            layout: &gpu.layout,
            entries: &entries,
        });
        let pipeline = self.pipeline(gpu, format);
        let mut e = gpu.device.create_command_encoder(&Default::default());
        {
            let mut p = e.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("marks"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: target,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations { load: wgpu::LoadOp::Load, store: wgpu::StoreOp::Store },
                })],
                ..Default::default()
            });
            p.set_pipeline(&pipeline);
            p.set_bind_group(0, &group, &[0, 0]);
            p.draw(0..3, 0..1);
        }
        gpu.queue.submit([e.finish()]);
    }
}
