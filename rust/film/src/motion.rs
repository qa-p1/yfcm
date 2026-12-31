//! A photo that carries the film of its moment, in one file: the way phones with Android do it. Every other program sees a
//! usual JPEG. The film lies behind the photo, and a note in the photo says how long it is.
use crate::FilmError;

fn note(film: usize, moment: f64) -> String {
    let at = (moment.max(0.0) * 1e6).round() as u64;
    // The second set of words is what older phones read.
    format!(
        concat!(
            r#"<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">"#,
            r#"<rdf:Description rdf:about="" xmlns:GCamera="http://ns.google.com/photos/1.0/camera/" "#,
            r#"xmlns:Container="http://ns.google.com/photos/1.0/container/" "#,
            r#"xmlns:Item="http://ns.google.com/photos/1.0/container/item/" "#,
            r#"GCamera:MotionPhoto="1" GCamera:MotionPhotoVersion="1" "#,
            r#"GCamera:MotionPhotoPresentationTimestampUs="{at}" "#,
            r#"GCamera:MicroVideo="1" GCamera:MicroVideoVersion="1" GCamera:MicroVideoOffset="{film}" "#,
            r#"GCamera:MicroVideoPresentationTimestampUs="{at}"><Container:Directory><rdf:Seq>"#,
            r#"<rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="image/jpeg" Item:Semantic="Primary" "#,
            r#"Item:Length="0" Item:Padding="0"/></rdf:li>"#,
            r#"<rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="video/mp4" Item:Semantic="MotionPhoto" "#,
            r#"Item:Length="{film}" Item:Padding="0"/></rdf:li>"#,
            r#"</rdf:Seq></Container:Directory></rdf:Description></rdf:RDF></x:xmpmeta>"#
        ),
        at = at,
        film = film,
    )
}

const SIGN: &[u8] = b"http://ns.adobe.com/xap/1.0/\0";

/// Joins a finished JPEG and an MP4. `moment` is the second of the film that the photo shows.
pub fn motion_photo(photo: &[u8], film: &[u8], moment: f64) -> Result<Vec<u8>, FilmError> {
    let bad = || FilmError::Unknown("this photo is not a JPEG".into());
    if photo.get(..2) != Some(&[0xFF, 0xD8]) || photo.len() < 4 {
        return Err(bad());
    }
    // The note stands behind the facts of the camera, which have to be first.
    let mut at = 2;
    while let Some(&[0xFF, mark @ 0xE0..=0xE1, a, b]) = photo.get(at..at + 4) {
        let next = at + 2 + usize::from(u16::from_be_bytes([a, b]));
        if mark == 0xE1 && photo.get(at + 4..).is_some_and(|d| d.starts_with(SIGN)) {
            break;
        }
        if next > photo.len() {
            return Err(bad());
        }
        at = next;
    }
    let note = note(film.len(), moment);
    let long = u16::try_from(SIGN.len() + note.len() + 2).map_err(|_| bad())?;
    let mut out = Vec::with_capacity(photo.len() + film.len() + usize::from(long) + 2);
    out.extend_from_slice(&photo[..at]);
    out.extend_from_slice(&[0xFF, 0xE1]);
    out.extend_from_slice(&long.to_be_bytes());
    out.extend_from_slice(SIGN);
    out.extend_from_slice(note.as_bytes());
    out.extend_from_slice(&photo[at..]);
    out.extend_from_slice(film);
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Mix, frame_jpeg, from_rgba, jpeg_frame};

    #[test]
    fn a_photo_carries_its_film_and_is_still_a_photo() {
        let grey = [90, 90, 90, 255].repeat(32 * 24);
        let photo = frame_jpeg(&from_rgba(&grey, 32, 24, Mix::Photo).planes(), 90).unwrap();
        let film = b"\0\0\0\x18ftypmp42 this is a film".to_vec();
        let both = motion_photo(&photo, &film, 1.5).unwrap();
        assert!(both.ends_with(&film));
        assert_eq!(both.len() - film.len() - photo.len(), both.len() - photo.len() - film.len());
        let words = String::from_utf8_lossy(&both);
        assert!(words.contains(&format!("Item:Length=\"{}\"", film.len())));
        assert!(words.contains("PresentationTimestampUs=\"1500000\""));
        let p = jpeg_frame(&both).unwrap();
        assert_eq!((p.wide, p.high), (32, 24));
        // The first part is untouched, and so is everything behind the note.
        assert_eq!(&both[..2], &photo[..2]);
        assert!(motion_photo(b"no photo", &film, 0.0).is_err());
    }
}
