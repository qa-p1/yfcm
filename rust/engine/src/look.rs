use std::sync::Arc;

use wgpu::util::DeviceExt as _;
use yfcm_core::{Params, Recipe, Table, colour};

use crate::gpu::{Gpu, LIGHT};

/// A camera ready to use: its numbers and its colours on the graphics card.
#[derive(Clone)]
pub struct Look {
    pub(crate) p: Params,
    pub(crate) strength: f32,
    pub(crate) table: wgpu::TextureView,
    pub(crate) table_size: u32,
}

impl Look {
    pub fn of(gpu: &Arc<Gpu>, recipe: &Recipe) -> Self {
        let table = match &recipe.look {
            Some(look) => look.table(),
            None => Table::of(33, |c| colour::look(c, &recipe.p)),
        };
        Self::with(gpu, &recipe.p, &table, recipe.strength)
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
        Self { p: p.clone(), strength, table: texture.create_view(&Default::default()), table_size: side }
    }
}
