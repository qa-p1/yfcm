use std::sync::Arc;

use crate::{
    Look, Picture, Pixels, Shot, Source,
    gpu::{EngineError, Gpu, LIGHT, Pass},
    plan::{LookNumbers, Plan, StepNumbers, dice},
};

/// Steps of one round of drawing. More than any camera needs.
const STEPS: u64 = 64;
const SLOT: u64 = 256;
const BAND: u32 = 3_000_000;
/// Halation and glow are wide and soft, so they are made in small pictures.
const NEAR_WIDE: u32 = 500;
const FAR_WIDE: u32 = 180;

/// Draws. One engine draws one thing at a time; clone it (cheap) to develop a photo while the live picture runs.
pub struct Engine {
    pub gpu: Arc<Gpu>,
    /// Pixels of a photo that are developed at once. More is quicker, less needs less memory.
    pub band: u32,
    numbers: wgpu::Buffer,
    pool: Vec<Canvas>,
}

/// A texture and the part of the picture it covers, in pixels of the sensor.
#[derive(Clone)]
struct Canvas {
    view: wgpu::TextureView,
    size: (u32, u32),
    part: [f32; 4],
}

/// One round of drawing: passes that go to the card together.
struct Round<'a> {
    gpu: &'a Gpu,
    buffer: &'a wgpu::Buffer,
    encoder: wgpu::CommandEncoder,
    numbers: Vec<u8>,
    table: &'a wgpu::TextureView,
}

impl Round<'_> {
    fn draw(
        &mut self,
        pass: Pass,
        into: (&wgpu::TextureView, wgpu::TextureFormat),
        step: StepNumbers,
        from: [Option<&wgpu::TextureView>; 5],
    ) -> Result<(), EngineError> {
        let at = self.numbers.len() as u64;
        if at + SLOT > STEPS * SLOT {
            return Err(EngineError::Lost("too many steps for one picture".into()));
        }
        self.numbers.extend_from_slice(bytemuck::bytes_of(&step));
        self.numbers.resize((at + SLOT) as usize, 0);
        let gpu = self.gpu;
        let slot = |size: usize| {
            wgpu::BindingResource::Buffer(wgpu::BufferBinding {
                buffer: self.buffer,
                offset: 0,
                size: wgpu::BufferSize::new(size as u64),
            })
        };
        let mut entries = vec![
            wgpu::BindGroupEntry { binding: 0, resource: slot(size_of::<LookNumbers>()) },
            wgpu::BindGroupEntry { binding: 1, resource: slot(size_of::<StepNumbers>()) },
            wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(&gpu.smooth) },
            wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::Sampler(&gpu.around) },
            wgpu::BindGroupEntry { binding: 9, resource: wgpu::BindingResource::TextureView(&gpu.noise) },
            wgpu::BindGroupEntry { binding: 10, resource: wgpu::BindingResource::TextureView(self.table) },
        ];
        entries.extend(from.iter().zip(4..).map(|(view, binding)| wgpu::BindGroupEntry {
            binding,
            resource: wgpu::BindingResource::TextureView(view.unwrap_or(&gpu.nothing)),
        }));
        let group = gpu.device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: None,
            layout: &gpu.layout,
            entries: &entries,
        });
        let pipeline = gpu.pass(pass, into.1)?;
        let mut p = self.encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
            label: None,
            color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                view: into.0,
                depth_slice: None,
                resolve_target: None,
                ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: wgpu::StoreOp::Store },
            })],
            ..Default::default()
        });
        p.set_pipeline(&pipeline);
        p.set_bind_group(0, &group, &[0, at as u32]);
        p.draw(0..3, 0..1);
        Ok(())
    }

    fn send(self) -> Option<wgpu::SubmissionIndex> {
        self.gpu.queue.write_buffer(self.buffer, 0, &self.numbers);
        self.gpu.queue.submit([self.encoder.finish()])
    }
}

impl Clone for Engine {
    fn clone(&self) -> Self {
        Self { band: self.band, ..Self::with(self.gpu.clone()) }
    }
}

/// What a picture needs to know at every step.
struct Work<'a> {
    source: &'a Source,
    look: &'a Look,
    plan: Plan,
    numbers: LookNumbers,
}

/// Soft light around bright spots, for the whole picture.
#[derive(Default)]
struct Lights {
    near: Option<Canvas>,
    middle: Option<Canvas>,
    wide: Option<Canvas>,
    mist: Option<Canvas>,
}

impl Engine {
    pub fn new() -> Result<Self, EngineError> {
        Ok(Self::with(Gpu::new()?))
    }

    pub fn with(gpu: Arc<Gpu>) -> Self {
        let numbers = gpu.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("numbers"),
            size: STEPS * SLOT,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        Self { gpu, band: BAND, numbers, pool: Vec::new() }
    }

    /// Forgets the textures kept for the next picture.
    pub fn rest(&mut self) {
        self.pool.clear();
    }

    /// Draws the live picture or a frame of a film into `target`, which has the size of the shot.
    pub fn paint(
        &mut self,
        source: &Source,
        look: &Look,
        shot: &Shot,
        target: &wgpu::TextureView,
        format: wgpu::TextureFormat,
    ) -> Result<Option<wgpu::SubmissionIndex>, EngineError> {
        let work = self.work(source, look, shot, 1.0 / 255.0)?;
        let gpu = self.gpu.clone();
        let numbers = self.numbers.clone();
        let mut round = round(&gpu, &numbers, &work);
        let whole = (0, work.plan.work.1);
        let light = self.light(&mut round, &work, whole)?;
        let lights = self.lights(&mut round, &work, &light)?;
        self.rest_of(&mut round, &work, light, &lights, (0, shot.size.1), (target, format))?;
        self.give_lights(lights);
        Ok(round.send())
    }

    /// Makes a photo. It is developed in bands, so a large one needs little memory.
    pub fn develop(&mut self, source: &Source, look: &Look, shot: &Shot) -> Result<Picture, EngineError> {
        let mut all = Vec::with_capacity(shot.size.0 as usize * shot.size.1 as usize * 4);
        self.develop_bands(source, look, shot, false, |rows| all.extend_from_slice(rows))?;
        Ok(Picture { wide: shot.size.0, high: shot.size.1, pixels: Pixels::Eight(all) })
    }

    /// The same with more than 8 bits.
    pub fn develop_deep(&mut self, source: &Source, look: &Look, shot: &Shot) -> Result<Picture, EngineError> {
        let mut all: Vec<half::f16> = Vec::with_capacity(shot.size.0 as usize * shot.size.1 as usize * 4);
        self.develop_bands(source, look, shot, true, |rows| {
            all.extend(rows.as_chunks::<2>().0.iter().map(|b| half::f16::from_le_bytes(*b)));
        })?;
        Ok(Picture { wide: shot.size.0, high: shot.size.1, pixels: Pixels::Deep(all) })
    }

    /// Hands out the rows of a photo from top to bottom, four bytes for each pixel, or eight with `deep`.
    pub fn develop_bands(
        &mut self,
        source: &Source,
        look: &Look,
        shot: &Shot,
        deep: bool,
        mut rows: impl FnMut(&[u8]),
    ) -> Result<(), EngineError> {
        let (format, each, dither) =
            if deep { (LIGHT, 8, 0.0) } else { (wgpu::TextureFormat::Rgba8Unorm, 4, 1.0 / 255.0) };
        let work = self.work(source, look, shot, dither)?;
        let gpu = self.gpu.clone();
        let numbers = self.numbers.clone();
        let (wide, high) = shot.size;
        let band = (self.band / wide).clamp(64, high.max(64)).min(high);
        let line = (wide * each).next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT);
        let target = gpu.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("band"),
            size: wgpu::Extent3d { width: wide, height: band, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
            view_formats: &[],
            texture_binding_view_dimension: None,
        });
        let target_view = target.create_view(&Default::default());
        let out = gpu.device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("band"),
            size: u64::from(line) * u64::from(band),
            usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
            mapped_at_creation: false,
        });

        // Light that spreads far is made once, from the whole picture.
        let mut lights = Lights::default();
        if band < high && work.spreads() {
            let mut r = round(&gpu, &numbers, &work);
            let small = self.overview(&mut r, &work)?;
            lights = self.lights(&mut r, &work, &small)?;
            self.pool.push(small);
            r.send();
        }
        let mut top = 0;
        while top < high {
            let bottom = (top + band).min(high);
            let mut r = round(&gpu, &numbers, &work);
            let light = self.light(&mut r, &work, work.rows(top, bottom))?;
            let own = if band >= high { Some(self.lights(&mut r, &work, &light)?) } else { None };
            self.rest_of(&mut r, &work, light, own.as_ref().unwrap_or(&lights), (top, band), (&target_view, format))?;
            r.encoder.copy_texture_to_buffer(
                target.as_image_copy(),
                wgpu::TexelCopyBufferInfo {
                    buffer: &out,
                    layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(line), rows_per_image: None },
                },
                wgpu::Extent3d { width: wide, height: bottom - top, depth_or_array_layers: 1 },
            );
            r.send();
            if let Some(own) = own {
                self.give_lights(own);
            }
            let slice = out.slice(..u64::from(line) * u64::from(bottom - top));
            let (tell, told) = std::sync::mpsc::channel();
            slice.map_async(wgpu::MapMode::Read, move |r| {
                let _ = tell.send(r);
            });
            gpu.device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| EngineError::Lost(e.to_string()))?;
            told.recv().map_err(|e| EngineError::Lost(e.to_string()))?.map_err(|e| EngineError::Lost(e.to_string()))?;
            {
                let seen = slice.get_mapped_range().map_err(|e| EngineError::Lost(e.to_string()))?;
                if line == wide * each {
                    rows(&seen);
                } else {
                    seen.chunks(line as usize).for_each(|l| rows(&l[..(wide * each) as usize]));
                }
            }
            out.unmap();
            top = bottom;
        }
        self.give_lights(lights);
        Ok(())
    }

    fn work<'a>(&self, source: &'a Source, look: &'a Look, shot: &Shot, dither: f32) -> Result<Work<'a>, EngineError> {
        let (w, h) = shot.size;
        if w == 0 || h == 0 || w.max(h) > self.gpu.max_side {
            return Err(EngineError::Size(format!("a picture of {w} by {h} cannot be made here")));
        }
        let p = &look.p;
        let plan = Plan::new(p, shot.size);
        let u = plan.work.0 as f32 / 1000.0;
        let percent = |v: f32| v / 100.0;
        let ev = 2f32.powf(p.ev + source.ev);
        let marks = dice(shot.seed, shot.marks.wrapping_add(1 << 31));
        let still = dice(shot.seed, u32::MAX);
        let numbers = LookNumbers {
            work: [plan.work.0 as f32, plan.work.1 as f32],
            out: [w as f32, h as f32],
            k: plan.k,
            u,
            out_u: w as f32 / 1000.0,
            hard: p.hard,
            gain: [
                ev * 2f32.powf(percent(p.temp) * 0.55),
                ev * 2f32.powf(-percent(p.tint) * 0.35),
                ev * 2f32.powf(-percent(p.temp) * 0.55),
            ],
            fish: percent(p.fish),
            ca: percent(p.ca),
            split: percent(p.split),
            halo: percent(p.halo),
            glow: percent(p.glow),
            mist: percent(p.mist),
            vig: percent(p.vig),
            sharp: percent(p.sharp),
            cn: percent(p.cn),
            grain: percent(p.grain),
            cn_size: plan.cn_size,
            grain_size: plan.grain_size,
            pal: p.pal,
            bleed: percent(p.bleed),
            bleed_shift: plan.bleed_shift,
            jit: percent(p.jit),
            scan: percent(p.scan),
            dust: percent(p.dust),
            scr: percent(p.scr),
            leak: percent(p.leak),
            kind: source.kind as u32 as f32,
            turn: shot.view.turn,
            move_by: shot.view.move_by,
            dither,
            pad0: 0.0,
            dice: dice(shot.seed, shot.frame),
            dice2: [marks[0], marks[1], still[2], still[3]],
            table: look.table_size as f32,
            strength: look.strength,
            pad: [0.0; 2],
        };
        Ok(Work { source, look, plan, numbers })
    }

    fn take(&mut self, size: (u32, u32), part: [f32; 4]) -> Canvas {
        if let Some(i) = self.pool.iter().position(|c| c.size == size) {
            let mut c = self.pool.swap_remove(i);
            c.part = part;
            return c;
        }
        // A new size: what is kept for older sizes would only fill the memory.
        if self.pool.len() > 16 {
            self.pool.drain(..8);
        }
        let texture = self.gpu.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("light"),
            size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format: LIGHT,
            usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::TEXTURE_BINDING,
            view_formats: &[],
            texture_binding_view_dimension: None,
        });
        Canvas { view: texture.create_view(&Default::default()), size, part }
    }

    fn give_lights(&mut self, l: Lights) {
        self.pool.extend([l.near, l.middle, l.wide, l.mist].into_iter().flatten());
    }

    /// The light that falls on rows of the sensor, through the glass.
    fn light(&mut self, r: &mut Round<'_>, w: &Work<'_>, (top, bottom): (u32, u32)) -> Result<Canvas, EngineError> {
        let (wide, high) = (w.plan.work.0, bottom - top);
        let c = self.take((wide, high), [0.0, top as f32, wide as f32, high as f32]);
        self.scene(r, w, &c)?;
        self.blurred(r, c, (w.plan.soft, w.plan.soft))
    }

    /// The whole picture, small.
    fn overview(&mut self, r: &mut Round<'_>, w: &Work<'_>) -> Result<Canvas, EngineError> {
        let (wide, high) = w.plan.work;
        let k = (1600.0 / wide.max(high) as f32).min(1.0);
        let size = (((wide as f32 * k) as u32).max(1), ((high as f32 * k) as u32).max(1));
        let c = self.take(size, [0.0, 0.0, wide as f32, high as f32]);
        self.scene(r, w, &c)?;
        self.blurred(r, c, (w.plan.soft * k, w.plan.soft * k))
    }

    fn scene(&mut self, r: &mut Round<'_>, w: &Work<'_>, c: &Canvas) -> Result<(), EngineError> {
        let mut step = c.step();
        // Pixels of the source for each one drawn. Look often enough to miss none of them.
        let (t, s, n) = (w.numbers.turn, w.source.size, w.plan.work);
        let along = (t[0] * s.0 as f32).hypot(t[2] * s.1 as f32) * step.scale[0] / n.0 as f32;
        let down = (t[1] * s.0 as f32).hypot(t[3] * s.1 as f32) * step.scale[1] / n.1 as f32;
        let each = along.max(down);
        step.sigma = if step.scale[0] == 1.0 { w.plan.pixel } else { 0.0 };
        step.extra = if step.sigma > 0.0 {
            (each * step.sigma * 4.0).ceil().clamp(4.0, 10.0)
        } else {
            (each / 2.0 - 0.05).ceil().clamp(1.0, 6.0)
        };
        r.draw(Pass::Scene, (&c.view, LIGHT), step, [Some(&w.source.first), None, None, None, None])
    }

    /// `strong` along and down, in pixels of the canvas.
    fn blurred(&mut self, r: &mut Round<'_>, c: Canvas, strong: (f32, f32)) -> Result<Canvas, EngineError> {
        let mut now = c;
        for (dir, sigma) in [([1.0, 0.0], strong.0), ([0.0, 1.0], strong.1)] {
            if sigma < 0.05 {
                continue;
            }
            let next = self.take(now.size, now.part);
            let step = StepNumbers { from0: now.part, dir, sigma, ..next.step() };
            r.draw(Pass::Blur, (&next.view, LIGHT), step, [Some(&now.view), None, None, None, None])?;
            self.pool.push(std::mem::replace(&mut now, next));
        }
        Ok(now)
    }

    fn smaller(&mut self, r: &mut Round<'_>, c: &Canvas, wide: u32, bright: bool) -> Result<Canvas, EngineError> {
        let wide = wide.min(c.size.0);
        let k = c.size.0 as f32 / wide as f32;
        let high = ((c.size.1 as f32 / k).round() as u32).max(1);
        let next = self.take((wide, high), c.part);
        let looks = (k / 1.5).ceil().clamp(1.0, 5.0);
        let step = StepNumbers { from0: c.part, sigma: looks, extra: f32::from(u8::from(bright)), ..next.step() };
        r.draw(Pass::Small, (&next.view, LIGHT), step, [Some(&c.view), None, None, None, None])?;
        Ok(next)
    }

    fn lights(&mut self, r: &mut Round<'_>, w: &Work<'_>, light: &Canvas) -> Result<Lights, EngineError> {
        let mut out = Lights::default();
        let both = |v: f32| (v, v);
        if w.look.p.halo > 0.0 || w.look.p.glow > 0.0 {
            let bright = self.smaller(r, light, NEAR_WIDE, true)?;
            let px = bright.size.0 as f32 / 1000.0;
            let near = self.blurred(r, bright, both(7.0 * px))?;
            // Each wider one is made from the one before: the squares of the strengths add up.
            let copy = self.smaller(r, &near, NEAR_WIDE, false)?;
            let middle = self.blurred(r, copy, both(51f32.sqrt() * px))?;
            let far = self.smaller(r, &middle, FAR_WIDE, false)?;
            let px = far.size.0 as f32 / 1000.0;
            out.wide = Some(self.blurred(r, far, both(1344f32.sqrt() * px))?);
            (out.near, out.middle) = (Some(near), Some(middle));
        }
        if w.look.p.mist > 0.0 {
            let near = self.smaller(r, light, NEAR_WIDE, false)?;
            let far = self.smaller(r, &near, FAR_WIDE, false)?;
            self.pool.push(near);
            let px = far.size.0 as f32 / 1000.0;
            out.mist = Some(self.blurred(r, far, both(24.0 * px))?);
        }
        Ok(out)
    }

    /// From light on the sensor to the finished picture. `rows` are the first row of the picture and how many.
    fn rest_of(
        &mut self,
        r: &mut Round<'_>,
        w: &Work<'_>,
        light: Canvas,
        lights: &Lights,
        rows: (u32, u32),
        (target, format): (&wgpu::TextureView, wgpu::TextureFormat),
    ) -> Result<(), EngineError> {
        let p = &w.look.p;
        let view = |c: &Option<Canvas>| c.as_ref().map(|c| c.view.clone());
        let [near, middle, wide, mist] = [&lights.near, &lights.middle, &lights.wide, &lights.mist].map(view);
        let mut now = self.take(light.size, light.part);
        let step = StepNumbers { from0: light.part, ..now.step() };
        let from = [Some(&light.view), near.as_ref(), middle.as_ref(), wide.as_ref(), mist.as_ref()];
        r.draw(Pass::Develop, (&now.view, LIGHT), step, from)?;
        self.pool.push(light);

        if p.sharp > 0.0 || p.cn > 0.0 || p.grain > 0.0 || p.pal > 1.0 {
            let mut soft = None;
            if p.sharp > 0.0 {
                // The first turn reads from `now`, which is still needed.
                let first = self.take(now.size, now.part);
                let sigma = w.plan.sharp;
                let step = StepNumbers { from0: now.part, dir: [1.0, 0.0], sigma, ..first.step() };
                r.draw(Pass::Blur, (&first.view, LIGHT), step, [Some(&now.view), None, None, None, None])?;
                soft = Some(self.blurred(r, first, (0.0, sigma))?);
            }
            let next = self.take(now.size, now.part);
            let step = StepNumbers { from0: now.part, from1: now.part, ..next.step() };
            let from = [Some(&now.view), soft.as_ref().map(|s| &s.view), None, None, None];
            r.draw(Pass::Sensor, (&next.view, LIGHT), step, from)?;
            self.pool.extend(soft);
            self.pool.push(std::mem::replace(&mut now, next));
        }

        let mut run = None;
        if p.bleed > 0.0 {
            let lab = self.take(now.size, now.part);
            let step = StepNumbers { from0: now.part, ..lab.step() };
            r.draw(Pass::AsLab, (&lab.view, LIGHT), step, [Some(&now.view), None, None, None, None])?;
            self.pool.push(std::mem::replace(&mut now, lab));
            let (down, along) = w.plan.bleed;
            let first = self.take(now.size, now.part);
            let step = StepNumbers { from0: now.part, dir: [1.0, 0.0], sigma: along, ..first.step() };
            r.draw(Pass::Blur, (&first.view, LIGHT), step, [Some(&now.view), None, None, None, None])?;
            run = Some(self.blurred(r, first, (0.0, down))?);
        }

        let step = StepNumbers {
            origin: [0.0, rows.0 as f32],
            scale: [1.0, 1.0],
            from0: now.part,
            from1: now.part,
            ..Default::default()
        };
        let from = [Some(&now.view), run.as_ref().map(|c| &c.view), None, None, None];
        r.draw(Pass::Finish, (target, format), step, from)?;
        self.pool.push(now);
        self.pool.extend(run);
        Ok(())
    }
}

fn round<'a>(gpu: &'a Gpu, buffer: &'a wgpu::Buffer, work: &'a Work<'_>) -> Round<'a> {
    let mut numbers = bytemuck::bytes_of(&work.numbers).to_vec();
    numbers.resize(SLOT as usize, 0);
    Round {
        gpu,
        buffer,
        encoder: gpu.device.create_command_encoder(&Default::default()),
        numbers,
        table: &work.look.table,
    }
}

impl Work<'_> {
    fn spreads(&self) -> bool {
        self.look.p.halo > 0.0 || self.look.p.glow > 0.0 || self.look.p.mist > 0.0
    }

    /// Rows of the sensor that rows of the picture need.
    fn rows(&self, top: u32, bottom: u32) -> (u32, u32) {
        let (k, m) = (self.plan.k.min(1.0), self.plan.margin);
        let first = (top as f32 * k) as u32;
        let last = (bottom as f32 * k).ceil() as u32 + 1;
        (first.saturating_sub(m), (last + m).min(self.plan.work.1))
    }
}

impl Canvas {
    fn step(&self) -> StepNumbers {
        let [x, y, w, h] = self.part;
        StepNumbers { origin: [x, y], scale: [w / self.size.0 as f32, h / self.size.1 as f32], ..Default::default() }
    }
}
