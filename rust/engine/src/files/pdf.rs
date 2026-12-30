//! Paper for a printer: pages of exact size with photos and cutting lines. The photos go in as the JPEG files they are.
use crate::EngineError;

/// A photo on a sheet. All in millimetres from the upper left corner.
#[derive(Clone, Debug, PartialEq)]
pub struct Printed<'a> {
    /// A JPEG with its size in pixels.
    pub jpeg: &'a [u8],
    pub size: (u32, u32),
    /// Left, top, wide, high of the place. What hangs over is cut away.
    pub at: [f32; 4],
    /// The photo fills its place. Else all of it is seen, with paper beside it.
    pub fill: bool,
    /// Turned by a quarter, so that a lying photo fits an upright place.
    pub turned: bool,
}

/// One sheet of paper.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Paper<'a> {
    pub wide: f32,
    pub high: f32,
    pub photos: Vec<Printed<'a>>,
    /// Thin lines to cut along: from x, y to x, y.
    pub cuts: Vec<[f32; 4]>,
}

const POINT: f32 = 72.0 / 25.4;

/// The number of colours in a JPEG: 1 or 3 parts.
fn parts(jpeg: &[u8]) -> Option<u8> {
    let mut i = 2;
    while i + 9 < jpeg.len() {
        if jpeg[i] != 0xFF {
            return None;
        }
        let kind = jpeg[i + 1];
        if (0xC0..=0xCF).contains(&kind) && !matches!(kind, 0xC4 | 0xC8 | 0xCC) {
            return Some(jpeg[i + 9]);
        }
        i += 2 + usize::from(jpeg[i + 2]) * 256 + usize::from(jpeg[i + 3]);
    }
    None
}

/// Writes sheets into one PDF.
pub fn pdf(sheets: &[Paper<'_>], title: &str) -> Result<Vec<u8>, EngineError> {
    let wrong = |s: &str| EngineError::Size(s.to_owned());
    if sheets.is_empty() {
        return Err(wrong("nothing to print"));
    }
    let mut out: Vec<u8> = b"%PDF-1.4\n%\xE2\xE3\xCF\xD3\n".to_vec();
    let mut places: Vec<usize> = Vec::new();
    let mut add = |out: &mut Vec<u8>, head: String, stream: Option<&[u8]>| {
        places.push(out.len());
        out.extend(format!("{} 0 obj\n{head}\n", places.len()).as_bytes());
        if let Some(s) = stream {
            out.extend(b"stream\n");
            out.extend(s);
            out.extend(b"\nendstream\n");
        }
        out.extend(b"endobj\n");
    };
    // 1 is the book, 2 the list of its pages, then for each page: itself, what is on it, its photos.
    let mut number = 3;
    let mut pages = Vec::new();
    for s in sheets {
        pages.push(number);
        number += 2 + s.photos.len();
    }
    add(&mut out, "<< /Type /Catalog /Pages 2 0 R >>".into(), None);
    let kids: Vec<String> = pages.iter().map(|p| format!("{p} 0 R")).collect();
    add(&mut out, format!("<< /Type /Pages /Kids [{}] /Count {} >>", kids.join(" "), pages.len()), None);
    for (s, page) in sheets.iter().zip(&pages) {
        if !(s.wide > 0.0 && s.high > 0.0 && s.wide < 5000.0 && s.high < 5000.0) {
            return Err(wrong("this paper has no size"));
        }
        let (w, h) = (s.wide * POINT, s.high * POINT);
        let names: Vec<String> = (0..s.photos.len()).map(|i| format!("/P{i} {} 0 R", page + 2 + i)).collect();
        add(
            &mut out,
            format!(
                "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {w:.3} {h:.3}] /Resources << /XObject << {} >> >> \
                 /Contents {} 0 R >>",
                names.join(" "),
                page + 1
            ),
            None,
        );
        let mut c = String::new();
        for (i, p) in s.photos.iter().enumerate() {
            let [x, y, pw, ph] = p.at.map(|v| v * POINT);
            // PDF counts from the lower left corner.
            let y = h - y - ph;
            let own = p.size.0 as f32 / p.size.1.max(1) as f32;
            let ratio = if p.turned { 1.0 / own } else { own };
            let wider = ratio > pw / ph;
            let (iw, ih) = if wider == p.fill { (ph * ratio, ph) } else { (pw, pw / ratio) };
            let (ix, iy) = (x + (pw - iw) / 2.0, y + (ph - ih) / 2.0);
            c += &format!("q {x:.3} {y:.3} {pw:.3} {ph:.3} re W n\n");
            c += &if p.turned {
                // A quarter clockwise.
                format!("0 {:.3} {iw:.3} 0 {ix:.3} {:.3} cm", -ih, iy + ih)
            } else {
                format!("{iw:.3} 0 0 {ih:.3} {ix:.3} {iy:.3} cm")
            };
            c += &format!(" /P{i} Do Q\n");
        }
        if !s.cuts.is_empty() {
            c += "q 0.25 w 0.55 G\n";
            for [a, b, x, y] in &s.cuts {
                let [a, x] = [a, x].map(|v| v * POINT);
                let [b, y] = [b, y].map(|v| h - v * POINT);
                c += &format!("{a:.3} {b:.3} m {x:.3} {y:.3} l S\n");
            }
            c += "Q\n";
        }
        add(&mut out, format!("<< /Length {} >>", c.len()), Some(c.as_bytes()));
        for p in &s.photos {
            let space = match parts(p.jpeg) {
                Some(1) => "/DeviceGray",
                Some(3) => "/DeviceRGB",
                _ => return Err(wrong("only a JPEG can be printed")),
            };
            add(
                &mut out,
                format!(
                    "<< /Type /XObject /Subtype /Image /Width {} /Height {} /ColorSpace {space} /BitsPerComponent 8 \
                     /Filter /DCTDecode /Length {} >>",
                    p.size.0,
                    p.size.1,
                    p.jpeg.len()
                ),
                Some(p.jpeg),
            );
        }
    }
    // Words in PDF are safe as numbers of UTF-16.
    let name: String = title.encode_utf16().map(|u| format!("{u:04X}")).collect();
    add(&mut out, format!("<< /Title <FEFF{name}> /Producer (yfcm) >>"), None);
    let table = out.len();
    let n = places.len();
    out.extend(format!("xref\n0 {}\n0000000000 65535 f \n", n + 1).as_bytes());
    for p in &places {
        out.extend(format!("{p:010} 00000 n \n").as_bytes());
    }
    out.extend(
        format!("trailer\n<< /Size {} /Root 1 0 R /Info {n} 0 R >>\nstartxref\n{table}\n%%EOF\n", n + 1).as_bytes(),
    );
    Ok(out)
}
