use std::sync::Arc;

use wgpu::util::DeviceExt as _;

use crate::gpu::{EngineError, Gpu, LIGHT};

/// What kind of numbers a source holds. The numbers are those of the shader file.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Kind {
    /// Light of the scene, middle grey at 0.18.
    Linear = 0,
    /// A finished picture of the screen. It goes back to light so that it comes out unchanged without a look.
    Screen = 1,
    /// Brightness and colour in two planes, as cameras give them.
    Feed = 2,
}

/// How a feed of brightness and colour was mixed.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Mix {
    pub matrix: Matrix,
    /// All steps from 0 to 255, or the 16 to 235 of television.
    pub full: bool,
    /// Apple Log. Everything else is a finished picture of the screen.
    pub log: bool,
}
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Matrix {
    Bt601 = 0,
    #[default]
    Bt709 = 1,
    Bt2020 = 2,
}

/// Light on the graphics card.
#[derive(Clone)]
pub struct Source {
    pub(crate) first: wgpu::TextureView,
    pub(crate) second: Option<wgpu::TextureView>,
    pub(crate) curve: Option<wgpu::TextureView>,
    pub(crate) kind: Kind,
    pub(crate) feed: [f32; 4],
    pub size: (u32, u32),
    /// Steps of exposure on top.
    pub ev: f32,
    /// Another one for each new light, so that what was worked out from it can be used again.
    pub(crate) id: u64,
}

impl Source {
    fn new(first: wgpu::TextureView, kind: Kind, size: (u32, u32)) -> Self {
        static NEXT: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
        let id = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        Self { first, second: None, curve: None, kind, feed: [0.0; 4], size, ev: 0.0, id }
    }

    /// Linear light, middle grey at 0.18, as red, green, blue and one unused half float for each pixel.
    pub fn linear(gpu: &Arc<Gpu>, wide: u32, high: u32, light: &[half::f16]) -> Result<Self, EngineError> {
        let t = upload(gpu, (wide, high), LIGHT, bytemuck::cast_slice(light), None)?;
        Ok(Self::new(t.create_view(&Default::default()), Kind::Linear, (wide, high)))
    }

    /// A finished picture, four bytes for each pixel.
    pub fn screen(gpu: &Arc<Gpu>, wide: u32, high: u32, rgba: &[u8]) -> Result<Self, EngineError> {
        let t = upload(gpu, (wide, high), wgpu::TextureFormat::Rgba8Unorm, rgba, None)?;
        Ok(Self::new(t.create_view(&Default::default()), Kind::Screen, (wide, high)))
    }

    /// A finished picture that is on the card already.
    pub fn from_screen_texture(texture: &wgpu::Texture) -> Self {
        Self::new(texture.create_view(&Default::default()), Kind::Screen, (texture.width(), texture.height()))
    }

    /// Linear light that is on the card already.
    pub(crate) fn from_light(texture: &wgpu::Texture) -> Self {
        Self::new(texture.create_view(&Default::default()), Kind::Linear, (texture.width(), texture.height()))
    }

    /// Brightness in full size and colour in half, both on the card already.
    pub fn from_feed_textures(brightness: &wgpu::Texture, colour: &wgpu::Texture, mix: Mix) -> Self {
        let size = (brightness.width(), brightness.height());
        let mut s = Self::new(brightness.create_view(&Default::default()), Kind::Feed, size);
        s.second = Some(colour.create_view(&Default::default()));
        s.feed = [mix.matrix as u32 as f32, f32::from(u8::from(mix.full)), f32::from(u8::from(mix.log)), 0.0];
        s
    }

    /// Takes the way from the screen back to light from a measurement: 256 steps, made by [`Curve::texture`].
    pub fn with_curve(mut self, curve: Option<&Curve>) -> Self {
        self.curve = curve.map(|c| c.0.clone());
        self.feed[3] = f32::from(u8::from(curve.is_some()));
        self
    }
}

/// A measured way from the numbers of a feed back to light.
#[derive(Clone)]
pub struct Curve(wgpu::TextureView);
impl Curve {
    pub fn texture(gpu: &Arc<Gpu>, steps: &[f32; 256]) -> Self {
        let cells: Vec<[half::f16; 4]> = steps.iter().map(|v| [half::f16::from_f32(*v); 4]).collect();
        let t = gpu.device.create_texture_with_data(
            &gpu.queue,
            &descriptor((256, 1), LIGHT),
            wgpu::util::TextureDataOrder::LayerMajor,
            bytemuck::cast_slice(&cells),
        );
        Self(t.create_view(&Default::default()))
    }
}

fn descriptor(size: (u32, u32), format: wgpu::TextureFormat) -> wgpu::TextureDescriptor<'static> {
    wgpu::TextureDescriptor {
        label: Some("source"),
        size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: wgpu::TextureUsages::TEXTURE_BINDING | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
        texture_binding_view_dimension: None,
    }
}

/// `line` is the length of a row in `data`, when there is space at its end.
fn upload(
    gpu: &Arc<Gpu>,
    (wide, high): (u32, u32),
    format: wgpu::TextureFormat,
    data: &[u8],
    line: Option<u32>,
) -> Result<wgpu::Texture, EngineError> {
    if wide == 0 || high == 0 {
        return Err(EngineError::Size("a picture without a size".into()));
    }
    if wide.max(high) > gpu.max_side {
        return Err(EngineError::Size(format!("{wide} by {high} is more than this graphics card can hold")));
    }
    let texture = gpu.device.create_texture(&descriptor((wide, high), format));
    write(gpu, &texture, data, line)?;
    Ok(texture)
}

fn write(gpu: &Arc<Gpu>, texture: &wgpu::Texture, data: &[u8], line: Option<u32>) -> Result<(), EngineError> {
    let (wide, high) = (texture.width(), texture.height());
    let each = texture.format().block_copy_size(None).unwrap_or(4);
    let row = wide * each;
    let line = line.unwrap_or(row);
    // The last row may end where its pixels end.
    let want = u64::from(line) * u64::from(high - 1) + u64::from(row);
    let whole = line == row;
    if line < row || (data.len() as u64) < want || (whole && data.len() as u64 != want) {
        return Err(EngineError::Size(format!("{wide} by {high} needs {want} bytes and not {}", data.len())));
    }
    gpu.queue.write_texture(
        texture.as_image_copy(),
        data,
        wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(line), rows_per_image: None },
        texture.size(),
    );
    Ok(())
}

/// Textures for a feed that comes through memory. They are used again for each frame.
#[derive(Default)]
pub struct Planes {
    kept: Option<(wgpu::Texture, wgpu::Texture)>,
}

/// One plane in memory: its bytes and the length of a row.
#[derive(Clone, Copy)]
pub struct Plane<'a> {
    pub data: &'a [u8],
    pub line: u32,
}

impl Planes {
    /// Brightness, and colour in half size with blue and red beside each other.
    pub fn feed(
        &mut self,
        gpu: &Arc<Gpu>,
        size: (u32, u32),
        brightness: Plane<'_>,
        colour: Plane<'_>,
        mix: Mix,
    ) -> Result<Source, EngineError> {
        let half = (size.0.div_ceil(2), size.1.div_ceil(2));
        if size.0 == 0 || size.1 == 0 || size.0.max(size.1) > gpu.max_side {
            return Err(EngineError::Size(format!("a feed of {} by {} cannot be shown", size.0, size.1)));
        }
        if self.kept.as_ref().is_none_or(|(y, _)| (y.width(), y.height()) != size) {
            self.kept = Some((
                gpu.device.create_texture(&descriptor(size, wgpu::TextureFormat::R8Unorm)),
                gpu.device.create_texture(&descriptor(half, wgpu::TextureFormat::Rg8Unorm)),
            ));
        }
        let Some((y, c)) = &self.kept else { return Err(EngineError::Lost("no planes".into())) };
        write(gpu, y, brightness.data, Some(brightness.line))?;
        write(gpu, c, colour.data, Some(colour.line))?;
        Ok(Source::from_feed_textures(y, c, mix))
    }
}

/// Finds the way from the numbers of a feed back to light, out of the feed and a RAW photo of the same scene.
///
/// Both show the same things, so the darkest tenth of one is the darkest tenth of the other. `feed` is brightness on the
/// screen (0 to 1), `light` is brightness in linear light. `None` when the scene says too little.
pub fn measure_curve(feed: &[f32], light: &[f32]) -> Option<[f32; 256]> {
    const PARTS: usize = 64;
    let sorted = |v: &[f32]| {
        let mut v: Vec<f32> = v.iter().copied().filter(|x| x.is_finite()).collect();
        v.sort_by(f32::total_cmp);
        v
    };
    let (feed, light) = (sorted(feed), sorted(light));
    if feed.len() < 1000 || light.len() < 1000 {
        return None;
    }
    let at = |v: &[f32], part: f32| v[(part * (v.len() - 1) as f32) as usize];
    // How far the measurement is from the curve that is used without one, in steps of light.
    let mut points: Vec<(f32, f32)> = Vec::new();
    for i in 1..PARTS {
        let part = i as f32 / PARTS as f32;
        let (f, l) = (at(&feed, part), at(&light, part));
        // Black and white are cut off in the feed and say nothing.
        if f > 0.04 && f < 0.94 && l > 1e-4 && points.last().is_none_or(|p| f > p.0 + 0.008) {
            points.push((f, (l / film_back(f)).log2()));
        }
    }
    let (first, last) = (*points.first()?, *points.last()?);
    if points.len() < 8 || last.0 - first.0 < 0.35 || points.iter().any(|p| p.1.abs() > 5.0) {
        return None;
    }
    let mut off: Vec<f32> = (0..256)
        .map(|i| {
            let v = i as f32 / 255.0;
            let n = points.partition_point(|p| p.0 <= v);
            match n {
                0 => first.1,
                n if n == points.len() => last.1,
                n => {
                    let (a, b) = (points[n - 1], points[n]);
                    a.1 + (b.1 - a.1) * (v - a.0) / (b.0 - a.0)
                }
            }
        })
        .collect();
    for _ in 0..60 {
        let old = off.clone();
        for i in 1..255 {
            off[i] = (old[i - 1] + 2.0 * old[i] + old[i + 1]) / 4.0;
        }
    }
    let mut out = [0.0; 256];
    for i in 1..256 {
        // More light in is never less light out.
        out[i] = (film_back(i as f32 / 255.0) * off[i].exp2()).max(out[i - 1]);
    }
    Some(out)
}

/// `film` of the shader file: light of the scene to the screen.
pub(crate) fn film(x: f32) -> f32 {
    let x = x.max(0.0);
    ((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14)).clamp(0.0, 1.0).powf(1.0 / 2.2)
}

/// `film_back` of the shader file.
pub(crate) fn film_back(v: f32) -> f32 {
    let y = v.max(0.0).powf(2.2).min(1.0);
    let (a, b) = (2.51 - 2.43 * y, 0.03 - 0.59 * y);
    ((-b + (b * b + 4.0 * a * 0.14 * y).sqrt()) / (2.0 * a)).max(0.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_curve_is_found_again() {
        // A phone that lifts the dark and holds back the light.
        let tone = |l: f32| (yfcm_core::colour::film(l * 1.6)).powf(0.85);
        let light: Vec<f32> = (0..5000).map(|i| 0.004 * 1.0013f32.powi(i)).collect();
        // The feed sees the same scene from a moment earlier: the same things in another order.
        let feed: Vec<f32> = light.iter().rev().map(|l| tone(*l)).collect();
        let curve = measure_curve(&feed, &light).unwrap();
        for l in [0.02, 0.05, 0.18, 0.4, 0.8] {
            let back = curve[(tone(l) * 255.0).round() as usize];
            assert!((back / l).log2().abs() < 0.12, "{l} came back as {back}");
        }
        assert!(curve.windows(2).all(|w| w[1] >= w[0]));
    }

    #[test]
    fn a_wall_says_too_little_for_a_curve() {
        assert!(measure_curve(&[0.5; 5000], &[0.18; 5000]).is_none());
        assert!(measure_curve(&[0.1, 0.9], &[0.01, 0.9]).is_none());
    }
}

impl Planes {
    /// The same for a film, whose numbers may have 16 bits (the upper ten of them count). A card that knows no textures
    /// with 16 bits gets the upper eight.
    pub fn feed_of(
        &mut self,
        gpu: &Arc<Gpu>,
        size: (u32, u32),
        y: Plane<'_>,
        c: Plane<'_>,
        mix: Mix,
        deep: bool,
    ) -> Result<Source, EngineError> {
        if !deep {
            return self.feed(gpu, size, y, c, mix);
        }
        if !gpu.device.features().contains(wgpu::Features::TEXTURE_FORMAT_16BIT_NORM) {
            let upper = |p: Plane<'_>| p.data.as_chunks::<2>().0.iter().map(|b| b[1]).collect::<Vec<u8>>();
            let (a, b) = (upper(y), upper(c));
            return self.feed(
                gpu,
                size,
                Plane { data: &a, line: y.line / 2 },
                Plane { data: &b, line: c.line / 2 },
                mix,
            );
        }
        let half = (size.0.div_ceil(2), size.1.div_ceil(2));
        let one = upload(gpu, size, wgpu::TextureFormat::R16Unorm, y.data, Some(y.line))?;
        let two = upload(gpu, half, wgpu::TextureFormat::Rg16Unorm, c.data, Some(c.line))?;
        Ok(Source::from_feed_textures(&one, &two, mix))
    }
}
