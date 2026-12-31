//! Light and depth: a small sharp range as a large lens has it, another ground behind somebody, a flash that dies on its
//! way, and the same scene seen from a little aside. All of it is made out of light, before any camera sees it.
mod mask;
mod shapes;

use std::sync::{Arc, OnceLock};

use wgpu::util::DeviceExt as _;
use yfcm_core::parts::{Blades, Depth};

pub use mask::{by_hand, corrected, sketch};

use crate::{
    EngineError, Gpu, Grey, Source, View,
    gpu::{LIGHT, extra_buffer},
};

pub(crate) const TAPS: usize = 2048;
const FLAT: wgpu::TextureFormat = wgpu::TextureFormat::R16Float;

/// `struct Go` of the shader file.
#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct Go {
    map: [f32; 4],
    map_by: [f32; 4],
    size: [f32; 2],
    from: [f32; 2],
    focus: f32,
    gain: f32,
    most: f32,
    reach: f32,
    long: f32,
    count: f32,
    kind: f32,
    area: f32,
    back: [f32; 4],
    colour: [f32; 4],
    fall: [f32; 4],
    moved: [f32; 4],
}

/// A picture of depth on the card and in memory, and how it lies on the light.
#[derive(Clone)]
pub struct Map {
    pub grey: Arc<Grey>,
    view: wgpu::TextureView,
    /// It lies as the sensor does and not as the person sees it.
    pub as_sensor: bool,
}
impl Map {
    pub fn new(gpu: &Gpu, grey: Grey, as_sensor: bool) -> Self {
        let t = gpu.device.create_texture_with_data(
            &gpu.queue,
            &wgpu::TextureDescriptor {
                label: Some("depth"),
                size: wgpu::Extent3d { width: grey.wide, height: grey.high, depth_or_array_layers: 1 },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format: wgpu::TextureFormat::R8Unorm,
                usage: wgpu::TextureUsages::TEXTURE_BINDING,
                view_formats: &[],
                texture_binding_view_dimension: None,
            },
            wgpu::util::TextureDataOrder::LayerMajor,
            &grey.cells,
        );
        Self { grey: Arc::new(grey), view: t.create_view(&Default::default()), as_sensor }
    }

    /// Depth at a place, from 0 to 1. The middle one of a few around it, so that a hole in the picture of depth or a tap a
    /// little beside does no harm.
    pub fn at(&self, x: f32, y: f32) -> f32 {
        self.grey.about(x, y)
    }
}

impl Grey {
    /// The same turned clockwise by quarters, then mirrored from left to right.
    pub fn turned(&self, quarters: u8, mirror: bool) -> Self {
        let (w, h) = (self.wide as usize, self.high as usize);
        let (nw, nh) = if quarters % 2 == 1 { (h, w) } else { (w, h) };
        let mut cells = Vec::with_capacity(w * h);
        for y in 0..nh {
            for x in 0..nw {
                let x = if mirror { nw - 1 - x } else { x };
                let (i, j) = match quarters % 4 {
                    0 => (x, y),
                    1 => (y, h - 1 - x),
                    2 => (w - 1 - x, h - 1 - y),
                    _ => (w - 1 - y, x),
                };
                cells.push(self.cells[j * w + i]);
            }
        }
        Self { wide: nw as u32, high: nh as u32, cells }
    }

    /// The middle one of a few cells around a place.
    pub fn about(&self, x: f32, y: f32) -> f32 {
        let mut v = Vec::with_capacity(25);
        for j in -2..=2i8 {
            for i in -2..=2i8 {
                v.push(self.at(x + f32::from(i) * 0.008, y + f32::from(j) * 0.008));
            }
        }
        v.sort_by(f32::total_cmp);
        v[12] / 255.0
    }
}

/// What a recipe wants to be done with depth, ready to use.
#[derive(Clone)]
pub(crate) struct Deep {
    pub part: Depth,
    /// Out of the file that the recipe names.
    pub map: Option<Map>,
}

/// What was worked out last, because a slider of another tool asks for the same again.
type Kept = Option<(u64, Arc<Deep>, View, u32, Source)>;

/// Draws all this. It belongs to one engine.
#[derive(Default)]
pub(crate) struct Deepener {
    /// What the camera sees now.
    pub seen: Option<Map>,
    /// Frames follow each other, so nothing is kept, and speed counts.
    pub moving: bool,
    kept: Kept,
    sheets: Vec<(&'static str, Sheet)>,
}

#[derive(Clone)]
struct Sheet {
    texture: wgpu::Texture,
    view: wgpu::TextureView,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Step {
    Small,
    Believed,
    Refine,
    Crisp,
    Hot,
    Prepare,
    Squares,
    Gather,
    Finish,
    Aside,
}
const STEPS: [(Step, &str); 10] = [
    (Step::Small, "small"),
    (Step::Believed, "believed"),
    (Step::Refine, "refine"),
    (Step::Crisp, "crisp"),
    (Step::Hot, "hot"),
    (Step::Prepare, "prepare"),
    (Step::Squares, "squares"),
    (Step::Gather, "gather"),
    (Step::Finish, "finish"),
    (Step::Aside, "aside"),
];

/// Pipelines, made once for each card, when somebody uses depth.
pub(crate) struct Tools {
    layout: wgpu::BindGroupLayout,
    made: Vec<(Step, wgpu::RenderPipeline)>,
}

impl Tools {
    fn of(gpu: &Gpu) -> &Self {
        gpu.deep.get_or_init(|| Self::new(gpu))
    }

    fn new(gpu: &Gpu) -> Self {
        let device = &gpu.device;
        let entry = |binding, ty| wgpu::BindGroupLayoutEntry {
            binding,
            visibility: wgpu::ShaderStages::FRAGMENT,
            ty,
            count: None,
        };
        let texture = wgpu::BindingType::Texture {
            sample_type: wgpu::TextureSampleType::Float { filterable: true },
            view_dimension: wgpu::TextureViewDimension::D2,
            multisampled: false,
        };
        let numbers = wgpu::BindingType::Buffer {
            ty: wgpu::BufferBindingType::Uniform,
            has_dynamic_offset: false,
            min_binding_size: None,
        };
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("deep"),
            entries: &[
                entry(0, numbers),
                entry(1, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering)),
                entry(2, texture),
                entry(3, texture),
                entry(4, texture),
                entry(5, texture),
                entry(6, texture),
            ],
        });
        let shader = device.create_shader_module(wgpu::include_wgsl!("deep.wgsl"));
        let pipes = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("deep"),
            bind_group_layouts: &[Some(&layout)],
            ..Default::default()
        });
        let made = STEPS
            .iter()
            .map(|(step, name)| {
                let targets: &[Option<wgpu::ColorTargetState>] = match step {
                    Step::Refine | Step::Crisp | Step::Squares => &[Some(FLAT.into())],
                    Step::Gather => &[Some(LIGHT.into()), Some(LIGHT.into())],
                    _ => &[Some(LIGHT.into())],
                };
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
                (*step, p)
            })
            .collect();
        Self { layout, made }
    }
}

pub(crate) type Slot = OnceLock<Tools>;

/// Not more pixels than this are kept sharp while a picture has depth: 24 million, as much as a phone gives such photos.
const MOST: f32 = 24.6e6;

impl Deepener {
    pub fn rest(&mut self) {
        self.kept = None;
        self.sheets.clear();
    }

    /// Nothing when the look does nothing with depth, or when nobody knows any.
    pub fn plan(&self, d: Option<&Arc<Deep>>) -> Option<(Arc<Deep>, Map)> {
        let d = d.filter(|d| d.part.does())?;
        let map = d.map.clone().or_else(|| self.seen.clone())?;
        Some((d.clone(), map))
    }

    /// What was made of this light last time, when nothing has changed.
    pub fn kept(&self, source: u64, deep: &Arc<Deep>, upright: View, long: u32) -> Option<Source> {
        let (s, d, u, l, out) = self.kept.as_ref()?;
        (!self.moving && *s == source && Arc::ptr_eq(d, deep) && *u == upright && *l == long).then(|| out.clone())
    }

    /// The size that is worth drawing: that of the light, or less when the picture is small.
    pub fn size(source: (u32, u32), each: f32) -> (u32, u32) {
        let (w, h) = (source.0 as f32, source.1 as f32);
        // A little more than the picture shows, or it would look soft.
        let k = (1.3 / each.max(1e-3)).min(1.0).min((MOST / (w * h)).sqrt());
        (((w * k).round() as u32).max(8), ((h * k).round() as u32).max(8))
    }

    fn sheet(&mut self, gpu: &Gpu, name: &'static str, size: (u32, u32), format: wgpu::TextureFormat) {
        let fits = |s: &Sheet| (s.texture.width(), s.texture.height()) == size && s.texture.format() == format;
        if self.sheets.iter().any(|(n, s)| *n == name && fits(s)) {
            return;
        }
        self.sheets.retain(|(n, _)| *n != name);
        self.sheets.push((name, sheet(gpu, size, format)));
    }

    /// A texture for the light of the original.
    pub fn light(&mut self, gpu: &Gpu, size: (u32, u32)) -> wgpu::Texture {
        self.sheet(gpu, "light", size, LIGHT);
        let kept = self.sheets.iter().find(|(n, _)| *n == "light").map(|(_, s)| s.texture.clone());
        kept.unwrap_or_else(|| sheet(gpu, size, LIGHT).texture)
    }

    /// The picture of depth with how far each part of it can be believed.
    fn believed(&mut self, gpu: &Gpu, map: &Map, go: &Go) -> Result<wgpu::TextureView, EngineError> {
        self.sheet(gpu, "believed", (map.grey.wide, map.grey.high), LIGHT);
        let v = self.view("believed").ok_or_else(|| EngineError::Lost("no picture for depth".into()))?;
        run(gpu, Step::Believed, &[&v], &[Some(&map.view)], go, None);
        Ok(v)
    }

    /// Gives back what is large, when nothing follows.
    pub fn done(&mut self) {
        if !self.moving {
            self.sheets.clear();
        }
    }

    fn view(&self, name: &str) -> Option<wgpu::TextureView> {
        self.sheets.iter().find(|(n, _)| *n == name).map(|(_, s)| s.view.clone())
    }

    /// `light` is the whole original as light, in the size that is wanted. What comes out lies as it does.
    pub fn draw(
        &mut self,
        gpu: &Gpu,
        light: &wgpu::Texture,
        (deep, map): &(Arc<Deep>, Map),
        upright: View,
        source: u64,
    ) -> Result<Source, EngineError> {
        let d = &deep.part;
        let size = (light.width(), light.height());
        let long = size.0.max(size.1);
        let mut go = numbers(d, map, upright, size);
        let most = go.most;
        // In the small picture the strongest blur is this many pixels wide. All of them are looked at.
        let fine = if self.moving { 9.0 } else { (long as f32 / 150.0).clamp(9.0, 24.0) };
        let small_long = if most > 0.0 { fine / most } else { 1024.0 };
        let small_long = small_long.min(if self.moving { 480.0 } else { 1400.0 }).min(long as f32).max(64.0);
        let k = small_long / long as f32;
        let small = (((size.0 as f32 * k).round() as u32).max(8), ((size.1 as f32 * k).round() as u32).max(8));
        let small_long = small.0.max(small.1) as f32;
        go.reach = (1.7 / k).max(2.0);
        let full = |mut g: Go| {
            (g.size, g.long) = ([size.0 as f32, size.1 as f32], long as f32);
            g
        };
        let little = |mut g: Go| {
            (g.size, g.long, g.from) = ([small.0 as f32, small.1 as f32], small_long, [size.0 as f32, size.1 as f32]);
            g
        };
        let light_view = light.create_view(&Default::default());
        for (name, format) in
            [("small", LIGHT), ("raw", FLAT), ("depth", FLAT), ("ready", LIGHT), ("far", LIGHT), ("near", LIGHT)]
        {
            self.sheet(gpu, name, small, format);
        }
        self.sheet(gpu, "hot", (small.0.div_ceil(4), small.1.div_ceil(4)), LIGHT);
        self.sheet(gpu, "squares", (small.0.div_ceil(8), small.1.div_ceil(8)), FLAT);
        let gone = || EngineError::Lost("no picture for depth".into());
        let v = |s: &Self, n: &str| s.view(n).ok_or_else(gone);
        let (small_v, raw, depth_v) = (v(self, "small")?, v(self, "raw")?, v(self, "depth")?);
        let (ready, far, near, squares) = (v(self, "ready")?, v(self, "far")?, v(self, "near")?, v(self, "squares")?);
        run(gpu, Step::Small, &[&small_v], &[Some(&light_view)], &little(go), None);
        let believed = self.believed(gpu, map, &go)?;
        run(gpu, Step::Refine, &[&raw], &[Some(&small_v), Some(&believed)], &little(go), None);
        run(gpu, Step::Crisp, &[&depth_v], &[Some(&raw)], &little(go), None);
        if most > 0.0 {
            let radius = most * small_long;
            let taps = shapes::taps(d.shape, radius, upright.turn);
            go.count = taps.len() as f32;
            go.area = shapes::area(d.shape);
            go.kind = match d.shape {
                Blades::Cat => 1.0,
                Blades::Swirl => 2.0,
                _ => 0.0,
            };
            let table = table(gpu, &taps);
            let hot = v(self, "hot")?;
            run(gpu, Step::Hot, &[&hot], &[Some(&small_v)], &little(go), None);
            run(gpu, Step::Prepare, &[&ready], &[Some(&small_v), Some(&depth_v), Some(&hot)], &little(go), None);
            run(gpu, Step::Squares, &[&squares], &[Some(&ready)], &little(go), None);
            // In parts, because a phone stops a card that works too long at once.
            let rows =
                if self.moving { small.1 } else { (150_000_000 / (taps.len() as u32 * small.0)).clamp(16, small.1) };
            let mut top = 0;
            while top < small.1 {
                let high = rows.min(small.1 - top);
                let part = Some((top, small.0, high));
                run(
                    gpu,
                    Step::Gather,
                    &[&far, &near],
                    &[Some(&ready), Some(&squares), Some(&table)],
                    &little(go),
                    part,
                );
                top += high;
            }
        }
        let out = if self.moving {
            self.sheet(gpu, "out", size, LIGHT);
            let s = self.sheets.iter().find(|(n, _)| *n == "out").map(|(_, s)| s.clone());
            s.ok_or_else(gone)?
        } else {
            sheet(gpu, size, LIGHT)
        };
        let from = [Some(&light_view), Some(&depth_v), Some(&small_v), Some(&far), Some(&near)];
        run(gpu, Step::Finish, &[&out.view], &from, &full(go), None);
        let s = Source::from_light(&out.texture);
        if !self.moving {
            self.kept = Some((source, deep.clone(), upright, long, s.clone()));
        }
        Ok(s)
    }

    /// The light as it looks from a little aside. `by` is how far near things move against far ones, right and down in the
    /// upright picture, in parts of its long side.
    pub fn aside(
        &mut self,
        gpu: &Gpu,
        light: &wgpu::Texture,
        map: &Map,
        upright: View,
        (focus, by, edge): ([f32; 2], [f32; 2], f32),
    ) -> Result<Source, EngineError> {
        let size = (light.width(), light.height());
        let long = size.0.max(size.1) as f32;
        let mut go = numbers(&Depth { x: focus[0], y: focus[1], ..Depth::default() }, map, upright, size);
        let k = (1400.0 / long).min(1.0);
        let small = (((size.0 as f32 * k).round() as u32).max(8), ((size.1 as f32 * k).round() as u32).max(8));
        let t = upright.turn;
        go.moved = [t[0] * by[0] + t[1] * by[1], t[2] * by[0] + t[3] * by[1], go.focus, edge];
        (go.size, go.long, go.from) =
            ([small.0 as f32, small.1 as f32], small.0.max(small.1) as f32, [size.0 as f32, size.1 as f32]);
        let light_view = light.create_view(&Default::default());
        self.sheet(gpu, "small", small, LIGHT);
        self.sheet(gpu, "raw", small, FLAT);
        self.sheet(gpu, "depth", small, FLAT);
        let (Some(small_v), Some(raw), Some(depth_v)) = (self.view("small"), self.view("raw"), self.view("depth"))
        else {
            return Err(EngineError::Lost("no picture for depth".into()));
        };
        run(gpu, Step::Small, &[&small_v], &[Some(&light_view)], &go, None);
        let believed = self.believed(gpu, map, &go)?;
        run(gpu, Step::Refine, &[&raw], &[Some(&small_v), Some(&believed)], &go, None);
        run(gpu, Step::Crisp, &[&depth_v], &[Some(&raw)], &go, None);
        (go.size, go.long) = ([size.0 as f32, size.1 as f32], long);
        let out = sheet(gpu, size, LIGHT);
        run(gpu, Step::Aside, &[&out.view], &[Some(&light_view), Some(&depth_v)], &go, None);
        Ok(Source::from_light(&out.texture))
    }
}

fn table(gpu: &Gpu, taps: &[[f32; 4]]) -> wgpu::TextureView {
    let mut cells = vec![[half::f16::ZERO; 4]; TAPS];
    for (to, t) in cells.iter_mut().zip(taps) {
        *to = t.map(half::f16::from_f32);
    }
    let t = gpu.device.create_texture_with_data(
        &gpu.queue,
        &wgpu::TextureDescriptor {
            label: Some("shape"),
            size: wgpu::Extent3d { width: 64, height: TAPS as u32 / 64, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: LIGHT,
            usage: wgpu::TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
            texture_binding_view_dimension: None,
        },
        wgpu::util::TextureDataOrder::LayerMajor,
        bytemuck::cast_slice(&cells),
    );
    t.create_view(&Default::default())
}

/// All numbers that do not depend on the size of a pass.
fn numbers(d: &Depth, map: &Map, upright: View, size: (u32, u32)) -> Go {
    let part = |v: f32| if v.is_finite() { v.clamp(0.0, 1.0) } else { 0.0 };
    let (x, y) = if map.as_sensor { upright.at(part(d.x), part(d.y)) } else { (part(d.x), part(d.y)) };
    let to = if map.as_sensor { View::WHOLE } else { upright.back() };
    let blur = d.blur();
    let c = d.colour.map_or([0.0; 3], |c| c.light());
    let mut go: Go = bytemuck::Zeroable::zeroed();
    go.map = to.turn;
    go.map_by = [to.move_by[0], to.move_by[1], 0.0, 0.0];
    go.size = [size.0 as f32, size.1 as f32];
    go.from = go.size;
    go.long = size.0.max(size.1) as f32;
    go.focus = map.at(x, y);
    // The usual scene has somebody at 0.9 and a wall at 0.3.
    go.gain = blur / 0.55;
    go.most = blur * 1.2;
    go.area = 1.0;
    go.back = [part(d.darker), part(d.grey), if d.colour.is_some() { part(d.much) } else { 0.0 }, 0.0];
    go.colour = [c[0], c[1], c[2], 1.0];
    go.fall = [part(d.fall), 0.0, 0.0, 0.0];
    go
}

fn sheet(gpu: &Gpu, size: (u32, u32), format: wgpu::TextureFormat) -> Sheet {
    let texture = gpu.device.create_texture(&wgpu::TextureDescriptor {
        label: Some("deep"),
        size: wgpu::Extent3d { width: size.0.max(1), height: size.1.max(1), depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let view = texture.create_view(&Default::default());
    Sheet { texture, view }
}

/// `part` is the first row, how wide, and how many rows, when only a part is drawn.
fn run(
    gpu: &Gpu,
    step: Step,
    into: &[&wgpu::TextureView],
    from: &[Option<&wgpu::TextureView>],
    go: &Go,
    part: Option<(u32, u32, u32)>,
) {
    let tools = Tools::of(gpu);
    let Some((_, pipeline)) = tools.made.iter().find(|(s, _)| *s == step) else { return };
    let numbers = extra_buffer(&gpu.device, go);
    let mut entries = vec![
        wgpu::BindGroupEntry { binding: 0, resource: numbers.as_entire_binding() },
        wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&gpu.smooth) },
    ];
    entries.extend((0..5).map(|i| wgpu::BindGroupEntry {
        binding: 2 + i as u32,
        resource: wgpu::BindingResource::TextureView(from.get(i).copied().flatten().unwrap_or(&gpu.nothing)),
    }));
    let group = gpu.device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some("deep"),
        layout: &tools.layout,
        entries: &entries,
    });
    let first = part.is_none_or(|(top, ..)| top == 0);
    let load = if first { wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT) } else { wgpu::LoadOp::Load };
    let targets: Vec<_> = into
        .iter()
        .map(|view| {
            Some(wgpu::RenderPassColorAttachment {
                view,
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations { load, store: wgpu::StoreOp::Store },
            })
        })
        .collect();
    let mut encoder = gpu.device.create_command_encoder(&Default::default());
    {
        let mut p = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            label: Some("deep"),
            color_attachments: &targets,
            ..Default::default()
        });
        p.set_pipeline(pipeline);
        p.set_bind_group(0, &group, &[]);
        if let Some((top, wide, high)) = part {
            p.set_scissor_rect(0, top, wide, high);
        }
        p.draw(0..3, 0..1);
    }
    gpu.queue.submit([encoder.finish()]);
}
