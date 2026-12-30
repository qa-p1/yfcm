use std::sync::Arc;

use wgpu::util::DeviceExt as _;
use yfcm_core::{Params, Recipe, Table, colour, parts::DateStamp};

use crate::{
    draw::Sheet,
    edit::{CURVE, Edited, edited},
    extras::{Needs, extras},
    gpu::{Gpu, LIGHT, Pass, extra_buffer},
    plan::dice,
};

/// A camera ready to use: its numbers and its colours on the graphics card, and what the recipe adds to them.
#[derive(Clone)]
pub struct Look {
    pub(crate) p: Params,
    pub(crate) strength: f32,
    pub(crate) table: wgpu::TextureView,
    pub(crate) table_size: u32,
    pub(crate) extra: wgpu::Buffer,
    pub(crate) needs: Needs,
    pub(crate) stretch: f32,
    pub(crate) stamp: Option<Arc<DateStamp>>,
    pub(crate) sheet: Option<Arc<Sheet>>,
    pub(crate) edit: Option<Arc<Edited>>,
    /// Lines for the colours of the print.
    pub(crate) curves: Option<wgpu::TextureView>,
}

fn line_texture(gpu: &Arc<Gpu>, cells: &[[f32; 4]]) -> wgpu::TextureView {
    let cells: Vec<[half::f16; 4]> = cells.iter().map(|c| c.map(half::f16::from_f32)).collect();
    let t = gpu.device.create_texture_with_data(
        &gpu.queue,
        &wgpu::TextureDescriptor {
            label: Some("curves"),
            size: wgpu::Extent3d { width: cells.len() as u32, height: 1, depth_or_array_layers: 1 },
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

impl Look {
    pub fn of(gpu: &Arc<Gpu>, recipe: &Recipe) -> Self {
        let p = recipe.texture.as_ref().map_or_else(|| recipe.p.clone(), |t| t.on(&recipe.p));
        let camera = |c| match &recipe.look {
            Some(look) => look.at(c),
            None => colour::look(c, &p),
        };
        let tilt = recipe.glass.as_ref().and_then(|g| g.tilt);
        let still = dice(recipe.seed, u32::MAX - 1);
        let tone = recipe.texture.clone().unwrap_or_default().tone(tilt, [still[0], still[1]]);
        let mut look = match tone {
            None => Self::with(gpu, &p, &Table::of(33, camera), recipe.strength),
            // Age and paper stay when the camera's own look is turned down.
            Some(tone) => {
                let s = recipe.strength;
                let mixed = |c: colour::Rgb| {
                    let to = camera(c);
                    tone([0, 1, 2].map(|i| c[i] + (to[i] - c[i]) * s))
                };
                Self::with(gpu, &p, &Table::of(33, mixed), 1.0)
            }
        };
        let (numbers, needs) = extras(recipe);
        if needs.any() {
            look.extra = extra_buffer(&gpu.device, &numbers);
        }
        look.needs = needs;
        look.stretch = recipe.glass.as_ref().map_or(1.0, |g| g.stretch());
        look.stamp = recipe.stamp.clone().filter(|s| s.date.is_some() || s.line.is_some()).map(Arc::new);
        look.sheet = Sheet::of(recipe).map(Arc::new);
        let mut passes = needs.passes();
        if look.stamp.is_some() || look.sheet.is_some() {
            passes.push(Pass::Worn);
        }
        look.edit = edited(recipe.edit.as_ref());
        if let Some(e) = &look.edit {
            passes.extend(e.needs.passes());
            if e.needs.print && !e.edit.curves.is_flat() {
                look.curves = Some(line_texture(gpu, &e.edit.curves.table(CURVE)));
            }
        }
        // A driver that refuses a pass says so again when it is used.
        let _ = gpu.warm(&passes);
        look
    }

    /// Reads the files that an edit names, inside of `home`: places that were found, and depth.
    pub fn load(mut self, home: &std::path::Path) -> Self {
        if let Some(e) = self.edit.take() {
            let mut e = Arc::unwrap_or_clone(e);
            e.load(home);
            self.edit = Some(Arc::new(e));
        }
        self
    }

    /// By how much the picture has to be stretched along its long side, for a real front lens that pressed it together.
    pub fn stretch(&self) -> f32 {
        self.stretch
    }

    /// The colours of `table` with everything else of `p`.
    pub fn with(gpu: &Arc<Gpu>, p: &Params, table: &Table, strength: f32) -> Self {
        let cells: Vec<[half::f16; 4]> =
            table.cells().iter().map(|c| [c[0], c[1], c[2], 1.0].map(half::f16::from_f32)).collect();
        let side = table.size() as u32;
        let texture = gpu.device.create_texture_with_data(
            &gpu.queue,
            &wgpu::TextureDescriptor {
                label: Some("colours"),
                size: wgpu::Extent3d { width: side, height: side, depth_or_array_layers: side },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D3,
                format: LIGHT,
                usage: wgpu::TextureUsages::TEXTURE_BINDING,
                view_formats: &[],
                texture_binding_view_dimension: None,
            },
            wgpu::util::TextureDataOrder::LayerMajor,
            bytemuck::cast_slice(&cells),
        );
        Self {
            p: p.clone(),
            strength,
            table: texture.create_view(&Default::default()),
            table_size: side,
            extra: gpu.no_extras.clone(),
            needs: Needs::default(),
            stretch: 1.0,
            stamp: None,
            sheet: None,
            edit: None,
            curves: None,
        }
    }
}
