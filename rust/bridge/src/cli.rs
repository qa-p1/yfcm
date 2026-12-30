//! `yfcm develop in.dng --camera ruby --out out.jpg`: the darkroom without a window. The packages of all three systems bring it
//! as `yfcm`. It uses the same engine, the same recipes and the same naming as batches in the app.
use std::{
    fmt::Write as _,
    fs,
    path::{Path, PathBuf},
};

use yfcm_core::{Camera, Recipe, cameras};

use crate::{
    api::photo::{Develop, develop},
    batch::{self, NameParts},
};

const CAMERAS: &str = include_str!("../../../assets/cameras.jsonl");

/// All went well, some photos did not, or the words made no sense.
const FINE: i32 = 0;
const SOME: i32 = 1;
const WORDS: i32 = 2;

const HELP: &str = "\
yfcm develops photos with one of 88 cameras. Everything happens on this computer.

  yfcm develop PHOTO... --camera ruby      makes finished photos, folders work too
  yfcm cameras                             lists the cameras
  yfcm help                                this page
  yfcm version                             the version
  yfcm                                     opens the window, also with photos after it

For develop:
  -c, --camera NAME     a camera, some with commas (ruby,neon), or all
  -r, --recipe FILE     a recipe.json instead of a camera, as it lies beside each shot
  -o, --out PATH        a file for one photo, a folder for many. Without it: beside the original
  -s, --strength 0-100  how much of the look, 100 at first
      --size N          the longest side in pixels, at first as large as the original
  -q, --quality 1-100   of the JPEG, 95 at first
      --seed N          grain, dust and leaks are thrown with this number, and stay the same with it
      --name PATTERN    how files are called, at first \"{name}-{camera}\".
                        {name} {camera} {number} {date} {time} are filled in
      --shape SHAPE     camera (at first), photo, or a shape like 3:2
      --plain           without the date, paper and glass of the camera
      --deep            also what lies in folders inside of a folder
      --replace         writes over finished photos that are there. Originals are never touched
      --quiet           says only what went wrong

yfcm answers 0 when all went well, 1 when a photo could not be made, 2 when it did not understand.
";

#[derive(Clone, Debug, PartialEq)]
enum Shape {
    Camera,
    Photo,
    Own(f32),
}

#[derive(Clone, Debug, PartialEq)]
struct Asked {
    photos: Vec<PathBuf>,
    cameras: Vec<String>,
    recipe: Option<PathBuf>,
    out: Option<PathBuf>,
    strength: f32,
    size: u32,
    quality: u8,
    seed: Option<u32>,
    name: String,
    shape: Shape,
    plain: bool,
    deep: bool,
    replace: bool,
    quiet: bool,
}
impl Default for Asked {
    fn default() -> Self {
        Self {
            photos: Vec::new(),
            cameras: Vec::new(),
            recipe: None,
            out: None,
            strength: 1.0,
            size: 0,
            quality: 95,
            seed: None,
            name: batch::USUAL_NAME.into(),
            shape: Shape::Camera,
            plain: false,
            deep: false,
            replace: false,
            quiet: false,
        }
    }
}

impl Asked {
    fn read(words: &[String]) -> Result<Self, String> {
        let mut a = Self::default();
        let mut words = words.iter();
        let mut only_photos = false;
        while let Some(w) = words.next() {
            if only_photos || !w.starts_with('-') || w == "-" {
                a.photos.push(w.into());
                continue;
            }
            // Both --size 2000 and --size=2000.
            let (word, joined) = match w.split_once('=') {
                Some((word, v)) if w.starts_with("--") => (word, Some(v.to_owned())),
                _ => (w.as_str(), None),
            };
            let mut value = || {
                (joined.clone().or_else(|| words.next().cloned()))
                    .ok_or_else(|| format!("{word} needs a value after it."))
            };
            fn number<T: std::str::FromStr + PartialOrd>(word: &str, v: &str, from: T, to: T) -> Result<T, String> {
                (v.parse().ok().filter(|n| *n >= from && *n <= to)).ok_or_else(|| format!("{word} {v} does not work."))
            }
            match word {
                "--" => only_photos = true,
                "-c" | "--camera" | "--cameras" => {
                    a.cameras.extend(value()?.split(',').map(|c| c.trim().to_lowercase()).filter(|c| !c.is_empty()));
                }
                "-r" | "--recipe" => a.recipe = Some(value()?.into()),
                "-o" | "--out" => a.out = Some(value()?.into()),
                "-s" | "--strength" => a.strength = number(word, &value()?, 0.0, 100.0)? / 100.0,
                "--size" => a.size = number(word, &value()?, 16, 65_500)?,
                "-q" | "--quality" => a.quality = number(word, &value()?, 1, 100)?,
                "--seed" => a.seed = Some(number(word, &value()?, 0, u32::MAX)?),
                "--name" => a.name = value()?,
                "--shape" => {
                    let v = value()?;
                    a.shape = match v.as_str() {
                        "camera" => Shape::Camera,
                        "photo" => Shape::Photo,
                        _ => {
                            let (w, h) = v.split_once(':').unwrap_or((&v, "1"));
                            let shape = number::<f32>(word, w, 0.01, 1e4)? / number::<f32>(word, h, 0.01, 1e4)?;
                            Shape::Own(shape.clamp(0.1, 10.0))
                        }
                    };
                }
                "--plain" => a.plain = true,
                "--deep" => a.deep = true,
                "--replace" => a.replace = true,
                "--quiet" => a.quiet = true,
                _ => return Err(format!("{word} is not known here.")),
            }
        }
        if a.photos.is_empty() {
            return Err("Which photo? Name one, or a folder.".into());
        }
        if a.cameras.is_empty() == a.recipe.is_none() {
            return Err(if a.recipe.is_some() {
                "A camera or a recipe, not both.".into()
            } else {
                "Which camera? For example --camera ruby. `yfcm cameras` lists them.".into()
            });
        }
        Ok(a)
    }
}

/// A look with the name that goes into the name of a file.
enum With {
    Camera(Box<Camera>),
    Recipe(Box<Recipe>, String),
}

fn looks(a: &Asked) -> Result<Vec<With>, String> {
    if let Some(path) = &a.recipe {
        let text = fs::read_to_string(path).map_err(|e| format!("{} cannot be read: {e}", path.display()))?;
        let r = Recipe::read(&text).map_err(|e| format!("{}: {e}", path.display()))?;
        let name = r.camera.clone();
        return Ok(vec![With::Recipe(Box::new(r), name)]);
    }
    let all = cameras(CAMERAS)?;
    if a.cameras.iter().any(|c| c == "all") {
        return Ok(all.into_iter().map(|c| With::Camera(Box::new(c))).collect());
    }
    (a.cameras.iter())
        .map(|id| match all.iter().find(|c| &c.id == id || c.name.to_lowercase() == *id) {
            Some(c) => Ok(With::Camera(Box::new(c.clone()))),
            None => {
                let near: Vec<&str> = all
                    .iter()
                    .filter(|c| c.id.starts_with(id.get(..2).unwrap_or(id)))
                    .map(|c| c.id.as_str())
                    .take(5)
                    .collect();
                let hint = if near.is_empty() { String::new() } else { format!(" Do you mean {}?", near.join(", ")) };
                Err(format!("There is no camera called {id}.{hint} `yfcm cameras` lists them."))
            }
        })
        .collect()
}

/// Where words go. Tests listen to them.
struct Say<'a> {
    out: &'a mut dyn std::io::Write,
    err: &'a mut dyn std::io::Write,
}
impl Say<'_> {
    // A closed pipe is no reason to stop.
    fn out(&mut self, s: &str) {
        let _ = self.out.write_all(s.as_bytes()).and_then(|()| self.out.flush());
    }
    fn err(&mut self, s: &str) {
        let _ = writeln!(self.err, "{s}");
    }
}

fn run_develop(words: &[String], say: &mut Say<'_>) -> i32 {
    let (a, looks) = match Asked::read(words).and_then(|a| looks(&a).map(|l| (a, l))) {
        Ok(v) => v,
        Err(e) => {
            say.err(&e);
            return WORDS;
        }
    };
    let mut wrong = 0;
    let (mut photos, mut folder) = (Vec::new(), false);
    for p in &a.photos {
        if p.is_dir() {
            folder = true;
            match batch::photos_in(p, a.deep) {
                Ok(found) if found.is_empty() => {
                    say.err(&format!("{}: no photos in it.", p.display()));
                    wrong += 1;
                }
                Ok(found) => photos.extend(found),
                Err(e) => {
                    say.err(&format!("{}: {e}", p.display()));
                    wrong += 1;
                }
            }
        } else if p.is_file() {
            photos.push(p.clone());
        } else {
            say.err(&format!("{}: there is no such file.", p.display()));
            wrong += 1;
        }
    }
    let many = folder || photos.len() * looks.len() > 1;
    // One photo with a name that ends like a photo is a file, all else is a folder.
    let file = a.out.as_ref().filter(|o| !o.is_dir() && batch::is_jpeg(o));
    if let (Some(f), true) = (file, many) {
        say.err(&format!("{} is one file, and there are more photos. Name a folder.", f.display()));
        return WORDS;
    }
    if let Some(o) = a.out.as_ref().filter(|o| !many && file.is_none() && !o.is_dir() && o.extension().is_some()) {
        say.err(&format!("{}: yfcm writes JPEG. Let the name end with .jpg.", o.display()));
        return WORDS;
    }
    let all = photos.len() * looks.len();
    let mut n = 0;
    for photo in &photos {
        for look in &looks {
            n += 1;
            match one(&a, photo, look, n, file.map(PathBuf::as_path)) {
                Ok((to, made)) if !a.quiet => {
                    let count = if all > 1 { format!("{n} of {all}  ") } else { String::new() };
                    say.out(&format!("{count}{}  {} x {}\n", to.display(), made.0, made.1));
                }
                Ok(_) => {}
                Err(e) => {
                    say.err(&format!("{}: {e}", photo.display()));
                    wrong += 1;
                }
            }
        }
    }
    if wrong > 0 { SOME } else { FINE }
}

fn one(
    a: &Asked,
    photo: &Path,
    look: &With,
    number: usize,
    file: Option<&Path>,
) -> Result<(PathBuf, (u32, u32)), String> {
    let seen = batch::look_at(photo)?;
    let lying = seen.wide >= seen.high;
    let seed = a.seed.unwrap_or_else(|| batch::seed_of(photo));
    let (mut recipe, name, usual) = match look {
        With::Camera(c) if a.plain => (Recipe::of(c, seed), c.id.as_str(), c.shape_for(lying)),
        With::Camera(c) => (Recipe::usual(c, seed, Some(&seen.taken)), c.id.as_str(), c.shape_for(lying)),
        With::Recipe(r, name) => {
            let mut r = (**r).clone();
            r.seed = a.seed.unwrap_or(r.seed);
            if a.plain {
                (r.stamp, r.frame, r.glass) = (None, None, None);
            }
            (r, name.as_str(), None)
        }
    };
    recipe.strength *= a.strength;
    let shape = match a.shape {
        Shape::Camera => usual.unwrap_or(0.0),
        Shape::Photo => 0.0,
        Shape::Own(s) if lying == (s >= 1.0) => s,
        Shape::Own(s) => 1.0 / s,
    };
    let to = match file {
        Some(f) => f.to_path_buf(),
        None => {
            let folder = a.out.clone().unwrap_or_else(|| photo.parent().unwrap_or(Path::new("")).to_path_buf());
            let parts = NameParts::of(photo, name, number as u32, &seen.taken);
            folder.join(batch::name(&a.name, &parts) + ".jpg")
        }
    };
    if to.exists() && fs::canonicalize(&to).ok() == fs::canonicalize(photo).ok() {
        return Err("this would write over the original. Give it another name.".into());
    }
    let to = if a.replace { to } else { batch::free(&to) };
    if let Some(folder) = to.parent().filter(|f| !f.as_os_str().is_empty()) {
        fs::create_dir_all(folder).map_err(|e| format!("{} cannot be made: {e}", folder.display()))?;
    }
    let d = Develop {
        from: photo.to_string_lossy().into_owned(),
        recipe: recipe.write(),
        shape,
        mirror: false,
        zoom: 1.0,
        longest: a.size,
    };
    let made = develop(d, to.to_string_lossy().into_owned(), a.quality)?;
    Ok((to, (made.wide, made.high)))
}

fn list_cameras(say: &mut Say<'_>) -> i32 {
    let all = match cameras(CAMERAS) {
        Ok(a) => a,
        Err(e) => {
            say.err(&e);
            return SOME;
        }
    };
    let mut out = String::new();
    let mut group = "";
    for c in &all {
        if c.group != group {
            let _ = writeln!(out, "{}{}", if group.is_empty() { "" } else { "\n" }, c.group);
            group = &c.group;
        }
        let _ = writeln!(out, "  {:<10} {}  {}", c.id, c.year, c.note);
    }
    say.out(&out);
    FINE
}

/// Does what the words say. `None` when they are not for the command line, and the window should open.
fn run(words: &[String], say: &mut Say<'_>) -> Option<i32> {
    Some(match words.first()?.as_str() {
        "develop" if words[1..].iter().any(|w| w == "-h" || w == "--help") => {
            say.out(HELP);
            FINE
        }
        "develop" => run_develop(&words[1..], say),
        "cameras" => list_cameras(say),
        "help" | "-h" | "--help" => {
            say.out(HELP);
            FINE
        }
        "version" | "-V" | "--version" => {
            say.out(concat!("yfcm ", env!("CARGO_PKG_VERSION"), "\n"));
            FINE
        }
        _ => return None,
    })
}

/// The same for a program: `words` without its own name.
pub fn main(words: &[String]) -> Option<i32> {
    run(words, &mut Say { out: &mut std::io::stdout(), err: &mut std::io::stderr() })
}

/// # Safety
/// `words` must point to `count` texts that end with a zero.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_cli(count: i32, words: *const *const std::ffi::c_char) -> i32 {
    if words.is_null() || count < 2 {
        return -1;
    }
    let words: Vec<String> = (1..count as usize)
        .map(|i| {
            // SAFETY: the caller gives that many texts.
            let w = unsafe { std::ffi::CStr::from_ptr(*words.add(i)) };
            w.to_string_lossy().into_owned()
        })
        .collect();
    std::panic::catch_unwind(|| main(&words)).unwrap_or(Some(SOME)).unwrap_or(-1)
}

#[cfg(test)]
mod tests {
    use super::*;
    use yfcm_core::Exif;
    use yfcm_engine::{Picture, Pixels, jpeg, open_photo};

    fn words(s: &str) -> Vec<String> {
        s.split_whitespace().map(str::to_owned).collect()
    }
    fn said(s: &[String]) -> (Option<i32>, String, String) {
        let (mut out, mut err) = (Vec::new(), Vec::new());
        let code = run(s, &mut Say { out: &mut out, err: &mut err });
        (code, String::from_utf8(out).unwrap(), String::from_utf8(err).unwrap())
    }

    #[test]
    fn words_are_understood() {
        let a = Asked::read(&words(
            "a.jpg b.dng -c Ruby,neon --out=o -s 40 --size 2000 -q 80 --seed 7 --shape 3:2 --plain",
        ))
        .unwrap();
        assert_eq!(a.photos, [PathBuf::from("a.jpg"), "b.dng".into()]);
        assert_eq!(a.cameras, ["ruby", "neon"]);
        assert_eq!((a.out, a.strength, a.size, a.quality, a.seed), (Some("o".into()), 0.4, 2000, 80, Some(7)));
        assert_eq!((a.shape, a.plain, a.replace), (Shape::Own(1.5), true, false));
        assert_eq!(Asked::read(&words("-c ruby -- -strange.jpg")).unwrap().photos, [PathBuf::from("-strange.jpg")]);
    }

    #[test]
    fn what_is_not_understood_is_said_and_answers_two() {
        for (s, part) in [
            ("develop", "Which photo"),
            ("develop a.jpg", "Which camera"),
            ("develop a.jpg -c ruby -r r.json", "not both"),
            ("develop a.jpg -c rubi", "Do you mean ruby"),
            ("develop a.jpg -c ruby -q 300", "300 does not work"),
            ("develop a.jpg -c ruby --fast", "--fast is not known"),
            ("develop a.jpg -c", "needs a value"),
        ] {
            let (code, out, err) = said(&words(s));
            assert_eq!((code, out.as_str()), (Some(2), ""), "{s}");
            assert!(err.contains(part), "{s}: {err}");
        }
    }

    #[test]
    fn other_words_open_the_window() {
        for s in ["", "photo.jpg", "/home/me/develop"] {
            assert_eq!(said(&words(s)).0, None, "{s}");
        }
        assert_eq!(said(&words("version")), (Some(0), format!("yfcm {}\n", env!("CARGO_PKG_VERSION")), String::new()));
        assert!(said(&words("develop --help")).1.contains("--strength"));
        let (code, out, _) = said(&words("cameras"));
        assert_eq!((code, out.lines().filter(|l| l.starts_with("  ")).count()), (Some(0), 88));
    }

    #[test]
    fn a_folder_of_photos_goes_through_and_a_broken_one_is_told() {
        let home = std::env::temp_dir().join(format!("yfcm-cli-{}", std::process::id()));
        let _ = fs::remove_dir_all(&home);
        fs::create_dir_all(home.join("in/deeper")).unwrap();
        let p = Picture { wide: 90, high: 60, pixels: Pixels::Eight([90, 140, 200, 255].repeat(90 * 60)) };
        let exif = Exif { taken: Some("2026:12:30 20:15:00".into()), orientation: Some(6), ..Exif::default() };
        let photo = jpeg(&p, 95, &exif).unwrap();
        for name in ["one.jpg", "two.JPG", "deeper/three.jpg"] {
            fs::write(home.join("in").join(name), &photo).unwrap();
        }
        fs::write(home.join("in/broken.jpg"), &photo[..200]).unwrap();
        fs::write(home.join("in/letter.txt"), "hello").unwrap();
        let path = |s: &str| home.join(s).to_string_lossy().into_owned();
        let go = |more: &[&str]| {
            let mut w = words("develop");
            w.push(path("in"));
            w.extend(["--out".into(), path("out"), "--size".into(), "48".into()]);
            w.extend(more.iter().map(|s| (*s).to_owned()));
            said(&w)
        };
        let (code, out, err) = go(&["-c", "ink", "--name", "{date} {name} {number}", "--plain", "--shape", "photo"]);
        assert_eq!(code, Some(1), "{err}");
        assert_eq!((out.lines().count(), err.lines().count()), (2, 1), "{out}{err}");
        assert!(err.contains("broken.jpg"));
        let made = open_photo(&fs::read(home.join("out/2026-12-30 one 2.jpg")).unwrap()).unwrap().unwrap();
        assert_eq!((made.wide, made.high), (32, 48), "it stands upright");
        assert_eq!(made.exif.taken, exif.taken);

        // The same once more does not touch what is there.
        let (_, out, _) = go(&["-c", "ink", "--name", "{date} {name} {number}", "--plain", "--shape", "photo"]);
        assert!(out.contains("one 2-2.jpg"), "{out}");

        // Onto itself is refused.
        let mut w = words("develop -c ink --replace");
        w.extend([path("in/one.jpg"), "--out".into(), path("in/one.jpg")]);
        let (code, _, err) = said(&w);
        assert!(code == Some(1) && err.contains("over the original"), "{err}");
        assert_eq!(fs::read(home.join("in/one.jpg")).unwrap(), photo);
        fs::remove_dir_all(&home).unwrap();
    }
}
