use std::sync::Arc;

use crate::gpu::{EngineError, Gpu, LIGHT};

/// What kind of numbers a source holds. The numbers are those of the shader file.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Kind {
    /// Light of the scene, middle grey at 0.18.
    Linear = 0,
    /// A finished picture of the screen. It goes back to light so that it comes out unchanged without a look.
    Screen = 1,
}

/// Light on the graphics card.
#[derive(Clone)]
pub struct Source {
    pub(crate) first: wgpu::TextureView,
    pub(crate) kind: Kind,
    pub size: (u32, u32),
    /// Steps of exposure on top.
    pub ev: f32,
}

impl Source {
    /// Linear light, middle grey at 0.18, as red, green, blue and one unused half float for each pixel.
    pub fn linear(gpu: &Arc<Gpu>, wide: u32, high: u32, light: &[half::f16]) -> Result<Self, EngineError> {
        Self::upload(gpu, wide, high, LIGHT, Kind::Linear, bytemuck::cast_slice(light))
    }

    /// A finished picture, four bytes for each pixel.
    pub fn screen(gpu: &Arc<Gpu>, wide: u32, high: u32, rgba: &[u8]) -> Result<Self, EngineError> {
        Self::upload(gpu, wide, high, wgpu::TextureFormat::Rgba8Unorm, Kind::Screen, rgba)
    }

    /// A finished picture that is on the card already.
    pub fn from_screen_texture(texture: &wgpu::Texture) -> Self {
        Self {
            first: texture.create_view(&Default::default()),
            kind: Kind::Screen,
            size: (texture.width(), texture.height()),
            ev: 0.0,
        }
    }

    fn upload(
        gpu: &Arc<Gpu>,
        wide: u32,
        high: u32,
        format: wgpu::TextureFormat,
        kind: Kind,
        data: &[u8],
    ) -> Result<Self, EngineError> {
        let each = format.block_copy_size(None).unwrap_or(4);
        let want = u64::from(wide) * u64::from(high) * u64::from(each);
        if wide == 0 || high == 0 || data.len() as u64 != want {
            return Err(EngineError::Size(format!("{wide} by {high} needs {want} bytes and not {}", data.len())));
        }
        if wide.max(high) > gpu.max_side {
            return Err(EngineError::Size(format!("{wide} by {high} is more than this graphics card can hold")));
        }
        let size = wgpu::Extent3d { width: wide, height: high, depth_or_array_layers: 1 };
        let texture = gpu.device.create_texture(&wgpu::TextureDescriptor {
            label: Some("source"),
            size,
            mip_level_count: 1,
            sample_count: 1,
            dimension: wgpu::TextureDimension::D2,
            format,
            usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
            view_formats: &[],
            texture_binding_view_dimension: None,
        });
        gpu.queue.write_texture(
            texture.as_image_copy(),
            data,
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(wide * each), rows_per_image: None },
            size,
        );
        Ok(Self { first: texture.create_view(&Default::default()), kind, size: (wide, high), ev: 0.0 })
    }
}
