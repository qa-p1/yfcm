//! Films of the camera that is not there, from the red button to the files.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use std::{
    path::{Path, PathBuf},
    sync::{Mutex, MutexGuard},
    thread::sleep,
    time::{Duration, Instant},
};

use rust_lib_yfcm::api::{
    fake::{FakeShape, fake_sound, fake_start, fake_stop},
    film::FilmPlan,
    live::{LiveShape, live_close, live_numbers, live_open},
    reel::{
        FilmStage, ReelOrder, ears_now, reel_begin, reel_end, reel_kept, reel_now, reel_pause, reel_picture, reel_ring,
        reel_save, reel_stage, reel_words,
    },
};
use yfcm_film::{Film, jpeg_frame, to_rgba};

/// There is one camera, so one film after the other.
static ONE: Mutex<()> = Mutex::new(());

struct Camera {
    live: u32,
    folder: PathBuf,
    recipe: String,
    _one: MutexGuard<'static, ()>,
}
impl Camera {
    fn open(id: &str, name: &str, fps: f32, size: (u32, u32)) -> Self {
        let one = ONE.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
        let cameras = yfcm_core::cameras(&std::fs::read_to_string(root.join("assets/cameras.jsonl")).unwrap()).unwrap();
        let camera = cameras.iter().find(|c| c.id == id).unwrap();
        let mut recipe = yfcm_core::Recipe::of(camera, 3);
        recipe.reel.clone_from(&camera.reel);
        let recipe = recipe.write();
        let (wide, high) = (size.0 / 2, size.1 / 2);
        let shape = LiveShape { wide, high, quarters: 0, mirror: false, zoom: 1.0, seed: 3, fps, film: true };
        let live = live_open(shape, recipe.clone()).unwrap();
        let day = std::fs::read(root.join("test/scenes/day.hdr")).unwrap();
        let shape = FakeShape {
            scene: 0,
            lens: 1.0,
            focus: 1.0,
            ev: 0.0,
            flash: false,
            person: None,
            iso: None,
            shutter: None,
            near: None,
            kelvin: None,
            tint: None,
            spot: None,
            large: None,
            depth: None,
        };
        fake_start(live, vec![day], shape).unwrap();
        fake_sound(true);
        let stage = FilmStage { wide: size.0, high: size.1, turned: 0, front: false };
        reel_stage(live, Some(stage), recipe.clone()).unwrap();
        let folder = std::env::temp_dir().join(format!("yfcm-reel-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&folder);
        std::fs::create_dir_all(&folder).unwrap();
        let me = Self { live, folder, recipe, _one: one };
        me.until("a picture", || live_numbers(live).is_some_and(|n| n.frames > 3));
        me
    }
    fn until(&self, what: &str, mut is: impl FnMut() -> bool) {
        let began = Instant::now();
        while !is() {
            assert!(began.elapsed() < Duration::from_secs(20), "waited for {what}");
            sleep(Duration::from_millis(10));
        }
    }
    fn seconds(&self) -> f64 {
        reel_now(self.live).map_or(0.0, |n| n.seconds)
    }
    fn order(&self, fps: f64, voice: &str) -> ReelOrder {
        let at = |n: &str| self.folder.join(n).to_string_lossy().into_owned();
        ReelOrder {
            looked: at("film.mov"),
            plain: at("original.mov"),
            plan: FilmPlan {
                wide: 0,
                high: 0,
                fps,
                kind: "jpeg".into(),
                mbit: 0.0,
                rate: 48_000,
                channels: 2,
                quarters: 0,
                taken: "2026-12-31T10:00:00+05:30".into(),
                place: None,
                camera: "ruby".into(),
                live_id: None,
                live_still: 0.0,
                timecode: None,
            },
            plain_longest: 640,
            lapse: 1.0,
            long: 0.0,
            voice: voice.into(),
            hold: 0.0,
        }
    }
    fn film(&self, name: &str) -> Film {
        Film::open(&self.folder.join(name)).unwrap()
    }
}
impl Drop for Camera {
    fn drop(&mut self) {
        fake_sound(false);
        fake_stop();
        live_close(self.live);
        let _ = std::fs::remove_dir_all(&self.folder);
    }
}

fn green(film: &mut Film, i: usize) -> f32 {
    let p = jpeg_frame(&film.picture(i).unwrap()).unwrap();
    let px = to_rgba(&p.planes());
    px.as_chunks::<4>().0.iter().map(|p| f32::from(p[1])).sum::<f32>() / (px.len() / 4) as f32
}

#[test]
fn a_film_has_its_look_its_original_and_its_sound() {
    let c = Camera::open("frost", "usual", 15.0, (480, 640));
    reel_begin(c.live, c.order(15.0, "clean")).unwrap();
    assert!(reel_begin(c.live, c.order(15.0, "clean")).is_err(), "one at a time");
    c.until("two seconds", || c.seconds() >= 2.0);
    let levels = ears_now().unwrap();
    assert!(levels.peak_left > 0.05 && levels.peak_right > 0.05);
    // A break of nearly a second is not in the film.
    reel_pause(c.live, true);
    let stands = c.seconds();
    sleep(Duration::from_millis(800));
    assert_eq!(c.seconds(), stands);
    reel_pause(c.live, false);
    c.until("three seconds", || c.seconds() >= 3.0);
    let made = reel_end(c.live).unwrap();
    assert!(reel_now(c.live).is_none());
    assert_eq!(made.trouble, None);
    let (looked, plain) = (made.looked.unwrap(), made.plain.unwrap());
    assert!((2.9..3.6).contains(&looked.seconds), "{}", looked.seconds);
    assert_eq!(looked.frames, plain.frames);
    let (mut a, mut b) = (c.film("film.mov"), c.film("original.mov"));
    assert_eq!((a.pictures.wide, a.pictures.high), (480, 640));
    assert_eq!((b.pictures.wide, b.pictures.high), (640, 480), "the plain one has all that the camera saw");
    for f in [&mut a, &mut b] {
        let sound = f.sound.as_ref().unwrap().seconds();
        assert!((sound - f.pictures.seconds()).abs() < 0.07, "{sound} and {}", f.pictures.seconds());
        let x = f.samples(0, 1 << 20).unwrap();
        assert!(x.iter().any(|v| v.abs() > 0.2));
        // One second of the camera is one second of the film.
        let knocks: Vec<usize> = (0..x.len() / 2).filter(|i| x[i * 2].abs() > 0.45).collect();
        let first = knocks[0];
        if let Some(next) = knocks.iter().find(|k| **k > first + 24_000)
            && *next < 90_000
        {
            assert!((*next as i64 - first as i64 - 48_000).abs() < 1200, "{}", next - first);
        }
    }
    // It was not too much for this machine, and if it was, it is said.
    println!("lost {} of {}", made.lost, looked.frames);
    let places = (looked.seconds * 15.0).round() as u32;
    assert_eq!(places, looked.frames + made.lost, "every place without a picture is counted");
}

#[test]
fn a_reel_has_its_start_its_end_and_its_projector() {
    let c = Camera::open("reel8", "reel", 18.0, (480, 360));
    reel_words(c.live, Some("2026-12-31T10:00".into()), Some(3));
    let mut order = c.order(18.0, "projector");
    order.plain.clear();
    reel_begin(c.live, order).unwrap();
    c.until("two seconds", || c.seconds() >= 2.0);
    let made = reel_end(c.live).unwrap();
    assert!(made.plain.is_none());
    let mut f = c.film("film.mov");
    let n = f.pictures.len();
    // A slow machine leaves some out, and those that are there have their right place.
    println!("{} of 36 and more", n);
    for i in 0..n {
        let at = f.pictures.time(i) * 18.0;
        assert!((at - at.round()).abs() < 0.01, "{i} at {at}");
    }
    let (first, middle, last) = (green(&mut f, 0), green(&mut f, n / 2), green(&mut f, n - 1));
    assert!(first > middle * 1.2 && (last - middle).abs() > 10.0, "{first} {middle} {last}");
    let x = f.samples(0, 1 << 20).unwrap();
    let power = (x.iter().map(|v| v * v).sum::<f32>() / x.len() as f32).sqrt();
    assert!(power > 0.004);
}

#[test]
fn an_hour_fits_into_seconds() {
    let c = Camera::open("frost", "lapse", 15.0, (240, 320));
    let mut order = c.order(24.0, "clean");
    order.lapse = 8.0;
    reel_begin(c.live, order).unwrap();
    let began = Instant::now();
    c.until("half a second", || c.seconds() >= 0.5);
    assert!((3.5..5.5).contains(&began.elapsed().as_secs_f32()), "{:?}", began.elapsed());
    let made = reel_end(c.live).unwrap();
    assert_eq!(made.looked.unwrap().frames, 12);
    let f = c.film("film.mov");
    assert!(f.sound.is_none() && (f.pictures.fps() - 24.0).abs() < 0.1);
    let mut order = c.order(24.0, "clean");
    (order.lapse, order.long) = (8.0, 1.0);
    reel_begin(c.live, order).unwrap();
    c.until("a third of a second", || c.seconds() >= 0.3);
    let made = reel_end(c.live).unwrap();
    assert!(made.trouble.is_none() && made.looked.unwrap().frames >= 7 && made.plain.unwrap().frames >= 7);
}

#[test]
fn the_last_seconds_are_there_when_somebody_asks_too_late() {
    let c = Camera::open("frost", "ring", 0.0, (240, 320));
    reel_ring(c.live, 2.0, 15.0, 320).unwrap();
    c.until("two seconds", || reel_kept(c.live) >= 1.9);
    let made = reel_save(c.live, c.order(15.0, "clean"), 1.5, 0.5).unwrap();
    let looked = made.looked.unwrap();
    assert!((1.7..2.3).contains(&looked.seconds), "{}", looked.seconds);
    assert!((1.2..1.7).contains(&made.moment), "{}", made.moment);
    let mut f = c.film("film.mov");
    assert!(f.samples(0, 1 << 20).unwrap().iter().any(|v| v.abs() > 0.05));
    assert!((f.sound.as_ref().unwrap().seconds() - f.pictures.seconds()).abs() < 0.05);
    assert_eq!(c.film("original.mov").pictures.wide, 320);
    reel_ring(c.live, 0.0, 15.0, 0).unwrap();
    assert!(reel_save(c.live, c.order(15.0, "clean"), 1.0, 0.0).is_err());
}

#[test]
fn a_camera_that_goes_away_leaves_a_whole_film() {
    let c = Camera::open("frost", "gone", 15.0, (240, 320));
    reel_begin(c.live, c.order(15.0, "clean")).unwrap();
    c.until("a second", || c.seconds() >= 1.0);
    live_close(c.live);
    assert!(c.film("film.mov").pictures.seconds() > 0.9);
    assert!(c.film("original.mov").pictures.seconds() > 0.9);
}

#[test]
fn single_pictures_for_a_film_of_dolls() {
    let c = Camera::open("frost", "still", 0.0, (240, 320));
    let (a, b) = (c.folder.join("1.jpg"), c.folder.join("1-plain.jpg"));
    reel_picture(c.live, a.to_string_lossy().into(), b.to_string_lossy().into(), 640).unwrap();
    let size = |p: &Path| yfcm_engine::jpeg_size(&std::fs::read(p).unwrap()).unwrap();
    assert_eq!((size(&a), size(&b)), ((240, 320), (640, 480)));
    assert!(reel_stage(c.live, None, String::new()).is_ok() && !c.recipe.is_empty());
}

#[test]
fn our_own_films_play_with_a_part_of_them_slow() {
    use rust_lib_yfcm::api::play::{
        FilmRamp, film_facts, film_slowed, film_still, play_close, play_go, play_now, play_open, play_ramp, play_seek,
    };
    let c = Camera::open("frost", "play", 15.0, (240, 320));
    reel_begin(c.live, c.order(15.0, "clean")).unwrap();
    c.until("two seconds", || c.seconds() >= 2.0);
    let made = reel_end(c.live).unwrap().looked.unwrap();
    fake_stop();
    sleep(Duration::from_millis(200));
    let path = c.folder.join("film.mov").to_string_lossy().into_owned();
    let facts = film_facts(path.clone()).unwrap();
    assert_eq!((facts.wide, facts.high, facts.codec.as_str(), facts.sound), (240, 320, "jpeg", true));
    play_open(c.live, path.clone(), None).unwrap();
    assert!((play_now(c.live).unwrap().seconds - made.seconds).abs() < 0.01);
    play_go(c.live, true);
    sleep(Duration::from_millis(500));
    let now = play_now(c.live).unwrap();
    assert!(now.on && (0.3..0.9).contains(&now.at), "{}", now.at);
    play_go(c.live, false);
    play_seek(c.live, 1.5);
    sleep(Duration::from_millis(100));
    assert_eq!(play_now(c.live).unwrap().at, 1.5);
    let ramp = || FilmRamp { from: 0.5, to: 1.5, times: 4.0 };
    play_ramp(c.live, Some(ramp()));
    sleep(Duration::from_millis(100));
    assert!(play_now(c.live).unwrap().seconds > made.seconds + 1.5);
    // It ends by itself.
    play_seek(c.live, 60.0);
    play_go(c.live, true);
    c.until("the end", || !play_now(c.live).unwrap().on);
    play_close(c.live);
    let still = c.folder.join("still.jpg").to_string_lossy().into_owned();
    film_still(path.clone(), 1.0, still.clone()).unwrap();
    assert!(std::fs::metadata(still).unwrap().len() > 1000);
    let slow = c.folder.join("slow.mov").to_string_lossy().into_owned();
    let plan = c.order(15.0, "clean").plan;
    assert!(film_slowed(path, slow, plan, ramp()).unwrap().seconds > made.seconds + 1.5);
}
