//! Live photos in one file: a JPEG with its film behind it, the way that phones with Android write and read them. Every
//! other program shows the photo.
const MARK: &[u8] = b"http://ns.adobe.com/xap/1.0/\0";

/// Puts `film` behind `photo` (a JPEG). `still` is the moment of the film that the photo shows, in seconds.
pub fn join(photo: &[u8], film: &[u8], mime: &str, still: f64) -> Result<Vec<u8>, String> {
    if !photo.starts_with(&[0xff, 0xd8]) {
        return Err("only a JPEG can be alive".into());
    }
    let us = (still.max(0.0) * 1e6) as u64;
    let long = film.len();
    let xmp = format!(
        r#"<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description rdf:about="" xmlns:Camera="http://ns.google.com/photos/1.0/camera/" xmlns:Container="http://ns.google.com/photos/1.0/container/" xmlns:Item="http://ns.google.com/photos/1.0/container/item/" Camera:MotionPhoto="1" Camera:MotionPhotoVersion="1" Camera:MotionPhotoPresentationTimestampUs="{us}"><Container:Directory><rdf:Seq><rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="image/jpeg" Item:Semantic="Primary"/></rdf:li><rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="{mime}" Item:Semantic="MotionPhoto" Item:Length="{long}"/></rdf:li></rdf:Seq></Container:Directory></rdf:Description></rdf:RDF></x:xmpmeta>"#
    );
    let size = u16::try_from(MARK.len() + xmp.len() + 2).map_err(|_| "too much is said about it")?;
    let mut out = Vec::with_capacity(photo.len() + film.len() + xmp.len() + 64);
    // The data of the camera stay first, because some programs look for them only there.
    let at = if photo.get(2..4) == Some(&[0xff, 0xe1]) || photo.get(2..4) == Some(&[0xff, 0xe0]) {
        4 + photo.get(4..6).map_or(0, |b| usize::from(u16::from_be_bytes([b[0], b[1]])))
    } else {
        2
    };
    out.extend_from_slice(photo.get(..at).ok_or("this JPEG is cut off")?);
    out.extend_from_slice(&[0xff, 0xe1]);
    out.extend_from_slice(&size.to_be_bytes());
    out.extend_from_slice(MARK);
    out.extend_from_slice(xmp.as_bytes());
    out.extend_from_slice(&photo[at..]);
    out.extend_from_slice(film);
    Ok(out)
}

/// The film behind a photo, and the moment that the photo shows. Nothing when it is only a photo.
pub fn film_of(file: &[u8]) -> Option<(&[u8], f64)> {
    let head = &file[..file.len().min(256 << 10)];
    let find = |what: &[u8]| head.windows(what.len()).position(|w| w == what).map(|i| i + what.len());
    find(MARK)?;
    let number = |after: &str| -> Option<u64> {
        let i = find(after.as_bytes())?;
        let end = head[i..].iter().position(|b| !b.is_ascii_digit())?;
        std::str::from_utf8(&head[i..i + end]).ok()?.parse().ok()
    };
    // The newer way, and the one before it.
    let long = find(b"Semantic=\"MotionPhoto\"")
        .and_then(|_| number("Item:Length=\""))
        .or_else(|| number("MicroVideoOffset=\""))?;
    let still = number("MotionPhotoPresentationTimestampUs=\"").or_else(|| number("PresentationTimestampUs=\""));
    let from = file.len().checked_sub(usize::try_from(long).ok()?)?;
    let film = file.get(from..).filter(|f| f.get(4..8) == Some(b"ftyp"))?;
    Some((film, still.unwrap_or(0) as f64 / 1e6))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_photo_with_its_film_is_still_a_photo_and_gives_the_film_back() {
        let photo = yfcm_engine::jpeg(
            &yfcm_engine::Picture { wide: 16, high: 8, pixels: yfcm_engine::Pixels::Eight(vec![90; 16 * 8 * 4]) },
            90,
            &yfcm_core::Exif { software: Some("yfcm".into()), ..Default::default() },
        )
        .unwrap();
        let film = [&[0, 0, 0, 8][..], b"ftyp", &[7; 500]].concat();
        let both = join(&photo, &film, "video/mp4", 1.25).unwrap();
        let (got, still) = film_of(&both).unwrap();
        assert_eq!((got, still), (&film[..], 1.25));
        assert_eq!(yfcm_engine::jpeg_size(&both), Some((16, 8)));
        assert_eq!(yfcm_engine::jpeg_exif(&both).unwrap().software.as_deref(), Some("yfcm"));
        assert!(film_of(&photo).is_none());
        assert!(join(b"no", &film, "video/mp4", 0.0).is_err());
    }
}
