//! Films that are made here, cut, played and written, the whole way that Dart goes.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use std::{
    path::{Path, PathBuf},
    time::{Duration, Instant},
};

use rust_lib_yfcm::api::{
    cutting::*,
    live::{LiveShape, live_close, live_numbers, live_open},
    photo::Develop,
};
use yfcm_film::{Film, FilmWriter as _, Jpegs, Nv12, Sound, Spec, jpeg_frame};

const PLAIN: &str = r#"{"version":3,"camera":"none","strength":0,"seed":1}"#;

fn folder(name: &str) -> PathBuf {
    let f = std::env::temp_dir().join(format!("yfcm-cut-{name}-{}", std::process::id()));
    std::fs::create_dir_all(&f).unwrap();
    f
}

/// A film whose brightness is its time: 16 at the beginning, two steps more with each picture. Its left half is red.
/// The sound is a tone of `hz`.
fn film(path: &Path, wide: u32, high: u32, frames: u32, hz: f32, quarters: u8) {
    let sound = (hz > 0.0).then_some(Sound { rate: 48_000, channels: 1 });
    let spec = Spec { wide, high, fps: 25.0, sound, quarters, ..Spec::default() };
    let mut w = Jpegs::new(path, &spec).unwrap();
    for i in 0..frames {
        let mut p = Nv12::new(wide, high, w.mix());
        p.y.fill((16 + i * 2) as u8);
        for row in p.c.chunks_exact_mut(wide as usize) {
            row[..wide as usize / 2].as_chunks_mut::<2>().0.fill([110, 200]);
        }
        w.frame(&p.planes(), f64::from(i) / 25.0).unwrap();
        if hz > 0.0 {
            let from = i * 1920;
            let v: Vec<f32> =
                (from..from + 1920).map(|n| (std::f32::consts::TAU * hz * n as f32 / 48_000.0).sin() * 0.4).collect();
            w.sound(&v).unwrap();
        }
    }
    Box::new(w).end().unwrap();
}

fn pack(kind: &str) -> CutPack {
    CutPack {
        kind: kind.into(),
        longest: 0,
        pace: 0.0,
        mbit: 0.0,
        taken: "2026-12-31T10:00:00+05:30".into(),
        camera: "clear".into(),
        place: None,
        live_id: None,
        live_still: 0.0,
    }
}

fn wait(id: u32) -> ExportNow {
    let began = Instant::now();
    loop {
        let n = export_now(id).unwrap();
        if n.over {
            export_end(id);
            assert!(export_now(id).is_none());
            return n;
        }
        assert!(began.elapsed() < Duration::from_secs(90), "{}", n.done);
        std::thread::sleep(Duration::from_millis(10));
    }
}

/// Brightness in the middle of a picture of a film.
fn light(f: &mut Film, i: usize) -> u8 {
    let p = jpeg_frame(&f.picture(i).unwrap()).unwrap();
    p.y[(p.high / 2 * p.wide + p.wide * 3 / 4) as usize]
}

fn text(p: &Path) -> String {
    p.to_string_lossy().into_owned()
}

#[test]
fn a_film_says_what_it_is_and_shows_its_pictures() {
    let f = folder("said");
    film(&f.join("a.mov"), 160, 90, 100, 0.0, 1);
    let s = film_said(text(&f.join("a.mov"))).unwrap();
    assert_eq!((s.wide, s.high, s.sound), (90, 160, false));
    assert!((s.fps - 25.0).abs() < 0.01 && (s.seconds - 4.0).abs() < 0.01);
    let p = film_look(text(&f.join("a.mov")), None, 2.0, 80, true).unwrap();
    assert_eq!((p.wide, p.high), (45, 80));
    // Turned to the right, the red half is above.
    let at = |x: u32, y: u32| &p.rgba[((y * p.wide + x) * 4) as usize..][..3];
    assert!(at(20, 10)[0] > at(20, 10)[2] + 60 && at(20, 70)[0].abs_diff(at(20, 70)[2]) < 6);
    assert!(at(20, 70)[1].abs_diff(116) < 5, "{:?}", at(20, 70));
    std::fs::write(f.join("no.mp4"), b"nothing").unwrap();
    assert_eq!(film_said(text(&f.join("no.mp4"))).err().as_deref(), Some("strange"));
    std::fs::remove_dir_all(f).unwrap();
}

#[test]
fn a_cut_film_has_the_pictures_and_the_sound_that_were_chosen() {
    let f = folder("export");
    film(&f.join("a.mov"), 160, 90, 100, 440.0, 0);
    film(&f.join("b.mov"), 90, 160, 50, 880.0, 0);
    // One second of the first, half as fast; then backwards; then the other one, which stands, with a fade.
    let doc = r#"{"pieces":[
        {"id":1,"film":"a.mov","from":1,"to":2,"speed":0.5},
        {"id":2,"film":"a.mov","from":0,"to":2,"back":true,"mute":true},
        {"id":3,"film":"b.mov","from":0,"to":2,"join":{"kind":"fade","long":1}}]}"#;
    let line = cut_line(doc.into());
    assert_eq!(line.spans.len(), 3);
    assert!((line.long - 5.0).abs() < 1e-9 && (line.spans[2].lead - 1.0).abs() < 1e-9);
    let size = cut_size(text(&f), doc.into(), "jpeg".into(), 0, 0.0, 0.0).unwrap();
    assert_eq!((size.wide, size.high, size.pace), (160, 90, 25.0));
    let to = f.join("out.mov");
    let id = cut_export(text(&f), doc.into(), PLAIN.into(), text(&to), pack("jpeg")).unwrap();
    let n = wait(id);
    assert_eq!(n.trouble, None);
    assert_eq!((n.wide, n.high), (160, 90));
    assert!(n.bytes > 1000.0, "{} {}", n.bytes, size.bytes);
    let mut out = Film::open(&to).unwrap();
    assert_eq!(out.pictures.len(), 125);
    // Picture 25 is one second in: 1.5 of the film, that is number 37.
    let near = |a: u8, b: i32| (i32::from(a) - b).abs() <= 4;
    let l = light(&mut out, 25);
    assert!(near(l, 16 + 37 * 2), "{l}");
    // Half a second after the way back began: 1.5 again, and it gets darker.
    let (a, b) = (light(&mut out, 62), light(&mut out, 70));
    assert!(near(a, 16 + 37 * 2) && b < a, "{a} {b}");
    // The other one fills the frame.
    let l = light(&mut out, 110);
    assert!(near(l, 16 + 35 * 2), "{l}");
    let part = |out: &mut Film, from: f64| {
        let v = out.samples((from * 48_000.0) as u64, 9_600).unwrap();
        let l: Vec<f32> = v.chunks(2).map(|p| p[0]).collect();
        let hz = l.windows(2).filter(|w| w[0] < 0.0 && w[1] >= 0.0).count() as f32 * 5.0;
        (hz, l.iter().fold(0.0f32, |a, b| a.max(b.abs())))
    };
    let (hz, much) = part(&mut out, 0.8);
    // Half as fast, and the voice stays as high.
    assert!((hz - 440.0).abs() < 25.0 && much > 0.3, "{hz} {much}");
    assert!(part(&mut out, 2.4).1 < 0.01);
    let (hz, much) = part(&mut out, 4.5);
    assert!((hz - 880.0).abs() < 12.0 && much > 0.3, "{hz} {much}");
    std::fs::remove_dir_all(f).unwrap();
}

#[test]
fn a_camera_with_few_pictures_shows_each_for_longer() {
    let f = folder("slow");
    film(&f.join("a.mov"), 64, 48, 50, 440.0, 0);
    let doc = r#"{"pieces":[{"id":1,"film":"a.mov","from":0,"to":2}]}"#;
    let slow = r#"{"version":3,"camera":"none","strength":0,"seed":1,"reel":{"fps":5.0,"voice":"silent"}}"#;
    let out = f.join("slow.mov");
    let folder = f.to_string_lossy().into_owned();
    let n = wait(cut_export(folder, doc.into(), slow.into(), text(&out), pack("jpeg")).unwrap());
    assert!(n.trouble.is_none(), "{:?}", n.trouble);
    let mut film = Film::open(&out).unwrap();
    let lights: Vec<u8> = (0..50).map(|i| light(&mut film, i)).collect();
    assert!((5..10).all(|i| lights[i].abs_diff(lights[5]) <= 1), "{lights:?}");
    assert!(lights[10] > lights[9] + 5 && lights[4] < 30, "{lights:?}");
    let heard = sound_peaks(text(&out), 0.0, 2.0, 4);
    assert!(heard.iter().all(|v| *v < 0.01), "{heard:?}");
}

#[test]
fn an_export_can_be_stopped_and_leaves_nothing() {
    let f = folder("stop");
    film(&f.join("a.mov"), 640, 360, 100, 0.0, 0);
    let doc = r#"{"pieces":[{"film":"a.mov","from":0,"to":4,"speed":0.1}]}"#;
    let to = f.join("out.mov");
    let id = cut_export(text(&f), doc.into(), PLAIN.into(), text(&to), pack("jpeg")).unwrap();
    while export_now(id).unwrap().done < 0.01 {
        std::thread::sleep(Duration::from_millis(5));
    }
    export_stop(id);
    assert_eq!(wait(id).trouble.as_deref(), Some("stopped"));
    assert!(!to.exists() && !yfcm_film::part(&to).exists());
    // A film that is gone is an error and no film.
    let doc = r#"{"pieces":[{"film":"gone.mov","from":0,"to":4}]}"#;
    let id = cut_export(text(&f), doc.into(), PLAIN.into(), text(&to), pack("jpeg")).unwrap();
    assert_eq!(wait(id).trouble.as_deref(), Some("strange"));
    std::fs::remove_dir_all(f).unwrap();
}

#[test]
fn a_gif_and_a_picture_out_of_a_film() {
    let f = folder("gif");
    film(&f.join("a.mov"), 160, 90, 50, 0.0, 3);
    let doc = r#"{"ratio":1,"pieces":[{"film":"a.mov","from":0,"to":2,"places":[{"x":0.5,"y":1}]}]}"#;
    let small = CutPack { longest: 60, pace: 10.0, ..pack("gif") };
    let n = wait(cut_export(text(&f), doc.into(), PLAIN.into(), text(&f.join("a.gif")), small).unwrap());
    assert_eq!((n.trouble, n.wide, n.high), (None, 60, 60));
    assert!(std::fs::read(f.join("a.gif")).unwrap().starts_with(b"GIF89a"));
    let of = cut_still(text(&f), doc.into(), 1.0, text(&f.join("still.jpg")), "2026:12:31 10:00:00".into()).unwrap();
    // All of the picture, upright, whatever the cut shows of it.
    assert_eq!((of.wide, of.high, of.film.as_str()), (90, 160, "a.mov"));
    assert!((of.time - 1.0).abs() < 1e-6);
    // The square at the lower end of the film.
    assert!(of.crop.contains(r#""wide":1.0"#) && of.crop.contains(r#""high":0.5625"#), "{}", of.crop);
    let o = yfcm_engine::open_photo(&std::fs::read(f.join("still.jpg")).unwrap()).unwrap().unwrap();
    assert_eq!((o.wide, o.high, o.exif.taken.as_deref()), (90, 160, Some("2026:12:31 10:00:00")));
    let size =
        cut_view(text(&f), doc.into(), PLAIN.into(), 0.5, 80, text(&f.join("view.jpg")), 88, String::new()).unwrap();
    assert_eq!(size, (80, 80));
    std::fs::remove_dir_all(f).unwrap();
}

#[test]
fn it_plays_stops_and_jumps() {
    let f = folder("play");
    film(&f.join("a.mov"), 160, 90, 50, 440.0, 0);
    let shape = LiveShape { wide: 64, high: 36, quarters: 0, mirror: false, zoom: 1.0, seed: 1, fps: 0.0, film: false };
    let live = live_open(shape, cut_plain()).unwrap();
    let doc = r#"{"pieces":[{"film":"a.mov","from":0,"to":2}]}"#;
    let id = cut_open(live, text(&f), doc.into(), PLAIN.into()).unwrap();
    let until = |what: &dyn Fn(&CutNow) -> bool| {
        let began = Instant::now();
        loop {
            let n = cut_now(id).unwrap();
            if what(&n) {
                return n;
            }
            assert!(began.elapsed() < Duration::from_secs(20), "{} {} {:?}", n.at, n.playing, n.trouble);
            std::thread::sleep(Duration::from_millis(5));
        }
    };
    assert!((until(&|n| n.long > 0.0).long - 2.0).abs() < 1e-6);
    cut_play(id, true, false);
    let a = until(&|n| n.playing && n.at > 0.3).at;
    let b = until(&|n| n.at > a + 0.2).at;
    cut_play(id, false, false);
    let still = until(&|n| !n.playing).at;
    assert!(still >= b && still < 2.0);
    std::thread::sleep(Duration::from_millis(80));
    assert!((cut_now(id).unwrap().at - still).abs() < 1e-9);
    cut_seek(id, 1.5);
    until(&|n| (n.at - 1.5).abs() < 1e-6 && !n.playing);
    // It stops at its end, and begins anew from there.
    cut_play(id, true, false);
    until(&|n| !n.playing && n.at > 1.99);
    cut_play(id, true, false);
    until(&|n| n.playing && n.at > 0.05 && n.at < 1.0);
    // While it plays it becomes another film.
    cut_change(id, r#"{"pieces":[{"film":"a.mov","from":0,"to":2,"speed":4}]}"#.into(), false);
    until(&|n| (n.long - 0.5).abs() < 1e-6);
    cut_change(id, r#"{"pieces":[{"film":"gone.mov","from":0,"to":1}]}"#.into(), false);
    until(&|n| n.trouble.as_deref() == Some("strange"));
    assert!(live_numbers(live).unwrap().frames > 5);
    cut_close(id);
    assert!(cut_now(id).is_none());
    live_close(live);
    std::fs::remove_dir_all(f).unwrap();
}

#[test]
fn slides_and_small_shows_of_a_photo() {
    let f = folder("slides");
    let photo = |name: &str, wide: u32, high: u32, c: [u8; 4]| {
        let p =
            yfcm_engine::Picture { wide, high, pixels: yfcm_engine::Pixels::Eight(c.repeat((wide * high) as usize)) };
        let data = yfcm_engine::jpeg(&p, 90, &yfcm_core::Exif::default()).unwrap();
        std::fs::write(f.join(name), data).unwrap();
        text(&f.join(name))
    };
    let (a, b) = (photo("a.jpg", 300, 200, [200, 60, 50, 255]), photo("b.jpg", 200, 300, [40, 70, 200, 255]));
    let slide = |p: &str| serde_json::json!({ "from": p, "recipe": PLAIN });
    let doc = serde_json::json!({ "slides": [slide(&a), slide(&b)], "each": 2, "projector": 0.8, "ratio": 1.5 });
    let doc = doc.to_string();
    let small = CutPack { longest: 240, pace: 20.0, ..pack("jpeg") };
    let n = wait(slides_export(text(&f), doc.clone(), text(&f.join("show.mov")), small).unwrap());
    assert_eq!((n.trouble, n.wide, n.high), (None, 240, 160));
    let mut film = Film::open(&f.join("show.mov")).unwrap();
    assert_eq!(film.pictures.len(), 80);
    let colour = |film: &mut Film, i: usize| {
        let p = jpeg_frame(&film.picture(i).unwrap()).unwrap();
        let at = ((p.high / 4 * p.wide.div_ceil(2) + p.wide / 4) * 2) as usize;
        (p.y[(p.high / 2 * p.wide + p.wide / 2) as usize], p.c[at], p.c[at + 1])
    };
    let (dark, one, two) = (colour(&mut film, 2), colour(&mut film, 30), colour(&mut film, 70));
    assert!(dark.0 < 25 && one.2 > 160 && two.1 > 160, "{dark:?} {one:?} {two:?}");
    // The clack of the slide that lands is the loudest there is.
    let peak = |film: &mut Film, from: f64| {
        film.samples((from * 48_000.0) as u64, 4_800).unwrap().iter().fold(0.0f32, |a, b| a.max(b.abs()))
    };
    assert!(peak(&mut film, 0.6) > peak(&mut film, 1.5) * 3.0);
    let p = slides_look(text(&f), doc, 1.8, 120).unwrap();
    assert_eq!((p.wide, p.high), (120, 80));

    let recipe = r#"{"version":3,"camera":"x","seed":3,"p":{"con":60,"sat":20,"grain":40}}"#;
    let d = || Develop { from: a.clone(), recipe: recipe.into(), zoom: 1.0, longest: 160, ..Develop::default() };
    for kind in ["slide", "grow"] {
        let to = f.join(format!("{kind}.mov"));
        let n = wait(show_export(kind.into(), d(), text(&to), pack("jpeg")).unwrap());
        assert_eq!(n.trouble, None);
        assert!(n.seconds > 1.5 && Film::open(&to).unwrap().pictures.len() > 40);
    }
    std::fs::remove_dir_all(f).unwrap();
}

#[test]
fn the_page_asks_for_times_and_places() {
    let doc = r#"{"pieces":[{"id":4,"film":"a.mov","from":0,"to":4,"speed":2}]}"#;
    let s = cut_seen(doc.into(), 0.5).unwrap();
    assert_eq!((s.piece, s.film, s.part), (0, 1.0, 0.25));
    let two = cut_split(doc.into(), 1.0).unwrap();
    assert_eq!(cut_line(two).spans.len(), 2);
    assert!(cut_split(doc.into(), 0.0).is_none());
    assert_eq!(cut_steps(r#"{"from":0,"to":4,"back":true}"#.into(), 2), [3.0, 1.0]);
    let c = cut_corners("{}".into(), 0.0, 16.0 / 9.0, 1.0);
    assert!((c[0] - 0.21875).abs() < 1e-4 && c[3].abs() < 1e-4 && (c[2] - 0.78125).abs() < 1e-4, "{c:?}");
}

#[test]
fn a_page_plays_the_films_on_it() {
    let f = folder("page");
    film(&f.join("a.mov"), 160, 90, 50, 440.0, 0);
    film(&f.join("b.mov"), 90, 160, 25, 0.0, 0);
    let grey = yfcm_engine::Picture { wide: 60, high: 60, pixels: yfcm_engine::Pixels::Eight(vec![128; 60 * 60 * 4]) };
    std::fs::write(f.join("a.jpg"), yfcm_engine::jpeg(&grey, 90, &Default::default()).unwrap()).unwrap();
    let doc = r##"{"ratio":0.5,"ground":{"colour":"#ffffff","paper":0},"cells":[
        {"at":[0,0,1,0.5],"files":["a.jpg"],"film":"a.mov"},{"at":[0,0.5,1,0.5],"files":["a.jpg"],"film":"b.mov"}]}"##;
    let to = f.join("page.mov");
    let small = CutPack { longest: 400, ..pack("jpeg") };
    let began = Instant::now();
    let n = wait(page_export(doc.into(), text(&f), text(&to), 8.0, true, small).unwrap());
    println!("{} ms", began.elapsed().as_millis());
    assert_eq!((n.trouble, n.wide, n.high), (None, 200, 400));
    let mut out = Film::open(&to).unwrap();
    let s = film_said(text(&to)).unwrap();
    assert!(s.sound && (s.seconds - 2.0).abs() < 0.05, "{} {}", s.sound, s.seconds);
    // The upper film gets brighter all the way, the lower one begins again after a second.
    let mut at = |i: usize| {
        let p = jpeg_frame(&out.picture(i).unwrap()).unwrap();
        let y = |line: u32| i32::from(p.y[(p.high * line / 4 * p.wide + p.wide * 3 / 4) as usize]);
        (y(1), y(3))
    };
    let (first, middle, last) = (at(2), at(26), at(46));
    assert!(first.0 + 30 < middle.0 && middle.0 + 25 < last.0, "{first:?} {middle:?} {last:?}");
    assert!((first.1 - middle.1).abs() < 8 && last.1 > middle.1 + 25, "{first:?} {middle:?} {last:?}");
    std::fs::remove_dir_all(f).unwrap();
}
