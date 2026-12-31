use std::sync::Arc;

use yfcm_core::{Params, Recipe, Table};

use crate::{
    Engine, EngineError, Gpu, Light, Look, Picture, Play, Shot, Source, View, extras::extras, gpu::extra_buffer,
    play::rows,
};

/// What a person set by hand on the camera that is not there. What is not set stays automatic.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Hand {
    pub iso: Option<f32>,
    /// Seconds.
    pub shutter: Option<f32>,
    /// Where the lens stands: 0 is as far as it goes, 1 as near.
    pub near: Option<f32>,
    pub kelvin: Option<f32>,
    /// To green below 0, to magenta above, up to 100.
    pub tint: f32,
    /// Only this place says how light the picture becomes: its middle in the picture, and half its size.
    pub spot: Option<[f32; 3]>,
    /// Photos have twice the pixels to each side.
    pub large: bool,
}

/// What the camera uses, after it measured.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Metered {
    pub iso: f32,
    pub shutter: f32,
    /// Steps away from what it would have chosen by itself.
    pub off: f32,
}

/// The lamp of each scene, and what the white of a photo does when the camera is told another one.
const LAMPS: [f32; 3] = [5500.0, 3200.0, 6500.0];
/// `temp` for twice the kelvin.
const WARM: f32 = 118.0;
pub const FAKE_ISO: [f32; 2] = [50.0, 6400.0];
pub const FAKE_SHUTTER: [f32; 2] = [1.0 / 8000.0, 1.0];

/// How the camera that is not there is set.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FakeSettings {
    pub scene: usize,
    /// 0.5 sees everything, 1 is the usual lens, 5 is far away.
    pub lens: f32,
    /// 0 to 1, near to far. The scenes are sharp at 1.
    pub focus: f32,
    /// Steps of light on top.
    pub ev: f32,
    pub flash: bool,
    /// How far the camera went to the right and down, in parts of the scene.
    pub pan: [f32; 2],
    /// Somebody stands in the scene, this far from its left side. They are four times as close as the rest.
    pub person: Option<f32>,
    pub hand: Hand,
    /// What goes on in front of it.
    pub play: Play,
}
impl Default for FakeSettings {
    fn default() -> Self {
        Self {
            scene: 0,
            lens: 1.0,
            focus: 1.0,
            ev: 0.0,
            flash: false,
            pan: [0.0; 2],
            person: None,
            hand: Hand::default(),
            play: Play::Nothing,
        }
    }
}

/// A camera for machines that have none. It looks around in a few scenes and gives what a phone gives: a finished picture
/// of 8 bits, with noise in the dark.
pub struct Fake {
    engine: Engine,
    scenes: Vec<(Source, f32)>,
    /// How light each place is, `MAP` numbers for each scene, for measuring one place.
    maps: Vec<Vec<f32>>,
    plain: Table,
    feed: Option<(wgpu::Texture, Source)>,
}

/// The shape and size of its feed, as a sensor lies in a phone: wide.
const FEED: (u32, u32) = (960, 720);
const PHOTO: (u32, u32) = (2016, 1512);
const MAP: (usize, usize) = (128, 64);

impl Fake {
    pub fn new(gpu: Arc<Gpu>, scenes: &[Light]) -> Result<Self, EngineError> {
        let maps = scenes.iter().map(|(w, h, light)| map_of(*w as usize, *h as usize, light)).collect();
        let scenes = scenes
            .iter()
            .map(|(w, h, light)| {
                let grey = light.as_chunks::<4>().0.iter().map(|p| (p[1].to_f32() + 1e-4).ln()).sum::<f32>()
                    / (light.len() / 4).max(1) as f32;
                Ok((Source::linear(&gpu, *w, *h, light)?, grey.exp()))
            })
            .collect::<Result<Vec<_>, EngineError>>()?;
        if scenes.is_empty() {
            return Err(EngineError::Size("the camera for tests needs a scene".into()));
        }
        Ok(Self { engine: Engine::with(gpu), scenes, maps, plain: Table::plain(2), feed: None })
    }

    /// How many steps of light a scene lacks for a usual picture.
    fn missing(&self, s: &FakeSettings) -> f32 {
        let at = s.scene % self.scenes.len();
        let grey = s.hand.spot.map_or(self.scenes[at].1, |spot| self.grey_at(at, s, spot));
        (0.16 / grey).log2().clamp(-3.0, 3.0)
    }

    /// The same for the meter, in steps of ISO times seconds. A night is far darker than a dim room.
    fn dim(&self, s: &FakeSettings) -> f32 {
        let m = self.missing(s);
        m * 2.5 + (m - 1.0).max(0.0) * 3.0
    }

    /// The light of one place alone.
    fn grey_at(&self, scene: usize, s: &FakeSettings, [x, y, r]: [f32; 3]) -> f32 {
        let view = Self::view(s, 0.0);
        let (mut sum, mut n) = (0.0, 0.0f32);
        for i in 0..81 {
            let by = |k: i32| (k as f32 / 4.0 - 1.0) * r;
            let p = view.at((x + by(i % 9)).clamp(0.0, 1.0), (y + by(i / 9)).clamp(0.0, 1.0));
            let at = |v: f32, n: usize| ((v * n as f32) as usize).min(n - 1);
            sum += self.maps[scene][at(p.1, MAP.1) * MAP.0 + at(p.0, MAP.0)];
            n += 1.0;
        }
        (sum / n).exp()
    }

    /// The light that the camera uses. What was not set by hand makes up for what was.
    pub fn meter(&self, s: &FakeSettings) -> Metered {
        // A usual picture of a scene needs this much of ISO times seconds.
        let need = 0.25 * 2f32.powf(self.dim(s) + s.ev - if s.flash { 2.0 } else { 0.0 });
        let iso = |v: f32| v.clamp(FAKE_ISO[0], FAKE_ISO[1]);
        let shutter = |v: f32| v.clamp(FAKE_SHUTTER[0], FAKE_SHUTTER[1]);
        let (i, t) = match (s.hand.iso.map(iso), s.hand.shutter.map(shutter)) {
            (Some(i), Some(t)) => (i, t),
            (Some(i), None) => (i, shutter(need / i)),
            (None, Some(t)) => (iso(need / t), t),
            (None, None) => {
                // A hand can hold a thirtieth. Then the sensor has to help.
                let t = shutter((need / 100.0).min(1.0 / 30.0));
                (iso(need / t), t)
            }
        };
        Metered { iso: i, shutter: t, off: (i * t / need).log2() }
    }

    /// Noise as from a sensor that had to make light out of nothing, blur of a lens and of a hand, and another white.
    fn look(&self, s: &FakeSettings) -> (Source, Look) {
        let at = s.scene % self.scenes.len();
        let mut source = self.scenes[at].0.clone();
        // The meter of the camera: a dark place is made lighter, but not as light as the day.
        let missing = self.missing(s);
        let m = self.meter(s);
        source.ev =
            missing * if s.hand.spot.is_some() { 0.8 } else { 0.55 } + s.ev + m.off + if s.flash { 0.7 } else { 0.0 };
        let gpu = &self.engine.gpu;
        let shaken = (m.shutter * 40.0).log2().max(0.0) * 14.0;
        let p = Params {
            cn: ((m.iso / 100.0).log2().max(0.0) * 7.5).min(60.0),
            soft: (1.0 - s.focus.clamp(0.0, 1.0)) * 120.0 + shaken,
            vig: if s.flash { 45.0 } else { 0.0 },
            temp: s.hand.kelvin.map_or(0.0, |k| (k / LAMPS[at % LAMPS.len()]).log2() * WARM),
            tint: s.hand.tint,
            ..Params::default()
        };
        let mut look = Look::with(gpu, &p, &self.plain, 0.0);
        if let Some(near) = s.hand.near {
            // The ground comes closer towards the lower edge, so another distance is another line.
            let y = 0.34 + near.clamp(0.0, 1.0) * 0.62;
            let tilt = format!(
                r#"{{"version":2,"camera":"none","seed":1,"p":{{}},"glass":{{"tilt":{{"kind":"line","y":{y},"wide":0.09,"much":0.9}}}}}}"#
            );
            if let Ok(r) = Recipe::read(&tilt) {
                let (numbers, needs) = extras(&r);
                look.extra = extra_buffer(&gpu.device, &numbers);
                look.needs = needs;
                let _ = gpu.warm(&needs.passes());
            }
        }
        (source, look)
    }

    fn view(s: &FakeSettings, seconds: f32) -> View {
        // A hand is never still.
        let part = 0.5 / s.lens.max(0.5) * 0.94;
        let room = 0.5 - part / 2.0;
        // While it is pulled to a side, it starts there and only shakes.
        let pulled = s.pan != [0.0; 2];
        let calm = if s.play.stands() {
            0.0
        } else if s.play == Play::Walkers {
            // It slides over a flat scene where a hand would turn, and that fits only for small ways.
            0.25
        } else if pulled {
            0.1
        } else {
            1.0
        };
        let x = ((seconds * 0.31).sin() * 0.02 + (seconds * 1.7).sin() * 0.002) * calm + s.pan[0];
        let y = (seconds * 0.23).cos() * 0.012 * calm + s.pan[1];
        let (x, y) = (room + x.clamp(-room, room), room + y.clamp(-room, room));
        View::part(x, y, part, part)
    }

    /// One frame of the feed at a time.
    pub fn frame(&mut self, s: &FakeSettings, seconds: f32) -> Result<Source, EngineError> {
        let gpu = self.engine.gpu.clone();
        if self.feed.is_none() {
            let texture = gpu.device.create_texture(&wgpu::TextureDescriptor {
                label: Some("feed"),
                size: wgpu::Extent3d { width: FEED.0, height: FEED.1, depth_or_array_layers: 1 },
                mip_level_count: 1,
                sample_count: 1,
                dimension: wgpu::TextureDimension::D2,
                format: wgpu::TextureFormat::Rgba8Unorm,
                usage: wgpu::TextureUsages::RENDER_ATTACHMENT
                    | wgpu::TextureUsages::TEXTURE_BINDING
                    | wgpu::TextureUsages::COPY_DST,
                view_formats: &[],
                texture_binding_view_dimension: None,
            });
            let source = Source::from_screen_texture(&texture);
            self.feed = Some((texture, source));
        }
        let (mut light, look) = self.look(s);
        light.ev += s.play.light(seconds);
        let shot =
            Shot { size: FEED, view: Self::view(s, seconds), frame: (seconds * 30.0) as u32, ..Shot::new(1, 1, 1) };
        let Some((texture, feed)) = &self.feed else { return Err(EngineError::Lost("no feed".into())) };
        let into = texture.create_view(&Default::default());
        self.engine.paint(&light, &look, &shot, &into, wgpu::TextureFormat::Rgba8Unorm)?;
        let write = |x: u32, y: u32, line: &[u8]| {
            gpu.queue.write_texture(
                wgpu::TexelCopyTextureInfo {
                    texture,
                    mip_level: 0,
                    origin: wgpu::Origin3d { x, y, z: 0 },
                    aspect: wgpu::TextureAspect::All,
                },
                line,
                wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(line.len() as u32), rows_per_image: None },
                wgpu::Extent3d { width: line.len() as u32 / 4, height: 1, depth_or_array_layers: 1 },
            );
        };
        // Those who only walk by are further away.
        let by = s.play.people(seconds).into_iter().map(|at| (at, 0.4));
        for (at, big) in s.person.map(|at| (at, 1.0)).into_iter().chain(by) {
            for y in 0..FEED.1 {
                let row: Vec<Option<[u8; 4]>> =
                    (0..FEED.0).map(|x| person(&shot.view, at, big, s.pan, x, y, FEED)).collect();
                let Some(from) = row.iter().position(Option::is_some) else { continue };
                let line: Vec<u8> = row[from..].iter().map_while(|c| *c).flatten().collect();
                write(from as u32, y, &line);
            }
        }
        for o in s.play.spots(seconds, FEED.1 as f32 / FEED.0 as f32) {
            for (x, y, n) in rows(&o, FEED) {
                write(x, y, &[o.rgb[0], o.rgb[1], o.rgb[2], 255].repeat(n as usize));
            }
        }
        Ok(feed.clone())
    }

    /// How far away everything in the feed is, as a phone with two lenses would say it: small, and a little soft.
    pub fn depth(s: &FakeSettings, seconds: f32) -> crate::Grey {
        let view = Self::view(s, seconds);
        let (wide, high) = (192, 144);
        let mut all = vec![0.0f32; (wide * high) as usize];
        for (i, to) in all.iter_mut().enumerate() {
            let (x, y) = (i as u32 % wide, i as u32 / wide);
            let someone = s.person.is_some_and(|at| person(&view, at, 1.0, s.pan, x, y, (wide, high)).is_some());
            let (_, v) = view.at((x as f32 + 0.5) / wide as f32, (y as f32 + 0.5) / high as f32);
            // A street that comes nearer from the middle of the scene on.
            *to = if someone { 0.9 } else { 0.14 + (v - 0.55).max(0.0) * 1.6 };
        }
        let at =
            |x: i32, y: i32| all[(y.clamp(0, high as i32 - 1) * wide as i32 + x.clamp(0, wide as i32 - 1)) as usize];
        let cells = (0..wide as i32 * high as i32)
            .map(|i| {
                let (x, y) = (i % wide as i32, i / wide as i32);
                let sum: f32 =
                    (-1..=1).flat_map(|j| (-1..=1).map(move |i| (i, j))).map(|(i, j)| at(x + i, y + j)).sum();
                (sum / 9.0 * 255.0).min(255.0) as u8
            })
            .collect();
        crate::Grey { wide, high, cells }
    }

    /// A photo at full size, as the phone would save it.
    pub fn photo(&mut self, s: &FakeSettings, seconds: f32) -> Result<Picture, EngineError> {
        let (light, look) = self.look(s);
        let size = if s.hand.large { (PHOTO.0 * 2, PHOTO.1 * 2) } else { PHOTO };
        let shot = Shot { size, view: Self::view(s, seconds), ..Shot::new(1, 1, seconds.to_bits()) };
        let mut p = self.engine.develop(&light, &look, &shot)?;
        if let (Some(at), crate::Pixels::Eight(px)) = (s.person, &mut p.pixels) {
            for (i, o) in (0u32..).zip(px.as_chunks_mut::<4>().0) {
                if let Some(c) = person(&shot.view, at, 1.0, s.pan, i % size.0, i / size.0, size) {
                    *o = c;
                }
            }
        }
        Ok(p)
    }
}

/// The logarithm of the light in fields of a scene.
fn map_of(w: usize, h: usize, light: &[half::f16]) -> Vec<f32> {
    (0..MAP.0 * MAP.1)
        .map(|i| {
            let (x, y) = ((i % MAP.0) * w / MAP.0, (i / MAP.0) * h / MAP.1);
            light.get((y * w + x) * 4 + 1).map_or(-4.0, |v| (v.to_f32() + 1e-4).ln())
        })
        .collect()
}

/// Somebody with a head, a striped shirt and trousers, or nothing at this pixel.
fn person(view: &View, at: f32, big: f32, pan: [f32; 2], x: u32, y: u32, size: (u32, u32)) -> Option<[u8; 4]> {
    let p = view.at((x as f32 + 0.5) / size.0 as f32, (y as f32 + 0.5) / size.1 as f32);
    // Close things go by faster.
    let (u, v) = ((p.0 - at + pan[0] * 3.0) / big, (p.1 - 0.69) / big + 0.17);
    let part = |r: [u8; 3]| Some([r[0], r[1], r[2], 255]);
    if (u / 0.018).powi(2) + ((v + 0.125) / 0.03).powi(2) < 1.0 {
        return part(if v < -0.137 { [58, 40, 32] } else { [206, 158, 128] });
    }
    if u.abs() < 0.033 && (-0.093..0.03).contains(&v) {
        let stripe = ((v + 0.093) * 90.0) as i32 % 2 == 0;
        return part(if stripe { [186, 44, 40] } else { [236, 230, 220] });
    }
    if u.abs() < 0.026 && (0.03..0.17).contains(&v) { part([38, 48, 82]) } else { None }
}
