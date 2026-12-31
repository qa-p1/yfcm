//! Writes a small film, for a look with other programs: `cargo run -p yfcm-film --example film -- out.mov 1920 1080 5`
use yfcm_film::{FilmWriter, Jpegs, Mix, Sound, Spec, from_rgba};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut words = std::env::args().skip(1);
    let path = words.next().unwrap_or_else(|| "film.mov".into());
    let mut n = |usual: u32| words.next().and_then(|w| w.parse().ok()).unwrap_or(usual);
    let (wide, high, seconds) = (n(1920), n(1080), n(5));
    let spec = Spec {
        wide,
        high,
        fps: 24.0,
        sound: Some(Sound { rate: 48_000, channels: 1 }),
        taken: "2026-12-30T20:15:00+05:30".into(),
        place: Some((22.7196, 75.8577)),
        camera: "cine 16".into(),
        timecode: Some(24 * 3600 * 9),
        ..Spec::default()
    };
    let began = std::time::Instant::now();
    let mut film = Box::new(Jpegs::new(path.as_ref(), &spec)?);
    for i in 0..seconds * 24 {
        let rgba: Vec<u8> = (0..wide * high)
            .flat_map(|p| [(p % wide * 255 / wide) as u8, (p / wide * 255 / high) as u8, (i * 5) as u8, 255])
            .collect();
        film.frame(&from_rgba(&rgba, wide, high, Mix::Photo).planes(), f64::from(i) / 24.0)?;
        film.sound(&(0..2000).map(|s| ((i * 2000 + s) as f32 * 0.0576).sin() * 0.3).collect::<Vec<_>>())?;
    }
    let done = film.end()?;
    println!("{done:?} in {:.2} s", began.elapsed().as_secs_f32());
    Ok(())
}
