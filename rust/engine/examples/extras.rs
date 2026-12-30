//! Every effect and every frame on one sheet, with its name under it:
//! `cargo run --example extras -p yfcm-engine -- glass|texture|stamp|frame|sticker out.ppm [scene] [words of a name]`
//! `WIDE` is the width of one picture, `COLUMNS` how many stand in a row, `LYING=0` makes them upright.
use serde_json::{Map, Value, json};
use yfcm_core::Recipe;
use yfcm_engine::{Engine, Look, Sheet, Shot, View};
#[allow(clippy::unwrap_used)]
#[path = "../tests/common/mod.rs"]
mod common;
#[path = "../tests/common/looks.rs"]
mod looks;

fn number(name: &str, usual: u32) -> u32 {
    std::env::var(name).ok().and_then(|v| v.parse().ok()).unwrap_or(usual)
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let scene = args.get(2).cloned().unwrap_or("day".into());
    let only = args.get(3..).unwrap_or_default();
    let all: Vec<_> = looks::all(&args[0])
        .into_iter()
        .filter(|(n, _)| only.is_empty() || only.iter().any(|o| n.contains(o.as_str())))
        .collect();
    let (wide, columns) = (number("WIDE", 400), number("COLUMNS", 6).min(all.len() as u32));
    let ratio = if number("LYING", 1) == 0 { 0.75 } else { 4.0 / 3.0f32 };
    let cell = (wide, if args[0] == "frame" { wide } else { (wide as f32 / ratio) as u32 });
    let mut e = Engine::new()?;
    let source = common::source(&e, &scene);
    let rows = (all.len() as u32).div_ceil(columns);
    let line = columns * cell.0 * 3;
    let mut sheet = vec![40u8; (line * rows * cell.1) as usize];
    for (i, (name, more)) in (0u32..).zip(&all) {
        let mut said = Map::new();
        said.extend(
            json!({"version": 2, "camera": "plain", "seed": number("SEED", 7) + i,
            "p": {"con": 25, "sat": 104}})
            .as_object()
            .cloned()
            .unwrap_or_default(),
        );
        said.extend(more.as_object().cloned().unwrap_or_default());
        let recipe = Recipe::read(&Value::Object(said).to_string())?;
        let look = Look::of(&e.gpu, &recipe);
        let began = std::time::Instant::now();
        let shape = more["shape"].as_f64().map_or(ratio, |v| v as f32);
        let view = View::middle((source.size.0 as f32, source.size.1 as f32), shape);
        let p = match Sheet::of(&recipe) {
            Some(s) if args[0] == "frame" || args[0] == "sticker" => {
                let s = s.load(std::path::Path::new("."));
                let shot = Shot { view, ..Shot::new(2000, (2000.0 / shape) as u32, recipe.seed) };
                e.develop_framed(&source, &look, &shot, &s, wide)?
            }
            _ => e.develop(&source, &look, &Shot { view, ..Shot::new(cell.0, cell.1, recipe.seed) })?,
        };
        println!("{i:3} {name}: {} by {} in {} ms", p.wide, p.high, began.elapsed().as_millis());
        let (dx, dy) = ((cell.0 - p.wide.min(cell.0)) / 2, (cell.1 - p.high.min(cell.1)) / 2);
        for y in 0..p.high.min(cell.1) {
            for x in 0..p.wide.min(cell.0) {
                let at = (i / columns * cell.1 + y + dy) * line + (i % columns * cell.0 + x + dx) * 3;
                let c = p.at(x, y);
                (0..3).for_each(|n| sheet[at as usize + n] = (c[n] * 255.0).round() as u8);
            }
        }
    }
    let mut out = format!("P6 {} {} 255\n", columns * cell.0, rows * cell.1).into_bytes();
    out.extend(sheet);
    std::fs::write(&args[1], out)?;
    Ok(())
}
