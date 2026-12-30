//! A sheet of what edits do to a scene, to look at: cargo run --example edit -p yfcm-engine -- day out.ppm [EDIT...]
use yfcm_core::Recipe;
use yfcm_engine::{Engine, Look, Negative, Shot, Source, View, read_hdr};

const USUAL: [&str; 20] = [
    "{}",
    r#"{"light":{"shadows":1}}"#,
    r#"{"light":{"shadows":-1}}"#,
    r#"{"light":{"highlights":-1}}"#,
    r#"{"light":{"shadows":1,"highlights":-1}}"#,
    r#"{"light":{"brilliance":1}}"#,
    r#"{"light":{"contrast":1}}"#,
    r#"{"light":{"contrast":-1}}"#,
    r#"{"light":{"white":1}}"#,
    r#"{"light":{"black":-1}}"#,
    r#"{"colour":{"warmth":0.7}}"#,
    r#"{"colour":{"vibrance":1}}"#,
    r#"{"colour":{"saturation":0.6}}"#,
    r#"{"colours":{"blue":[-0.6,0.3,-0.7],"orange":[0,0.4,0.2]}}"#,
    r#"{"detail":{"clarity":1}}"#,
    r#"{"detail":{"haze":1}}"#,
    r#"{"detail":{"haze":-1}}"#,
    r#"{"detail":{"texture":1,"sharp":0.6}}"#,
    r#"{"wheels":{"split_shadows":[220,0.7],"split_lights":[70,0.8]}}"#,
    r#"{"curves":{"all":[[0,0.08],[0.25,0.2],[0.75,0.82],[1,0.95]]}}"#,
];

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let scene = args.first().map_or("day", String::as_str);
    let own: Vec<&str> = args.iter().skip(2).map(String::as_str).collect();
    let edits = if own.is_empty() { USUAL.to_vec() } else { own };
    let columns = if edits.len() > 6 { 4 } else { 2 };
    let (w, h) = if columns == 4 { (480, 360) } else { (900, 675) };
    let mut e = Engine::new()?;
    let (sw, sh, light) =
        read_hdr(&std::fs::read(format!("{}/../../test/scenes/{scene}.hdr", env!("CARGO_MANIFEST_DIR")))?)?;
    let source = Source::linear(&e.gpu, sw, sh, &light)?;
    let rows = edits.len().div_ceil(columns);
    let line = w * columns * 3;
    let mut sheet = vec![0u8; line * h * rows];
    for (i, edit) in edits.iter().enumerate() {
        let r = Recipe::read(&format!(r#"{{"version":3,"camera":"none","strength":0,"seed":4,"edit":{edit}}}"#))?;
        let shot =
            Shot { negative: Negative::new(View::WHOLE, (sw as f32, sh as f32)), ..Shot::new(w as u32, h as u32, 4) };
        let look = Look::of(&e.gpu, &r);
        let p = e.develop(&source, &look, &shot)?;
        for y in 0..h {
            for x in 0..w {
                let c = p.at(x as u32, y as u32).map(|v| (v * 255.0) as u8);
                let to = (i / columns * h + y) * line + (i % columns * w + x) * 3;
                sheet[to..to + 3].copy_from_slice(&c);
            }
        }
    }
    let mut out = format!("P6\n{} {}\n255\n", w * columns, h * rows).into_bytes();
    out.extend(sheet);
    std::fs::write(args.get(1).map_or("edit.ppm", String::as_str), out)?;
    Ok(())
}
