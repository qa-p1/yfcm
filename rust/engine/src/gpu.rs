use std::{
    fmt,
    sync::{Arc, Mutex, OnceLock},
};

use wgpu::util::DeviceExt as _;

use crate::{edit::EditNumbers, extras::ExtraNumbers};

/// Why there is no picture. The app turns each into a plain sentence.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum EngineError {
    /// No graphics card, or none that can draw into 16 bit floats.
    NoCard(String),
    /// The card stopped working, or a driver refused a step.
    Lost(String),
    /// A size of nothing, or data that does not fit its size.
    Size(String),
}
impl fmt::Display for EngineError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let (Self::NoCard(s) | Self::Lost(s) | Self::Size(s)) = self;
        f.write_str(s)
    }
}
impl std::error::Error for EngineError {}

/// Light is kept in this until the last step.
pub(crate) const LIGHT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;
pub(crate) const NOISE: u32 = 512;

/// The passes, by the names they have in the shader file.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(crate) enum Pass {
    Scene,
    Blur,
    Small,
    Develop,
    Sensor,
    AsLab,
    Finish,
    // The passes of `extras.wgsl`. They are made ready when a recipe asks for them.
    SceneGlass,
    BlurredFar,
    Sparks,
    RaysNear,
    RaysFar,
    Ovals,
    Column,
    Veil,
    GlassOver,
    Faults,
    Worn,
    /// Two pictures side by side, or one that runs over the other. Made ready when it is wanted.
    Beside,
    // The passes of `edit.wgsl`. The first is `SceneGlass` with an edit in it. It serves without glass as well, because
    // it reads the light in one place of its text only and so is ready sooner than `Scene`.
    SceneEdit,
    Glimpse,
    Air,
    GuideIn,
    GuideOut,
    Root,
    Calm,
    Crisp,
    Print,
    Under,
}
impl Pass {
    const ALL: [Self; 7] =
        [Self::Scene, Self::Blur, Self::Small, Self::Develop, Self::Sensor, Self::AsLab, Self::Finish];
    fn is_extra(self) -> bool {
        self as usize >= Self::ALL.len()
    }
    fn is_edit(self) -> bool {
        self as usize >= Self::SceneEdit as usize
    }
    fn name(self) -> &'static str {
        match self {
            Self::Scene => "scene",
            Self::Blur => "blur",
            Self::Small => "small",
            Self::Develop => "develop",
            Self::Sensor => "sensor",
            Self::AsLab => "as_lab",
            Self::Finish => "finish",
            Self::SceneGlass => "scene_glass",
            Self::BlurredFar => "blurred_far",
            Self::Sparks => "sparks",
            Self::RaysNear => "rays_near",
            Self::RaysFar => "rays_far",
            Self::Ovals => "ovals",
            Self::Column => "column",
            Self::Veil => "veil",
            Self::GlassOver => "glass_over",
            Self::Faults => "faults",
            Self::Worn => "worn",
            Self::Beside => "beside",
            Self::SceneEdit => "scene_glass",
            Self::Glimpse => "glimpse",
            Self::Air => "air",
            Self::GuideIn => "guide_in",
            Self::GuideOut => "guide_out",
            Self::Root => "root",
            Self::Calm => "calm",
            Self::Crisp => "crisp",
            Self::Print => "print_",
            Self::Under => "under",
        }
    }
}

/// The graphics card with everything that never changes: pipelines, grain, samplers. Shared by all engines.
pub struct Gpu {
    pub device: wgpu::Device,
    pub queue: wgpu::Queue,
    pub info: wgpu::AdapterInfo,
    /// For the screens of a system that the engine draws into by itself.
    pub instance: wgpu::Instance,
    pub adapter: wgpu::Adapter,
    pub(crate) layout: wgpu::BindGroupLayout,
    pub(crate) smooth: wgpu::Sampler,
    pub(crate) around: wgpu::Sampler,
    pub(crate) noise: wgpu::TextureView,
    pub(crate) nothing: wgpu::TextureView,
    pub(crate) max_side: u32,
    passes: Vec<wgpu::RenderPipeline>,
    shader: wgpu::ShaderModule,
    pipeline_layout: wgpu::PipelineLayout,
    /// Pipelines made on demand: a last pass for each kind of screen, and all of the extras.
    more: Mutex<Vec<Made>>,
    extras: OnceLock<wgpu::ShaderModule>,
    edits: OnceLock<wgpu::ShaderModule>,
    /// Numbers for a look without extras.
    pub(crate) no_extras: wgpu::Buffer,
    pub(crate) no_edit: wgpu::Buffer,
    /// Everything for long light, made when it is wanted.
    pub(crate) long: OnceLock<Arc<crate::long::Card>>,
    pub(crate) deep: crate::deep::Slot,
}
type Made = (Pass, wgpu::TextureFormat, wgpu::RenderPipeline);

impl Gpu {
    pub fn new() -> Result<Arc<Self>, EngineError> {
        let how = wgpu::InstanceDescriptor::new_without_display_handle_from_env;
        let first = Self::with(&wgpu::Instance::new(how()), None);
        if cfg!(target_os = "android") && first.is_err() {
            // Old phones have a Vulkan that lacks something, but a good OpenGL.
            let gl = wgpu::InstanceDescriptor { backends: wgpu::Backends::GL, ..how() };
            return Self::with(&wgpu::Instance::new(gl), None).or(first);
        }
        first
    }

    pub fn with(instance: &wgpu::Instance, surface: Option<&wgpu::Surface<'_>>) -> Result<Arc<Self>, EngineError> {
        let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions {
            power_preference: wgpu::PowerPreference::HighPerformance,
            compatible_surface: surface,
            ..Default::default()
        }))
        .map_err(|e| EngineError::NoCard(e.to_string()))?;
        let can = adapter.get_texture_format_features(LIGHT).allowed_usages;
        if !can.contains(wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING) {
            return Err(EngineError::NoCard("this graphics card cannot draw into 16 bit floats".into()));
        }
        let limits = adapter.limits();
        let max_side = limits.max_texture_dimension_2d;
        let wanted = wgpu::Features::TEXTURE_FORMAT_16BIT_NORM & adapter.features();
        let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
            label: Some("yfcm"),
            required_features: wanted,
            required_limits: wgpu::Limits::downlevel_defaults().using_resolution(limits),
            ..Default::default()
        }))
        .map_err(|e| EngineError::NoCard(e.to_string()))?;
        Ok(Arc::new(Self::ready(device, queue, instance.clone(), adapter, max_side)))
    }

    fn ready(
        device: wgpu::Device,
        queue: wgpu::Queue,
        instance: wgpu::Instance,
        adapter: wgpu::Adapter,
        max_side: u32,
    ) -> Self {
        let seen = wgpu::ShaderStages::FRAGMENT;
        let entry = |binding, ty| wgpu::BindGroupLayoutEntry { binding, visibility: seen, ty, count: None };
        let uniform = || wgpu::BindingType::Buffer {
            ty: wgpu::BufferBindingType::Uniform,
            has_dynamic_offset: true,
            min_binding_size: None,
        };
        let texture = |view_dimension| wgpu::BindingType::Texture {
            sample_type: wgpu::TextureSampleType::Float { filterable: true },
            view_dimension,
            multisampled: false,
        };
        let sampler = || wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering);
        let mut entries = vec![entry(0, uniform()), entry(1, uniform()), entry(2, sampler()), entry(3, sampler())];
        entries.extend((4..=9).map(|n| entry(n, texture(wgpu::TextureViewDimension::D2))));
        entries.push(entry(10, texture(wgpu::TextureViewDimension::D3)));
        entries.extend([11, 15].map(|n| {
            let ty = wgpu::BufferBindingType::Uniform;
            entry(n, wgpu::BindingType::Buffer { ty, has_dynamic_offset: false, min_binding_size: None })
        }));
        entries.extend((12..=14).map(|n| entry(n, texture(wgpu::TextureViewDimension::D2))));
        let layout = device
            .create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor { label: Some("yfcm"), entries: &entries });
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("yfcm"),
            bind_group_layouts: &[Some(&layout)],
            ..Default::default()
        });
        let shader = device.create_shader_module(wgpu::include_wgsl!("yfcm.wgsl"));
        let passes = Pass::ALL.map(|p| pipeline(&device, &pipeline_layout, &shader, p, LIGHT)).into();
        let sampler = |mode| {
            device.create_sampler(&wgpu::SamplerDescriptor {
                address_mode_u: mode,
                address_mode_v: mode,
                address_mode_w: mode,
                mag_filter: wgpu::FilterMode::Linear,
                min_filter: wgpu::FilterMode::Linear,
                ..Default::default()
            })
        };
        let (smooth, around) = (sampler(wgpu::AddressMode::ClampToEdge), sampler(wgpu::AddressMode::Repeat));
        let flat = |label, side, data: &[u8]| {
            let size = wgpu::Extent3d { width: side, height: side, depth_or_array_layers: 1 };
            device
                .create_texture_with_data(
                    &queue,
                    &wgpu::TextureDescriptor {
                        label: Some(label),
                        size,
                        mip_level_count: 1,
                        sample_count: 1,
                        dimension: wgpu::TextureDimension::D2,
                        format: LIGHT,
                        usage: wgpu::TextureUsages::TEXTURE_BINDING,
                        view_formats: &[],
                        texture_binding_view_dimension: None,
                    },
                    wgpu::util::TextureDataOrder::LayerMajor,
                    data,
                )
                .create_view(&wgpu::TextureViewDescriptor::default())
        };
        let noise = flat("noise", NOISE, bytemuck::cast_slice(&grain(NOISE as usize)));
        let nothing = flat("nothing", 1, &[0; 8]);
        let no_extras = extra_buffer(&device, &ExtraNumbers::default());
        let no_edit = extra_buffer::<EditNumbers>(&device, &bytemuck::Zeroable::zeroed());
        Self {
            layout,
            smooth,
            around,
            noise,
            nothing,
            max_side,
            passes,
            shader,
            pipeline_layout,
            info: adapter.get_info(),
            instance,
            adapter,
            more: Default::default(),
            extras: OnceLock::new(),
            edits: OnceLock::new(),
            no_extras,
            no_edit,
            long: OnceLock::new(),
            deep: OnceLock::new(),
            device,
            queue,
        }
    }

    /// Hands out the first `size.1` rows of a texture, each `size.0` bytes long. `line` is the length of a row in `buffer`.
    pub(crate) fn read(
        &self,
        texture: &wgpu::Texture,
        buffer: &wgpu::Buffer,
        line: u32,
        size: (u32, u32),
        mut row: impl FnMut(&[u8]),
    ) -> Result<(), EngineError> {
        let lost = |e: &dyn fmt::Display| EngineError::Lost(e.to_string());
        let mut encoder = self.device.create_command_encoder(&Default::default());
        encoder.copy_texture_to_buffer(
            texture.as_image_copy(),
            wgpu::TexelCopyBufferInfo {
                buffer,
                layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(line), rows_per_image: None },
            },
            wgpu::Extent3d { width: texture.width(), height: size.1, depth_or_array_layers: 1 },
        );
        self.queue.submit([encoder.finish()]);
        let slice = buffer.slice(..u64::from(line) * u64::from(size.1));
        let (tell, told) = std::sync::mpsc::channel();
        slice.map_async(wgpu::MapMode::Read, move |r| {
            let _ = tell.send(r);
        });
        self.device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| lost(&e))?;
        told.recv().map_err(|e| lost(&e))?.map_err(|e| lost(&e))?;
        {
            let seen = slice.get_mapped_range().map_err(|e| lost(&e))?;
            if line == size.0 {
                row(&seen);
            } else {
                seen.chunks(line as usize).for_each(|l| row(&l[..size.0 as usize]));
            }
        }
        buffer.unmap();
        Ok(())
    }

    /// The pipeline of a pass. Only the last one draws into something else than light.
    pub(crate) fn pass(&self, pass: Pass, into: wgpu::TextureFormat) -> Result<wgpu::RenderPipeline, EngineError> {
        if into == LIGHT && !pass.is_extra() {
            return Ok(self.passes[pass as usize].clone());
        }
        let mut made = self.more.lock().map_err(|e| EngineError::Lost(e.to_string()))?;
        if let Some((.., p)) = made.iter().find(|(p, f, _)| (*p, *f) == (pass, into)) {
            return Ok(p.clone());
        }
        let shader = if pass.is_edit() {
            self.edits.get_or_init(|| self.edit_shader())
        } else if pass.is_extra() && pass != Pass::Beside {
            self.extras.get_or_init(|| self.extra_shader())
        } else {
            &self.shader
        };
        let p = pipeline(&self.device, &self.pipeline_layout, shader, pass, into);
        made.push((pass, into, p.clone()));
        Ok(p)
    }

    fn extra_shader(&self) -> wgpu::ShaderModule {
        self.device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("extras"),
            source: wgpu::ShaderSource::Wgsl(concat!(include_str!("yfcm.wgsl"), include_str!("extras.wgsl")).into()),
        })
    }

    /// All three files. `taken`, which every pass takes its light from, is the one of the edit.
    fn edit_shader(&self) -> wgpu::ShaderModule {
        let first = include_str!("yfcm.wgsl").replace("fn taken(", "fn taken_plain(");
        self.device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: Some("edit"),
            source: wgpu::ShaderSource::Wgsl(
                [&first, include_str!("extras.wgsl"), include_str!("edit.wgsl")].concat().into(),
            ),
        })
    }

    /// Makes pipelines ready before the first frame that needs them, for every kind of screen seen so far.
    pub(crate) fn warm(&self, passes: &[Pass]) -> Result<(), EngineError> {
        let mut screens: Vec<_> = match self.more.lock() {
            Ok(made) => made.iter().filter(|(p, f, _)| *p == Pass::Finish && *f != LIGHT).map(|(_, f, _)| *f).collect(),
            Err(e) => return Err(EngineError::Lost(e.to_string())),
        };
        screens.push(LIGHT);
        for pass in passes {
            for into in &screens {
                if *into == LIGHT || matches!(pass, Pass::Faults | Pass::Worn | Pass::Beside) {
                    self.pass(*pass, *into)?;
                }
            }
        }
        Ok(())
    }
}

pub(crate) fn extra_buffer<T: bytemuck::Pod>(device: &wgpu::Device, numbers: &T) -> wgpu::Buffer {
    device.create_buffer_init(&wgpu::util::BufferInitDescriptor {
        label: Some("extras"),
        contents: bytemuck::bytes_of(numbers),
        usage: wgpu::BufferUsages::UNIFORM,
    })
}

fn pipeline(
    device: &wgpu::Device,
    layout: &wgpu::PipelineLayout,
    shader: &wgpu::ShaderModule,
    pass: Pass,
    format: wgpu::TextureFormat,
) -> wgpu::RenderPipeline {
    device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
        label: Some(pass.name()),
        layout: Some(layout),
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
            entry_point: Some(pass.name()),
            compilation_options: Default::default(),
            targets: &[Some(format.into())],
        }),
        multiview_mask: None,
        cache: None,
    })
}

/// Four fields of grain that repeat without a seam. Each has a mean of 0, a spread of 1 and spots of the size
/// `GRAIN_SIZE` of the shader file.
fn grain(side: usize) -> Vec<[half::f16; 4]> {
    const SIZE: f32 = 1.5;
    let mut state = 0x9E37_79B9_7F4A_7C15_u64;
    let mut dice = move || {
        // xorshift64*
        state ^= state >> 12;
        state ^= state << 25;
        state ^= state >> 27;
        (state.wrapping_mul(0x2545_F491_4F6C_DD1D) >> 40) as f32 / (1u64 << 24) as f32
    };
    let weights: Vec<f32> = (-6i32..=6).map(|d| (-(d * d) as f32 / (2.0 * SIZE * SIZE)).exp()).collect();
    let mut out = vec![[half::f16::ZERO; 4]; side * side];
    for channel in [0, 1, 2, 3] {
        let mut field: Vec<f32> = (0..side * side)
            .map(|_| (-2.0 * dice().max(1e-7).ln()).sqrt() * (std::f32::consts::TAU * dice()).cos())
            .collect();
        for across in [true, false] {
            let old = field.clone();
            for y in 0..side {
                for x in 0..side {
                    field[y * side + x] = weights
                        .iter()
                        .enumerate()
                        .map(|(i, w)| {
                            let (dx, dy) = if across { (i, 0) } else { (0, i) };
                            let away = side - 6;
                            w * old[(y + dy + if across { 0 } else { away }) % side * side
                                + (x + dx + if across { away } else { 0 }) % side]
                        })
                        .sum();
                }
            }
        }
        let n = field.len() as f32;
        let mean = field.iter().sum::<f32>() / n;
        let spread = (field.iter().map(|v| (v - mean).powi(2)).sum::<f32>() / n).sqrt();
        for (o, v) in out.iter_mut().zip(&field) {
            o[channel] = half::f16::from_f32((v - mean) / spread);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    #[test]
    fn grain_is_even_and_has_no_seam() {
        let side = 64;
        let g = super::grain(side);
        for channel in [0, 1, 2, 3] {
            let v = |i: usize| g[i][channel].to_f32();
            let spread = (0..side * side).map(|i| v(i).powi(2)).sum::<f32>() / (side * side) as f32;
            assert!((spread - 1.0).abs() < 0.02, "{spread}");
            // Neighbours over the seam are as alike as neighbours inside.
            let alike = |a: usize, b: usize| (0..side).map(|y| v(y * side + a) * v(y * side + b)).sum::<f32>();
            assert!(alike(0, side - 1) > 0.5 * alike(20, 21));
        }
    }
}
