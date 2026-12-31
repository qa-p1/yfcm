//! Plays sound through the speaker of the device. Whoever opens one gives the numbers when they are asked for.

/// Fills pairs of numbers, left and right beside each other. It is called from the thread of the sound card, so it must
/// be quick and wait for nothing.
pub type Pull = Box<dyn FnMut(&mut [f32]) + Send>;

/// As long as it lives, it plays.
pub struct Speaker {
    /// Pairs in a second that it asks for.
    pub rate: u32,
    _playing: Playing,
}

impl Speaker {
    /// Nothing when there is no speaker, or another app holds it.
    pub fn open(pull: Pull) -> Option<Self> {
        let (playing, rate) = open(pull)?;
        Some(Self { rate, _playing: playing })
    }
}

#[cfg(any(target_vendor = "apple", windows))]
use others::{Playing, open};
#[cfg(any(target_vendor = "apple", windows))]
mod others {
    use cpal::{
        FromSample, SampleFormat, SizedSample, Stream, StreamConfig,
        traits::{DeviceTrait as _, HostTrait as _, StreamTrait as _},
    };

    use super::Pull;

    /// A stream may not leave its thread on every system, so it stays on one of its own until nobody wants it.
    pub struct Playing(std::sync::mpsc::Sender<()>);
    impl Drop for Playing {
        fn drop(&mut self) {
            let _ = self.0.send(());
        }
    }

    pub fn open(pull: Pull) -> Option<(Playing, u32)> {
        let (end, ended) = std::sync::mpsc::channel();
        let (tell, told) = std::sync::mpsc::channel();
        std::thread::Builder::new()
            .name("speaker".into())
            .spawn(move || match start(pull) {
                Some((stream, rate)) => {
                    let _ = tell.send(Some(rate));
                    // Ends when the speaker is dropped.
                    let _ = ended.recv();
                    drop(stream);
                }
                None => {
                    let _ = tell.send(None);
                }
            })
            .ok()?;
        told.recv().ok().flatten().map(|rate| (Playing(end), rate))
    }

    fn start(pull: Pull) -> Option<(Stream, u32)> {
        let device = cpal::default_host().default_output_device()?;
        let config = device.default_output_config().ok()?;
        let (format, config) = (config.sample_format(), StreamConfig::from(config));
        let rate = config.sample_rate;
        let stream = match format {
            SampleFormat::F32 => build::<f32>(&device, config, pull),
            SampleFormat::I16 => build::<i16>(&device, config, pull),
            SampleFormat::I32 => build::<i32>(&device, config, pull),
            _ => None,
        }?;
        stream.play().ok()?;
        Some((stream, rate))
    }

    fn build<T: SizedSample + FromSample<f32>>(
        device: &cpal::Device,
        config: StreamConfig,
        mut pull: Pull,
    ) -> Option<Stream> {
        let channels = usize::from(config.channels.max(1));
        let mut pairs = Vec::new();
        let fill = move |out: &mut [T], _: &cpal::OutputCallbackInfo| {
            pairs.resize(out.len() / channels * 2, 0.0);
            pull(&mut pairs);
            for (o, p) in out.chunks_exact_mut(channels).zip(pairs.as_chunks::<2>().0) {
                if let [one] = o {
                    *one = T::from_sample_((p[0] + p[1]) / 2.0);
                } else {
                    // Only the first two of many speakers.
                    o.iter_mut().enumerate().for_each(|(i, o)| *o = T::from_sample_(p.get(i).copied().unwrap_or(0.0)));
                }
            }
        };
        device.build_output_stream(config, fill, |_| (), None).ok()
    }
}

#[cfg(target_os = "android")]
use android::{Playing, open};
#[cfg(target_os = "android")]
mod android {
    use std::{ffi::c_void, ptr::null_mut};

    use ndk_sys::{
        AAUDIO_CALLBACK_RESULT_CONTINUE, AAUDIO_FORMAT_PCM_FLOAT, AAudio_createStreamBuilder, AAudioStream,
        AAudioStream_close, AAudioStream_getSampleRate, AAudioStream_requestStart, AAudioStream_requestStop,
        AAudioStreamBuilder_delete, AAudioStreamBuilder_openStream, AAudioStreamBuilder_setChannelCount,
        AAudioStreamBuilder_setDataCallback, AAudioStreamBuilder_setFormat, aaudio_data_callback_result_t,
    };

    use super::Pull;

    pub struct Playing {
        stream: *mut AAudioStream,
        pull: *mut Pull,
    }
    // SAFETY: a stream may be closed from any thread but its own, and nothing else is done with it.
    unsafe impl Send for Playing {}
    impl Drop for Playing {
        fn drop(&mut self) {
            // SAFETY: closing waits for a call that runs. After it nobody has `pull`.
            unsafe {
                AAudioStream_requestStop(self.stream);
                AAudioStream_close(self.stream);
                drop(Box::from_raw(self.pull));
            }
        }
    }

    unsafe extern "C" fn fill(
        _: *mut AAudioStream,
        user: *mut c_void,
        into: *mut c_void,
        pairs: i32,
    ) -> aaudio_data_callback_result_t {
        // SAFETY: `user` is the `Pull` of `Playing`, and the system gives room for `pairs` pairs of floats.
        let (pull, out) = unsafe {
            (&mut *user.cast::<Pull>(), std::slice::from_raw_parts_mut(into.cast::<f32>(), pairs.max(0) as usize * 2))
        };
        pull(out);
        AAUDIO_CALLBACK_RESULT_CONTINUE as aaudio_data_callback_result_t
    }

    pub fn open(pull: Pull) -> Option<(Playing, u32)> {
        let pull = Box::into_raw(Box::new(pull));
        // SAFETY: the builder is ours until it is deleted, and `pull` stays until the stream is closed.
        unsafe {
            let (mut builder, mut stream) = (null_mut(), null_mut());
            let made = AAudio_createStreamBuilder(&mut builder) == 0;
            if made {
                AAudioStreamBuilder_setFormat(builder, AAUDIO_FORMAT_PCM_FLOAT as _);
                AAudioStreamBuilder_setChannelCount(builder, 2);
                AAudioStreamBuilder_setDataCallback(builder, Some(fill), pull.cast());
                let opened = AAudioStreamBuilder_openStream(builder, &mut stream) == 0;
                AAudioStreamBuilder_delete(builder);
                if opened {
                    let playing = Playing { stream, pull };
                    let rate = AAudioStream_getSampleRate(stream).max(1) as u32;
                    return (AAudioStream_requestStart(stream) == 0).then_some((playing, rate));
                }
            }
            drop(Box::from_raw(pull));
        }
        None
    }
}

#[cfg(not(any(target_vendor = "apple", windows, target_os = "android")))]
use linux::{Playing, open};
#[cfg(not(any(target_vendor = "apple", windows, target_os = "android")))]
mod linux {
    use std::{
        ffi::{CStr, c_char, c_int, c_long, c_uint, c_ulong, c_void},
        ptr::null_mut,
        sync::{
            Arc,
            atomic::{AtomicBool, Ordering},
        },
        thread::JoinHandle,
    };

    use super::Pull;

    unsafe extern "C" {
        fn dlopen(name: *const c_char, flags: c_int) -> *mut c_void;
        fn dlsym(library: *mut c_void, name: *const c_char) -> *mut c_void;
    }

    /// The five calls of the sound library of Linux that are needed. It is asked for while yfcm runs, so a machine
    /// without it only has no sound.
    struct Alsa {
        open: unsafe extern "C" fn(*mut *mut c_void, *const c_char, c_int, c_int) -> c_int,
        set: unsafe extern "C" fn(*mut c_void, c_int, c_int, c_uint, c_uint, c_int, c_uint) -> c_int,
        write: unsafe extern "C" fn(*mut c_void, *const c_void, c_ulong) -> c_long,
        recover: unsafe extern "C" fn(*mut c_void, c_int, c_int) -> c_int,
        close: unsafe extern "C" fn(*mut c_void) -> c_int,
    }

    /// A machine without a sound card is no reason to write into the console.
    extern "C" fn quiet(_: *const c_char, _: c_int, _: *const c_char, _: c_int, _: *const c_char) {}

    fn alsa() -> Option<Alsa> {
        // SAFETY: the library stays open for good, and these are the types of its calls.
        unsafe {
            let library = dlopen(c"libasound.so.2".as_ptr(), 2);
            if library.is_null() {
                return None;
            }
            let call = |name: &CStr| Some(dlsym(library, name.as_ptr())).filter(|p| !p.is_null());
            if let Some(say) = call(c"snd_lib_error_set_handler") {
                type Say = extern "C" fn(*const c_char, c_int, *const c_char, c_int, *const c_char);
                std::mem::transmute::<*mut c_void, unsafe extern "C" fn(Say) -> c_int>(say)(quiet);
            }
            Some(Alsa {
                open: std::mem::transmute::<
                    *mut c_void,
                    unsafe extern "C" fn(*mut *mut c_void, *const c_char, c_int, c_int) -> c_int,
                >(call(c"snd_pcm_open")?),
                set: std::mem::transmute::<
                    *mut c_void,
                    unsafe extern "C" fn(*mut c_void, c_int, c_int, c_uint, c_uint, c_int, c_uint) -> c_int,
                >(call(c"snd_pcm_set_params")?),
                write: std::mem::transmute::<
                    *mut c_void,
                    unsafe extern "C" fn(*mut c_void, *const c_void, c_ulong) -> c_long,
                >(call(c"snd_pcm_writei")?),
                recover: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(*mut c_void, c_int, c_int) -> c_int>(
                    call(c"snd_pcm_recover")?,
                ),
                close: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(*mut c_void) -> c_int>(call(
                    c"snd_pcm_close",
                )?),
            })
        }
    }

    pub struct Playing {
        over: Arc<AtomicBool>,
        thread: Option<JoinHandle<()>>,
    }
    impl Drop for Playing {
        fn drop(&mut self) {
            self.over.store(true, Ordering::Relaxed);
            if let Some(t) = self.thread.take() {
                let _ = t.join();
            }
        }
    }

    struct Card(*mut c_void);
    // SAFETY: only the thread that writes has it.
    unsafe impl Send for Card {}

    pub fn open(mut pull: Pull) -> Option<(Playing, u32)> {
        const RATE: u32 = 48_000;
        // `SND_PCM_FORMAT_FLOAT_LE`, `SND_PCM_ACCESS_RW_INTERLEAVED`, and a tenth of a second on its way.
        const FLOAT: c_int = 14;
        const PAIRS: c_int = 3;
        const LATE: c_uint = 100_000;
        let alsa = alsa()?;
        let mut card = null_mut();
        // SAFETY: the card is ours when both calls went well, and it is closed by the thread or here.
        unsafe {
            if (alsa.open)(&mut card, c"default".as_ptr(), 0, 0) < 0 {
                return None;
            }
            if (alsa.set)(card, FLOAT, PAIRS, 2, RATE, 1, LATE) < 0 {
                (alsa.close)(card);
                return None;
            }
        }
        let over = Arc::new(AtomicBool::new(false));
        let (stop, card) = (over.clone(), Card(card));
        let thread = std::thread::Builder::new().name("speaker".into()).spawn(move || {
            let card = card;
            let mut some = [0.0f32; 960];
            while !stop.load(Ordering::Relaxed) {
                pull(&mut some);
                // SAFETY: `some` holds 480 pairs of floats. Writing waits until there is room.
                let n = unsafe { (alsa.write)(card.0, some.as_ptr().cast(), 480) };
                // SAFETY: the card is ours.
                if n < 0 && unsafe { (alsa.recover)(card.0, n as c_int, 1) } < 0 {
                    break;
                }
            }
            // SAFETY: nothing uses it after this.
            unsafe { (alsa.close)(card.0) };
        });
        Some((Playing { over, thread: Some(thread.ok()?) }, RATE))
    }
}
