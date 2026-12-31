//! The C side, for the camera code of each system. The declarations are in `native/yfcm.h`.
use std::{
    ffi::{CStr, CString, c_char, c_void},
    sync::Mutex,
};

use yfcm_core::Exif;
use yfcm_engine::{Light, Matrix, Mix, Opened, Plane};

use crate::rooms::{Room, Tell, hold, room};

pub(crate) fn mix(matrix: u8, full: bool, log: bool) -> Mix {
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

/// Says how the device stands now, as a quaternion that brings its own axes (right, up, out of the screen) to those of the
/// world. Long light lays frames on each other with it. It may come from any thread.
#[unsafe(no_mangle)]
pub extern "C" fn yfcm_live_motion(id: u32, x: f32, y: f32, z: f32, w: f32) {
    if let Some(r) = room(id) {
        *hold(&r.motion) = [x, y, z, w].iter().all(|v| v.is_finite()).then_some([x, y, z, w]);
    }
}

/// Says how far away things are in the frames that come now: one over metres for each cell, and no number where the sensor
/// knows nothing. The cells lie as the frames do. `line` is bytes from row to row. No values at all mean that nothing is
/// known any more. It may come from any thread.
///
/// # Safety
/// `values` must hold `high` rows of `line` bytes, or be null.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_live_depth(id: u32, wide: u32, high: u32, values: *const f32, line: u32) {
    let Some(r) = room(id) else { return };
    if values.is_null() || wide == 0 || high == 0 || line < wide * 4 || !line.is_multiple_of(4) {
        return r.deep(None, true);
    }
    let step = line as usize / 4;
    // SAFETY: the caller gives as many rows, and they are only read here.
    let all = unsafe { std::slice::from_raw_parts(values, step * (high as usize - 1) + wide as usize) };
    let rows: Vec<f32> = all.chunks(step).flat_map(|r| r[..wide as usize].iter().copied()).collect();
    r.deep_of(wide, high, &rows);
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
    let planes = [Plane { data: y, line: y_line }, Plane { data: c, line: c_line }];
    feed(&r, (wide, high), planes, mix(matrix, full, false))
}

pub(crate) fn feed(r: &Room, size: (u32, u32), [y, c]: [Plane<'_>; 2], mix: Mix) -> i32 {
    let gpu = hold(&r.live).gpu().clone();
    let source = hold(&r.planes).feed(&gpu, size, y, c, mix);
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
            r.counts(r.since());
            let mut live = hold(&r.live);
            if live.settings.size != (out.width(), out.height()) {
                // The size changed a moment ago. The next frame has a texture of the new size.
                return Ok(false);
            }
            let at = r.since();
            let drawn = live.draw_into(&source, at, &view, wgpu::TextureFormat::Bgra8Unorm)?;
            drop(live);
            gpu.device.poll(wgpu::PollType::wait_indefinitely()).map_err(|e| EngineError::Lost(e.to_string()))?;
            let drawn = Ok(drawn);
            r.filmed(&drawn, &source, at);
            drawn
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

// ---- the calls of Kotlin ----

/// What `Native.kt` calls. The names are those of its class, so both change together.
#[cfg(target_os = "android")]
pub mod android {
    use std::{
        ffi::{CStr, CString, c_char, c_void},
        ptr::null_mut,
        sync::Mutex,
    };

    use jni::{
        Env, EnvUnowned, JavaVM,
        errors::{Error, LogErrorAndDefault},
        jni_sig, jni_str,
        objects::{JByteBuffer, JClass, JObject, JString},
        refs::Global,
        sys::{jboolean, jfloat, jint, jlong},
    };
    use ndk_sys::{
        ANativeWindow_fromSurface, AndroidBitmap_getInfo, AndroidBitmap_lockPixels, AndroidBitmap_unlockPixels,
        AndroidBitmapInfo,
    };
    use yfcm_engine::Plane;

    use super::{YfcmOpened, feed, mix, yfcm_set_opener};
    use crate::{
        planes::Colours,
        rooms::{gpu, hold, room},
        screen::{Screen, Window},
    };

    /// `ANDROID_BITMAP_FORMAT_RGBA_8888`
    const RGBA: i32 = 1;

    static OPENER: Mutex<Option<Global<JObject<'static>>>> = Mutex::new(None);

    /// Remembers who opens the files that Rust does not know.
    #[unsafe(no_mangle)]
    pub extern "system" fn Java_io_github_qap1_yfcm_1native_Native_start<'a>(
        mut env: EnvUnowned<'a>,
        _: JClass<'a>,
        opener: JObject<'a>,
    ) {
        env.with_env(|env| -> Result<(), Error> {
            *hold(&OPENER) = Some(env.new_global_ref(opener)?);
            yfcm_set_opener(Some(open), Some(end));
            Ok(())
        })
        .resolve::<LogErrorAndDefault>();
    }

    /// The size that the live picture wants: width in the upper half, height in the lower. 0 when it is closed.
    #[unsafe(no_mangle)]
    pub extern "system" fn Java_io_github_qap1_yfcm_1native_Native_size<'a>(
        _: EnvUnowned<'a>,
        _: JClass<'a>,
        live: jint,
    ) -> jlong {
        let Some(r) = room(live as u32) else { return 0 };
        let (wide, high) = hold(&r.live).settings.size;
        i64::from(wide) << 32 | i64::from(high)
    }

    /// How the phone stands, see `yfcm_live_motion`.
    #[unsafe(no_mangle)]
    pub extern "system" fn Java_io_github_qap1_yfcm_1native_Native_motion<'a>(
        _: EnvUnowned<'a>,
        _: JClass<'a>,
        live: jint,
        x: jfloat,
        y: jfloat,
        z: jfloat,
        w: jfloat,
    ) {
        super::yfcm_live_motion(live as u32, x, y, z, w);
    }

    /// Gives the live picture a surface, or takes it away when it is null. After that the old one is not touched any more.
    /// Returns 0 without a surface, 1 when the card draws into it, 2 when pixels are copied.
    #[unsafe(no_mangle)]
    pub extern "system" fn Java_io_github_qap1_yfcm_1native_Native_attach<'a>(
        mut env: EnvUnowned<'a>,
        _: JClass<'a>,
        live: jint,
        surface: JObject<'a>,
        wide: jint,
        high: jint,
    ) -> jint {
        env.with_env(|env| -> Result<jint, Error> {
            let Some(r) = room(live as u32) else { return Ok(0) };
            // First away with the old one: two swapchains cannot stand on one window.
            r.put_on(None);
            if surface.as_raw().is_null() || wide <= 0 || high <= 0 {
                return Ok(0);
            }
            // SAFETY: `surface` is an `android.view.Surface` of this call, and the window is handed over to us.
            let window =
                unsafe { Window::own(ANativeWindow_fromSurface(env.get_raw().cast(), surface.as_raw().cast())) };
            let (Some(window), Ok(gpu)) = (window, gpu()) else { return Ok(0) };
            let screen = Screen::new(&gpu, window, (wide as u32, high as u32));
            let way = if screen.copies() { 2 } else { 1 };
            r.way.store(way as u32, std::sync::atomic::Ordering::Relaxed);
            r.put_on(Some(screen));
            Ok(way)
        })
        .resolve::<LogErrorAndDefault>()
    }

    /// Bytes of a direct buffer. They are only there during the call.
    fn bytes<'b>(env: &Env<'_>, b: &'b JByteBuffer<'_>) -> Result<&'b [u8], Error> {
        let (at, len) = (env.get_direct_buffer_address(b)?, env.get_direct_buffer_capacity(b)?);
        // SAFETY: Kotlin holds the frame until the call is over, and nobody writes into it.
        Ok(unsafe { std::slice::from_raw_parts(at, len) })
    }

    /// Draws a frame of the camera (`YUV_420_888`). `c_line` and `c_step` belong to both colour planes.
    /// Returns 1 when it was drawn, 0 when it was left out, -1 when it failed.
    #[unsafe(no_mangle)]
    pub extern "system" fn Java_io_github_qap1_yfcm_1native_Native_feed<'a>(
        mut env: EnvUnowned<'a>,
        _: JClass<'a>,
        live: jint,
        wide: jint,
        high: jint,
        y: JByteBuffer<'a>,
        y_line: jint,
        blue: JByteBuffer<'a>,
        red: JByteBuffer<'a>,
        c_line: jint,
        c_step: jint,
        matrix: jint,
        full: jboolean,
    ) -> jint {
        let outcome = env.with_env(|env| -> Result<jint, Error> {
            let Some(r) = room(live as u32) else { return Ok(-1) };
            if wide <= 0 || high <= 0 || y_line < wide || c_line <= 0 || c_step <= 0 {
                return Ok(-1);
            }
            let (w, h) = (wide as usize, high as usize);
            let half = (w.div_ceil(2), h.div_ceil(2));
            let y = bytes(env, &y)?;
            let colours = Colours {
                blue: bytes(env, &blue)?,
                red: bytes(env, &red)?,
                line: c_line as usize,
                step: c_step as usize,
            };
            let Some(y) = y.get(..y_line as usize * (h - 1) + w) else { return Ok(-1) };
            let mut kept = hold(&r.pairs);
            let need = colours.line * (half.1 - 1) + half.0 * 2;
            let pairs = if colours.is_ready() && colours.line >= half.0 * 2 && colours.red.len() + 1 >= need {
                // SAFETY: red is one byte behind blue in the same memory, so blue goes on until the end of red.
                let data = unsafe { std::slice::from_raw_parts(colours.blue.as_ptr(), need) };
                Plane { data, line: c_line as u32 }
            } else if colours.beside(half, &mut kept) {
                Plane { data: &kept, line: half.0 as u32 * 2 }
            } else {
                return Ok(-1);
            };
            let planes = [Plane { data: y, line: y_line as u32 }, pairs];
            Ok(feed(&r, (wide as u32, high as u32), planes, mix(matrix as u8, full, false)))
        });
        outcome.resolve::<LogErrorAndDefault>()
    }

    // ---- files ----

    /// Holds the picture of the system until Rust has taken it.
    struct Kept {
        bitmap: Global<JObject<'static>>,
        _exif: Option<CString>,
    }

    /// Asks `Opener.kt`. Called from the threads of Rust.
    extern "C" fn open(path: *const c_char, longest: u32, out: *mut YfcmOpened) -> bool {
        let asked = || -> Result<bool, Error> {
            // SAFETY: the caller gives a text that ends with a zero.
            let path = unsafe { CStr::from_ptr(path) }.to_string_lossy().into_owned();
            JavaVM::singleton()?.attach_current_thread(|env| -> Result<bool, Error> {
                let answer = ask(env, &path, longest);
                if env.exception_check() {
                    env.exception_clear();
                }
                let Some(o) = answer? else { return Ok(false) };
                // SAFETY: the caller gives a place for the answer.
                unsafe { *out = o };
                Ok(true)
            })
        };
        asked().unwrap_or(false)
    }

    fn ask(env: &mut Env<'_>, path: &str, longest: u32) -> Result<Option<YfcmOpened>, Error> {
        let path = env.new_string(path)?;
        let said = {
            let opener = hold(&OPENER);
            let Some(opener) = opener.as_ref() else { return Ok(None) };
            env.call_method(
                opener,
                jni_str!("open"),
                jni_sig!("(Ljava/lang/String;I)Lio/github/qap1/yfcm_native/Opened;"),
                &[(&path).into(), (longest as jint).into()],
            )?
            .l()?
        };
        if said.as_raw().is_null() {
            return Ok(None);
        }
        let bitmap = env.get_field(&said, jni_str!("bitmap"), jni_sig!("Landroid/graphics/Bitmap;"))?.l()?;
        let exif = env.get_field(&said, jni_str!("exif"), jni_sig!("Ljava/lang/String;"))?.l()?;
        let exif = if exif.as_raw().is_null() {
            None
        } else {
            let exif = env.cast_local::<JString>(exif)?;
            CString::new(exif.to_string()).ok()
        };
        let mut info = AndroidBitmapInfo { width: 0, height: 0, stride: 0, format: 0, flags: 0 };
        let mut pixels: *mut c_void = null_mut();
        let raw = env.get_raw().cast();
        // SAFETY: `bitmap` is a bitmap of this call, and both places are ours.
        let locked = unsafe {
            AndroidBitmap_getInfo(raw, bitmap.as_raw().cast(), &mut info) == 0
                && info.format == RGBA
                && AndroidBitmap_lockPixels(raw, bitmap.as_raw().cast(), &mut pixels) == 0
        };
        if !locked {
            return Ok(None);
        }
        let kept = Box::new(Kept { bitmap: env.new_global_ref(&bitmap)?, _exif: exif });
        Ok(Some(YfcmOpened {
            wide: info.width,
            high: info.height,
            kind: 0,
            pixels: pixels.cast(),
            line: info.stride as usize,
            exif: kept._exif.as_ref().map_or(std::ptr::null(), |e| e.as_ptr()),
            keep: Box::into_raw(kept).cast(),
        }))
    }

    extern "C" fn end(o: *mut YfcmOpened) {
        // SAFETY: `open` filled it, and this is called once for each.
        let kept = unsafe {
            let keep = std::mem::replace(&mut (*o).keep, null_mut());
            if keep.is_null() {
                return;
            }
            Box::from_raw(keep.cast::<Kept>())
        };
        let Ok(vm) = JavaVM::singleton() else { return };
        // A large picture goes at once and does not wait for the next cleaning of the system.
        let _ = vm.attach_current_thread(|env| -> Result<(), Error> {
            // SAFETY: `open` locked it.
            unsafe { AndroidBitmap_unlockPixels(env.get_raw().cast(), kept.bitmap.as_raw().cast()) };
            env.call_method(&kept.bitmap, jni_str!("recycle"), jni_sig!("()V"), &[])?;
            Ok(())
        });
    }
}
