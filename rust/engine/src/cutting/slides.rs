//! Photos as a projector for slides shows them: dark, a click, the slide falls in, finds its focus, and a fan hums.
use std::sync::Arc;

use crate::{EngineError, Frame, Gpu, cutting::RATE};

/// How a slide stands in the projector at one moment.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Standing {
    /// How far above its place it is. 1 is out of sight.
    pub drop: f32,
    /// 0 is dark, 1 is the lamp.
    pub light: f32,
    /// How far out of focus, in parts of the height.
    pub soft: f32,
}

/// The slide lies in its place this many seconds after the change began.
pub const LANDS: f64 = 0.62;
const FALLS: f64 = 0.17;
/// The one before is gone after this.
const GOES: f64 = 0.10;

/// How slide `i` of `count` stands `t` seconds after the show began, when each is seen for `each` seconds, and which one
/// is in the projector.
pub fn standing(t: f64, each: f64, count: usize) -> (usize, Standing) {
    let each = each.max(1.0);
    let i = ((t / each) as usize).min(count.saturating_sub(1));
    let s = t - i as f64 * each;
    if s < GOES && i > 0 {
        // The old one goes up again while the light goes.
        let k = (s / GOES) as f32;
        return (i - 1, Standing { drop: k * k * 0.5, light: 1.0 - k, soft: 0.0 });
    }
    let begins = LANDS - FALLS;
    if s < begins {
        return (i, Standing { drop: 1.0, light: 0.0, soft: 0.0 });
    }
    let end = count as f64 * each - t;
    let lamp = (end / 0.45).clamp(0.0, 1.0) as f32;
    if s < LANDS {
        let k = ((s - begins) / FALLS) as f32;
        return (i, Standing { drop: 1.0 - k * k, light: (k * 1.6).min(1.0) * lamp, soft: 0.02 });
    }
    // It springs back a little, twice, and the lens finds the focus.
    let u = (s - LANDS) as f32;
    let spring = (u * 46.0).sin().abs() * 0.016 * (-u * 17.0).exp();
    let soft = if u < 0.9 { 0.02 * (1.0 - u / 0.9).powi(2) * (1.0 - 0.35 * (u * 14.0).sin()) } else { 0.0 };
    // A lamp is never quite still.
    let shiver = 1.0 - 0.012 * ((t * 23.0).sin() * (t * 7.3).sin()).abs() as f32;
    (i, Standing { drop: spring, light: lamp * lamp * shiver, soft: soft.max(0.0) })
}

#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
struct Numbers {
    rect: [f32; 4],
    drop: f32,
    light: f32,
    soft: f32,
    ratio: f32,
}

/// Draws slides.
pub struct Projector {
    gpu: Arc<Gpu>,
    layout: wgpu::BindGroupLayout,
    pipeline: wgpu::RenderPipeline,
    numbers: wgpu::Buffer,
    sampler: wgpu::Sampler,
    out: Option<wgpu::Texture>,
}

const EIGHT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8Unorm;

impl Projector {
    pub fn new(gpu: Arc<Gpu>) -> Self {
        let shader = gpu.device.create_shader_module(wgpu::include_wgsl!("slide.wgsl"));
        let entry = |binding, ty| wgpu::BindGroupLayoutEntry {
            binding,
            visibility: wgpu::ShaderStages::FRAGMENT,
            ty,
            count: None,
        };
        let layout = gpu.device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("slide"),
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
                entry(
                    2,
                    wgpu::BindingType::Texture {
                        sample_type: wgpu::TextureSampleType::Float { filterable: true },
                        view_dimension: wgpu::TextureViewDimension::D2,
                        multisampled: false,
                    },
                ),
            ],
        });
        let pipeline = gpu.device.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some("slide"),
            layout: Some(&gpu.device.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor {
                label: Some("slide"),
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
                entry_point: Some("slide"),
                compilation_options: Default::default(),
                targets: &[Some(EIGHT.into())],
            }),
            multiview_mask: None,
            cache: None,
        });
        let numbers = gpu.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("slide"),
            size: size_of::<Numbers>() as u64,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let sampler = gpu.device.create_sampler(&wgpu::SamplerDescriptor {
            mag_filter: wgpu::FilterMode::Linear,
            min_filter: wgpu::FilterMode::Linear,
            ..Default::default()
        });
        Self { gpu, layout, pipeline, numbers, sampler, out: None }
    }

    /// Where a picture of the shape `ratio` lies in a frame of `size`, with a dark rim around it.
    pub fn place(size: (u32, u32), ratio: f32) -> [f32; 4] {
        const RIM: f32 = 0.035;
        let (w, h) = (size.0 as f32, size.1 as f32);
        let rim = h.min(w) * RIM;
        let (rw, rh) = (w - 2.0 * rim, h - 2.0 * rim);
        let (pw, ph) = if rw / rh > ratio { (rh * ratio, rh) } else { (rw, rw / ratio) };
        [(w - pw) / 2.0 / w, (h - ph) / 2.0 / h, pw / w, ph / h]
    }

    /// Draws the slide that is in `picture` and leaves the frame on the card.
    pub fn draw(&mut self, picture: &wgpu::Texture, how: Standing, size: (u32, u32)) -> wgpu::Texture {
        let gpu = &self.gpu;
        let ratio = picture.width() as f32 / picture.height().max(1) as f32;
        let numbers = Numbers {
            rect: Self::place(size, ratio),
            drop: how.drop,
            light: how.light,
            soft: how.soft,
            ratio: size.0 as f32 / size.1.max(1) as f32,
        };
        gpu.queue.write_buffer(&self.numbers, 0, bytemuck::bytes_of(&numbers));
        if self.out.as_ref().is_none_or(|t| (t.width(), t.height()) != size) {
            self.out = None;
        }
        let out = self
            .out
            .get_or_insert_with(|| {
                gpu.device.create_texture(&wgpu::TextureDescriptor {
                    label: Some("slide"),
                    size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format: EIGHT,
                    usage: wgpu::TextureUsages::RENDER_ATTACHMENT
                        | wgpu::TextureUsages::COPY_SRC
                        | wgpu::TextureUsages::TEXTURE_BINDING,
                    view_formats: &[],
                    texture_binding_view_dimension: None,
                })
            })
            .clone();
        let view = picture.create_view(&Default::default());
        let group = gpu.device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("slide"),
            layout: &self.layout,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: self.numbers.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::Sampler(&self.sampler) },
                wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(&view) },
            ],
        });
        let mut encoder = gpu.device.create_command_encoder(&Default::default());
        {
            let mut p = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("slide"),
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
            p.set_pipeline(&self.pipeline);
            p.set_bind_group(0, &group, &[]);
            p.draw(0..3, 0..1);
        }
        gpu.queue.submit([encoder.finish()]);
        out
    }
}

/// Dice for sound that come out the same each time.
struct Dice(u32);
impl Dice {
    /// -1 to 1.
    fn next(&mut self) -> f32 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 17;
        self.0 ^= self.0 << 5;
        self.0 as f32 / u32::MAX as f32 * 2.0 - 1.0
    }
}

/// The sound of the projector: a fan that hums, and what is heard when the tray goes on.
pub struct Rattle {
    fan: Vec<f32>,
    change: Vec<f32>,
}
impl Default for Rattle {
    fn default() -> Self {
        Self::new()
    }
}
impl Rattle {
    pub fn new() -> Self {
        let rate = RATE as f32;
        // Air through a grille, and the coil of the motor under it. It goes round without a seam.
        let long = RATE as usize * 4;
        let seam = RATE as usize / 2;
        let mut dice = Dice(0x5EED);
        let (mut a, mut b, mut c) = (0.0f32, 0.0, 0.0);
        let raw: Vec<f32> = (0..long + seam)
            .map(|i| {
                let n = dice.next();
                a += (n - a) * 0.09;
                b += (a - b) * 0.09;
                c += (b - c) * 0.003;
                let t = i as f32 / rate;
                // Whole turns in four seconds, so the hum has no seam either.
                let turn = std::f32::consts::TAU * t;
                let coil = (turn * 100.0).sin() * 0.018 + (turn * 200.0).sin() * 0.009 + (turn * 300.0).sin() * 0.004;
                let blades = 1.0 + 0.18 * (turn * 23.5).sin();
                ((b - c) * 0.55 * blades + coil) * 0.45
            })
            .collect();
        let fan = (0..long)
            .map(|i| {
                if i >= seam {
                    return raw[i];
                }
                let k = i as f32 / seam as f32;
                raw[i] * k.sqrt() + raw[long + i] * (1.0 - k).sqrt()
            })
            .collect();

        // One change: the shutter clicks, the motor turns the tray, the slide falls and hits.
        let mut change = vec![0.0f32; RATE as usize];
        let mut hit = |at: f32, hz: &[(f32, f32, f32)], noise: (f32, f32)| {
            let from = (at * rate) as usize;
            let mut low = 0.0;
            for i in 0..(0.3 * rate) as usize {
                let Some(o) = change.get_mut(from + i) else { break };
                let t = i as f32 / rate;
                // A hit has no beginning of its own, only a quick one.
                let up = (t * 2500.0).min(1.0);
                let ring: f32 = hz
                    .iter()
                    .map(|(f, much, dies)| (std::f32::consts::TAU * f * t).sin() * much * (-t * dies).exp())
                    .sum();
                low += (dice.next() - low) * 0.6;
                *o += (ring + low * noise.0 * (-t * noise.1).exp()) * up;
            }
        };
        hit(0.02, &[(2350.0, 0.16, 190.0), (980.0, 0.14, 120.0)], (0.30, 260.0));
        hit(0.075, &[(1650.0, 0.10, 170.0), (310.0, 0.14, 70.0)], (0.22, 220.0));
        hit(0.40, &[(1900.0, 0.07, 200.0), (520.0, 0.08, 90.0)], (0.12, 240.0));
        hit(LANDS as f32, &[(148.0, 0.42, 30.0), (620.0, 0.20, 65.0), (1480.0, 0.13, 120.0)], (0.38, 150.0));
        hit(LANDS as f32 + 0.066, &[(176.0, 0.14, 45.0), (890.0, 0.07, 110.0)], (0.12, 200.0));
        let (mut low, mut slow) = (0.0, 0.0);
        for (i, o) in change.iter_mut().enumerate() {
            // Teeth of a wheel, 88 in a second.
            let t = i as f32 / rate;
            let k = ((t - 0.10) / 0.03).clamp(0.0, 1.0) * ((0.42 - t) / 0.05).clamp(0.0, 1.0);
            let tooth = (t * 88.0).fract();
            low += (dice.next() - low) * 0.35;
            slow += (low - slow) * 0.02;
            *o += k * ((low - slow) * (-tooth * 9.0).exp() * 0.5 + (std::f32::consts::TAU * 88.0 * t).sin() * 0.03);
        }
        Self { fan, change }
    }

    /// Adds the projector to pairs of sound that begin at the pair `from`. `long` is all of the show in seconds.
    pub fn add(&self, from: i64, out: &mut [f32], each: f64, count: usize, long: f64, much: f32) {
        let rate = f64::from(RATE);
        let each = (each.max(1.0) * rate) as i64;
        let end = (long * rate) as i64;
        for (i, o) in (from..).zip(out.as_chunks_mut::<2>().0) {
            if i < 0 || i >= end {
                continue;
            }
            // The lamp and the fan come on and go off.
            let up = (i as f32 / (RATE as f32 * 0.35)).min(1.0) * ((end - i) as f32 / (RATE as f32 * 0.4)).min(1.0);
            let fan = self.fan[i as usize % self.fan.len()] * up;
            // A little later on the other side, so that it stands in a room.
            let far = self.fan[(i as usize + 331) % self.fan.len()] * up;
            let n = (i / each).min(count as i64 - 1);
            let s = i - n * each;
            // Each change is a little quicker or slower than the last.
            let pace = 1.0 + ((n * 7919 % 13) as f32 / 13.0 - 0.5) * 0.03;
            let hit = |late: i64| {
                let at = (s - late) as f32 * pace;
                if at < 0.0 {
                    return 0.0;
                }
                let (k, t) = (at as usize, at.fract());
                match self.change.get(k..k + 2) {
                    Some([a, b]) => a + (b - a) * t,
                    _ => 0.0,
                }
            };
            o[0] += (fan * 0.8 + far * 0.2 + hit(0)) * much;
            o[1] += (far * 0.8 + fan * 0.2 + hit(9) * 0.9) * much;
        }
    }
}

/// Copies a frame into memory.
pub fn read(gpu: &Gpu, texture: &wgpu::Texture, into: &mut Frame) -> Result<(), EngineError> {
    let (wide, high) = (texture.width(), texture.height());
    let line = (wide * 4).next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT);
    let buffer = gpu.device.create_buffer(&wgpu::BufferDescriptor {
        label: Some("reading"),
        size: u64::from(line) * u64::from(high),
        usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
        mapped_at_creation: false,
    });
    (into.wide, into.high) = (wide, high);
    into.rgba.clear();
    gpu.read(texture, &buffer, line, (wide * 4, high), |row| into.rgba.extend_from_slice(row))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_slide_falls_lands_and_gets_sharp() {
        let at = |t| standing(t, 4.0, 3);
        assert_eq!((at(0.0).0, at(0.0).1.light), (0, 0.0));
        assert_eq!((at(0.3).1.drop, at(0.3).1.light), (1.0, 0.0));
        let mut last = 1.0;
        for i in 0..=17 {
            let s = at(0.45 + f64::from(i) * 0.01).1;
            assert!(s.drop <= last + 1e-3, "{i}");
            last = s.drop;
        }
        assert!(at(LANDS + 0.01).1.soft > 0.01 && at(2.0).1.soft == 0.0 && at(2.0).1.drop < 1e-4);
        assert!(at(2.0).1.light > 0.97);
        // The next one: first the old one goes.
        assert_eq!((at(4.05).0, at(4.2).0, at(4.2).1.light), (0, 1, 0.0));
        assert_eq!((at(11.9).0, at(12.5).0), (2, 2));
        assert!(at(11.99).1.light < 0.05);
    }

    #[test]
    fn it_is_heard_when_the_slide_lands() {
        let r = Rattle::new();
        let mut v = vec![0.0; RATE as usize * 2 * 9];
        r.add(0, &mut v, 4.0, 2, 8.0, 1.0);
        let loud = |from: f64, to: f64| {
            let p = &v[(from * 96_000.0) as usize / 2 * 2..(to * 96_000.0) as usize / 2 * 2];
            (p.iter().map(|v| v * v).sum::<f32>() / p.len() as f32).sqrt()
        };
        let (fan, land, click) = (loud(2.0, 3.5), loud(LANDS, LANDS + 0.06), loud(4.02, 4.05));
        assert!(fan > 0.005 && fan < 0.06, "{fan}");
        assert!(land > fan * 4.0 && click > fan * 2.0, "{fan} {land} {click}");
        assert!((loud(4.0 + LANDS, 4.0 + LANDS + 0.06) - land).abs() < land * 0.2);
        assert_eq!(loud(8.1, 8.9), 0.0);
        assert!(v.iter().all(|v| v.abs() < 1.0));
        // No click where the fan goes round.
        let seam = RATE as usize * 4 * 2;
        assert!((v[seam] - v[seam - 2]).abs() < 0.05);
    }

    #[test]
    fn it_lies_in_the_middle() {
        let [x, y, w, h] = Projector::place((1500, 1000), 1.5);
        assert!((x * 2.0 + w - 1.0).abs() < 1e-5 && (y * 2.0 + h - 1.0).abs() < 1e-5 && h > 0.9);
        let [_, y, w, h] = Projector::place((1500, 1000), 0.5);
        assert!((w * 1500.0 / (h * 1000.0) - 0.5).abs() < 1e-3 && y < 0.05);
    }
}
