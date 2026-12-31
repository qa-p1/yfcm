//! Several originals that become one, measured against the scene they were cut out of.
#![allow(clippy::unwrap_used, clippy::expect_used)]
use yfcm_engine::{
    f16,
    join::{Grey, Photo, Similar, clone, fit, hold_still, shift, still, stitch},
};

mod common;

/// Light of a scene as a round wall: 1 wide, as high as its shape says, brighter or darker by `gain`.
struct World {
    photo: Photo,
}
impl World {
    fn new(name: &str) -> Self {
        let (w, h, light) = common::scene(name);
        Self { photo: Photo::light(w, h, light.to_vec()) }
    }
    fn at(&self, x: f32, y: f32) -> [f32; 3] {
        let w = self.photo.wide as f32;
        self.photo.between(x * w, y * w)
    }
}

/// A file as a camera writes it: 8 bits.
fn taken(wide: u32, high: u32, gain: f32, at: impl Fn(f32, f32) -> [f32; 3]) -> Photo {
    let light = (0..wide * high)
        .flat_map(|i| {
            let c = at((i % wide) as f32 + 0.5 - wide as f32 / 2.0, (i / wide) as f32 + 0.5 - high as f32 / 2.0);
            [c[0] * gain, c[1] * gain, c[2] * gain, 1.0].map(f16::from_f32)
        })
        .collect();
    Photo::screen(wide, high, Photo::light(wide, high, light).as_screen())
}

/// Mean difference of two pictures on the screen, 0 to 1, after the second was laid on the first.
fn apart(a: &Photo, b: &Photo) -> (f32, Similar) {
    let wide = 480.min(a.wide);
    let (sa, sb) = (a.small(wide), b.small((wide as f32 * b.wide as f32 / a.wide as f32) as u32));
    let (ga, gb) = (Grey::of(&sa, sa.wide), Grey::of(&sb, sb.wide));
    let (x, y, _) = shift(&ga, &gb);
    let (to, ..) = fit(&ga, &gb, Similar { x, y, ..Similar::SAME }, true).expect("they show the same place");
    let (pa, pb) = (sa.as_screen(), sb.as_screen());
    let (mut sum, mut n) = (0.0, 0.0);
    for y in 0..sa.high {
        for x in 0..sa.wide {
            let q = to.at([x as f32 + 0.5 - sa.wide as f32 / 2.0, y as f32 + 0.5 - sa.high as f32 / 2.0]);
            let q = [q[0] + sb.wide as f32 / 2.0, q[1] + sb.high as f32 / 2.0];
            if q[0] < 1.0 || q[1] < 1.0 || q[0] > sb.wide as f32 - 1.0 || q[1] > sb.high as f32 - 1.0 {
                continue;
            }
            let i = ((y * sa.wide + x) * 4) as usize;
            // Between the four nearest, as numbers of the screen.
            let (u, v) = (q[0] - 0.5, q[1] - 0.5);
            let (l, t) = (u as usize, v as usize);
            let (u, v) = (u.fract(), v.fract());
            for k in 0..3 {
                let g = |x: usize, y: usize| {
                    let (x, y) = (x.min(sb.wide as usize - 1), y.min(sb.high as usize - 1));
                    f32::from(pb[(y * sb.wide as usize + x) * 4 + k])
                };
                let c = (g(l, t) * (1.0 - u) + g(l + 1, t) * u) * (1.0 - v)
                    + (g(l, t + 1) * (1.0 - u) + g(l + 1, t + 1) * u) * v;
                sum += (f32::from(pa[i + k]) - c).abs() / 255.0;
                n += 1.0;
            }
        }
    }
    (sum / n, to)
}

fn save(p: &Photo, name: &str) {
    if let Ok(folder) = std::env::var("YFCM_LOOK") {
        let mut out = format!("P6 {} {} 255\n", p.wide, p.high).into_bytes();
        p.as_screen().as_chunks::<4>().0.iter().for_each(|c| out.extend(&c[..3]));
        std::fs::write(format!("{folder}/{name}.ppm"), out).unwrap();
    }
}

/// A hand that shakes a little: small numbers that look like chance.
fn hand(i: usize, k: f32) -> f32 {
    ((i as f32 * 12.9898 + k * 78.233).sin() * 43758.547).fract()
}

#[test]
fn a_camera_that_turns_makes_a_long_picture_like_the_scene() {
    for name in ["day", "sea"] {
        let world = World::new(name);
        // The scene stands as 110 degrees of a round wall. The lens sees 40 of them.
        let all = 110f32.to_radians();
        let (w, h) = (640u32, 400u32);
        let f = w as f32 / 2.0 / 20f32.to_radians().tan();
        let shots: Vec<Photo> = (0..9)
            .map(|i| {
                let yaw = 20f32.to_radians() + i as f32 / 8.0 * (all - 40f32.to_radians());
                let (turn, up) = (hand(i, 1.0) * 0.012, hand(i, 2.0) * 0.012);
                taken(w, h, 1.0 + 0.25 * hand(i, 3.0), |x, y| {
                    let (x, y) = (x * turn.cos() - y * turn.sin(), x * turn.sin() + y * turn.cos());
                    world.at((yaw + (x / f).atan()) / all, 0.375 + (y / x.hypot(f) + up) / all)
                })
            })
            .collect();
        for said in [f / w as f32, 0.0] {
            let s = stitch(shots.len(), &mut |i| shots.get(i).cloned(), &[], false, said, 0, 8192).unwrap();
            assert_eq!(s.used.len(), 9);
            assert!(s.focal > 0.0, "it turned");
            save(&s.photo, &format!("wide-{name}-{said:.1}"));
            // The same part of the wall, seen all at once.
            let wide = s.photo.wide;
            let truth = taken(wide, s.photo.high, 1.0, |x, y| {
                let k = 1.0 / (s.focal * w as f32) / all;
                world.at(0.5 + x * k, 0.375 + y * k)
            });
            save(&truth, &format!("wide-{name}-truth"));
            let (e, to) = apart(&s.photo, &truth);
            println!(
                "{name} turned, focal {:.2} of {:.2}: error {e:.4}, {to:?}, off {:.5}",
                s.focal,
                f / w as f32,
                s.off
            );
            assert!(s.photo.wide as f32 / s.photo.high as f32 > 3.0, "{} by {}", s.photo.wide, s.photo.high);
            assert!(e < if said > 0.0 { 0.02 } else { 0.035 }, "{name} {said}: {e}");
        }
    }
}

#[test]
fn a_camera_that_goes_by_makes_one_without_bending_it_and_upwards_too() {
    let world = World::new("day");
    let (w, h) = (480u32, 360u32);
    for upright in [false, true] {
        let shots: Vec<Photo> = (0..8)
            .map(|i| {
                let to = i as f32 / 7.0;
                let (x0, y0) = if upright { (0.5, 0.6 - to * 0.45) } else { (0.2 + to * 0.6, 0.4) };
                let k = 0.36 / w as f32 * if upright { 0.8 } else { 1.0 };
                let up = hand(i, 5.0) * 0.004;
                taken(w, h, 1.0, |x, y| world.at(x0 + x * k + if upright { up } else { 0.0 }, y0 + y * k + up))
            })
            .collect();
        let s = stitch(shots.len(), &mut |i| shots.get(i).cloned(), &[], upright, 0.0, 0, 8192).unwrap();
        save(&s.photo, if upright { "wide-up" } else { "wide-flat" });
        assert_eq!((s.used.len(), s.focal), (8, 0.0));
        let ratio = s.photo.ratio();
        assert!(if upright { ratio < 0.75 } else { ratio > 2.3 }, "{ratio}");
        let k = 0.36 / w as f32 * if upright { 0.8 } else { 1.0 };
        let y0 = if upright { 0.375 } else { 0.4 };
        let truth = taken(s.photo.wide, s.photo.high, 1.0, |x, y| world.at(0.5 + x * k, y0 + y * k));
        let (e, _) = apart(&s.photo, &truth);
        println!("went by, upright {upright}: error {e:.4}, off {:.5}, {} by {}", s.off, s.photo.wide, s.photo.high);
        assert!(e < 0.015, "{e}");
    }
}

#[test]
fn pictures_that_do_not_belong_together_are_left_out() {
    let (day, night) = (World::new("day"), World::new("night"));
    let part = |w: &World, x0: f32| taken(320, 240, 1.0, |x, y| w.at(x0 + x * 0.0012, 0.375 + y * 0.0012));
    let shots = [part(&day, 0.3), part(&day, 0.4), part(&night, 0.5), part(&day, 0.5)];
    let s = stitch(4, &mut |i| shots.get(i).cloned(), &[], false, 0.0, 0, 8192).unwrap();
    assert_eq!(s.used.iter().map(|u| u.0).collect::<Vec<_>>(), [0, 1, 3]);
    // Unless the live picture knew where it was.
    let places = [[0.0, 0.0], [0.26, 0.0], [0.52, 0.0], [0.52, 0.0]];
    let s = stitch(3, &mut |i| shots.get(i).cloned(), &places, false, 0.0, 0, 8192).unwrap();
    assert_eq!(s.used.len(), 3);
    assert!(stitch(0, &mut |_| None, &[], false, 0.0, 0, 8192).is_none());
    // One alone is itself.
    let one = stitch(1, &mut |_| Some(shots[0].clone()), &[], false, 0.0, 0, 8192).unwrap();
    assert_eq!((one.photo.wide, one.photo.high), (320, 240));
}

#[test]
fn a_small_copy_of_a_long_picture_is_the_same_picture() {
    let world = World::new("day");
    let shots: Vec<Photo> = (0..5)
        .map(|i| taken(480, 360, 1.0, |x, y| world.at(0.25 + i as f32 * 0.12 + x * 7e-4, 0.4 + y * 7e-4)))
        .collect();
    let make = |longest| stitch(5, &mut |i| shots.get(i).cloned(), &[], false, 0.0, longest, 8192).unwrap().photo;
    let (large, small) = (make(0), make(400));
    assert_eq!(small.wide.max(small.high), 400);
    assert!((large.ratio() - small.ratio()).abs() < 0.02);
    let (e, to) = apart(&small, &large.small(400));
    assert!(e < 0.02 && to.x.abs() < 1.0, "{e} {to:?}");
}

/// Somebody with a head, a shirt and trousers, `at` in parts of the width of the scene.
fn person(c: [f32; 3], x: f32, y: f32, at: f32) -> [f32; 3] {
    let (u, v) = (x - at, y - 0.42);
    if (u / 0.022).powi(2) + ((v + 0.13) / 0.028).powi(2) < 1.0 {
        return [0.42, 0.26, 0.18];
    }
    if u.abs() < 0.04 && (-0.1..0.03).contains(&v) {
        return if (v * 120.0) as i32 % 2 == 0 { [0.5, 0.05, 0.05] } else { [0.45, 0.42, 0.38] };
    }
    if u.abs() < 0.03 && (0.03..0.16).contains(&v) { [0.03, 0.04, 0.09] } else { c }
}

#[test]
fn the_same_person_stands_there_as_often_as_pictures_were_taken() {
    let world = World::new("day");
    let (w, h) = (640u32, 480u32);
    let k = 0.9 / w as f32;
    let places = [0.2, 0.42, 0.62, 0.82];
    let shot = |i: usize, all: &[f32]| {
        let (dx, dy, turn) = (hand(i, 1.0) * 0.004, hand(i, 2.0) * 0.004, hand(i, 3.0) * 0.006);
        taken(w, h, 1.0 + 0.06 * hand(i, 4.0), |x, y| {
            let (x, y) = (0.5 + (x - y * turn) * k + dx, 0.375 + (y + x * turn) * k + dy);
            all.iter().fold(world.at(x, y), |c, at| person(c, x, y, *at))
        })
    };
    for n in [2, 3, 4] {
        let shots: Vec<Photo> = (0..n).map(|i| shot(i, &places[i..=i])).collect();
        let got = clone(n, &mut |i| shots.get(i).cloned()).unwrap();
        save(&got, &format!("clone-{n}"));
        // As if all of them had been there.
        let (dx, dy, turn) = (hand(0, 1.0) * 0.004, hand(0, 2.0) * 0.004, hand(0, 3.0) * 0.006);
        let truth = taken(w, h, 1.0 + 0.06 * hand(0, 4.0), |x, y| {
            let (x, y) = (0.5 + (x - y * turn) * k + dx, 0.375 + (y + x * turn) * k + dy);
            places[..n].iter().fold(world.at(x, y), |c, at| person(c, x, y, *at))
        });
        let (a, b) = (got.as_screen(), truth.as_screen());
        let e = a.iter().zip(&b).map(|(a, b)| f32::from(a.abs_diff(*b))).sum::<f32>() / a.len() as f32 / 255.0;
        let far = a.iter().zip(&b).filter(|(a, b)| a.abs_diff(**b) > 40).count() as f32 / a.len() as f32;
        println!("{n} clones: error {e:.4}, wrong pixels {far:.4}");
        assert!(e < 0.01 && far < 0.006, "{n}: {e} {far}");
    }
}

#[test]
fn views_turn_around_the_point_that_was_tapped() {
    let world = World::new("day");
    let (w, h) = (480u32, 640u32);
    let k = 0.5 / w as f32;
    // Somebody close by, who moves four times as far as the wall behind.
    let views: Vec<Photo> = (0..4)
        .map(|i| {
            let go = i as f32 * 0.008;
            taken(w, h, 1.0, |x, y| {
                let (x, y) = (0.5 + x * k, 0.375 + y * k);
                person(world.at(x + go, y), x, y, 0.5 - go * 3.0)
            })
        })
        .collect();
    // The shirt stands still.
    let at = [0.5, 0.5 + (0.40 - 0.375) / k / h as f32];
    let places = hold_still(&views, at);
    assert_eq!(places.len(), 4);
    let moved = -places[3].1.x / (0.024 * 3.0 / 0.5);
    assert!((moved - 1.0).abs() < 0.08, "the person moved {moved} of what they did, {:?}", places[3]);
    let out = still(&views, &places, 0);
    assert_eq!(out.len(), 4);
    out.iter().enumerate().for_each(|(i, p)| save(p, &format!("wiggle-{i}")));
    assert!((out[0].ratio() - 0.75).abs() < 0.01 && out[0].wide > 380, "{} by {}", out[0].wide, out[0].high);
    // In the background instead, the wall stands still.
    let wall = hold_still(&views, [0.12, 0.3]);
    let moved = wall[3].1.x / (0.024 / 0.5);
    assert!((moved.abs() - 1.0).abs() < 0.1, "the wall moved {moved}");
}

#[test]
fn somebody_close_by_is_found_again_after_a_wide_move() {
    let world = World::new("day");
    let (w, h) = (480u32, 640u32);
    let k = 0.5 / w as f32;
    // From view to view the wall goes by a twentieth of the picture and the person by almost a fifth, a little up and down too.
    let views: Vec<Photo> = [(0.0f32, 0.0f32), (0.025, 0.004), (0.05, -0.002), (0.075, 0.003)]
        .map(|(go, up)| {
            taken(w, h, 1.0, |x, y| {
                let (x, y) = (0.5 + x * k, 0.375 + y * k + up);
                person(world.at(x + go, y), x, y, 0.6 - go * 3.5)
            })
        })
        .into();
    // In the middle of the shirt and near its edges, where the wall behind changes.
    for at in [[0.7, 0.53], [0.65, 0.53], [0.75, 0.53]] {
        let places = hold_still(&views, at);
        assert_eq!(places.len(), 4, "{at:?}: {places:?}");
        let moved = -places[3].1.x / (0.075 * 3.5 / 0.5);
        assert!((moved - 1.0).abs() < 0.08, "the person moved {moved} of what they did, {:?}", places[3]);
        assert_eq!(still(&views, &places, 0).len(), 4);
    }
    // A picture of something else in between is left out, and the next one is still found.
    let sea = World::new("sea");
    let mut views = views;
    views.insert(2, taken(w, h, 1.0, |x, y| sea.at(0.5 + x * k, 0.375 + y * k)));
    let left: Vec<usize> = hold_still(&views, [0.7, 0.53]).iter().map(|p| p.0).collect();
    assert_eq!(left, [0, 1, 3, 4]);
}

#[test]
fn the_live_picture_shows_a_double_exposure_as_the_photo_becomes() {
    use yfcm_core::{
        Params, Table,
        parts::{Place, Way},
    };
    use yfcm_engine::{Engine, Look, Shot, Source, join::Mixed};
    let mut e = Engine::new().unwrap();
    let (day, sea) = (World::new("day"), World::new("sea"));
    let part = |w: &World| taken(320, 240, 1.0, |x, y| w.at(0.5 + x / 320.0, 0.375 + y / 320.0));
    let (a, b) = (part(&day), part(&sea));
    for way in [Way::Film, Way::Screen, Way::Lighten, Way::Darken, Way::Average] {
        let mut m = Mixed::new(320, 240, way);
        m.add(&a, &Place::default(), 1.0);
        let under = m.under(&e.gpu).unwrap();
        m.add(&b, &Place::default(), 1.0);
        let look = Look::with(&e.gpu, &Params { con: 30.0, glow: 20.0, ..Params::default() }, &Table::plain(2), 1.0);
        let done = m.done();
        let photo = Source::linear(&e.gpu, 320, 240, &done.as_light()).unwrap();
        let photo = e.develop(&photo, &look, &Shot::new(320, 240, 1)).unwrap();
        let next = Source::screen(&e.gpu, 320, 240, &b.as_screen()).unwrap();
        let live = look.with_under(&e.gpu, Some(under));
        let live = e.develop(&next, &live, &Shot::new(320, 240, 1)).unwrap();
        let mut sum = 0.0;
        for i in 0..320 * 240 {
            let (p, q) = (photo.at(i % 320, i / 320), live.at(i % 320, i / 320));
            sum += (0..3).map(|k| (p[k] - q[k]).abs()).sum::<f32>();
        }
        let off = sum / (320.0 * 240.0 * 3.0);
        assert!(off < 0.004, "{way:?}: {off}");
        save(&Photo::light(320, 240, done.as_light().into_owned()), &format!("mix-{way:?}"));
    }
}
