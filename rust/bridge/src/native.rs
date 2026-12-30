//! The C side, for the camera code of each system. The declarations are in `native/yfcm.h`.
use std::{
    ffi::{CStr, CString, c_char, c_void},
    sync::Mutex,
};

use yfcm_core::Exif;
use yfcm_engine::{Light, Matrix, Mix, Opened, Plane};

use crate::rooms::{Tell, hold, room};

fn mix(matrix: u8, full: bool, log: bool) -> Mix {
    let matrix = match matrix {
        0 => Matrix::Bt601,
        2 => Matrix::Bt2020,
        _ => Matrix::Bt709,
    };
    Mix { matrix, full, log }
}

/// Calls `call` with `user` from any thread each time a new live picture is there. A null `call` ends it.
///
/// # Safety
/// `call` and `user` must stay usable from any thread until this is called again with a null `call`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_live_tell(id: u32, call: Option<extern "C" fn(*mut c_void)>, user: *mut c_void) {
    if let Some(r) = room(id) {
        *hold(&r.tell) = call.map(|call| Tell { call, user });
    }
}

/// Copies the newest live picture, four bytes for each pixel, and says how large it is. Returns how many bytes it has.
/// Nothing is copied when `room_for` is smaller than that, so ask with 0 first.
///
/// # Safety
/// `into` must have space for `room_for` bytes, `wide` and `high` must point to a number each.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_live_copy(
    id: u32,
    into: *mut u8,
    room_for: usize,
    wide: *mut u32,
    high: *mut u32,
) -> usize {
    let Some(r) = room(id) else { return 0 };
    let front = hold(&r.front);
    // SAFETY: the caller gives two places for the size.
    unsafe {
        *wide = front.wide;
        *high = front.high;
    }
    if !into.is_null() && room_for >= front.rgba.len() {
        // SAFETY: the caller has room for that many bytes, and the picture is ours.
        unsafe { std::ptr::copy_nonoverlapping(front.rgba.as_ptr(), into, front.rgba.len()) };
    }
    front.rgba.len()
}

/// The size that the live picture wants to be drawn in.
///
/// # Safety
/// `wide` and `high` must point to a number each.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_live_size(id: u32, wide: *mut u32, high: *mut u32) -> bool {
    let Some(r) = room(id) else { return false };
    let size = hold(&r.live).settings.size;
    // SAFETY: the caller gives two places for the size.
    unsafe {
        *wide = size.0;
        *high = size.1;
    }
    true
}

/// Draws a frame out of memory: brightness, and colour in half size with blue and red beside each other (NV12).
/// Returns 1 when it was drawn, 0 when it was left out, -1 when it failed.
///
/// # Safety
/// `y` must hold `high` rows of `y_line` bytes, `c` half as many rows, rounded up, of `c_line` bytes. The last row of
/// each may end with its last pixel.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_live_feed(
    id: u32,
    wide: u32,
    high: u32,
    y: *const u8,
    y_line: u32,
    c: *const u8,
    c_line: u32,
    matrix: u8,
    full: bool,
) -> i32 {
    let Some(r) = room(id) else { return -1 };
    if y.is_null() || c.is_null() || wide == 0 || high == 0 || y_line < wide || c_line < wide.div_ceil(2) * 2 {
        return -1;
    }
    let size = |line: u32, rows: u32, row: u32| line as usize * (rows as usize - 1) + row as usize;
    // SAFETY: the caller gives planes of these sizes, and they are only read here.
    let (y, c) = unsafe {
        (
            std::slice::from_raw_parts(y, size(y_line, high, wide)),
            std::slice::from_raw_parts(c, size(c_line, high.div_ceil(2), wide.div_ceil(2) * 2)),
        )
    };
    let gpu = hold(&r.live).gpu().clone();
    let source = hold(&r.planes).feed(
        &gpu,
        (wide, high),
        Plane { data: y, line: y_line },
        Plane { data: c, line: c_line },
        mix(matrix, full, false),
    );
    match source.map(|s| r.ready(s)).and_then(|s| r.show(&s)) {
        Ok(true) => 1,
        Ok(false) => 0,
        Err(_) => -1,
    }
}

// ---- files that only the system can open ----

/// A photo that the system opened, upright. `kind` 0 is a finished picture with four bytes for each pixel, 1 is linear
/// light (middle grey at 0.18) with four half floats. `exif` is JSON as in `rust/core/src/exif.rs`, or null.
#[repr(C)]
pub struct YfcmOpened {
    pub wide: u32,
    pub high: u32,
    pub kind: u32,
    pub pixels: *const u8,
    pub line: usize,
    pub exif: *const c_char,
    /// For the system, to let go of what it holds.
    pub keep: *mut c_void,
}
type OpenCall = extern "C" fn(*const c_char, u32, *mut YfcmOpened) -> bool;
type EndCall = extern "C" fn(*mut YfcmOpened);
static OPENER: Mutex<Option<(OpenCall, EndCall)>> = Mutex::new(None);

/// Tells Rust how the system opens a photo that Rust does not know: HEIF, DNG and the files of real cameras.
/// `open` gets a path and the longest side that is needed (0 is all), and may be called from any thread.
#[unsafe(no_mangle)]
pub extern "C" fn yfcm_set_opener(open: Option<OpenCall>, end: Option<EndCall>) {
    *hold(&OPENER) = open.zip(end);
}

/// What the system makes of a file.
pub enum Seen {
    Finished(Opened),
    Light(Light, Exif),
}

pub fn open_by_system(path: &str, longest: u32) -> Option<Seen> {
    let (open, end) = (*hold(&OPENER))?;
    let path = CString::new(path).ok()?;
    let mut o = YfcmOpened {
        wide: 0,
        high: 0,
        kind: 0,
        pixels: std::ptr::null(),
        line: 0,
        exif: std::ptr::null(),
        keep: std::ptr::null_mut(),
    };
    if !open(path.as_ptr(), longest, &mut o) {
        return None;
    }
    let seen = read_opened(&o);
    end(&mut o);
    seen
}

fn read_opened(o: &YfcmOpened) -> Option<Seen> {
    let each = if o.kind == 1 { 8 } else { 4 };
    let row = o.wide as usize * each;
    if o.pixels.is_null() || o.wide == 0 || o.high == 0 || o.line < row {
        return None;
    }
    let exif = if o.exif.is_null() {
        Exif::default()
    } else {
        // SAFETY: the system gives a text that ends with a zero.
        serde_json::from_slice(unsafe { CStr::from_ptr(o.exif) }.to_bytes()).unwrap_or_default()
    };
    let mut data = Vec::with_capacity(row * o.high as usize);
    for y in 0..o.high as usize {
        // SAFETY: the system gives `high` rows of `line` bytes, and a row of pixels is not longer.
        data.extend_from_slice(unsafe { std::slice::from_raw_parts(o.pixels.add(y * o.line), row) });
    }
    Some(if o.kind == 1 {
        let light = data.as_chunks::<2>().0.iter().map(|b| yfcm_engine::f16::from_le_bytes(*b)).collect();
        Seen::Light((o.wide, o.high, light), exif)
    } else {
        Seen::Finished(Opened { wide: o.wide, high: o.high, rgba: data, exif })
    })
}

// ---- textures of Metal ----

#[cfg(target_vendor = "apple")]
pub mod metal {
    use std::{ffi::c_void, time::Instant};

    use objc2::{rc::Retained, runtime::ProtocolObject};
    use objc2_metal::{MTLTexture, MTLTextureType};
    use yfcm_engine::{
        EngineError, Gpu, Source,
        wgpu::{self, hal},
    };

    use super::mix;
    use crate::rooms::{gpu, hold, room};

    /// The graphics card (`id<MTLDevice>`) that textures must be made on. It is not handed over: do not release it.
    #[unsafe(no_mangle)]
    pub extern "C" fn yfcm_metal_device() -> *mut c_void {
        let Ok(gpu) = gpu() else { return std::ptr::null_mut() };
        // SAFETY: only its address is taken, and the card lives as long as the app.
        let Some(device) = (unsafe { gpu.device.as_hal::<hal::api::Metal>() }) else { return std::ptr::null_mut() };
        Retained::as_ptr(device.raw_device()) as *mut c_void
    }

    /// # Safety
    /// `raw` is an `id<MTLTexture>` made on `yfcm_metal_device`, of `format`.
    unsafe fn texture(
        gpu: &Gpu,
        raw: *mut c_void,
        format: wgpu::TextureFormat,
        usage: wgpu::TextureUsages,
        state: wgpu::TextureUses,
    ) -> Option<wgpu::Texture> {
        // SAFETY: the caller gives a texture. It is held for as long as wgpu uses it.
        let raw = unsafe { Retained::retain(raw.cast::<ProtocolObject<dyn MTLTexture>>()) }?;
        let (width, height) = (raw.width() as u32, raw.height() as u32);
        let size = wgpu::Extent3d { width, height, depth_or_array_layers: 1 };
        // SAFETY: size and format are those of the texture.
        unsafe {
            let hal = hal::metal::Device::texture_from_raw(
                raw,
                format,
                MTLTextureType::Type2D,
                1,
                1,
                hal::CopyExtent { width, height, depth: 1 },
                None,
            );
            Some(gpu.device.create_texture_from_hal::<hal::api::Metal>(
                hal,
                &wgpu::TextureDescriptor {
                    label: Some("system"),
                    size,
                    mip_level_count: 1,
                    sample_count: 1,
                    dimension: wgpu::TextureDimension::D2,
                    format,
                    usage,
                    view_formats: &[],
                    texture_binding_view_dimension: None,
                },
                state,
                true,
            ))
        }
    }

    /// Draws a frame from textures into a texture (BGRA), and waits until it is there. `y` and `c` are brightness and
    /// colour. With `deep` they have 16 bits for each number. Returns 1 when it was drawn, 0 when left out, -1 when it failed.
    ///
    /// # Safety
    /// `y`, `c` and `out` are `id<MTLTexture>` made on `yfcm_metal_device`.
    #[unsafe(no_mangle)]
    pub unsafe extern "C" fn yfcm_live_metal(
        id: u32,
        y: *mut c_void,
        c: *mut c_void,
        out: *mut c_void,
        matrix: u8,
        full: bool,
        log: bool,
        deep: bool,
    ) -> i32 {
        let Some(r) = room(id) else { return -1 };
        let began = Instant::now();
        let draw = || -> Result<bool, EngineError> {
            let gpu = gpu()?;
            let lost = || EngineError::Lost("a frame without textures".into());
            let (one, two) = if deep {
                (wgpu::TextureFormat::R16Unorm, wgpu::TextureFormat::Rg16Unorm)
            } else {
                (wgpu::TextureFormat::R8Unorm, wgpu::TextureFormat::Rg8Unorm)
            };
            let (read, seen) = (wgpu::TextureUsages::TEXTURE_BINDING, wgpu::TextureUses::RESOURCE);
            let (paint, target) = (wgpu::TextureUsages::RENDER_ATTACHMENT, wgpu::TextureUses::COLOR_TARGET);
            // SAFETY: the caller gives textures of these formats.
            let (y, c, out) = unsafe {
                (
                    texture(&gpu, y, one, read, seen).ok_or_else(lost)?,
                    texture(&gpu, c, two, read, seen).ok_or_else(lost)?,
                    texture(&gpu, out, wgpu::TextureFormat::Bgra8Unorm, paint, target).ok_or_else(lost)?,
                )
            };
            let source = r.ready(Source::from_feed_textures(&y, &c, mix(matrix, full, log)));
            let view = out.create_view(&Default::default());
            let mut live = hold(&r.live);
            if live.settings.size != (out.width(), out.height()) {
                // The size changed a moment ago. The next frame has a texture of the new size.
                return Ok(false);
            }
            let drawn = live.draw_into(&source, r.since(), &view, wgpu::TextureFormat::Bgra8Unorm)?;
            drop(live);
            gpu.device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| EngineError::Lost(e.to_string()))?;
            Ok(drawn)
        };
        let drawn = draw();
        r.count(&drawn, began);
        match drawn {
            Ok(true) => 1,
            Ok(false) => 0,
            Err(_) => -1,
        }
    }
}
