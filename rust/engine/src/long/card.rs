//! The part of long light that runs on the graphics card.
use std::sync::Arc;

use half::f16;

use super::align::Mat;
use crate::{
    EngineError, Gpu,
    gpu::{LIGHT, extra_buffer},
    join::Grey,
};

/// `struct Go` of the shader file.
#[repr(C)]
#[derive(Clone, Copy, Debug, bytemuck::Pod, bytemuck::Zeroable)]
pub(super) struct Go {
    way: [[f32; 4]; 3],
    size: [f32; 2],
    pub much: f32,
    moved: f32,
    pub a: [f32; 4],
    pub b: [f32; 4],
}
impl Go {
    pub fn new(size: (u32, u32)) -> Self {
        Self {
            way: [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0]],
            size: [size.0 as f32, size.1 as f32],
            much: 1.0,
            moved: 0.0,
            a: [0.0; 4],
            b: [1.0; 4],
        }
    }
    pub fn turned(&mut self, to: &Mat, moved: bool) {
        self.way = to.map(|r| [r[0], r[1], r[2], 0.0]);
        self.moved = f32::from(u8::from(moved));
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Step {
    Mean,
    Lights,
    Empty,
    ShowMean,
    ShowEmpty,
    ShowLights,
    Grey,
    Edges,
    Wide,
    Fuse,
    Copy,
}
impl Step {
    const ALL: [(Self, &'static str); 11] = [
        (Self::Mean, "mean_"),
        (Self::Lights, "lights"),
        (Self::Empty, "empty"),
        (Self::ShowMean, "show_mean"),
        (Self::ShowEmpty, "show_empty"),
        (Self::ShowLights, "show_lights"),
        (Self::Grey, "grey"),
        (Self::Edges, "edges"),
        (Self::Wide, "wide"),
        (Self::Fuse, "fuse"),
        (Self::Copy, "copy"),
    ];
}

pub(super) struct Tex {
    pub texture: wgpu::Texture,
    pub view: wgpu::TextureView,
}

/// What was added up so far. Each round reads one side and writes the other.
pub(super) struct Pile {
    a: [Tex; 2],
    b: Option<[Tex; 2]>,
    side: usize,
    empty: bool,
}
impl Pile {
    pub fn new(card: &Card, size: (u32, u32), two: bool) -> Self {
        let deep = if card.deep { wgpu::TextureFormat::Rgba32Float } else { LIGHT };
        let pair = |f| [card.texture(size, f), card.texture(size, f)];
        Self { a: pair(deep), b: two.then(|| pair(LIGHT)), side: 0, empty: true }
    }
    /// The next frame is the first one again.
    pub fn clear(&mut self) {
        self.empty = true;
    }
}

/// Pipelines for long light. Made once for each card.
pub(crate) struct Card {
    device: wgpu::Device,
    queue: wgpu::Queue,
    gpu: std::sync::Weak<Gpu>,
    layout: wgpu::BindGroupLayout,
    smooth: wgpu::Sampler,
    nothing: wgpu::TextureView,
    made: Vec<(Step, bool, wgpu::RenderPipeline)>,
    /// The card can draw into 32 bits.
    pub deep: bool,
}

const SMALL: wgpu::TextureFormat = wgpu::TextureFormat::R16Float;

impl Card {
    pub(super) fn of(gpu: &Arc<Gpu>) -> Result<Arc<Self>, EngineError> {
        Ok(gpu.long.get_or_init(|| Arc::new(Self::new(gpu))).clone())
    }

    fn new(gpu: &Arc<Gpu>) -> Self {
        let device = &gpu.device;
        let seen = wgpu::ShaderStages::FRAGMENT;
        let entry = |binding, ty| wgpu::BindGroupLayoutEntry { binding, visibility: seen, ty, count: None };
        let texture = |filterable| wgpu::BindingType::Texture {
            sample_type: wgpu::TextureSampleType::Float { filterable },
            view_dimension: wgpu::TextureViewDimension::D2,
            multisampled: false,
        };
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("long"),
            entries: &[
                entry(
                    0,
                    wgpu::BindingType::Buffer {
                        ty: wgpu::BufferBindingType::Uniform,
                        has_dynamic_offset: false,
                        min_binding_size: None,
                    },
                ),
                entry(1, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering)),
                entry(2, texture(true)),
                // Numbers with 32 bits cannot be mixed by the card.
                entry(3, texture(false)),
                entry(4, texture(true)),
                entry(5, texture(true)),
            ],
        });
        let deep = gpu
            .adapter
            .get_texture_format_features(wgpu::TextureFormat::Rgba32Float)
            .allowed_usages
            .contains(wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING);
        let shader = device.create_shader_module(wgpu::include_wgsl!("long.wgsl"));
        let pipes = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("long"),
            bind_group_layouts: &[Some(&layout)],
            ..Default::default()
        });
        let sum = if deep { wgpu::TextureFormat::Rgba32Float } else { LIGHT };
        let mut made = Vec::new();
        for (step, name) in Step::ALL {
            let both: &[(bool, &[Option<wgpu::ColorTargetState>])] = match step {
                Step::Mean => &[(false, &[Some(sum.into())])],
                Step::Lights | Step::Empty => &[(true, &[Some(sum.into()), Some(LIGHT.into())])],
                Step::Grey => &[(false, &[Some(SMALL.into())])],
                _ => &[(false, &[Some(LIGHT.into())])],
            };
            for (two, targets) in both {
                let p = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                    label: Some(name),
                    layout: Some(&pipes),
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
                        entry_point: Some(name),
                        compilation_options: Default::default(),
                        targets,
                    }),
                    multiview_mask: None,
                    cache: None,
                });
                made.push((step, *two, p));
            }
        }
        Self {
            device: device.clone(),
            queue: gpu.queue.clone(),
            gpu: Arc::downgrade(gpu),
            layout,
            smooth: gpu.smooth.clone(),
            nothing: gpu.nothing.clone(),
            made,
            deep,
        }
    }

    pub(super) fn texture(&self, size: (u32, u32), format: wgpu::TextureFormat) -> Tex {
        let texture = self.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("long"),
            size: wgpu::Extent3d { width: size.0.max(1), height: size.1.max(1), depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT
                | wgpu::TextureUsages::TEXTURE_BINDING
                | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
            texture_binding_view_dimension: None,
        });
        let view = texture.create_view(&Default::default());
        Tex { texture, view }
    }

    pub(super) fn half(&self, size: (u32, u32)) -> Tex {
        self.texture(size, LIGHT)
    }

    fn draw(&self, step: Step, into: &[&wgpu::TextureView], from: [Option<&wgpu::TextureView>; 4], go: &Go) {
        let numbers = extra_buffer(&self.device, go);
        let texture = |i: usize| wgpu::BindGroupEntry {
            binding: 2 + i as u32,
            resource: wgpu::BindingResource::TextureView(from[i].unwrap_or(&self.nothing)),
        };
        let group = self.device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: None,
            layout: &self.layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: numbers.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.smooth) },
                texture(0),
                texture(1),
                texture(2),
                texture(3),
            ],
        });
        let two = into.len() == 2;
        let Some((.., pipeline)) = self.made.iter().find(|(s, t, _)| *s == step && *t == two) else { return };
        let mut encoder = self.device.create_command_encoder(&Default::default());
        {
            let targets: Vec<_> = into
                .iter()
                .map(|view| {
                    Some(wgpu::RenderPassColorAttachment {
                        view,
                        depth_slice: None,
                        resolve_target: None,
                        ops: wgpu::Operations {
                            load: wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT),
                            store: wgpu::StoreOp::Store,
                        },
                    })
                })
                .collect();
            let mut p = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: None,
                color_attachments: &targets,
                ..Default::default()
            });
            p.set_pipeline(pipeline);
            p.set_bind_group(0, &group, &[]);
            p.draw(0..3, 0..1);
        }
        self.queue.submit([encoder.finish()]);
    }

    /// Adds a frame.
    pub(super) fn gather(&self, step: Step, light: &Tex, pile: &mut Pile, go: &Go) {
        let (old, new) = (pile.side, 1 - pile.side);
        // Before the first one the texture of nothing stands there, one pixel of zeros, and outside of it are zeros too.
        let a = (!pile.empty).then_some(&pile.a[old].view);
        let b = pile.b.as_ref().filter(|_| !pile.empty).map(|b| &b[old].view);
        let mut into = vec![&pile.a[new].view];
        into.extend(pile.b.as_ref().map(|b| &b[new].view));
        self.draw(step, &into, [Some(&light.view), a, b, None], go);
        pile.side = new;
        pile.empty = false;
    }

    /// What was joined, as light.
    pub(super) fn resolve(&self, step: Step, pile: &Pile, go: &Go) -> Tex {
        let a = &pile.a[pile.side];
        let out = self.half((a.texture.width(), a.texture.height()));
        let b = pile.b.as_ref().map(|b| &b[pile.side].view);
        self.draw(step, &[&out.view], [None, Some(&a.view), b, None], go);
        out
    }

    pub(super) fn copy(&self, from: &Tex, to: &Tex, brighter: f32) {
        let mut go = Go::new((to.texture.width(), to.texture.height()));
        go.b[0] = brighter;
        self.draw(Step::Copy, &[&to.view], [Some(&from.view), None, None, None], &go);
    }

    /// The sky out of one picture and the ground out of the other.
    pub(super) fn fuse(&self, sky: &Tex, still: &Tex) -> Tex {
        let size = (sky.texture.width(), sky.texture.height());
        let small = ((size.0 / 4).max(1), (size.1 / 4).max(1));
        let mut go = Go::new(size);
        go.a = [size.0 as f32 / small.0 as f32, size.1 as f32 / small.1 as f32, 0.0, 0.0];
        let (one, two) = (self.half(small), self.half(small));
        self.draw(Step::Edges, &[&one.view], [Some(&sky.view), None, None, Some(&still.view)], &go);
        // Twice there and back, about a fiftieth of the picture wide.
        let far = small.0.max(small.1) as f32 / 400.0;
        for (from, to, dir) in [
            (&one, &two, [far, 0.0]),
            (&two, &one, [0.0, far]),
            (&one, &two, [far * 1.6, 0.0]),
            (&two, &one, [0.0, far * 1.6]),
        ] {
            go.a = [dir[0], dir[1], 0.0, 0.0];
            self.draw(Step::Wide, &[&to.view], [Some(&from.view), None, None, None], &go);
        }
        let out = self.half(size);
        self.draw(Step::Fuse, &[&out.view], [Some(&sky.view), None, Some(&one.view), Some(&still.view)], &go);
        out
    }

    /// A small grey copy, as an eye sees it.
    pub(super) fn grey(&self, of: &Tex, size: (u32, u32)) -> Result<Grey, EngineError> {
        let t = self.texture(size, SMALL);
        let mut go = Go::new(size);
        let from = (of.texture.width() as f32, of.texture.height() as f32);
        go.a = [from.0 / size.0 as f32, from.1 / size.1 as f32, 0.0, 0.0];
        self.draw(Step::Grey, &[&t.view], [Some(&of.view), None, None, None], &go);
        let mut v = Vec::with_capacity((size.0 * size.1) as usize);
        self.rows(&t, 2, |row| v.extend(row.as_chunks::<2>().0.iter().map(|b| f16::from_le_bytes(*b).to_f32())))?;
        Ok(Grey::new(size.0 as usize, size.1 as usize, v))
    }

    pub(super) fn read(&self, t: &Tex) -> Result<Vec<f16>, EngineError> {
        let mut out = Vec::with_capacity(t.texture.width() as usize * t.texture.height() as usize * 4);
        self.rows(t, 8, |row| out.extend(row.as_chunks::<2>().0.iter().map(|b| f16::from_le_bytes(*b))))?;
        Ok(out)
    }

    fn rows(&self, t: &Tex, each: u32, row: impl FnMut(&[u8])) -> Result<(), EngineError> {
        let gpu = self.gpu.upgrade().ok_or_else(|| EngineError::Lost("the card is gone".into()))?;
        let (wide, high) = (t.texture.width(), t.texture.height());
        let line = (wide * each).next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT);
        let buffer = self.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("long"),
            size: u64::from(line) * u64::from(high),
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
            mapped_at_creation: false,
        });
        gpu.read(&t.texture, &buffer, line, (wide * each, high), row)
    }
}
