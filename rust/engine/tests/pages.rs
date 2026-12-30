//! Pages with several photos, pictures that move, and paper for a printer.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use yfcm_core::{Exif, Recipe, page::Page};
use yfcm_engine::{
    Engine, Look, Paper, Part, Picture, Pixels, Printed, Shot, Shown, gif, jpeg, page_layer, page_picture, pdf, shown,
};

mod common;

fn save(p: &Picture, name: &str) {
    if let Ok(folder) = std::env::var("YFCM_LOOK") {
        let mut out = format!("P6 {} {} 255\n", p.wide, p.high).into_bytes();
        let Pixels::Eight(px) = &p.pixels else { return };
        px.as_chunks::<4>().0.iter().for_each(|c| out.extend(&c[..3]));
        std::fs::write(format!("{folder}/{name}.ppm"), out).unwrap();
    }
}

fn photo(e: &mut Engine, scene: &str, wide: u32, high: u32) -> Picture {
    let s = common::source(e, scene);
    let r = Recipe::read(r#"{"version":3,"camera":"x","seed":3,"p":{"con":30,"sat":110,"glow":14}}"#).unwrap();
    let look = Look::of(&e.gpu, &r);
    let view = yfcm_engine::View::middle((s.size.0 as f32, s.size.1 as f32), wide as f32 / high as f32);
    e.develop(&s, &look, &Shot { view, ..Shot::new(wide, high, 3) }).unwrap()
}

fn plain(w: u32, h: u32, c: [u8; 3]) -> Picture {
    Picture { wide: w, high: h, pixels: Pixels::Eight([c[0], c[1], c[2], 255].repeat((w * h) as usize)) }
}

#[test]
fn photos_stand_in_their_windows_and_nowhere_else() {
    let photos: Vec<Option<Shown>> =
        vec![shown(plain(40, 30, [200, 30, 30])), shown(plain(30, 40, [30, 30, 200])), None];
    let p = Page::read(
        r##"{"ratio":0.5,"ground":{"colour":"#ffffff","paper":0},"cells":[
        {"at":[0.1,0.05,0.8,0.4]},{"at":[0.1,0.5,0.3,0.3],"shape":"oval"},{"at":[0.6,0.5,0.3,0.3]}]}"##,
    )
    .unwrap();
    let out = page_picture(&p, &photos, 200).unwrap();
    assert_eq!((out.wide, out.high), (200, 400));
    let at = |x: f32, y: f32| out.at((x * 200.0) as u32, (y * 400.0) as u32).map(|v| (v * 255.0).round() as i32);
    let close = |a: [i32; 3], b: [i32; 3]| (0..3).all(|i| (a[i] - b[i]).abs() < 3);
    assert!(close(at(0.5, 0.2), [200, 30, 30]) && close(at(0.105, 0.055), [200, 30, 30]));
    assert!(close(at(0.05, 0.2), [255; 3]) && close(at(0.5, 0.48), [255; 3]));
    // An oval leaves its corners open.
    assert!(close(at(0.25, 0.65), [30, 30, 200]) && close(at(0.11, 0.51), [255; 3]));
    // A window that waits for its photo is grey.
    let empty = at(0.75, 0.65);
    assert!((200..250).contains(&empty[0]), "{empty:?}");
}

#[test]
fn a_photo_is_moved_and_zoomed_inside_of_its_window() {
    // Red, green and blue, from left to right.
    let px: Vec<u8> =
        (0..300 * 100).flat_map(|i| [[255, 0, 0, 255], [0, 255, 0, 255], [0, 0, 255, 255]][i % 300 / 100]).collect();
    let photos = vec![shown(Picture { wide: 300, high: 100, pixels: Pixels::Eight(px) })];
    let seen = |more: &str| {
        let p = Page::read(&format!(r##"{{"ground":{{"paper":0}},"cells":[{{"at":[0,0,1,1]{more}}}]}}"##)).unwrap();
        let out = page_picture(&p, &photos, 60).unwrap();
        out.at(30, 30).map(|v| v > 0.5)
    };
    assert_eq!(seen(""), [false, true, false]);
    assert_eq!(seen(r#","shift":[-1,0]"#), [true, false, false]);
    assert_eq!(seen(r#","shift":[1,0]"#), [false, false, true]);
    assert_eq!(seen(r#","zoom":3,"shift":[-0.9,0]"#), [true, false, false]);
}

#[test]
fn a_large_page_is_the_small_one_with_more_pixels() {
    let mut e = Engine::new().unwrap();
    let photos: Vec<Option<Shown>> = vec![
        shown(photo(&mut e, "day", 1200, 900)),
        shown(photo(&mut e, "sea", 900, 1200)),
        shown(photo(&mut e, "night", 900, 900)),
    ];
    let p = Page::read(
        r##"{"ratio":0.5625,"seed":4,"ground":{"colour":"#f3ead6","pattern":"dots","second":"#e2684a"},"cells":[
        {"at":[0.08,0.05,0.84,0.34],"turn":-3,"edge":"#ffffff","rim":0.03,"foot":0.07,"shadow":0.8,"tape":true},
        {"at":[0.1,0.43,0.38,0.3],"round":0.05},{"at":[0.52,0.43,0.38,0.3],"shape":"arch"}],
        "words":[{"text":"Sunday\nby the sea","font":"bold","at":[0.5,0.83],"size":0.1,"ink":"#21110e"},
        {"text":"with everybody","at":[0.5,0.94],"size":0.07,"turn":-3}],
        "stickers":[{"name":"heart","at":[0.88,0.72],"size":0.12}]}"##,
    )
    .unwrap();
    let began = std::time::Instant::now();
    let large = page_picture(&p, &photos, 1080).unwrap();
    println!("1080 by {} in {} ms", large.high, began.elapsed().as_millis());
    save(&large, "page-story");
    let small = page_picture(&p, &photos, 270).unwrap();
    let mut off = 0.0;
    for y in 0..small.high {
        for x in 0..small.wide {
            let a = small.at(x, y);
            let mut b = [0.0; 3];
            for k in 0..16 {
                let c = large.at((x * 4 + k % 4).min(large.wide - 1), (y * 4 + k / 4).min(large.high - 1));
                (0..3).for_each(|n| b[n] += c[n] / 16.0);
            }
            off += (0..3).map(|n| (a[n] - b[n]).abs()).sum::<f32>() / 3.0;
        }
    }
    off /= (small.wide * small.high) as f32;
    assert!(off < 0.02, "{off}");
    // What the app lays over its own photos is the same drawing.
    let over = page_layer(&p, Part::Over, 270, &photos);
    assert_eq!((over.wide, over.high), (270, 480));
    let heart = ((0.72 * 480.0) as usize * 270 + (0.88 * 270.0) as usize) * 4;
    assert!(over.rgba[heart + 3] > 250 && over.rgba[3] == 0);
}

#[test]
fn a_contact_sheet_has_film_numbers_and_a_red_pencil() {
    use yfcm_engine::film_gates;
    let mut e = Engine::new().unwrap();
    let all =
        [photo(&mut e, "day", 600, 400), photo(&mut e, "sea", 600, 400), photo(&mut e, "night", 600, 400)].map(shown);
    let ratio = 0.8;
    let films: Vec<String> = (0..3)
        .map(|i| format!(r#"{{"at":[0.04,{},0.92,0.19],"count":4,"first":{}}}"#, 0.12 + i as f32 * 0.22, i * 4 + 1))
        .collect();
    let mut p = Page::read(&format!(
        r##"{{"ratio":{ratio},"ground":{{"colour":"#0c0c0d","paper":0.2}},"films":[{}],
        "words":[{{"text":"Goa, December","font":"plain","at":[0.05,0.06],"align":"left","size":0.03,"ink":"#f7f4ec"}}],
        "strokes":[{{"points":[0.05,0.17,0.24,0.16,0.26,0.28,0.06,0.29,0.05,0.17],"ink":"#e0291f","wide":0.006,"soft":true}}]}}"##,
        films.join(",")
    ))
    .unwrap();
    let mut photos = Vec::new();
    for f in p.films.clone() {
        for (i, g) in film_gates(&f, 1.0 / ratio).into_iter().enumerate() {
            p.cells.push(yfcm_core::page::Cell { at: [g[0], g[1] * ratio, g[2], g[3] * ratio], ..Default::default() });
            photos.push(all[i % 3].clone());
        }
    }
    let out = page_picture(&p, &photos, 1200).unwrap();
    save(&out, "page-contact");
    assert_eq!(p.cells.len(), 12);
    let red = (0..out.wide * out.high)
        .filter(|i| {
            let c = out.at(i % out.wide, i / out.wide);
            c[0] > 0.6 && c[1] < 0.3
        })
        .count();
    assert!(red > 1500, "{red}");
}

#[test]
fn a_gif_moves_loops_and_looks_like_its_pictures() {
    let mut e = Engine::new().unwrap();
    let frames: Vec<Picture> = ["day", "sea", "night"].iter().map(|s| photo(&mut e, s, 320, 240)).collect();
    let began = std::time::Instant::now();
    let data = gif(&frames, &[(0, 10), (1, 20), (2, 10), (1, 20)]).unwrap();
    println!("{} bytes in {} ms", data.len(), began.elapsed().as_millis());
    if let Ok(folder) = std::env::var("YFCM_LOOK") {
        std::fs::write(format!("{folder}/three.gif"), &data).unwrap();
    }
    let (times, seen) = opened(&data);
    assert_eq!(times, [10, 20, 10, 20]);
    for (s, f) in seen.iter().zip([0, 1, 2, 1]) {
        let Pixels::Eight(px) = &frames[f].pixels else { unreachable!() };
        // From a little further away the dots are gone.
        let mean = |v: &[u8], x: usize, y: usize, c: usize| {
            (0..64).map(|k| f32::from(v[((y + k / 8) * 320 + x + k % 8) * 4 + c])).sum::<f32>() / 64.0
        };
        let mut off = 0.0;
        for i in 0..40 * 30 {
            for c in 0..3 {
                off += (mean(s, i % 40 * 8, i / 40 * 8, c) - mean(px, i % 40 * 8, i / 40 * 8, c)).abs() / 255.0;
            }
        }
        off /= 40.0 * 30.0 * 3.0;
        assert!(off < 0.008, "picture {f}: {off}");
    }
}

/// Another reader than our own writer: times in hundredths, and what stands on the screen after each picture.
fn opened(data: &[u8]) -> (Vec<u16>, Vec<Vec<u8>>) {
    let mut o = gif_reader::DecodeOptions::new();
    o.set_color_output(gif_reader::ColorOutput::RGBA);
    let mut d = o.read_info(data).unwrap();
    assert_eq!(d.repeat(), gif_reader::Repeat::Infinite);
    let (w, h) = (usize::from(d.width()), usize::from(d.height()));
    let mut now = vec![0u8; w * h * 4];
    let (mut times, mut all) = (Vec::new(), Vec::new());
    while let Some(f) = d.read_next_frame().unwrap() {
        times.push(f.delay);
        for y in 0..usize::from(f.height) {
            for x in 0..usize::from(f.width) {
                let s = &f.buffer[(y * usize::from(f.width) + x) * 4..][..4];
                if s[3] > 0 {
                    let i = ((y + usize::from(f.top)) * w + x + usize::from(f.left)) * 4;
                    now[i..i + 4].copy_from_slice(s);
                }
            }
        }
        all.push(now.clone());
    }
    (times, all)
}

#[test]
fn what_stands_still_costs_nothing_in_a_gif() {
    let mut e = Engine::new().unwrap();
    let a = photo(&mut e, "day", 320, 240);
    let mut b = a.clone();
    if let Pixels::Eight(v) = &mut b.pixels {
        for y in 100..140 {
            v[(y * 320 + 100) * 4..(y * 320 + 140) * 4].fill(255);
        }
    }
    let one = gif(std::slice::from_ref(&a), &[(0, 10)]).unwrap().len();
    let two = gif(&[a, b], &[(0, 10), (1, 10)]).unwrap().len();
    assert!(two < one + 2500, "{one} and {two}");
    // Long runs and all sizes of numbers in the packing.
    let calm = gif(&[plain(1500, 1000, [9, 90, 200])], &[(0, 10)]).unwrap();
    assert!(calm.len() < 8000);
    let seen = &opened(&calm).1[0];
    assert!(seen.as_chunks::<4>().0.iter().all(|p| *p == [9, 90, 200, 255]));
}

#[test]
fn paper_has_exact_millimetres() {
    let mut e = Engine::new().unwrap();
    let p = photo(&mut e, "day", 600, 400);
    let j = jpeg(&p, 90, &Exif::default()).unwrap();
    let one = |at, fill, turned| Printed { jpeg: &j, size: (600, 400), at, fill, turned };
    let sheets = [
        Paper {
            wide: 100.0,
            high: 150.0,
            photos: vec![one([0.0, 0.0, 50.0, 150.0], true, true), one([55.0, 5.0, 40.0, 60.0], false, false)],
            cuts: vec![[50.0, 0.0, 50.0, 150.0]],
        },
        Paper { wide: 210.0, high: 297.0, photos: vec![one([10.0, 10.0, 190.0, 126.7], true, false)], cuts: vec![] },
    ];
    let out = pdf(&sheets, "Goa \u{2600}").unwrap();
    if let Ok(folder) = std::env::var("YFCM_LOOK") {
        std::fs::write(format!("{folder}/print.pdf"), &out).unwrap();
    }
    let text = String::from_utf8_lossy(&out);
    // 100 by 150 mm in points of 1/72 inch.
    assert!(text.contains("/MediaBox [0 0 283.465 425.197]"), "{text:.900}");
    assert!(text.contains("/MediaBox [0 0 595.276 841.890]"));
    assert!(text.contains("141.732 425.197 m 141.732 0.000 l S"));
    // Every object is where the table says, and the photos are the files themselves.
    let table: usize = text.rsplit("startxref\n").next().unwrap().lines().next().unwrap().parse().unwrap();
    let head = String::from_utf8_lossy(&out[table..]).into_owned();
    for (i, l) in head.lines().skip(3).take_while(|l| l.ends_with(" n ")).enumerate() {
        let at: usize = l[..10].parse().unwrap();
        assert!(out[at..].starts_with(format!("{} 0 obj", i + 1).as_bytes()), "object {}", i + 1);
    }
    assert_eq!(out.windows(j.len()).filter(|w| *w == &j[..]).count(), 3);
    assert!(pdf(&[], "").is_err());
    assert!(
        pdf(
            &[Paper {
                photos: vec![Printed { jpeg: b"no", size: (1, 1), at: [0.0; 4], fill: true, turned: false }],
                ..sheets[1].clone()
            }],
            ""
        )
        .is_err()
    );
}
