use serde::{Deserialize, Serialize};

use crate::Exif;

/// What a person wrote into the data of a photo, in place of what the camera wrote. The original keeps its own. A word that
/// is there and empty takes the one of the camera out of the finished file.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Noted {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub artist: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub copyright: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub note: Option<String>,
    /// `2026:12:30 20:15:00`
    #[serde(skip_serializing_if = "Option::is_none")]
    pub taken: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub make: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub model: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub lens: Option<String>,
    /// Degrees north and east. An empty list takes the place out.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub place: Option<Vec<f64>>,
    /// Shutter, aperture, sensitivity and focal length are left out.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub no_light: bool,
}

impl Noted {
    /// The data of the finished file.
    pub fn on(&self, x: Exif) -> Exif {
        let word = |own: &Option<String>, was: Option<String>| match own.as_deref().map(str::trim) {
            None => was,
            Some("") => None,
            Some(s) => Some(s.to_owned()),
        };
        let (place, height) = match self.place.as_deref() {
            None => (x.place, x.height),
            // The height belonged to the other place.
            Some(&[n, e]) if n.abs() <= 90.0 && e.abs() <= 180.0 => (Some([n, e]), None),
            Some(_) => (None, None),
        };
        let light = !self.no_light;
        Exif {
            artist: word(&self.artist, x.artist),
            copyright: word(&self.copyright, x.copyright),
            note: word(&self.note, x.note),
            taken: word(&self.taken, x.taken),
            make: word(&self.make, x.make),
            model: word(&self.model, x.model),
            lens: word(&self.lens, x.lens),
            place,
            height,
            shutter: x.shutter.filter(|_| light),
            aperture: x.aperture.filter(|_| light),
            iso: x.iso.filter(|_| light),
            focal: x.focal.filter(|_| light),
            focal35: x.focal35.filter(|_| light),
            ..x
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn words_of_a_person_take_the_place_of_the_camera() {
        let was = Exif {
            model: Some("a phone".into()),
            artist: Some("somebody".into()),
            iso: Some(100),
            place: Some([1.0, 2.0]),
            height: Some(5.0),
            ..Exif::default()
        };
        let n: Noted = serde_json::from_str(r#"{"copyright":" me ","model":"","place":[22.7,75.9]}"#).unwrap();
        let now = n.on(was.clone());
        assert_eq!((now.copyright.as_deref(), now.model, now.artist.as_deref()), (Some("me"), None, Some("somebody")));
        assert_eq!((now.place, now.height, now.iso), (Some([22.7, 75.9]), None, Some(100)));
        let n: Noted = serde_json::from_str(r#"{"place":[],"no_light":true}"#).unwrap();
        let now = n.on(was.clone());
        assert_eq!((now.place, now.iso, now.artist), (None, None, Some("somebody".into())));
        assert_eq!(Noted::default().on(was.clone()), was);
    }
}
