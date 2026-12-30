//! All cameras on one sheet: `cargo run --release --example sheet -- day out.ppm [ids]`
use yfcm_core::Recipe;
use yfcm_engine::{Engine, Look, Shot};
#[allow(clippy::unwrap_used)]
#[path = "../tests/common/mod.rs"]
mod common;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let wide: u32 = std::env::var("WIDE").ok().and_then(|v| v.parse().ok()).unwrap_or(360);
    let columns: u32 = std::env::var("COLUMNS").ok().and_then(|v| v.parse().ok()).unwrap_or(8);
    let high = wide * 3 / 4;
    let cameras: Vec<_> =
        common::cameras().into_iter().filter(|c| args.len() < 3 || args[2..].contains(&c.id)).collect();
    let mut e = Engine::new()?;
    let source = common::source(&e, &args[0]);
    let rows = (cameras.len() as u32).div_ceil(columns);
    let mut sheet = vec![0u8; (columns * wide * rows * high * 3) as usize];
    for (i, camera) in (0u32..).zip(&cameras) {
        let look = Look::of(&e.gpu, &Recipe::of(camera, i));
        let p = e.develop(&source, &look, &Shot::new(wide, high, i))?;
        for y in 0..high {
            for x in 0..wide {
                let at = ((i / columns * high + y) * columns * wide + i % columns * wide + x) as usize * 3;
                let c = p.at(x, y);
                (0..3).for_each(|n| sheet[at + n] = (c[n] * 255.0).round() as u8);
            }
        }
    }
    let mut out = format!("P6 {} {} 255\n", columns * wide, rows * high).into_bytes();
    out.extend(sheet);
    std::fs::write(&args[1], out)?;
    Ok(())
}
