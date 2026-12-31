//! The stage of a film: what is on the screen is in the file, and what moves in a film camera moves.
#![allow(clippy::unwrap_used, clippy::expect_used)]
mod common;
use std::time::Duration;

use yfcm_core::{
    Recipe,
    parts::{Reel, Rim},
};
use yfcm_engine::{
    Fake, FakeSettings, FileMix, Frame, Gpu, Grab, Inset, Live, LiveSettings, Look, Screen, StageSettings,
};

fn stage(size: (u32, u32), reel: Reel) -> StageSettings {
    StageSettings { size, turned: 0, front: false, reel }
}
fn at(i: u64, fps: u64) -> Duration {
    Duration::from_micros(i * 1_000_000 / fps)
}
/// Brightness of a place of a finished live picture and of a grabbed one, from 0 to 1.
fn of(f: &Frame, x: f32, y: f32) -> f32 {
    let i = ((y * f.high as f32) as usize * f.wide as usize + (x * f.wide as f32) as usize) * 4;
    (f32::from(f.rgba[i]) * 0.299 + f32::from(f.rgba[i + 1]) * 0.587 + f32::from(f.rgba[i + 2]) * 0.114) / 255.0
}
fn off(g: &Grab, x: f32, y: f32) -> f32 {
    f32::from(g.y[(y * g.high as f32) as usize * g.wide as usize + (x * g.wide as f32) as usize]) / 255.0
}
fn mean(g: &Grab) -> f32 {
    g.y.iter().map(|v| f32::from(*v)).sum::<f32>() / g.y.len() as f32 / 255.0
}

struct Set {
    live: Live,
    fake: Fake,
    camera: FakeSettings,
}
impl Set {
    fn new(camera: &str, size: (u32, u32), reel: Reel) -> Self {
        let gpu = Gpu::new().unwrap();
        let fake = Fake::new(gpu.clone(), &[common::scene("day")]).unwrap();
        let recipe = Recipe::of(common::cameras().iter().find(|c| c.id == camera).unwrap(), 1);
        let look = Look::of(&gpu, &recipe);
        let settings = LiveSettings { size: (180, 320), film: true, ..Default::default() };
        let mut live = Live::new(gpu, look, settings);
        live.set_stage(Some(stage(size, reel)));
        Self { live, fake, camera: FakeSettings::default() }
    }
    fn draw(&mut self, i: u64) -> Frame {
        // The hand of the fake camera is held still, so that only the film moves.
        let feed = self.fake.frame(&self.camera, 0.0).unwrap();
        let mut f = Frame::default();
        assert!(self.live.draw(&feed, at(i, 30), &mut f).unwrap());
        f
    }
    fn grab(&mut self) -> Grab {
        let mut g = Grab::default();
        self.live.grab(FileMix::Photo, &mut g).unwrap();
        g
    }
}

#[test]
fn the_file_has_what_the_screen_shows() {
    let mut s = Set::new("ruby", (540, 960), Reel::default());
    let f = s.draw(0);
    let g = s.grab();
    assert_eq!((f.wide, f.high, g.wide, g.high), (180, 320, 540, 960));
    assert_eq!((g.y.len(), g.c.len()), (540 * 960, 540 * 480));
    let mut far = 0.0f32;
    for i in 1..9 {
        for j in 1..9 {
            let (x, y) = (i as f32 / 9.0, j as f32 / 9.0);
            far += (of(&f, x, y) - off(&g, x, y)).abs() / 64.0;
        }
    }
    assert!(far < 0.03, "{far}");
    // The steps of television: nothing is darker than 16.
    let mut film = Grab::default();
    s.live.grab(FileMix::Film, &mut film).unwrap();
    assert!(film.y.iter().all(|v| (15..=236).contains(v)));
}

#[test]
fn a_film_that_is_held_sideways_stands_upright_in_the_file() {
    let mut s = Set::new("tide", (540, 960), Reel::default());
    s.live.settings.quarters = 0;
    let feed = s.fake.frame(&s.camera, 0.0).unwrap();
    let mut held = Frame::default();
    s.live.settings.size = (320, 180);
    s.live.set_stage(Some(stage((960, 540), Reel::default())));
    s.live.draw(&feed, at(0, 30), &mut held).unwrap();
    let straight = s.grab();
    // Now the device is turned against the clock: the feed lies on its side for the page, and the film does not.
    s.live.settings.size = (180, 320);
    s.live.settings.quarters = 1;
    s.live.set_stage(Some(StageSettings { size: (960, 540), turned: 1, front: false, reel: Reel::default() }));
    let mut page = Frame::default();
    s.live.draw(&feed, at(1, 30), &mut page).unwrap();
    let turned = s.grab();
    let same = straight.y.iter().zip(&turned.y).map(|(a, b)| f32::from(a.abs_diff(*b))).sum::<f32>();
    assert!(same / (straight.y.len() as f32) < 3.0);
    // On the page the upper edge of the film stands on the right, where up is now.
    for (x, y) in [(0.2, 0.3), (0.7, 0.2), (0.4, 0.8)] {
        let (a, b) = (of(&held, x, y), of(&page, 1.0 - y, x));
        assert!((a - b).abs() < 0.12, "{a} {b}");
    }
    // A camera that looks at the person sees the world turn the other way, and a mirror is a mirror.
    s.live.settings.quarters = 3;
    s.live.settings.mirror = true;
    s.live.set_stage(Some(StageSettings { size: (960, 540), turned: 1, front: true, reel: Reel::default() }));
    s.live.draw(&feed, at(2, 30), &mut page).unwrap();
    let mirrored = s.grab();
    let same = |x: f32, y: f32| (off(&straight, x, y) - off(&mirrored, 1.0 - x, y)).abs();
    assert!(same(0.2, 0.3) < 0.1 && same(0.7, 0.2) < 0.1 && same(0.4, 0.8) < 0.1);
}

#[test]
fn a_reel_shakes_flickers_begins_and_ends() {
    let reel = Reel { shake: 1.0, flicker: 1.0, start: Rim::Leader, end: Rim::Tape, ..Reel::default() };
    let mut s = Set::new("tide", (270, 480), reel);
    s.draw(0);
    let one = s.grab();
    s.draw(1);
    let two = s.grab();
    assert_ne!(one, two, "the film moves although the camera does not");
    let usual = mean(&two);
    s.live.film_begins(Some(at(2, 30)));
    s.draw(2);
    assert!(mean(&s.grab()) > usual * 1.3, "the first pictures saw the light");
    s.draw(60);
    assert!((mean(&s.grab()) - usual).abs() < usual * 0.3);
    let mut end = Grab::default();
    assert!(s.live.grab_end(0.79, FileMix::Photo, &mut end).unwrap());
    let blue = end.c.as_chunks::<2>().0.iter().filter(|c| c[0] > 190).count();
    assert!(blue > end.c.len() / 2 * 9 / 10, "a tape ends blue");
    assert!(!s.live.grab_end(0.9, FileMix::Photo, &mut end).unwrap());
}

#[test]
fn slides_stand_still_while_the_camera_moves() {
    let mut s = Set::new("tide", (270, 480), Reel { hold: 2.0, ..Reel::default() });
    s.live.film_begins(Some(Duration::ZERO));
    s.draw(0);
    let one = s.grab();
    s.camera.lens = 3.0;
    s.draw(30);
    assert_eq!(one, s.grab());
    s.draw(75);
    assert_ne!(one, s.grab(), "the next slide shows what the camera sees then");
}

#[test]
fn a_recorder_writes_its_counter_and_a_second_camera_has_its_place() {
    let mut s = Set::new("tide", (270, 480), Reel::default());
    s.draw(0);
    let bare = s.grab();
    let screen = Screen { date: None, counter: "0:00:07".into(), battery: 2, records: true };
    s.live.set_screen(Some(screen.clone()));
    s.draw(1);
    let one = s.grab();
    let differs = |a: &Grab, b: &Grab| a.y.iter().zip(&b.y).filter(|(a, b)| a.abs_diff(**b) > 20).count();
    assert!(differs(&bare, &one) > 500);
    s.live.set_screen(Some(Screen { counter: "0:00:08".into(), ..screen }));
    s.draw(2);
    let two = s.grab();
    assert!((10..1200).contains(&differs(&one, &two)), "only the counter went on");
    s.live.set_screen(None);
    let other = s.live.staged().unwrap();
    s.live.set_inset(Some((other, Inset::Small([0.6, 0.05, 0.35, 0.35]))));
    s.draw(3);
    let both = s.grab();
    let lower = both.y.len() * 6 / 10;
    assert!(both.y[lower..].iter().zip(&bare.y[lower..]).all(|(a, b)| a.abs_diff(*b) < 25));
    assert!(differs(&bare, &both) > 2000);
}

#[test]
fn a_film_as_quick_as_the_feed_gets_each_of_its_frames() {
    let mut s = Set::new("tide", (90, 160), Reel::default());
    s.live.settings.size = (90, 160);
    let feed = s.fake.frame(&s.camera, 0.0).unwrap();
    for (fps, from, want) in [(30.0, 30.0, 90), (24.0, 30.0, 72), (18.0, 30.0, 54), (15.0, 60.0, 45), (8.0, 25.0, 24)] {
        s.live.settings.fps = fps;
        s.live.set_stage(None);
        s.live.set_stage(Some(stage((90, 160), Reel::default())));
        let mut f = Frame::default();
        // Frames come up to a quarter of their time too early or too late.
        let drawn = (0..(from * 3.0) as u32)
            .filter(|i| {
                let late = ((i * 7919) % 100) as f32 / 100.0 * 0.5 - 0.25;
                let t = (*i as f32 + 1.0 + late) / from;
                s.live.draw(&feed, Duration::from_secs_f32(t), &mut f).unwrap()
            })
            .count();
        assert!((want - 2..=want + 1).contains(&drawn), "{fps} of {from}: {drawn} and not {want}");
    }
}

#[test]
fn the_plain_film_is_the_feed_without_a_look() {
    let mut s = Set::new("silent", (270, 480), Reel { shake: 1.0, ..Reel::default() });
    s.live.settings.quarters = 1;
    let feed = s.fake.frame(&s.camera, 0.0).unwrap();
    let mut f = Frame::default();
    s.live.draw(&feed, at(0, 30), &mut f).unwrap();
    let (mut one, mut two) = (Grab::default(), Grab::default());
    s.live.grab_plain(&feed, 640, FileMix::Photo, &mut one).unwrap();
    s.live.grab_plain(&feed, 640, FileMix::Photo, &mut two).unwrap();
    assert_eq!((one.wide, one.high), (480, 640));
    assert_eq!(one, two);
    let looked = s.grab();
    let colour = |g: &Grab| g.c.iter().map(|v| u32::from(v.abs_diff(128))).sum::<u32>() / g.c.len() as u32;
    assert!(colour(&one) > colour(&looked), "the look is black and white, the plain film is not");
}
