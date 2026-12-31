//! Cameras that people make: packed into a few bytes for a file, a link or a QR code, and read again.
use std::fmt;

use serde_json::{Map, Value, json};

use crate::look::{Look, Part};

/// Links begin with this. Nothing on the network has this name; an app that knows it opens yfcm.
pub const LINK: &str = "yfcm:look/";
const SIGN: [u8; 3] = *b"yf1";
/// What an own camera may have. Anything else stays at home: ids, dates, and names of files.
const SAID: [&str; 12] =
    ["name", "note", "body", "p", "strength", "flash", "stamp", "glass", "texture", "frame", "edit", "aspect"];

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OwnError {
    /// Not one of ours.
    Strange,
    /// One of ours, but damaged or from a later yfcm.
    Broken,
    /// Its colours are in a table, which is too large for a code.
    Large,
}
impl fmt::Display for OwnError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::Strange => "this is not a camera of yfcm",
            Self::Broken => "this camera is damaged, or a newer yfcm made it",
            Self::Large => "a camera with a colour table is too large for a code",
        })
    }
}
impl std::error::Error for OwnError {}

/// Points of the line of brightness that travel. The line is smooth, so the ones between come back.
const KNOTS: usize = 25;

fn look_bytes(l: &Look) -> Vec<u8> {
    let last = (l.tone.len() - 1) as f32;
    let mut out = Vec::with_capacity(KNOTS * 2 + 36);
    for i in 0..KNOTS {
        let at = i as f32 / (KNOTS - 1) as f32 * last;
        let low = (at as usize).min(l.tone.len() - 2);
        let v = l.tone[low] + (l.tone[low + 1] - l.tone[low]) * (at - low as f32);
        out.extend(((v.clamp(0.0, 1.0) * 65_535.0) as u16).to_le_bytes());
    }
    for p in &l.parts {
        for v in p.m.iter().flatten() {
            out.extend(((v.clamp(-3.9, 3.9) * 8192.0) as i16).to_le_bytes());
        }
        for v in p.d {
            out.extend(((v.clamp(-0.49, 0.49) * 65_536.0) as i16).to_le_bytes());
        }
    }
    out
}

fn look_of(b: &[u8]) -> Option<Look> {
    if b.len() != KNOTS * 2 + 36 {
        return None;
    }
    let two: Vec<[u8; 2]> = b.as_chunks::<2>().0.to_vec();
    let knots: Vec<[f32; 2]> =
        (0..KNOTS).map(|i| [i as f32 / (KNOTS - 1) as f32, f32::from(u16::from_le_bytes(two[i])) / 65_535.0]).collect();
    let n = |i: usize, k: f32| f32::from(i16::from_le_bytes(two[KNOTS + i])) / k;
    let part = |i: usize| Part {
        m: [[n(i, 8192.0), n(i + 1, 8192.0)], [n(i + 2, 8192.0), n(i + 3, 8192.0)]],
        d: [n(i + 4, 65_536.0), n(i + 5, 65_536.0)],
    };
    Some(Look { tone: crate::parts::edit::bent(&knots, 49), parts: [part(0), part(6), part(12)] })
}

/// Numbers with more places than anybody sees only make a code larger.
fn shorter(v: &mut Value) {
    match v {
        Value::Number(n) if n.is_f64() => {
            let short = (n.as_f64().unwrap_or(0.0) * 1000.0).round() / 1000.0;
            *v = if short.fract() == 0.0 { json!(short as i64) } else { json!(short) };
        }
        Value::Array(a) => a.iter_mut().for_each(shorter),
        Value::Object(o) => o.iter_mut().for_each(|(_, v)| shorter(v)),
        _ => {}
    }
}

/// No number of a camera is larger than a sensor is wide.
fn small(v: &Value) -> bool {
    match v {
        Value::Array(a) => a.iter().all(small),
        v => v.as_f64().is_some_and(|n| n.abs() <= 10_000.0),
    }
}

/// Takes out what belongs to one shot or to one device.
fn cleaned(o: &Map<String, Value>) -> Map<String, Value> {
    let mut out: Map<String, Value> = SAID.iter().filter_map(|k| Some(((*k).to_owned(), o.get(*k)?.clone()))).collect();
    if let Some(e) = out.get_mut("edit").and_then(Value::as_object_mut) {
        for k in ["local", "crop", "heal", "lamp"] {
            e.remove(k);
        }
    }
    if let Some(f) = out.get_mut("frame").and_then(Value::as_object_mut) {
        for k in ["file", "others", "strokes", "words", "stickers"] {
            f.remove(k);
        }
    }
    out.iter_mut().for_each(|(_, v)| shorter(v));
    out
}

/// An own camera, as JSON, in a few bytes.
pub fn pack(json: &str) -> Result<Vec<u8>, OwnError> {
    let v: Value = serde_json::from_str(json).map_err(|_| OwnError::Strange)?;
    let o = v.as_object().ok_or(OwnError::Strange)?;
    if o.contains_key("table") {
        return Err(OwnError::Large);
    }
    let look: Option<Look> = o.get("look").and_then(|l| serde_json::from_value(l.clone()).ok());
    let look = look.filter(|l| l.tone.len() > 1).map(|l| look_bytes(&l)).unwrap_or_default();
    let words = Value::Object(cleaned(o)).to_string();
    let mut raw = vec![look.len() as u8];
    raw.extend(&look);
    raw.extend(words.as_bytes());
    Ok([&SIGN[..], &miniz_oxide::deflate::compress_to_vec(&raw, 9)].concat())
}

pub fn unpack(data: &[u8]) -> Result<String, OwnError> {
    let packed = data.strip_prefix(&SIGN).ok_or(OwnError::Strange)?;
    let raw = miniz_oxide::inflate::decompress_to_vec_with_limit(packed, 1 << 20).map_err(|_| OwnError::Broken)?;
    let (long, rest) = raw.split_first().ok_or(OwnError::Broken)?;
    let (look, words) = rest.split_at_checked(*long as usize).ok_or(OwnError::Broken)?;
    let v: Value = serde_json::from_slice(words).map_err(|_| OwnError::Broken)?;
    // Whoever made it, nothing comes in that has no place in a camera.
    let mut o = cleaned(v.as_object().ok_or(OwnError::Broken)?);
    // Numbers that no camera has would break each photo that is taken with it.
    if let Some(p) = o.get("p") {
        let said = p.as_object().ok_or(OwnError::Broken)?;
        let read: crate::Params = serde_json::from_value(p.clone()).map_err(|_| OwnError::Broken)?;
        let sane = serde_json::to_value(&read).map_err(|_| OwnError::Broken)?;
        if !sane.as_object().is_some_and(|p| p.values().all(small)) {
            return Err(OwnError::Broken);
        }
        let known = said.iter().filter(|(k, _)| sane.get(k.as_str()).is_some());
        let kept = known.map(|(k, v)| (k.clone(), v.clone())).collect();
        o.insert("p".into(), Value::Object(kept));
    }
    if o.get("strength").is_some_and(|s| !s.is_number()) {
        o.remove("strength");
    }
    if !look.is_empty() {
        let look = look_of(look).ok_or(OwnError::Broken)?;
        o.insert("look".into(), serde_json::to_value(look).map_err(|_| OwnError::Broken)?);
    }
    Ok(Value::Object(o).to_string())
}

const LETTERS: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

pub fn link(data: &[u8]) -> String {
    let mut out = String::from(LINK);
    for c in data.chunks(3) {
        let n = c.iter().fold(0u32, |v, b| v << 8 | u32::from(*b)) << (8 * (3 - c.len()));
        for i in 0..=c.len() {
            out.push(LETTERS[(n >> (18 - 6 * i) & 63) as usize] as char);
        }
    }
    out
}

/// The bytes of the first link in a text, wherever it stands.
pub fn read_link(text: &str) -> Option<Vec<u8>> {
    // Links of other kinds are written with two strokes, and so may be ours when a person or an app put it right.
    let from = [LINK, "yfcm://look/"].iter().find_map(|l| text.find(l).map(|at| at + l.len()))?;
    let six: Vec<u32> =
        text[from..].bytes().map_while(|b| LETTERS.iter().position(|l| *l == b)).map(|v| v as u32).collect();
    let mut out = Vec::with_capacity(six.len() * 3 / 4);
    for c in six.chunks(4) {
        let n = c.iter().fold(0, |v, b| v << 6 | b) << (6 * (4 - c.len()));
        out.extend((1..c.len()).map(|i| (n >> (24 - 8 * i)) as u8));
    }
    Some(out)
}

/// A QR code: how many modules a side has, and which are dark.
pub fn code(text: &str) -> Option<(usize, Vec<bool>)> {
    let c = [qrcode::EcLevel::M, qrcode::EcLevel::L]
        .into_iter()
        .find_map(|l| qrcode::QrCode::with_error_correction_level(text.as_bytes(), l).ok())?;
    Some((c.width(), c.to_colors().iter().map(|c| *c == qrcode::Color::Dark).collect()))
}

/// The texts of all codes in a grey picture.
pub fn read_codes(wide: usize, grey: &[u8]) -> Vec<String> {
    if wide == 0 || grey.len() < wide {
        return Vec::new();
    }
    let mut p = rqrr::PreparedImage::prepare_from_greyscale(wide, grey.len() / wide, |x, y| grey[y * wide + x]);
    p.detect_grids().into_iter().filter_map(|g| g.decode().ok()).map(|(_, text)| text).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn camera() -> Value {
        let photo: Vec<_> = (0..4000)
            .map(|i| [(i % 97) as f32 / 110.0, (i % 53) as f32 / 90.0 + 0.1, (i % 31) as f32 / 60.0 + 0.2])
            .collect();
        json!({
            "id": "own-7", "made": "2026-12-30", "name": "Goa evening \u{0928}", "note": "Stolen from a beach",
            "body": ["compact", "gloss", "#C93A2B", "#222222", ""],
            "p": {"grain": 31.234567, "gs": 14.0, "vig": 22.5, "glow": 12.0}, "strength": 0.8,
            "look": serde_json::to_value(crate::look::steal(&photo)).unwrap(),
            "edit": {"light": {"shadows": 0.25}, "crop": {"wide": 0.5}},
            "frame": {"kind": "square", "words": [{"text": "mine"}]},
        })
    }

    #[test]
    fn an_own_camera_travels_in_a_code() {
        let c = camera();
        let bytes = pack(&c.to_string()).unwrap();
        assert!(bytes.len() < 520, "{}", bytes.len());
        let (side, dark) = code(&link(&bytes)).unwrap();
        assert!(side <= 97, "{side} modules are too fine for a phone");
        // Drawn with six pixels for each module and a white rim, a little grey and slanted light.
        let (k, rim) = (6, 4);
        let wide = (side + 2 * rim) * k;
        let grey: Vec<u8> = (0..wide * wide)
            .map(|i| {
                let (x, y) = (i % wide / k, i / wide / k);
                let on = x >= rim && y >= rim && x < side + rim && y < side + rim && dark[(y - rim) * side + x - rim];
                (if on { 40.0 } else { 170.0 } + (i % wide) as f32 / wide as f32 * 40.0) as u8
            })
            .collect();
        let texts = read_codes(wide, &grey);
        assert_eq!(texts.len(), 1);
        let back: Value = serde_json::from_str(&unpack(&read_link(&texts[0]).unwrap()).unwrap()).unwrap();
        assert_eq!((&back["name"], &back["body"]), (&c["name"], &c["body"]));
        assert_eq!(back["p"]["grain"], json!(31.235));
        assert_eq!(back["strength"], json!(0.8));
        assert!(back.get("id").is_none() && back["edit"].get("crop").is_none() && back["frame"].get("words").is_none());
        let look = |v: &Value| serde_json::from_value::<Look>(v["look"].clone()).unwrap();
        let (a, b) = (look(&c), look(&back));
        for i in 0..64 {
            let c = [(i % 4) as f32 / 3.0, (i / 4 % 4) as f32 / 3.0, (i / 16) as f32 / 3.0];
            assert!((0..3).all(|k| (a.at(c)[k] - b.at(c)[k]).abs() < 0.006), "{:?} {:?}", a.at(c), b.at(c));
        }
    }

    #[test]
    fn links_are_found_in_a_text() {
        for n in 0..9 {
            let data: Vec<u8> = (0..n).map(|i: u8| i.wrapping_mul(29).wrapping_add(200)).collect();
            let text = format!("Look at this: {} it is nice", link(&data));
            assert_eq!(read_link(&text), Some(data));
            assert_eq!(read_link(&text.replace("yfcm:look/", "yfcm://look/")), read_link(&text));
        }
        assert_eq!(read_link("https://example.org"), None);
    }

    #[test]
    fn a_camera_with_impossible_numbers_does_not_come_in() {
        for p in [json!({"con": "much"}), json!({"px": 1e30}), json!({"sh": [1]}), json!([1, 2])] {
            let bytes = pack(&json!({"name": "a", "p": p}).to_string()).unwrap();
            assert_eq!(unpack(&bytes), Err(OwnError::Broken), "{p}");
        }
        let bytes = pack(r#"{"name":"a","p":{"con":12.5,"of a newer one":3},"strength":"all"}"#).unwrap();
        let back: Value = serde_json::from_str(&unpack(&bytes).unwrap()).unwrap();
        assert_eq!((&back["p"], back.get("strength")), (&json!({"con": 12.5}), None));
    }

    #[test]
    fn strange_and_broken_things_are_told_apart() {
        assert_eq!(unpack(b"hello"), Err(OwnError::Strange));
        assert_eq!(unpack(b"yf1 nothing"), Err(OwnError::Broken));
        assert_eq!(pack("[]"), Err(OwnError::Strange));
        assert_eq!(pack(r#"{"name":"a","table":"tables/a.cube"}"#), Err(OwnError::Large));
        assert!(read_codes(8, &[200; 64]).is_empty() && read_codes(0, &[]).is_empty());
        assert!(code(&"x".repeat(9000)).is_none());
    }
}
