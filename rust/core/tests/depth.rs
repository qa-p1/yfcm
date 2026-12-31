//! The part of a recipe that says how far away things are.
#![allow(clippy::unwrap_used)]
use yfcm_core::{
    Recipe,
    parts::{Blades, Depth},
};

fn read(more: &str) -> Recipe {
    Recipe::read(&format!(r#"{{"version":3,"camera":"ruby","p":{{}},"seed":1{more}}}"#)).unwrap()
}

#[test]
fn depth_is_read_and_written_and_may_be_missing() {
    assert!(read("").depth.is_none() && !read("").write().contains("depth"));
    let r = read(r##","depth":{"file":"shots/a/depth.png","f":2.0,"x":0.3,"shape":"heart","colour":"#203040"}"##);
    let d = r.depth.clone().unwrap();
    assert_eq!((d.f, d.x, d.y, d.shape), (Some(2.0), 0.3, 0.5, Blades::Heart));
    assert!(d.does() && d.behind());
    assert_eq!(Recipe::read(&r.write()).unwrap(), r);
    assert!(read(r#","depth":{"shape":"cloud"}"#).depth.is_none());
}

#[test]
fn a_file_alone_changes_nothing_and_a_wider_lens_blurs_more() {
    assert!(!Depth { file: Some("x.png".into()), ..Depth::default() }.does());
    let blur = |f| Depth { f: Some(f), ..Depth::default() }.blur();
    assert!(blur(1.2) > blur(2.0) && blur(2.0) > blur(16.0) && blur(16.0) > 0.0);
    assert!((blur(1.4) / blur(2.8) - 2.0).abs() < 1e-3);
    assert_eq!(blur(f32::NAN), 0.0);
}
