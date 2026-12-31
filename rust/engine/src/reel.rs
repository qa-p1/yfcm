//! The stage of a film: a finished picture in the size of the film, what moves in a film camera on top of it, and from there
//! the way to the screen and into a file. What is on the screen is what is in the file, because it is the same picture.
use std::{
    sync::{Arc, Mutex, OnceLock},
    time::Duration,
};

use yfcm_core::parts::{Moment, Moved, Reel, When};

use crate::{
    EngineError, Gpu, View,
    draw::{Layer, recorder_layer},
};

/// Pictures on the stage have the finished numbers of the screen.
pub(crate) const STAGE: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8Unorm;

/// What a recorder writes on its picture.
#[derive(Clone, Debug, PartialEq)]
pub struct Screen {
    pub date: Option<When>,
    /// `0:12:04`
    pub counter: String,
    /// Quarters of the battery that are left, 0 to 4.
    pub battery: u8,
    /// The red dot and the word beside it.
    pub records: bool,
}

/// Where a second camera stands on the picture.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Inset {
    /// Left, top, wide and high from 0 to 1, with round corners.
    Small([f32; 4]),
    /// It has the lower or the right half, and the first camera keeps the whole picture behind it.
    Half([f32; 4]),
}

/// How a film is made.
#[derive(Clone, Debug, PartialEq)]
pub struct StageSettings {
    /// Pixels of the film, as it is looked at.
    pub size: (u32, u32),
    /// Quarters clockwise that things on the screen turn to stand upright, as the device is held. The film stands upright,
    /// and the screen shows it turned like everything else.
    pub turned: u8,
    /// The camera looks at the person. Then the world turns the other way.
    pub front: bool,
    pub reel: Reel,
}

/// How brightness and colour are mixed for a file.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FileMix {
    /// BT.601, 0 to 255, for JPEG.
    Photo,
    /// BT.709, 16 to 235, for films.
    Film,
}

/// A picture as brightness and colour in memory, without space between rows. Its memory is used again.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Grab {
    pub wide: u32,
    pub high: u32,
    pub y: Vec<u8>,
    pub c: Vec<u8>,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, bytemuck::Pod, bytemuck::Zeroable)]
struct Numbers {
    shift: [f32; 2],
    turn: f32,
    grow: f32,
    wash: [f32; 4],
    tear: [f32; 4],
    size: [f32; 2],
    gain: f32,
    trail: f32,
    snow: f32,
    blocks: f32,
    squeeze: f32,
    dice: f32,
    words: [f32; 4],
    inset: [f32; 4],
    round: f32,
    split: f32,
    spare: [f32; 2],
}

type Kits = (std::sync::Weak<Gpu>, Arc<Kit>);

/// The pipelines, made once for a card.
struct Kit {
    layout: wgpu::BindGroupLayout,
    shader: wgpu::ShaderModule,
    pipeline_layout: wgpu::PipelineLayout,
    made: Mutex<Vec<(&'static str, wgpu::TextureFormat, wgpu::RenderPipeline)>>,
}

impl Kit {
    fn of(gpu: &Arc<Gpu>) -> Arc<Self> {
        // There is one card in the app. Tests may open several one after the other.
        static KITS: OnceLock<Mutex<Vec<Kits>>> = OnceLock::new();
        let mut kits = KITS.get_or_init(Mutex::default).lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        kits.retain(|k| k.0.strong_count() > 0);
        if let Some(k) = kits.iter().find(|k| k.0.as_ptr() == Arc::as_ptr(gpu)) {
            return k.1.clone();
        }
        let kit = Arc::new(Self::new(&gpu.device));
        kits.push((Arc::downgrade(gpu), kit.clone()));
        kit
    }

    fn new(device: &wgpu::Device) -> Self {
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
            label: Some("reel"),
            entries: &[
                entry(0, numbers),
                entry(1, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering)),
                entry(2, texture),
                entry(3, texture),
                entry(4, texture),
                entry(5, texture),
            ],
        });
        let pipeline_layout = device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
            label: Some("reel"),
            bind_group_layouts: &[Some(&layout)],
            ..Default::default()
        });
        let shader = device.create_shader_module(wgpu::include_wgsl!("reel.wgsl"));
        Self { layout, shader, pipeline_layout, made: Mutex::default() }
    }

    fn pipeline(&self, device: &wgpu::Device, name: &'static str, into: wgpu::TextureFormat) -> wgpu::RenderPipeline {
        let mut made = self.made.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        if let Some((.., p)) = made.iter().find(|(n, f, _)| (*n, *f) == (name, into)) {
            return p.clone();
        }
        let p = device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some(name),
            layout: Some(&self.pipeline_layout),
            vertex: wgpu::VertexState {
                module: &self.shader,
                entry_point: Some("whole"),
                compilation_options: Default::default(),
                buffers: &[],
            },
            primitive: Default::default(),
            depth_stencil: None,
            multisample: Default::default(),
            fragment: Some(wgpu::FragmentState {
                module: &self.shader,
                entry_point: Some(name),
                compilation_options: Default::default(),
                targets: &[Some(into.into())],
            }),
            multiview_mask: None,
            cache: None,
        });
        made.push((name, into, p.clone()));
        p
    }
}

pub(crate) fn texture(gpu: &Gpu, size: (u32, u32), format: wgpu::TextureFormat) -> wgpu::Texture {
    gpu.device.create_texture(&wgpu::TextureDescriptor {
        label: Some("stage"),
        size: wgpu::Extent3d { width: size.0.max(1), height: size.1.max(1), depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT
            | wgpu::TextureUsages::COPY_SRC
            | wgpu::TextureUsages::COPY_DST
            | wgpu::TextureUsages::TEXTURE_BINDING,
        view_formats: &[],
        texture_binding_view_dimension: None,
    })
}

/// The way of a finished picture into memory.
pub struct Files {
    gpu: Arc<Gpu>,
    kit: Arc<Kit>,
    kept: Option<((u32, u32), wgpu::Texture, wgpu::Texture, wgpu::Buffer)>,
}

impl Files {
    pub fn new(gpu: &Arc<Gpu>) -> Self {
        Self { gpu: gpu.clone(), kit: Kit::of(gpu), kept: None }
    }

    /// Mixes a finished picture into brightness and colour and brings both into memory.
    pub fn grab(
        &mut self,
        picture: &wgpu::TextureView,
        size: (u32, u32),
        mix: FileMix,
        out: &mut Grab,
    ) -> Result<(), EngineError> {
        let gpu = self.gpu.clone();
        let half = (size.0.div_ceil(2), size.1.div_ceil(2));
        let line = |bytes: u32| bytes.next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT);
        let (y_line, c_line) = (line(size.0), line(half.0 * 2));
        let y_bytes = u64::from(y_line) * u64::from(size.1);
        if self.kept.as_ref().is_none_or(|k| k.0 != size) {
            let buffer = gpu.device.create_buffer(&wgpu::BufferDescriptor {
                label: Some("film"),
                size: y_bytes + u64::from(c_line) * u64::from(half.1),
                usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
                mapped_at_creation: false,
            });
            self.kept = Some((
                size,
                texture(&gpu, size, wgpu::TextureFormat::R8Unorm),
                texture(&gpu, half, wgpu::TextureFormat::Rg8Unorm),
                buffer,
            ));
        }
        let Some((_, y, c, buffer)) = &self.kept else { return Err(EngineError::Lost("no planes".into())) };
        let (red, blue, black, light, colour) = match mix {
            FileMix::Photo => (0.299, 0.114, 0.0, 1.0, 1.0),
            FileMix::Film => (0.2126, 0.0722, 16.0 / 255.0, 219.0 / 255.0, 224.0 / 255.0),
        };
        // A half pixel of colour lies between four of the picture, also at the end of an odd row.
        let numbers = Numbers {
            wash: [red, blue, black, light],
            gain: colour,
            size: [size.0 as f32, size.1 as f32],
            ..Numbers::default()
        };
        let mut encoder = gpu.device.create_command_encoder(&Default::default());
        let views = [picture; 4];
        for (name, to) in [("luma", y), ("chroma", c)] {
            pass(
                &gpu,
                &self.kit,
                &mut encoder,
                name,
                &numbers,
                views,
                &to.create_view(&Default::default()),
                to.format(),
            );
        }
        for (from, offset, line, size) in [(y, 0, y_line, size), (c, y_bytes, c_line, half)] {
            encoder.copy_texture_to_buffer(
                from.as_image_copy(),
                wgpu::TexelCopyBufferInfo {
                    buffer,
                    layout: wgpu::TexelCopyBufferLayout { offset, bytes_per_row: Some(line), rows_per_image: None },
                },
                wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
            );
        }
        gpu.queue.submit([encoder.finish()]);
        let lost = |e: &dyn std::fmt::Display| EngineError::Lost(e.to_string());
        let (tell, told) = std::sync::mpsc::channel();
        buffer.slice(..).map_async(wgpu::MapMode::Read, move |r| {
            let _ = tell.send(r);
        });
        gpu.device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| lost(&e))?;
        told.recv().map_err(|e| lost(&e))?.map_err(|e| lost(&e))?;
        {
            let all = buffer.slice(..).get_mapped_range().map_err(|e| lost(&e))?;
            let (y, c) = all.split_at(y_bytes as usize);
            (out.wide, out.high) = size;
            for (to, from, line, row) in
                [(&mut out.y, y, y_line, size.0 as usize), (&mut out.c, c, c_line, half.0 as usize * 2)]
            {
                to.clear();
                from.chunks(line as usize).for_each(|l| to.extend_from_slice(&l[..row]));
            }
        }
        buffer.unmap();
        Ok(())
    }
}

#[expect(clippy::too_many_arguments, reason = "one pass with all that it needs")]
fn pass(
    gpu: &Gpu,
    kit: &Kit,
    encoder: &mut wgpu::CommandEncoder,
    name: &'static str,
    numbers: &Numbers,
    views: [&wgpu::TextureView; 4],
    into: &wgpu::TextureView,
    format: wgpu::TextureFormat,
) {
    let buffer = crate::gpu::extra_buffer(&gpu.device, numbers);
    let mut entries = vec![
        wgpu::BindGroupEntry { binding: 0, resource: buffer.as_entire_binding() },
        wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&gpu.smooth) },
    ];
    entries.extend(
        (2..)
            .zip(views)
            .map(|(binding, v)| wgpu::BindGroupEntry { binding, resource: wgpu::BindingResource::TextureView(v) }),
    );
    let group = gpu.device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: None,
        layout: &kit.layout,
        entries: &entries,
    });
    let pipeline = kit.pipeline(&gpu.device, name, format);
    let mut p = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
        label: None,
        color_attachments: &[Some(wgpu::RenderPassColorAttachment {
            view: into,
            depth_slice: None,
            resolve_target: None,
            ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: wgpu::StoreOp::Store },
        })],
        ..Default::default()
    });
    p.set_pipeline(&pipeline);
    p.set_bind_group(0, &group, &[]);
    p.draw(0..3, 0..1);
}

pub(crate) struct Stage {
    pub settings: StageSettings,
    pub screen: Option<Screen>,
    /// A second camera and where it stands.
    pub inset: Option<(wgpu::TextureView, Inset)>,
    /// The film began at this moment of the live picture.
    pub begun: Option<Duration>,
    gpu: Arc<Gpu>,
    kit: Arc<Kit>,
    /// With the look on it and nothing else.
    pub look: wgpu::TextureView,
    /// This picture and the one before.
    out: [(wgpu::Texture, wgpu::TextureView); 2],
    now: usize,
    drawn: Option<(Screen, wgpu::TextureView, [f32; 4])>,
    pub slide: Option<u32>,
    files: Files,
    pub frame: u32,
    pub last: Duration,
}

impl Stage {
    pub fn new(gpu: &Arc<Gpu>, settings: StageSettings) -> Self {
        let make = || {
            let t = texture(gpu, settings.size, STAGE);
            let v = t.create_view(&Default::default());
            (t, v)
        };
        Self {
            look: make().1,
            out: [make(), make()],
            now: 0,
            settings,
            screen: None,
            inset: None,
            begun: None,
            gpu: gpu.clone(),
            kit: Kit::of(gpu),
            drawn: None,
            slide: None,
            files: Files::new(gpu),
            frame: 0,
            last: Duration::ZERO,
        }
    }

    /// Quarters clockwise that bring a feed upright for the film, when `quarters` bring it upright for the page.
    pub fn quarters(&self, quarters: u8) -> u8 {
        let t = self.settings.turned % 4;
        (quarters + if self.settings.front { t } else { 4 - t }) % 4
    }

    /// Seconds of the film, or of the live picture before it began.
    pub fn time(&self, at: Duration) -> f32 {
        at.saturating_sub(self.begun.unwrap_or_default()).as_secs_f32()
    }

    fn words(&mut self) -> Option<(wgpu::TextureView, [f32; 4])> {
        let screen = self.screen.clone()?;
        if let Some((s, v, part)) = &self.drawn
            && *s == screen
        {
            return Some((v.clone(), *part));
        }
        // Letters are drawn once a second. More than a screen shows would only cost time.
        let k = (1440.0 / self.settings.size.0.max(self.settings.size.1) as f32).min(1.0);
        let size = ((self.settings.size.0 as f32 * k) as u32, (self.settings.size.1 as f32 * k) as u32);
        let Layer { wide, high, rgba, part } = recorder_layer(&screen, size)?;
        let t = texture(&self.gpu, (wide, high), STAGE);
        self.gpu.queue.write_texture(
            t.as_image_copy(),
            &rgba,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(wide * 4), rows_per_image: None },
            t.size(),
        );
        let v = t.create_view(&Default::default());
        self.drawn = Some((screen, v.clone(), part));
        Some((v, part))
    }

    /// Draws the picture of a moment out of the one with the look. `ends` says how long ago the end was asked for.
    pub fn act(&mut self, at: Duration, seed: u32, ends: Option<f32>) {
        let time = self.time(at);
        self.last = at;
        self.frame = self.frame.wrapping_add(1);
        let m = self.settings.reel.at(Moment { time, frame: self.frame, begun: self.begun.is_some(), ends }, seed);
        self.act_as(&m);
    }

    pub fn act_as(&mut self, m: &Moved) {
        let words = self.words();
        let inset = self.inset.clone();
        let (place, round, split) = match inset.as_ref().map(|i| i.1) {
            Some(Inset::Small(p)) => (p, 0.12, 0.0),
            Some(Inset::Half(p)) => (p, 0.0, 1.0),
            None => ([0.0; 4], 0.0, 0.0),
        };
        let (w, h) = self.settings.size;
        let numbers = Numbers {
            shift: m.shift,
            turn: m.turn,
            grow: m.grow,
            wash: m.wash,
            tear: [m.tear[0], m.tear[1], m.tear[2], m.roll],
            size: [w as f32, h as f32],
            gain: m.gain,
            trail: m.trail,
            snow: m.snow,
            blocks: m.blocks,
            squeeze: m.squeeze,
            dice: m.dice,
            words: words.as_ref().map_or([0.0; 4], |w| w.1),
            inset: place,
            round,
            split,
            spare: [0.0; 2],
        };
        let (before, next) = (self.now, 1 - self.now);
        let nothing = &self.gpu.nothing;
        let views = [
            &self.look,
            &self.out[before].1,
            words.as_ref().map_or(nothing, |w| &w.0),
            inset.as_ref().map_or(nothing, |i| &i.0),
        ];
        let mut encoder = self.gpu.device.create_command_encoder(&Default::default());
        pass(&self.gpu, &self.kit, &mut encoder, "reel", &numbers, views, &self.out[next].1, STAGE);
        self.gpu.queue.submit([encoder.finish()]);
        self.now = next;
    }

    /// The same as a texture.
    pub fn finished(&self) -> wgpu::Texture {
        self.out[self.now].0.clone()
    }

    /// The finished picture, for a second stage or for a texture of the screen.
    pub fn picture(&self) -> wgpu::TextureView {
        self.out[self.now].1.clone()
    }

    /// Shows the finished picture on a screen of `size`, turned clockwise by quarters.
    pub fn show(&self, into: &wgpu::TextureView, format: wgpu::TextureFormat, size: (u32, u32), turned: u8) {
        let way = View::turned(turned, false);
        let numbers =
            Numbers { shift: way.move_by, wash: way.turn, size: [size.0 as f32, size.1 as f32], ..Numbers::default() };
        let mut encoder = self.gpu.device.create_command_encoder(&Default::default());
        pass(&self.gpu, &self.kit, &mut encoder, "show", &numbers, [&self.out[self.now].1; 4], into, format);
        self.gpu.queue.submit([encoder.finish()]);
    }

    pub fn grab(&mut self, mix: FileMix, out: &mut Grab) -> Result<(), EngineError> {
        let picture = self.picture();
        self.files.grab(&picture, self.settings.size, mix, out)
    }
}
