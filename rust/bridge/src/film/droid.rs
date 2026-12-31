//! The codecs of Android, reached through `FilmEncoder.kt`. It packs, and the file is written here, because a film of the
//! system's own writer is lost when the app is killed.
use std::{
    collections::HashMap,
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicI64, Ordering},
    },
};

use jni::{
    Env, EnvUnowned, JValue, JavaVM,
    errors::{Error, LogErrorAndDefault},
    jni_sig, jni_str,
    objects::{JByteBuffer, JClass, JObject, JString},
    refs::Global,
    sys::{jboolean, jint, jlong},
};
use yfcm_film::{FilmError, FilmWriter, Kind, Lies, Mix, Packed, Planes, Spec, Written};

use crate::rooms::hold;

struct Maker {
    maker: Global<JObject<'static>>,
    kinds: Vec<Kind>,
}
static MAKER: Mutex<Option<Maker>> = Mutex::new(None);
/// Films that are being written, by the number that Kotlin knows them by.
type Films = HashMap<jlong, Arc<Mutex<(Packed, Option<FilmError>)>>>;
static FILMS: Mutex<Option<Films>> = Mutex::new(None);
static NEXT: AtomicI64 = AtomicI64::new(1);

/// Remembers who makes encoders, and what they can pack.
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_qap1_yfcm_1native_NativeFilm_start<'a>(
    mut env: EnvUnowned<'a>,
    _: JClass<'a>,
    maker: JObject<'a>,
    kinds: JString<'a>,
) {
    env.with_env(|env| -> Result<(), Error> {
        let kinds = kinds.to_string().split(',').map(Kind::of).filter(|k| *k != Kind::Usual).collect();
        *hold(&MAKER) = Some(Maker { maker: env.new_global_ref(maker)?, kinds });
        Ok(())
    })
    .resolve::<LogErrorAndDefault>();
}

pub fn kinds() -> Vec<Kind> {
    hold(&MAKER).as_ref().map(|m| m.kinds.clone()).unwrap_or_default()
}

fn bytes<'b>(
    env: &Env<'_>,
    b: &'b JByteBuffer<'_>,
) -> Result<(*mut u8, usize, std::marker::PhantomData<&'b ()>), Error> {
    Ok((env.get_direct_buffer_address(b)?, env.get_direct_buffer_capacity(b)?, std::marker::PhantomData))
}

/// A packed piece. `flags`: 1 it stands alone, 2 it says how the codec packs. The buffer is direct.
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_qap1_yfcm_1native_NativeFilm_packed<'a>(
    mut env: EnvUnowned<'a>,
    _: JClass<'a>,
    film: jlong,
    sound: jboolean,
    data: JByteBuffer<'a>,
    from: jint,
    size: jint,
    micros: jlong,
    flags: jint,
) {
    env.with_env(|env| -> Result<(), Error> {
        let Some(film) = hold(&FILMS).get_or_insert_default().get(&film).cloned() else { return Ok(()) };
        let (at, all, _) = bytes(env, &data)?;
        let (from, size) = (from.max(0) as usize, size.max(0) as usize);
        if from + size > all {
            return Ok(());
        }
        // SAFETY: the codec leaves the buffer alone until Kotlin gives it back, which is after this call.
        let data = unsafe { std::slice::from_raw_parts(at.add(from), size) };
        let mut film = hold(&film);
        let done = if flags & 2 != 0 {
            film.0.setup(sound, data)
        } else {
            film.0.add(sound, data, micros.max(0) as u64, flags & 1 != 0)
        };
        if let Err(e) = done {
            film.1.get_or_insert(e);
        }
        Ok(())
    })
    .resolve::<LogErrorAndDefault>();
}

/// Lays a picture of ours into the memory of the codec. `false` when it does not fit.
#[unsafe(no_mangle)]
pub extern "system" fn Java_io_github_qap1_yfcm_1native_NativeFilm_lay<'a>(
    mut env: EnvUnowned<'a>,
    _: JClass<'a>,
    wide: jint,
    high: jint,
    y: JByteBuffer<'a>,
    y_line: jint,
    c: JByteBuffer<'a>,
    c_line: jint,
    to_y: JByteBuffer<'a>,
    to_y_line: jint,
    to_blue: JByteBuffer<'a>,
    to_red: JByteBuffer<'a>,
    to_c_line: jint,
    to_c_step: jint,
) -> jboolean {
    env.with_env(|env| -> Result<jboolean, Error> {
        let (y, c) = (bytes(env, &y)?, bytes(env, &c)?);
        // SAFETY: both are pictures of ours that stay until `frame` of Kotlin returns.
        let (y, c) = unsafe { (std::slice::from_raw_parts(y.0, y.1), std::slice::from_raw_parts(c.0, c.1)) };
        let n = |v: jint| v.max(0) as usize;
        let picture = Planes {
            wide: n(wide) as u32,
            high: n(high) as u32,
            y,
            y_line: n(y_line),
            c,
            c_line: n(c_line),
            mix: Mix::Film,
        };
        let place = |b: &JByteBuffer<'_>| bytes(env, b).map(|b| (b.0, b.1));
        let lies = Lies {
            y: place(&to_y)?,
            blue: place(&to_blue)?,
            red: place(&to_red)?,
            y_line: n(to_y_line),
            c_line: n(to_c_line),
            c_step: n(to_c_step),
        };
        // SAFETY: the planes belong to a picture that the codec gave us to fill.
        Ok(unsafe { lies.lay(&picture) })
    })
    .resolve::<LogErrorAndDefault>()
}

struct DroidFilm {
    id: jlong,
    encoder: Global<JObject<'static>>,
    film: Arc<Mutex<(Packed, Option<FilmError>)>>,
    size: (u32, u32),
}

fn failed(e: impl std::fmt::Display) -> FilmError {
    FilmError::Failed(e.to_string())
}

/// Calls something of the encoder that answers with yes or no. What goes wrong over there is no, never a crash.
fn asks(what: impl FnOnce(&mut Env<'_>) -> Result<bool, Error>) -> Result<bool, FilmError> {
    JavaVM::singleton()
        .and_then(|vm| {
            vm.attach_current_thread(|env| -> Result<bool, Error> {
                let said = what(env);
                if env.exception_check() {
                    env.exception_clear();
                    return Ok(false);
                }
                said
            })
        })
        .map_err(failed)
}

pub fn open(path: &Path, spec: &Spec) -> Result<Box<dyn FilmWriter>, FilmError> {
    if spec.wide < 2 || spec.high < 2 || spec.wide % 2 + spec.high % 2 > 0 {
        return Err(failed("sizes of a film are even"));
    }
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    let film = Arc::new(Mutex::new((Packed::new(path, spec), None)));
    hold(&FILMS).get_or_insert_default().insert(id, film.clone());
    let json = serde_json::to_string(&Spec { mbit: spec.mbit(), ..spec.clone() }).map_err(failed)?;
    let mut encoder = None;
    let made = asks(|env| {
        let maker = hold(&MAKER);
        let Some(m) = maker.as_ref() else { return Ok(false) };
        let json = env.new_string(&json)?;
        let said = env
            .call_method(
                &m.maker,
                jni_str!("begin"),
                jni_sig!("(JLjava/lang/String;)Lio/github/qap1/yfcm_native/FilmEncoder;"),
                &[JValue::Long(id), (&json).into()],
            )?
            .l()?;
        if said.as_raw().is_null() {
            return Ok(false);
        }
        encoder = Some(env.new_global_ref(said)?);
        Ok(true)
    });
    let Some(encoder) = encoder.filter(|_| matches!(made, Ok(true))) else {
        hold(&FILMS).get_or_insert_default().remove(&id);
        return Err(failed("no codec for this film"));
    };
    Ok(Box::new(DroidFilm { id, encoder, film, size: (spec.wide, spec.high) }))
}

impl DroidFilm {
    /// The encoder gives out what it still has and lets go of its codecs. The second time nothing happens.
    fn close(&mut self) {
        if hold(&FILMS).get_or_insert_default().contains_key(&self.id) {
            let _ = asks(|env| env.call_method(&self.encoder, jni_str!("end"), jni_sig!("()Z"), &[])?.z());
            hold(&FILMS).get_or_insert_default().remove(&self.id);
        }
    }

    fn said(&self, ok: Result<bool, FilmError>) -> Result<(), FilmError> {
        if let Some(e) = &hold(&self.film).1 {
            return Err(e.clone());
        }
        if ok? { Ok(()) } else { Err(failed("the codec gave up")) }
    }
}

impl FilmWriter for DroidFilm {
    fn mix(&self) -> Mix {
        Mix::Film
    }

    fn frame(&mut self, p: &Planes<'_>, time: f64) -> Result<(), FilmError> {
        if (p.wide, p.high) != self.size || !p.is_whole() || p.mix != Mix::Film {
            return Err(failed("a picture that does not fit this film"));
        }
        let ok = asks(|env| {
            // SAFETY: Kotlin only reads them, and has forgotten them when the call returns.
            let (y, c) = unsafe {
                (
                    env.new_direct_byte_buffer(p.y.as_ptr().cast_mut(), p.y.len())?,
                    env.new_direct_byte_buffer(p.c.as_ptr().cast_mut(), p.c.len())?,
                )
            };
            env.call_method(
                &self.encoder,
                jni_str!("frame"),
                jni_sig!("(JLjava/nio/ByteBuffer;ILjava/nio/ByteBuffer;I)Z"),
                &[
                    JValue::Long((time * 1e6).round() as i64),
                    (&y).into(),
                    JValue::Int(p.y_line as i32),
                    (&c).into(),
                    JValue::Int(p.c_line as i32),
                ],
            )?
            .z()
        });
        self.said(ok)
    }

    fn sound(&mut self, samples: &[f32]) -> Result<(), FilmError> {
        if samples.is_empty() {
            return Ok(());
        }
        let mut data: Vec<u8> =
            samples.iter().flat_map(|v| ((v.clamp(-1.0, 1.0) * 32767.0).round() as i16).to_ne_bytes()).collect();
        let ok = asks(|env| {
            // SAFETY: as above.
            let b = unsafe { env.new_direct_byte_buffer(data.as_mut_ptr(), data.len())? };
            env.call_method(&self.encoder, jni_str!("sound"), jni_sig!("(Ljava/nio/ByteBuffer;)Z"), &[(&b).into()])?.z()
        });
        self.said(ok)
    }

    fn end(mut self: Box<Self>) -> Result<Written, FilmError> {
        // Also when something went wrong: what was written until then is a film.
        self.close();
        let film = std::mem::replace(
            &mut self.film,
            Arc::new(Mutex::new((Packed::new(Path::new(""), &Spec::default()), None))),
        );
        let film = Arc::into_inner(film).ok_or_else(|| failed("still at work"))?;
        film.into_inner().unwrap_or_else(std::sync::PoisonError::into_inner).0.end()
    }
}

impl Drop for DroidFilm {
    fn drop(&mut self) {
        self.close();
    }
}
