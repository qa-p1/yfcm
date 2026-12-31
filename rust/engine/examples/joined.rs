//! Joins photos the way a shot does: `cargo run --example joined -p yfcm-engine -- bracket|focus OUT.ppm ONE.jpg TWO.jpg ...`
use std::io::Write as _;

use yfcm_engine::{
    join::{Photo, bracket, focus},
    open_photo,
};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let all: Vec<String> = std::env::args().skip(1).collect();
    let [kind, out, files @ ..] = all.as_slice() else {
        return Err("bracket or focus, a file to write, photos".into());
    };
    let mut load = |i: usize| {
        let o = open_photo(&std::fs::read(files.get(i)?).ok()?).ok()??;
        Some(Photo::screen(o.wide, o.high, o.rgba))
    };
    let made = if kind == "focus" { focus(files.len(), &mut load) } else { bracket(files.len(), &mut load, &[]) };
    let p = made.ok_or("nothing could be joined")?;
    let mut f = std::fs::File::create(out)?;
    writeln!(f, "P6 {} {} 255", p.wide, p.high)?;
    f.write_all(&p.as_screen().as_chunks::<4>().0.iter().flat_map(|c| [c[0], c[1], c[2]]).collect::<Vec<u8>>())?;
    Ok(())
}
