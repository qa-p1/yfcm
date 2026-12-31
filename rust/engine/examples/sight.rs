//! Says what `sight` finds in photos: cargo run --release --example sight -p yfcm-engine -- a.jpg b.jpg
use yfcm_engine::{BLURRED, COLOURS, open_photo, sight};

fn main() {
    for path in std::env::args().skip(1) {
        let Some(o) = std::fs::read(&path).ok().and_then(|d| open_photo(&d).ok()).flatten() else {
            println!("{path}: cannot be read");
            continue;
        };
        let s = sight(&o, None);
        let mut c: Vec<_> = COLOURS.iter().zip(&s.colours).filter(|c| *c.1 > 0.08).collect();
        c.sort_by(|a, b| b.1.total_cmp(a.1));
        let c: Vec<_> = c.iter().map(|(n, v)| format!("{n} {:.0}%", *v * 100.0)).collect();
        println!(
            "{path}: edge {:.1}{} light {:.2} spread {:.2} chroma {:.3} sky {:.2}  {}",
            s.edge,
            if s.edge > BLURRED { " BLURRED" } else { "" },
            s.light,
            s.spread,
            s.chroma,
            s.sky,
            c.join(", ")
        );
    }
}
