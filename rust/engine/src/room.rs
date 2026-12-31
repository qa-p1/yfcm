use std::sync::Arc;

use wgpu::util::DeviceExt as _;
use yfcm_core::parts::{DateStamp, Frame};

use crate::{
    Look, Picture, Pixels, Shot, Source,
    deep::{Deepener, Map},
    draw::{Layer, Sheet, stamp_layer},
    edit::{Edited, GUIDE},
    gpu::{EngineError, Gpu, LIGHT, Pass, extra_buffer},
    plan::{LookNumbers, Plan, StepNumbers, View, dice},
};

/// Steps of one round of drawing. More than any camera needs.
const STEPS: u64 = 64;
const SLOT: u64 = 256;
const BAND: u32 = 3_000_000;
/// Halation and glow are wide and soft, so they are made in small pictures.
const NEAR_WIDE: u32 = 500;
const FAR_WIDE: u32 = 180;

/// How two looks share one picture.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Beside {
    /// The first one up to `at` (0 to 1 across), then the second. `soft` is the width of the step between them.
    Line { at: f32, soft: f32 },
    /// 0 is all of the first, 1 all of the second.
    Mix(f32),
}

/// Draws. One engine draws one thing at a time; clone it (cheap) to develop a photo while the live picture runs.
pub struct Engine {
    pub gpu: Arc<Gpu>,
    /// Pixels of a photo that are developed at once. More is quicker, less needs less memory.
    pub band: u32,
    numbers: wgpu::Buffer,
    pool: Vec<Canvas>,
    /// The date and the paper of the last picture, because the next one is likely to have the same.
    drawn: Vec<(Drawn, Option<Printed>)>,
    /// The large even parts of the last negative and the colour of its haze.
    guide: Option<(u64, View, Canvas, Canvas)>,
    /// The drawn places of the last edit.
    places: Option<(Arc<Edited>, (u32, u32), Places)>,
    /// No camera at all, for bare light.
    plain: Option<Look>,
    pub(crate) deep: Deepener,
}

/// Drawn places in two pictures, and depth.
type Places = [Option<wgpu::TextureView>; 3];

/// What a layer was drawn from.
#[derive(PartialEq)]
enum Drawn {
    Date(Arc<DateStamp>, (u32, u32)),
    Sheet(Arc<Frame>, u32, (u32, u32)),
}

/// A drawing on the graphics card and the part of the picture it covers.
#[derive(Clone)]
struct Printed {
    view: wgpu::TextureView,
    part: [f32; 4],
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
    look: &'a Look,
    edit: &'a wgpu::Buffer,
}

/// The places of the textures in the shader file.
const PLACES: [u32; 8] = [4, 5, 6, 7, 8, 12, 13, 14];

impl Round<'_> {
    fn draw(
        &mut self,
        pass: Pass,
        into: (&wgpu::TextureView, wgpu::TextureFormat),
        step: StepNumbers,
        from: &[Option<&wgpu::TextureView>],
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
            wgpu::BindGroupEntry { binding: 10, resource: wgpu::BindingResource::TextureView(&self.look.table) },
            wgpu::BindGroupEntry { binding: 11, resource: self.look.extra.as_entire_binding() },
            wgpu::BindGroupEntry { binding: 15, resource: self.edit.as_entire_binding() },
        ];
        entries.extend(PLACES.iter().enumerate().map(|(i, binding)| wgpu::BindGroupEntry {
            binding: *binding,
            resource: wgpu::BindingResource::TextureView(from.get(i).copied().flatten().unwrap_or(&gpu.nothing)),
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
    date: Option<Printed>,
    sheet: Option<Printed>,
    /// Numbers of the edit for this shot, and what it reads.
    edit: wgpu::Buffer,
    guide: Option<(wgpu::TextureView, wgpu::TextureView)>,
    places: Places,
    /// The cut leans, which only the pass with an edit can do.
    leans: bool,
}

/// Soft light around bright spots, for the whole picture.
#[derive(Default)]
struct Lights {
    near: Option<Canvas>,
    middle: Option<Canvas>,
    wide: Option<Canvas>,
    mist: Option<Canvas>,
    /// The parts that are out of focus, and all light that glass and film add.
    blurred: Option<Canvas>,
    veil: Option<Canvas>,
    /// The soft picture that texture is measured against.
    even: Option<Canvas>,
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
        Self {
            gpu,
            band: BAND,
            numbers,
            pool: Vec::new(),
            drawn: Vec::new(),
            guide: None,
            places: None,
            plain: None,
            deep: Deepener::default(),
        }
    }

    /// Forgets the textures kept for the next picture.
    pub fn rest(&mut self) {
        self.pool.clear();
        self.drawn.clear();
        self.guide = None;
        self.places = None;
        self.deep.rest();
    }

    /// What the camera sees of depth now, for looks that name no file. `moving` is for a live picture: quick, and nothing is
    /// kept from one frame to the next.
    pub fn set_depth(&mut self, map: Option<Map>, moving: bool) {
        self.deep.seen = map;
        self.deep.moving = moving;
    }

    pub fn knows_depth(&self) -> bool {
        self.deep.seen.is_some()
    }

    /// The light with what depth does to it: blur, another ground, a flash that dies on its way. Nothing when the look
    /// wants none of it, and then no step more is made than ever.
    pub fn deepened(&mut self, source: &Source, look: &Look, shot: &Shot) -> Result<Option<Source>, EngineError> {
        let Some(plan) = self.deep.plan(look.deep.as_ref()) else { return Ok(None) };
        let (t, s) = (shot.view.turn, source.size);
        let along = (t[0] * s.0 as f32).hypot(t[2] * s.1 as f32) / shot.size.0.max(1) as f32;
        let down = (t[1] * s.0 as f32).hypot(t[3] * s.1 as f32) / shot.size.1.max(1) as f32;
        let size = Deepener::size(s, along.max(down));
        let upright = shot.negative.upright;
        if let Some(s) = self.deep.kept(source.id, &plan.0, upright, size.0.max(size.1)) {
            return Ok(Some(s));
        }
        let gpu = self.gpu.clone();
        let light = self.deep.light(&gpu, size);
        self.light_into(source, &Shot::new(size.0, size.1, 0), &light.create_view(&Default::default()))?;
        let out = self.deep.draw(&gpu, &light, &plan, upright, source.id)?;
        self.deep.done();
        Ok(Some(out))
    }

    /// The same scene from a little aside, see [`Deepener::aside`]. `map` is upright as `upright` says.
    pub fn aside(
        &mut self,
        source: &Source,
        map: &Map,
        upright: View,
        longest: u32,
        (focus, by, edge): ([f32; 2], [f32; 2], f32),
    ) -> Result<Source, EngineError> {
        let long = source.size.0.max(source.size.1);
        let size = Deepener::size(source.size, long as f32 / longest.clamp(1, long) as f32);
        let gpu = self.gpu.clone();
        let light = self.deep.light(&gpu, size);
        self.light_into(source, &Shot::new(size.0, size.1, 0), &light.create_view(&Default::default()))?;
        self.deep.aside(&gpu, &light, map, upright, (focus, by, edge))
    }

    /// Draws two looks of the same moment: `left` up to a line and `right` behind it, or both mixed.
    pub fn paint_beside(
        &mut self,
        source: &Source,
        (left, right): (&Look, &Look),
        how: Beside,
        shot: &Shot,
        target: &wgpu::TextureView,
        format: wgpu::TextureFormat,
    ) -> Result<Option<wgpu::SubmissionIndex>, EngineError> {
        // At its ends there is only one of them.
        let alone = match how {
            Beside::Line { at, soft } if at - soft / 2.0 >= 1.0 => Some(left),
            Beside::Line { at, soft } if at + soft / 2.0 <= 0.0 => Some(right),
            Beside::Mix(part) if part <= 0.0 => Some(left),
            Beside::Mix(part) if part >= 1.0 => Some(right),
            _ => None,
        };
        if let Some(look) = alone {
            return self.paint(source, look, shot, target, format);
        }
        let whole = [0.0, 0.0, shot.size.0 as f32, shot.size.1 as f32];
        let (a, b) = (self.take(shot.size, whole), self.take(shot.size, whole));
        self.paint(source, left, shot, &a.view, LIGHT)?;
        self.paint(source, right, shot, &b.view, LIGHT)?;
        let work = self.work(source, right, shot, 1.0 / 255.0)?;
        let gpu = self.gpu.clone();
        let numbers = self.numbers.clone();
        let mut r = round(&gpu, &numbers, &work);
        let step = match how {
            Beside::Line { at, soft } => StepNumbers { dir: [at, soft], ..a.step() },
            Beside::Mix(part) => StepNumbers { sigma: part.max(1e-4), ..a.step() },
        };
        let step = StepNumbers { extra: work.numbers.dither, ..step };
        r.draw(Pass::Beside, (target, format), step, &[Some(&a.view), Some(&b.view)])?;
        self.pool.extend([a, b]);
        Ok(r.send())
    }

    /// The light of a source without any camera, into a texture of light that has the size of the shot.
    pub(crate) fn light_into(
        &mut self,
        source: &Source,
        shot: &Shot,
        target: &wgpu::TextureView,
    ) -> Result<(), EngineError> {
        let gpu = self.gpu.clone();
        let plain =
            self.plain.get_or_insert_with(|| Look::with(&gpu, &Default::default(), &yfcm_core::Table::plain(2), 0.0));
        let plain = plain.clone();
        let work = self.work(source, &plain, shot, 0.0)?;
        let numbers = self.numbers.clone();
        let mut r = round(&gpu, &numbers, &work);
        let part = [0.0, 0.0, shot.size.0 as f32, shot.size.1 as f32];
        self.scene(&mut r, &work, &Canvas { view: target.clone(), size: shot.size, part })?;
        r.send();
        Ok(())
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
        let deep = self.deepened(source, look, shot)?;
        let source = deep.as_ref().unwrap_or(source);
        let mut work = self.work(source, look, shot, 1.0 / 255.0)?;
        work.sheet = self.sheet(look, shot);
        let gpu = self.gpu.clone();
        let numbers = self.numbers.clone();
        let mut round = round(&gpu, &numbers, &work);
        let whole = (0, work.plan.work.1);
        let first = if work.apart(false) { Some(self.first_lights(&mut round, &work)?) } else { None };
        let light = self.light(&mut round, &work, whole, first.as_ref().and_then(|l| l.even.as_ref()))?;
        let lights = match first {
            Some(l) => l,
            None => self.lights(&mut round, &work, &light)?,
        };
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

    /// Makes a photo with its paper around it, and everything that lies on both. The size of the shot is the size of the
    /// picture alone; `longest` (0 is any) is the limit for the whole.
    pub fn develop_framed(
        &mut self,
        source: &Source,
        look: &Look,
        shot: &Shot,
        sheet: &Sheet,
        longest: u32,
    ) -> Result<Picture, EngineError> {
        let ratio = shot.size.0 as f32 / shot.size.1.max(1) as f32;
        let room = sheet.room(shot.size, longest, 65_000);
        let line = room.wide as usize * 4;
        let mut all = vec![255u8; line * room.high as usize];
        let [x, y, w, h] = room.places[0];
        let shot = Shot { size: (w, h), ..*shot };
        // Rows go straight to their place, so a large photo is in the memory only once.
        let mut at = (y as usize * line) + x as usize * 4;
        let own = w as usize * 4;
        self.develop_bands(source, look, &shot, false, |rows| {
            for row in rows.chunks_exact(own) {
                all[at..at + own].copy_from_slice(row);
                at += line;
            }
        })?;
        for (i, place) in room.places.iter().enumerate().skip(1) {
            match sheet.others.get(i - 1) {
                Some(p) => put(&mut all, line, *place, p),
                None => repeat(&mut all, line, room.places[0], *place),
            }
        }
        let mut p = Picture { wide: room.wide, high: room.high, pixels: Pixels::Eight(all) };
        let small = sheet.wants_colours().then(|| small_part(&p, room.places[0]));
        sheet.finish(&mut p, ratio, small.as_ref())?;
        Ok(p)
    }

    /// The same as [`Self::develop`] with more than 8 bits.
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
        let deep = self.deepened(source, look, shot)?;
        let source = deep.as_ref().unwrap_or(source);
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
        if work.apart(band < high) {
            let mut r = round(&gpu, &numbers, &work);
            lights = self.first_lights(&mut r, &work)?;
            r.send();
        }
        let mut top = 0;
        while top < high {
            let bottom = (top + band).min(high);
            let mut r = round(&gpu, &numbers, &work);
            let more = work.reach();
            let needed = work.rows(top.saturating_sub(more), (bottom + more).min(high));
            let light = self.light(&mut r, &work, needed, lights.even.as_ref())?;
            let own = if band >= high && !work.apart(false) { Some(self.lights(&mut r, &work, &light)?) } else { None };
            self.rest_of(&mut r, &work, light, own.as_ref().unwrap_or(&lights), (top, band), (&target_view, format))?;
            r.send();
            if let Some(own) = own {
                self.give_lights(own);
            }
            gpu.read(&target, &out, line, (wide * each, bottom - top), &mut rows)?;
            top = bottom;
        }
        self.give_lights(lights);
        Ok(())
    }

    fn work<'a>(
        &mut self,
        source: &'a Source,
        look: &'a Look,
        shot: &Shot,
        dither: f32,
    ) -> Result<Work<'a>, EngineError> {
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
            feed: source.feed,
        };
        let date = self.date(look, shot);
        let mut plan = plan;
        let edit = match &look.edit {
            None if shot.negative.lean.is_some() => extra_buffer(&self.gpu.device, &crate::edit::bare(shot)),
            None => self.gpu.no_edit.clone(),
            Some(e) => {
                plan.margin += detail_reach(e, u, looks_per_pixel(source, &numbers, (1.0, 1.0)));
                extra_buffer(&self.gpu.device, &e.numbers(shot))
            }
        };
        let mut work = Work {
            source,
            look,
            plan,
            numbers,
            date,
            sheet: None,
            edit,
            guide: None,
            places: Places::default(),
            leans: shot.negative.lean.is_some(),
        };
        if let Some(e) = look.edit.as_ref().filter(|e| e.needs.scene) {
            work.places = self.places(e, shot);
            if e.needs.guide {
                work.guide = Some(self.guide(&work, shot)?);
            }
        }
        Ok(work)
    }

    /// The places of an edit that are drawn, for the size of a shot.
    fn places(&mut self, e: &Arc<Edited>, shot: &Shot) -> Places {
        let (w, h) = shot.negative.size;
        // Large enough for the edge of a hard brush, small enough for the memory of a phone.
        let long = shot.size.0.max(shot.size.1).clamp(1024, 2560) as f32;
        let side = |v: f32| ((v / w.max(h) * long) as u32).max(1);
        let size = (side(w), side(h));
        if let Some((.., p)) = self.places.as_ref().filter(|(of, s, _)| Arc::ptr_eq(of, e) && *s == size) {
            return p.clone();
        }
        let up = |size: (u32, u32), format, data: &[u8]| {
            (!data.is_empty()).then(|| {
                let t = self.gpu.device.create_texture_with_data(
                    &self.gpu.queue,
                    &wgpu::TextureDescriptor {
                        label: Some("places"),
                        size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
                        mip_level_count: 1,
                        sample_count: 1,
                        dimension: wgpu::TextureDimension::D2,
                        format,
                        usage: wgpu::TextureUsages::TEXTURE_BINDING,
                        view_formats: &[],
                        texture_binding_view_dimension: None,
                    },
                    wgpu::util::TextureDataOrder::LayerMajor,
                    data,
                );
                t.create_view(&Default::default())
            })
        };
        let [a, b] = e.places(size);
        let four = wgpu::TextureFormat::Rgba8Unorm;
        let depth = e.depth.as_ref().and_then(|d| up((d.wide, d.high), wgpu::TextureFormat::R8Unorm, &d.cells));
        let p = [up(size, four, &a), up(size, four, &b), depth];
        self.places = Some((e.clone(), size, p.clone()));
        p
    }

    /// The large even parts of the negative, and the colour of its haze. They follow the picture at its edges: a guided
    /// filter in a small picture, used in full size. The cut and the camera have no part in it.
    fn guide(&mut self, w: &Work<'_>, shot: &Shot) -> Result<(wgpu::TextureView, wgpu::TextureView), EngineError> {
        let up = shot.negative.upright;
        if let Some((.., g, a)) = self.guide.as_ref().filter(|(id, u, ..)| *id == w.source.id && *u == up) {
            return Ok((g.view.clone(), a.view.clone()));
        }
        if let Some((.., a, b)) = self.guide.take() {
            self.pool.extend([a, b]);
        }
        let (gpu, numbers) = (self.gpu.clone(), self.numbers.clone());
        let mut r = round(&gpu, &numbers, w);
        let (nw, nh) = shot.negative.size;
        let k = GUIDE as f32 / nw.max(nh);
        let size = (((nw * k) as u32).max(1), ((nh * k) as u32).max(1));
        let whole = [0.0, 0.0, 1.0, 1.0];
        let small = self.take(size, whole);
        let (t, s) = (up.turn, w.source.size);
        let along = (t[0] * s.0 as f32).hypot(t[2] * s.1 as f32) / size.0 as f32;
        let down = (t[1] * s.0 as f32).hypot(t[3] * s.1 as f32) / size.1 as f32;
        let step = StepNumbers { sigma: (along.max(down) / 2.0).ceil().clamp(1.0, 6.0), ..small.step() };
        let from = [Some(&w.source.first), w.source.second.as_ref(), w.source.curve.as_ref()];
        r.draw(Pass::Glimpse, (&small.view, LIGHT), step, &from)?;
        let air = self.take((1, 1), whole);
        r.draw(Pass::Air, (&air.view, LIGHT), air.step(), &[Some(&small.view)])?;
        let products = self.take(size, whole);
        r.draw(Pass::GuideIn, (&products.view, LIGHT), products.step(), &[Some(&small.view), Some(&air.view)])?;
        let means = self.blurred(&mut r, products, (11.0, 11.0))?;
        let follow = self.take(size, whole);
        r.draw(Pass::GuideOut, (&follow.view, LIGHT), follow.step(), &[Some(&means.view)])?;
        let follow = self.blurred(&mut r, follow, (7.0, 7.0))?;
        r.send();
        self.pool.extend([small, means]);
        let out = (follow.view.clone(), air.view.clone());
        self.guide = Some((w.source.id, up, follow, air));
        Ok(out)
    }

    /// The date of a look, drawn for the size of a shot.
    fn date(&mut self, look: &Look, shot: &Shot) -> Option<Printed> {
        let stamp = look.stamp.as_ref()?;
        self.printed(Drawn::Date(stamp.clone(), shot.size), || stamp_layer(stamp, shot.size))
    }

    /// What of the frame lies on the picture itself. In a photo the whole frame is drawn afterwards.
    fn sheet(&mut self, look: &Look, shot: &Shot) -> Option<Printed> {
        let sheet = look.sheet.as_ref()?;
        self.printed(Drawn::Sheet(sheet.frame.clone(), sheet.seed, shot.size), || sheet.over_picture(shot.size))
    }

    fn printed(&mut self, what: Drawn, draw: impl FnOnce() -> Option<Layer>) -> Option<Printed> {
        if let Some((_, p)) = self.drawn.iter().find(|(w, _)| *w == what) {
            return p.clone();
        }
        let printed = draw().map(|l| {
            let texture = self.gpu.device.create_texture_with_data(
                &self.gpu.queue,
                &wgpu::TextureDescriptor {
                    label: Some("drawing"),
                    size: wgpu::Extent3d { width: l.wide, height: l.high, depth_or_array_layers: 1 },
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format: wgpu::TextureFormat::Rgba8Unorm,
                    usage: wgpu::TextureUsages::TEXTURE_BINDING,
                    view_formats: &[],
                    texture_binding_view_dimension: None,
                },
                wgpu::util::TextureDataOrder::LayerMajor,
                &l.rgba,
            );
            Printed { view: texture.create_view(&Default::default()), part: l.part }
        });
        // Two dates and two sheets, for a live picture with two looks. A photo has its own engine.
        let same = |w: &Drawn| std::mem::discriminant(w) == std::mem::discriminant(&what);
        if self.drawn.iter().filter(|(w, _)| same(w)).count() > 1
            && let Some(i) = self.drawn.iter().position(|(w, _)| same(w))
        {
            self.drawn.remove(i);
        }
        self.drawn.push((what, printed.clone()));
        printed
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
        self.pool.extend([l.near, l.middle, l.wide, l.mist, l.blurred, l.veil, l.even].into_iter().flatten());
    }

    /// The light that falls on rows of the sensor, through the glass. `even` comes from the whole picture when these rows
    /// are only a part of it.
    fn light(
        &mut self,
        r: &mut Round<'_>,
        w: &Work<'_>,
        (top, bottom): (u32, u32),
        even: Option<&Canvas>,
    ) -> Result<Canvas, EngineError> {
        let (wide, high) = (w.plan.work.0, bottom - top);
        let c = self.take((wide, high), [0.0, top as f32, wide as f32, high as f32]);
        self.scene(r, w, &c)?;
        let c = self.on_others(r, w, c)?;
        let c = match &w.look.edit {
            Some(e) if e.needs.detail => {
                let own = if even.is_none() && e.needs.texture { Some(self.even(r, w, &c)?) } else { None };
                let c = self.detail(r, w, e, c, even.or(own.as_ref()))?;
                self.pool.extend(own);
                c
            }
            _ => c,
        };
        self.blurred(r, c, (w.plan.soft, w.plan.soft))
    }

    /// The whole picture, small, and what texture is measured against.
    fn overview(&mut self, r: &mut Round<'_>, w: &Work<'_>) -> Result<(Canvas, Option<Canvas>), EngineError> {
        let (wide, high) = w.plan.work;
        let k = (1600.0 / wide.max(high) as f32).min(1.0);
        let size = (((wide as f32 * k) as u32).max(1), ((high as f32 * k) as u32).max(1));
        let c = self.take(size, [0.0, 0.0, wide as f32, high as f32]);
        self.scene(r, w, &c)?;
        let c = self.on_others(r, w, c)?;
        let even =
            if w.look.edit.as_ref().is_some_and(|e| e.needs.texture) { Some(self.even(r, w, &c)?) } else { None };
        Ok((self.blurred(r, c, (w.plan.soft * k, w.plan.soft * k))?, even))
    }

    /// The picture without anything smaller than about six pixels of one that is 1000 wide, in roots.
    fn even(&mut self, r: &mut Round<'_>, w: &Work<'_>, c: &Canvas) -> Result<Canvas, EngineError> {
        let small = self.smaller(r, c, NEAR_WIDE, false)?;
        let rooted = self.take(small.size, small.part);
        let step = StepNumbers { from0: small.part, ..rooted.step() };
        r.draw(Pass::Root, (&rooted.view, LIGHT), step, &[Some(&small.view)])?;
        self.pool.push(small);
        debug_assert_eq!(rooted.part[2], w.plan.work.0 as f32);
        let sigma = 6.0 * rooted.size.0 as f32 / 1000.0;
        self.blurred(r, rooted, (sigma, sigma))
    }

    /// Takes noise away and makes details clearer or calmer, in the size of the sensor.
    fn detail(
        &mut self,
        r: &mut Round<'_>,
        w: &Work<'_>,
        e: &Edited,
        c: Canvas,
        even: Option<&Canvas>,
    ) -> Result<Canvas, EngineError> {
        let mut now = self.take(c.size, c.part);
        let from = |c: &Canvas, to: &Canvas| StepNumbers { from0: c.part, ..to.step() };
        r.draw(Pass::Root, (&now.view, LIGHT), from(&c, &now), &[Some(&c.view)])?;
        self.pool.push(c);
        for (step, sigma, extra) in calm_rounds(e, looks_per_pixel(w.source, &w.numbers, (1.0, 1.0))) {
            let next = self.take(now.size, now.part);
            let numbers = StepNumbers { dir: [step, 0.0], sigma, extra, ..from(&now, &next) };
            r.draw(Pass::Calm, (&next.view, LIGHT), numbers, &[Some(&now.view)])?;
            self.pool.push(std::mem::replace(&mut now, next));
        }
        let u = w.plan.work.0 as f32 / 1000.0;
        let mut softer = [None, None];
        for (to, on, sigma) in [(0, e.needs.sharp, sharp_soft(u)), (1, e.needs.texture, texture_soft(u))] {
            if on {
                // The first turn reads from `now`, which is still needed.
                let first = self.take(now.size, now.part);
                let step = StepNumbers { dir: [1.0, 0.0], sigma, ..from(&now, &first) };
                r.draw(Pass::Blur, (&first.view, LIGHT), step, &[Some(&now.view)])?;
                softer[to] = Some(self.blurred(r, first, (0.0, sigma))?);
            }
        }
        let out = self.take(now.size, now.part);
        let views = [
            Some(&now.view),
            softer[0].as_ref().map(|c| &c.view),
            softer[1].as_ref().map(|c| &c.view),
            even.map(|c| &c.view),
        ];
        r.draw(Pass::Crisp, (&out.view, LIGHT), from(&now, &out), &views)?;
        self.pool.push(now);
        self.pool.extend(softer.into_iter().flatten());
        Ok(out)
    }

    /// Lays light on the exposures before it, when there are any.
    fn on_others(&mut self, r: &mut Round<'_>, w: &Work<'_>, c: Canvas) -> Result<Canvas, EngineError> {
        let Some(under) = &w.look.under else { return Ok(c) };
        let next = self.take(c.size, c.part);
        let step = StepNumbers { from0: c.part, extra: under.way, ..next.step() };
        r.draw(Pass::Under, (&next.view, LIGHT), step, &[Some(&c.view), Some(&under.view)])?;
        self.pool.push(c);
        Ok(next)
    }

    fn scene(&mut self, r: &mut Round<'_>, w: &Work<'_>, c: &Canvas) -> Result<(), EngineError> {
        let mut step = c.step();
        // Pixels of the source for each one drawn. Look often enough to miss none of them.
        let each = looks_per_pixel(w.source, &w.numbers, (step.scale[0], step.scale[1]));
        step.sigma = if step.scale[0] == 1.0 { w.plan.pixel } else { 0.0 };
        step.extra = if step.sigma > 0.0 {
            (each * step.sigma * 4.0).ceil().clamp(4.0, 10.0)
        } else {
            // Bent glass presses parts of the picture together.
            (each / 2.0 - 0.05).ceil().clamp(1.0, 6.0) + f32::from(u8::from(w.look.needs.bends))
        };
        let edits = w.look.edit.as_ref().is_some_and(|e| e.needs.scene) || w.leans;
        let pass = match (w.look.needs.glass, edits) {
            (false, false) => Pass::Scene,
            (true, false) => Pass::SceneGlass,
            (_, true) => Pass::SceneEdit,
        };
        let [a, b, depth] = &w.places;
        let from = [
            Some(&w.source.first),
            w.source.second.as_ref(),
            w.source.curve.as_ref(),
            w.guide.as_ref().map(|g| &g.0),
            a.as_ref(),
            b.as_ref(),
            depth.as_ref(),
            w.guide.as_ref().map(|g| &g.1),
        ];
        r.draw(pass, (&c.view, LIGHT), step, if edits { &from } else { &from[..3] })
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
            r.draw(Pass::Blur, (&next.view, LIGHT), step, &[Some(&now.view)])?;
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
        r.draw(Pass::Small, (&next.view, LIGHT), step, &[Some(&c.view)])?;
        Ok(next)
    }

    /// Light that spreads far, out of a small picture of its own.
    fn first_lights(&mut self, r: &mut Round<'_>, w: &Work<'_>) -> Result<Lights, EngineError> {
        let (small, even) = self.overview(r, w)?;
        let lights = self.lights(r, w, &small)?;
        self.pool.push(small);
        Ok(Lights { even, ..lights })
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
        if w.look.needs.blur || w.look.needs.veil {
            self.more_lights(r, w, light, &mut out)?;
        }
        Ok(out)
    }

    /// Small pictures for the extras: what is out of focus, and all light that is added.
    fn more_lights(
        &mut self,
        r: &mut Round<'_>,
        w: &Work<'_>,
        light: &Canvas,
        out: &mut Lights,
    ) -> Result<(), EngineError> {
        let n = w.look.needs;
        let all = self.smaller(r, light, NEAR_WIDE, false)?;
        let whole = [0.0, 0.0, w.plan.work.0 as f32, w.plan.work.1 as f32];
        let px = all.size.0 as f32 / 1000.0;
        if n.blur {
            let c = self.take(all.size, whole);
            let step = StepNumbers { from0: all.part, ..c.step() };
            r.draw(Pass::BlurredFar, (&c.view, LIGHT), step, &[Some(&all.view)])?;
            out.blurred = Some(c);
        }
        if !n.veil {
            self.pool.push(all);
            return Ok(());
        }
        let both = |v: f32| (v, v);
        let mut made: Vec<Canvas> = Vec::new();
        let hot = self.smaller(r, light, NEAR_WIDE, true)?;
        let copy = self.smaller(r, &hot, NEAR_WIDE, false)?;
        let middle = self.blurred(r, copy, both(10.0 * px))?;
        let small = self.smaller(r, &middle, FAR_WIDE, false)?;
        let far_px = small.size.0 as f32 / 1000.0;
        let wide = self.blurred(r, small, both(38.0 * far_px))?;
        let mut soft = None;
        if n.soft {
            let copy = self.smaller(r, &all, NEAR_WIDE, false)?;
            soft = Some(self.blurred(r, copy, both(8.0 * px))?);
        }
        let mut mist = None;
        if n.mist {
            let copy = self.smaller(r, &all, FAR_WIDE, false)?;
            mist = Some(self.blurred(r, copy, both(26.0 * far_px))?);
        }
        let from_hot = |c: &Canvas| StepNumbers { from0: hot.part, ..c.step() };
        let (mut star, mut other) = (None, None);
        if n.star || n.glitter {
            let sparks = self.take(all.size, whole);
            let from = [Some(&hot.view), Some(&middle.view), Some(&all.view), soft.as_ref().map(|s| &s.view)];
            r.draw(Pass::Sparks, (&sparks.view, LIGHT), from_hot(&sparks), &from)?;
            for (on, which, to) in [(n.star, 0.0, &mut star), (n.glitter, 1.0, &mut other)] {
                if !on {
                    continue;
                }
                let near = self.take(all.size, whole);
                let step = StepNumbers { from0: whole, extra: which, ..near.step() };
                r.draw(Pass::RaysNear, (&near.view, LIGHT), step, &[Some(&sparks.view)])?;
                let far = self.take(all.size, whole);
                r.draw(Pass::RaysFar, (&far.view, LIGHT), step, &[Some(&near.view)])?;
                self.pool.push(near);
                *to = Some(far);
            }
            made.push(sparks);
        }
        let mut ovals = None;
        if n.ovals {
            let c = self.take(all.size, whole);
            r.draw(Pass::Ovals, (&c.view, LIGHT), from_hot(&c), &[Some(&hot.view), Some(&middle.view)])?;
            ovals = Some(c);
        }
        let mut column = None;
        if n.smear {
            let c = self.take((all.size.0, 1), whole);
            r.draw(Pass::Column, (&c.view, LIGHT), from_hot(&c), &[Some(&hot.view), Some(&middle.view)])?;
            column = Some(c);
        }
        let veil = self.take(all.size, whole);
        let view = |c: &'_ Option<Canvas>| c.as_ref().map(|c| c.view.clone());
        let [soft_, mist_, star_, other_, ovals_, column_] = [&soft, &mist, &star, &other, &ovals, &column].map(view);
        let from = [
            column_.as_ref(),
            Some(&middle.view),
            Some(&wide.view),
            soft_.as_ref(),
            mist_.as_ref(),
            star_.as_ref(),
            other_.as_ref(),
            ovals_.as_ref(),
        ];
        r.draw(Pass::Veil, (&veil.view, LIGHT), veil.step(), &from)?;
        out.veil = Some(veil);
        self.pool.extend(made);
        self.pool.extend([soft, mist, star, other, ovals, column].into_iter().flatten());
        self.pool.extend([all, hot, middle, wide]);
        Ok(())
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
        let mut light = light;
        if lights.blurred.is_some() || lights.veil.is_some() {
            let next = self.take(light.size, light.part);
            let which =
                f32::from(u8::from(lights.blurred.is_some())) + 2.0 * f32::from(u8::from(lights.veil.is_some()));
            let step = StepNumbers { from0: light.part, extra: which, ..next.step() };
            let from =
                [Some(&light.view), lights.blurred.as_ref().map(|c| &c.view), lights.veil.as_ref().map(|c| &c.view)];
            r.draw(Pass::GlassOver, (&next.view, LIGHT), step, &from)?;
            self.pool.push(std::mem::replace(&mut light, next));
        }
        let mut now = self.take(light.size, light.part);
        let step = StepNumbers { from0: light.part, ..now.step() };
        let from = [Some(&light.view), near.as_ref(), middle.as_ref(), wide.as_ref(), mist.as_ref()];
        r.draw(Pass::Develop, (&now.view, LIGHT), step, &from)?;
        self.pool.push(light);
        if w.look.edit.as_ref().is_some_and(|e| e.needs.print) {
            let next = self.take(now.size, now.part);
            let step = StepNumbers { from0: now.part, ..next.step() };
            r.draw(Pass::Print, (&next.view, LIGHT), step, &[Some(&now.view), w.look.curves.as_ref()])?;
            self.pool.push(std::mem::replace(&mut now, next));
        }

        if p.sharp > 0.0 || p.cn > 0.0 || p.grain > 0.0 || p.pal > 1.0 {
            let mut soft = None;
            if p.sharp > 0.0 {
                // The first turn reads from `now`, which is still needed.
                let first = self.take(now.size, now.part);
                let sigma = w.plan.sharp;
                let step = StepNumbers { from0: now.part, dir: [1.0, 0.0], sigma, ..first.step() };
                r.draw(Pass::Blur, (&first.view, LIGHT), step, &[Some(&now.view)])?;
                soft = Some(self.blurred(r, first, (0.0, sigma))?);
            }
            let next = self.take(now.size, now.part);
            let step = StepNumbers { from0: now.part, from1: now.part, ..next.step() };
            let from = [Some(&now.view), soft.as_ref().map(|s| &s.view)];
            r.draw(Pass::Sensor, (&next.view, LIGHT), step, &from)?;
            self.pool.extend(soft);
            self.pool.push(std::mem::replace(&mut now, next));
        }

        let mut run = None;
        if p.bleed > 0.0 {
            let lab = self.take(now.size, now.part);
            let step = StepNumbers { from0: now.part, ..lab.step() };
            r.draw(Pass::AsLab, (&lab.view, LIGHT), step, &[Some(&now.view)])?;
            self.pool.push(std::mem::replace(&mut now, lab));
            let (down, along) = w.plan.bleed;
            let first = self.take(now.size, now.part);
            let step = StepNumbers { from0: now.part, dir: [1.0, 0.0], sigma: along, ..first.step() };
            r.draw(Pass::Blur, (&first.view, LIGHT), step, &[Some(&now.view)])?;
            run = Some(self.blurred(r, first, (0.0, down))?);
        }

        // What stands behind the camera needs its rows, and a few more of them.
        let (faults, worn) = (w.look.needs.faults, w.look.needs.worn || w.date.is_some() || w.sheet.is_some());
        let (wide, high) = (w.numbers.out[0] as u32, w.numbers.out[1] as u32);
        let first = rows.0.saturating_sub(w.reach());
        let last = (rows.0 + rows.1 + w.reach()).min(high.max(rows.0 + rows.1));
        let own = (faults || worn).then(|| {
            let (y, h) = if faults { (first, last - first) } else { rows };
            self.take((wide, h), [0.0, y as f32, wide as f32, h as f32])
        });
        let step = StepNumbers {
            origin: [0.0, own.as_ref().map_or(rows.0 as f32, |c| c.part[1])],
            scale: [1.0, 1.0],
            from0: now.part,
            from1: now.part,
            extra: f32::from(u8::from(own.is_some())),
            ..Default::default()
        };
        let from = [Some(&now.view), run.as_ref().map(|c| &c.view)];
        r.draw(Pass::Finish, own.as_ref().map_or((target, format), |c| (&c.view, LIGHT)), step, &from)?;
        self.pool.push(now);
        self.pool.extend(run);
        let Some(mut now) = own else { return Ok(()) };
        let step = StepNumbers { origin: [0.0, rows.0 as f32], scale: [1.0, 1.0], ..Default::default() };
        if faults {
            let next = worn.then(|| self.take((wide, rows.1), [0.0, rows.0 as f32, wide as f32, rows.1 as f32]));
            let into = next.as_ref().map_or((target, format), |c| (&c.view, LIGHT));
            r.draw(
                Pass::Faults,
                into,
                StepNumbers { from0: now.part, extra: if worn { 0.0 } else { w.numbers.dither }, ..step },
                &[Some(&now.view)],
            )?;
            let Some(next) = next else {
                self.pool.push(now);
                return Ok(());
            };
            self.pool.push(std::mem::replace(&mut now, next));
        }
        let on = |p: &Option<Printed>| f32::from(u8::from(p.is_some()));
        let step = StepNumbers {
            from0: now.part,
            from1: w.date.as_ref().map_or([0.0, 0.0, 1.0, 1.0], |d| d.part),
            dir: [on(&w.sheet), on(&w.date)],
            extra: w.numbers.dither,
            ..step
        };
        let from = [Some(&now.view), w.date.as_ref().map(|d| &d.view), w.sheet.as_ref().map(|d| &d.view)];
        r.draw(Pass::Worn, (target, format), step, &from)?;
        self.pool.push(now);
        Ok(())
    }
}

/// Copies the picture at `from` to another place that may be a pixel larger or smaller.
fn repeat(all: &mut [u8], line: usize, from: [u32; 4], to: [u32; 4]) {
    for y in 0..to[3] {
        let a = (from[1] + y.min(from[3] - 1)) as usize * line + from[0] as usize * 4;
        let b = (to[1] + y) as usize * line + to[0] as usize * 4;
        let n = from[2].min(to[2]) as usize * 4;
        all.copy_within(a..a + n, b);
        for x in from[2]..to[2] {
            let end = a + (from[2] as usize - 1) * 4;
            all.copy_within(end..end + 4, b + x as usize * 4);
        }
    }
}

/// Puts the middle of another picture into a place, made smaller by the mean of its pixels.
fn put(all: &mut [u8], line: usize, to: [u32; 4], p: &Picture) {
    let (w, h) = (to[2] as f32, to[3] as f32);
    let k = (p.wide as f32 / w).min(p.high as f32 / h);
    let (x0, y0) = ((p.wide as f32 - w * k) / 2.0, (p.high as f32 - h * k) / 2.0);
    let n = (k.ceil() as u32).clamp(1, 6);
    for y in 0..to[3] {
        for x in 0..to[2] {
            let mut sum = [0.0; 3];
            for i in 0..n * n {
                let off = |i: u32| (i as f32 + 0.5) / n as f32;
                let sx = (x0 + (x as f32 + off(i % n)) * k) as u32;
                let sy = (y0 + (y as f32 + off(i / n)) * k) as u32;
                let c = p.at(sx.min(p.wide - 1), sy.min(p.high - 1));
                (0..3).for_each(|n| sum[n] += c[n]);
            }
            let o = (to[1] + y) as usize * line + (to[0] + x) as usize * 4;
            (0..3).for_each(|c| all[o + c] = (sum[c] / (n * n) as f32 * 255.0 + 0.5) as u8);
        }
    }
}

/// A small copy of the photo inside a sheet.
fn small_part(p: &Picture, [x, y, w, h]: [u32; 4]) -> Picture {
    let wide = w.min(160);
    let high = ((h * wide) as f32 / w as f32).round().max(1.0) as u32;
    let mut out = Vec::with_capacity((wide * high * 4) as usize);
    for j in 0..high {
        for i in 0..wide {
            let mut sum = [0.0; 3];
            for k in 0..16u32 {
                let at = |i: u32, k: u32, n: u32, of: u32| {
                    ((i as f32 + (k as f32 + 0.5) / 4.0) / n as f32 * of as f32) as u32
                };
                let c = p.at(x + at(i, k % 4, wide, w).min(w - 1), y + at(j, k / 4, high, h).min(h - 1));
                (0..3).for_each(|n| sum[n] += c[n] / 16.0);
            }
            out.extend([sum[0], sum[1], sum[2], 1.0].map(|v| (v * 255.0 + 0.5) as u8));
        }
    }
    Picture { wide, high, pixels: Pixels::Eight(out) }
}

fn round<'a>(gpu: &'a Gpu, buffer: &'a wgpu::Buffer, work: &'a Work<'_>) -> Round<'a> {
    let mut numbers = bytemuck::bytes_of(&work.numbers).to_vec();
    numbers.resize(SLOT as usize, 0);
    Round {
        gpu,
        buffer,
        encoder: gpu.device.create_command_encoder(&Default::default()),
        numbers,
        look: work.look,
        edit: &work.edit,
    }
}

/// How many pixels of the source, along one side, stand behind one of the picture.
fn looks_per_pixel(source: &Source, n: &LookNumbers, scale: (f32, f32)) -> f32 {
    let (t, s) = (n.turn, source.size);
    let along = (t[0] * s.0 as f32).hypot(t[2] * s.1 as f32) * scale.0 / n.work[0];
    let down = (t[1] * s.0 as f32).hypot(t[3] * s.1 as f32) * scale.1 / n.work[1];
    along.max(down)
}

/// Rounds of smoothing against noise: how far each looks, and how much brightness and colour may differ. Noise is as large
/// as pixels of the source, so in a small picture only the wide rounds are left.
fn calm_rounds(e: &Edited, each: f32) -> impl Iterator<Item = (f32, f32, f32)> {
    let (y, k) = (e.needs.noise, e.needs.colour_noise);
    let rounds = [(0.048, 0.10), (0.032, 0.08), (0.018, 0.055), (0.0, 0.035)];
    rounds.into_iter().enumerate().filter_map(move |(i, (a, b))| {
        let step = (1 << i) as f32 / each.max(0.01);
        let (sigma, extra) = (y * a, k * b);
        (step > 0.7 && step < 60.0 && (sigma > 0.0 || extra > 0.0)).then_some((step, sigma.max(1e-4), extra.max(1e-4)))
    })
}
fn sharp_soft(u: f32) -> f32 {
    (0.55 * u).max(0.45)
}
fn texture_soft(u: f32) -> f32 {
    (1.1 * u).max(0.5)
}

/// Rows above and below that detail needs.
fn detail_reach(e: &Edited, u: f32, each: f32) -> u32 {
    if !e.needs.detail {
        return 0;
    }
    let soft = if e.needs.texture { texture_soft(u) } else { sharp_soft(u) };
    (calm_rounds(e, each).map(|r| 2.0 * r.0).sum::<f32>() + 3.0 * soft).ceil() as u32 + 2
}

impl Work<'_> {
    /// Whether light that spreads is made before the rest: when the picture comes in bands, and when its details are
    /// changed. Then it is the same in both cases.
    fn apart(&self, bands: bool) -> bool {
        (bands || self.look.edit.as_ref().is_some_and(|e| e.needs.detail)) && self.spreads()
    }

    fn spreads(&self) -> bool {
        let (p, n) = (&self.look.p, self.look.needs);
        p.halo > 0.0
            || p.glow > 0.0
            || p.mist > 0.0
            || n.blur
            || n.veil
            || self.look.edit.as_ref().is_some_and(|e| e.needs.texture)
    }

    /// Rows above and below that faults of a machine reach for.
    fn reach(&self) -> u32 {
        if self.look.needs.faults { (self.look.needs.reach * self.numbers.out_u).ceil() as u32 + 1 } else { 0 }
    }

    /// Rows of the sensor that rows of the picture need.
    fn rows(&self, top: u32, bottom: u32) -> (u32, u32) {
        let blur = if self.look.needs.blur { (4.0 * self.plan.work.0 as f32 / 1000.0).ceil() as u32 + 1 } else { 0 };
        let (k, m) = (self.plan.k.min(1.0), self.plan.margin + blur);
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
