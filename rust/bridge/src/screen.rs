//! Where Flutter on Android takes the live picture from: a surface that the graphics card draws into. When no card can do
//! that, the finished pixels are copied into it.
use std::{ptr::NonNull, time::Duration};

use ndk_sys::{
    ANativeWindow, ANativeWindow_Buffer, ANativeWindow_lock, ANativeWindow_release, ANativeWindow_setBuffersGeometry,
    ANativeWindow_unlockAndPost,
};
use yfcm_engine::{
    EngineError, Frame, Gpu, Live, Source,
    wgpu::{self, rwh},
};

/// `WINDOW_FORMAT_RGBA_8888` of the system.
const RGBA: i32 = 1;

/// A window of the system. It lives until this is dropped.
pub struct Window(NonNull<ANativeWindow>);
// SAFETY: the system counts who holds a window and lets any thread use it.
unsafe impl Send for Window {}
impl Window {
    /// # Safety
    /// `raw` was made by `ANativeWindow_fromSurface` and is handed over.
    pub unsafe fn own(raw: *mut ANativeWindow) -> Option<Self> {
        NonNull::new(raw).map(Self)
    }
}
impl Drop for Window {
    fn drop(&mut self) {
        // SAFETY: it was handed over to us once.
        unsafe { ANativeWindow_release(self.0.as_ptr()) }
    }
}

enum Way {
    Card { surface: wgpu::Surface<'static>, config: wgpu::SurfaceConfiguration, again: bool },
    Copies(Frame),
}

/// The surface of a live picture. The order matters: the surface of the card goes before the window it stands on.
pub struct Screen {
    way: Way,
    size: (u32, u32),
    window: Window,
}

impl Screen {
    pub fn new(gpu: &Gpu, window: Window, size: (u32, u32)) -> Self {
        let way = match card(gpu, &window, size) {
            Some((surface, config)) => Way::Card { surface, config, again: false },
            None => Way::Copies(Frame::default()),
        };
        Self { way, size, window }
    }

    /// True when the card cannot draw into the surface and each picture is copied.
    pub fn copies(&self) -> bool {
        matches!(self.way, Way::Copies(_))
    }

    /// Draws a frame. `false` when it is left out, because it is not its time or the size has just changed.
    pub fn draw(&mut self, live: &mut Live, source: &Source, at: Duration) -> Result<bool, EngineError> {
        if live.settings.size != self.size || !live.is_due(at) {
            return Ok(false);
        }
        match &mut self.way {
            Way::Card { surface, config, again } => {
                let gpu = live.gpu().clone();
                if std::mem::take(again) {
                    configure(&gpu, surface, config)?;
                }
                let texture = match surface.get_current_texture() {
                    wgpu::CurrentSurfaceTexture::Success(t) => t,
                    wgpu::CurrentSurfaceTexture::Suboptimal(t) => {
                        *again = true;
                        t
                    }
                    wgpu::CurrentSurfaceTexture::Timeout | wgpu::CurrentSurfaceTexture::Occluded => return Ok(false),
                    wgpu::CurrentSurfaceTexture::Outdated | wgpu::CurrentSurfaceTexture::Lost => {
                        *again = true;
                        return Ok(false);
                    }
                    wgpu::CurrentSurfaceTexture::Validation => {
                        *again = true;
                        return Err(EngineError::Lost("the surface gave no texture".into()));
                    }
                };
                let view = texture.texture.create_view(&Default::default());
                let drawn = live.draw_into(source, at, &view, config.format);
                // Also after an error, because a texture that is not shown never comes back.
                gpu.queue.present(texture);
                // Lets go of what earlier frames held. It does not wait.
                gpu.device.poll(wgpu::PollType::Poll).map_err(|e| EngineError::Lost(e.to_string()))?;
                drawn
            }
            Way::Copies(frame) => {
                if !live.draw(source, at, frame)? {
                    return Ok(false);
                }
                copy(&self.window, frame)
            }
        }
    }
}

fn card(gpu: &Gpu, window: &Window, size: (u32, u32)) -> Option<(wgpu::Surface<'static>, wgpu::SurfaceConfiguration)> {
    let target = wgpu::SurfaceTargetUnsafe::RawHandle {
        raw_display_handle: Some(rwh::RawDisplayHandle::Android(rwh::AndroidDisplayHandle::new())),
        raw_window_handle: rwh::RawWindowHandle::AndroidNdk(rwh::AndroidNdkWindowHandle::new(window.0.cast())),
    };
    // SAFETY: `Screen` keeps the window longer than the surface.
    let surface = unsafe { gpu.instance.create_surface_unsafe(target) }.ok()?;
    let can = surface.get_capabilities(&gpu.adapter);
    // The engine gives finished numbers of the screen, so the surface must not change them again.
    let format = [wgpu::TextureFormat::Rgba8Unorm, wgpu::TextureFormat::Bgra8Unorm]
        .into_iter()
        .find(|f| can.formats.contains(f))?;
    let mut config = surface.get_default_config(&gpu.adapter, size.0, size.1)?;
    config.format = format;
    config.view_formats.clear();
    // The newest picture counts. Waiting for the screen would hold up the camera.
    config.present_mode = if can.present_modes.contains(&wgpu::PresentMode::Mailbox) {
        wgpu::PresentMode::Mailbox
    } else {
        wgpu::PresentMode::Fifo
    };
    configure(gpu, &surface, &config).ok()?;
    Some((surface, config))
}

fn configure(gpu: &Gpu, surface: &wgpu::Surface<'_>, config: &wgpu::SurfaceConfiguration) -> Result<(), EngineError> {
    // Without a scope an error here would end the app.
    let scope = gpu.device.push_error_scope(wgpu::ErrorFilter::Validation);
    surface.configure(&gpu.device, config);
    match pollster::block_on(scope.pop()) {
        Some(e) => Err(EngineError::Lost(e.to_string())),
        None => Ok(()),
    }
}

fn copy(window: &Window, frame: &Frame) -> Result<bool, EngineError> {
    let lost = || EngineError::Lost("the surface takes no pixels".into());
    let row = frame.wide as usize * 4;
    let mut to = ANativeWindow_Buffer {
        width: 0,
        height: 0,
        stride: 0,
        format: 0,
        bits: std::ptr::null_mut(),
        reserved: [0; 6],
    };
    let raw = window.0.as_ptr();
    // SAFETY: the window is ours, and between lock and post its buffer has `height` rows of `stride` pixels.
    unsafe {
        if ANativeWindow_setBuffersGeometry(raw, frame.wide as i32, frame.high as i32, RGBA) != 0
            || ANativeWindow_lock(raw, &mut to, std::ptr::null_mut()) != 0
        {
            return Err(lost());
        }
        let fits = !to.bits.is_null() && to.stride as usize * 4 >= row && to.format == RGBA;
        if fits {
            for (y, from) in frame.rgba.chunks_exact(row).take(to.height as usize).enumerate() {
                let into = to.bits.cast::<u8>().add(y * to.stride as usize * 4);
                std::ptr::copy_nonoverlapping(from.as_ptr(), into, row);
            }
        }
        ANativeWindow_unlockAndPost(raw);
        if fits { Ok(true) } else { Err(lost()) }
    }
}
