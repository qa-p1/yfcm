//! Films that are cut: what is in them, how they play while they are changed, and how they become files.
use std::{
    collections::HashMap,
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicU32, Ordering},
    },
};

use yfcm_core::{
    Recipe,
    cut::{Cutting, Piece},
    page::Page,
    parts::Crop,
};
use yfcm_engine::{
    Frame, Pixels,
    cutting::{Composer, Lay, Mixer, Reading},
    show,
};
use yfcm_film::{Kind, LiveMark, Spec};

use crate::{
    api::photo::{Develop, Small},
    cutting::{
        PLAIN, alive,
        export::{Cut, Export, GIF_MOST, Pack},
        leaf::Leaf,
        player::Player,
        read::{FilmFacts, FilmReader, open_film, open_sound},
        slides::{Row, SlideShow, Slides},
        stage::Stage,
    },
    film::kinds,
    rooms::{self, hold},
};

/// What a film says about itself. The size is that of the upright picture.
pub struct FilmSaid {
    pub wide: u32,
    pub high: u32,
    pub fps: f64,
    pub seconds: f64,
    pub sound: bool,
    pub codec: String,
}
impl FilmSaid {
    fn of(f: &FilmFacts) -> Self {
        let (wide, high) = if f.quarters % 2 == 1 { (f.high, f.wide) } else { (f.wide, f.high) };
        Self { wide, high, fps: f.fps, seconds: f.seconds, sound: f.sound, codec: f.codec.clone() }
    }
}

/// Films that were looked at last, still open.
static LOOKED: Mutex<Vec<(String, Arc<Mutex<FilmReader>>)>> = Mutex::new(Vec::new());

fn looked(path: &str) -> Result<Arc<Mutex<FilmReader>>, String> {
    let mut all = hold(&LOOKED);
    if let Some(i) = all.iter().position(|(p, _)| p == path) {
        let one = all.remove(i);
        all.push(one);
    } else {
        // Phones have codecs for a few films only.
        if all.len() >= 2 {
            all.remove(0);
        }
        all.push((path.to_owned(), Arc::new(Mutex::new(open_film(Path::new(path))?))));
    }
    all.last().map(|(_, r)| r.clone()).ok_or_else(|| "no film".into())
}

/// Opens a film. The error is `strange` when this device does not know its kind.
pub fn film_said(path: String) -> Result<FilmSaid, String> {
    let film = looked(&path)?;
    let film = hold(&film);
    Ok(FilmSaid::of(film.facts()))
}

/// Closes the films and shows that were only looked at.
pub fn film_rest() {
    hold(&LOOKED).clear();
    *hold(&TRAY) = None;
}

/// How far a composer for small pictures is shared.
static SMALL: Mutex<Option<Composer>> = Mutex::new(None);

/// A picture of a film for the screen, upright, `longest` pixels large, with the look of `recipe`. Without `exact` a
/// picture close by is enough and comes sooner.
pub fn film_look(path: String, recipe: Option<String>, time: f64, longest: u32, exact: bool) -> Result<Small, String> {
    let recipe = Recipe::read(recipe.as_deref().unwrap_or(PLAIN)).map_err(|e| e.to_string())?;
    let film = looked(&path)?;
    let mut film = hold(&film);
    let quarters = film.facts().quarters;
    let near = if exact { None } else { film.near(time, longest) };
    let frame = match near {
        Some(f) => Arc::new(f),
        None => film.at(time, false)?,
    };
    drop(film);
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let source = frame.source(&gpu, &mut Default::default()).map_err(|e| e.to_string())?;
    let look = yfcm_engine::Look::at_home(&gpu, &recipe, &rooms::home());
    let lay = Lay {
        source: &source,
        look: &look,
        quarters,
        mirror: false,
        crop: Default::default(),
        whole: false,
        seed: recipe.seed,
        frame: 0,
        moved: None,
    };
    let (w, h) = lay.upright();
    let k = (longest.max(8) as f32 / w.max(h)).min(1.0);
    let size = (((w * k).round() as u32).max(1), ((h * k).round() as u32).max(1));
    let mut small = hold(&SMALL);
    let c = small.get_or_insert_with(|| Composer::new(gpu));
    let t = c.draw(size, Some(&lay), None, (Default::default(), 0.0, 0)).map_err(|e| e.to_string())?;
    let mut f = Frame::default();
    c.read(&t, &mut f).map_err(|e| e.to_string())?;
    Ok(Small { wide: f.wide, high: f.high, rgba: f.rgba })
}

/// How loud a film or a file with music is, in even stretches from 0 to 1. Empty when there is nothing to hear.
pub fn sound_peaks(path: String, from: f64, to: f64, parts: u32) -> Vec<f32> {
    let Some(s) = open_sound(Path::new(&path)) else { return Vec::new() };
    Mixer::peaks(&mut Reading::new(s), from, to, parts.min(4000) as usize)
}

/// How many seconds of sound are in a file. Nothing when there is none that this device knows.
pub fn sound_seconds(path: String) -> Option<f64> {
    open_sound(Path::new(&path)).map(|s| Reading::new(s).seconds())
}

// ---- the document. Its times are worked out in one place only.

/// A piece on the line of time.
pub struct CutSpan {
    pub piece: u32,
    pub begins: f64,
    pub long: f64,
    /// How long it is seen together with the one before.
    pub lead: f64,
}
pub struct CutLine {
    pub spans: Vec<CutSpan>,
    pub long: f64,
}

fn read(doc: &str) -> Cutting {
    Cutting::read(doc).unwrap_or_default()
}

#[flutter_rust_bridge::frb(sync)]
pub fn cut_line(doc: String) -> CutLine {
    let l = read(&doc).line();
    let span =
        |s: &yfcm_core::cut::Span| CutSpan { piece: s.piece as u32, begins: s.begins, long: s.long, lead: s.lead };
    CutLine { spans: l.spans.iter().map(span).collect(), long: l.long }
}

/// The document with the piece at `t` cut in two. Nothing when a part would be too short.
#[flutter_rust_bridge::frb(sync)]
pub fn cut_split(doc: String, t: f64) -> Option<String> {
    let mut c = read(&doc);
    c.split(t).map(|_| c.write())
}

/// Which piece is seen at `t`, which second of its film, and which part of the piece from 0 to 1.
pub struct CutSeen {
    pub piece: u32,
    pub film: f64,
    pub part: f64,
}
#[flutter_rust_bridge::frb(sync)]
pub fn cut_seen(doc: String, t: f64) -> Option<CutSeen> {
    let c = read(&doc);
    let m = c.at(&c.line(), t);
    let s = if m.part > 0.5 { m.second.or(m.first) } else { m.first.or(m.second) }?;
    Some(CutSeen { piece: s.piece as u32, film: s.film, part: s.part.into() })
}

/// The seconds of a film at even steps along a piece (JSON), for its strip of small pictures.
#[flutter_rust_bridge::frb(sync)]
pub fn cut_steps(piece: String, steps: u32) -> Vec<f64> {
    let p: Piece = serde_json::from_str(&piece).unwrap_or_default();
    let long = p.long();
    (0..steps.min(2000)).map(|i| p.at(long * (f64::from(i) + 0.5) / f64::from(steps.max(1))).0).collect()
}

/// The place of a cut in the upright film at a part of a piece: four corners as x, y from 0 to 1, for a film and a frame of
/// these shapes.
#[flutter_rust_bridge::frb(sync)]
pub fn cut_corners(piece: String, part: f64, film_ratio: f64, ratio: f64) -> Vec<f64> {
    let p: Piece = serde_json::from_str(&piece).unwrap_or_default();
    let size = (film_ratio as f32, 1.0);
    let m = p.crop(part as f32, size, ratio as f32).map(size);
    [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
        .iter()
        .flat_map(|(x, y)| [0, 1].map(|i| f64::from(m[i][0] * x + m[i][1] * y + m[i][2])))
        .collect()
}

// ---- playing

type Players = HashMap<u32, Arc<Player>>;
static PLAYERS: Mutex<Option<Players>> = Mutex::new(None);
static NEXT: AtomicU32 = AtomicU32::new(1);

fn player(id: u32) -> Option<Arc<Player>> {
    hold(&PLAYERS).as_ref()?.get(&id).cloned()
}

/// Plays the document into a live picture whose look is `cut_plain`. Its films lie in `folder`. `recipe` is how the shot
/// is developed.
pub fn cut_open(live: u32, folder: String, doc: String, recipe: String) -> Result<u32, String> {
    let room = rooms::room(live).ok_or("the live picture is closed")?;
    let cut = Cutting::read(&doc).map_err(|e| e.to_string())?;
    let base = Recipe::read(&recipe).map_err(|e| e.to_string())?;
    let p = Player::open(&room, Path::new(&folder), cut, base)?;
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    hold(&PLAYERS).get_or_insert_default().insert(id, Arc::new(p));
    Ok(id)
}

/// A recipe that changes nothing, for the live picture that a film plays into.
#[flutter_rust_bridge::frb(sync)]
pub fn cut_plain() -> String {
    PLAIN.into()
}

/// Shows another document from now on. With `only_seen` nothing that is heard has changed, so the sound goes on.
#[flutter_rust_bridge::frb(sync)]
pub fn cut_change(id: u32, doc: String, only_seen: bool) {
    if let (Some(p), Ok(c)) = (player(id), Cutting::read(&doc)) {
        if only_seen { p.repaint(c) } else { p.change(c) }
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn cut_play(id: u32, on: bool, round: bool) {
    if let Some(p) = player(id) {
        p.play(on, round);
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn cut_seek(id: u32, to: f64) {
    if let Some(p) = player(id) {
        p.seek(to);
    }
}

/// Draws what is seen once more, after the live picture got another size.
#[flutter_rust_bridge::frb(sync)]
pub fn cut_again(id: u32) {
    if let Some(p) = player(id) {
        p.again();
    }
}

pub struct CutNow {
    pub at: f64,
    pub long: f64,
    pub playing: bool,
    /// Why nothing is seen: `strange`, or the words of a system for the log.
    pub trouble: Option<String>,
    /// Pictures that came too late.
    pub late: u32,
    /// False on a machine without a speaker.
    pub sound: bool,
}

#[flutter_rust_bridge::frb(sync)]
pub fn cut_now(id: u32) -> Option<CutNow> {
    let n = player(id)?.now();
    Some(CutNow { at: n.at, long: n.long, playing: n.playing, trouble: n.trouble, late: n.late, sound: n.sound })
}

pub fn cut_close(id: u32) {
    // Outside of the lock, because closing a speaker waits for it.
    let gone = hold(&PLAYERS).as_mut().and_then(|p| p.remove(&id));
    drop(gone);
}

// ---- one picture

/// Where a picture of a film came from.
pub struct FrameOf {
    pub piece: u32,
    pub film: String,
    pub time: f64,
    pub wide: u32,
    pub high: u32,
    /// Where the person put the picture, as the part `crop` of an edit. Empty when all of it is seen as it is.
    pub crop: String,
}

/// Writes the picture at `t` in full size, as it is in the film and without a look, so that it can be developed like any
/// photo. `taken` is `2026:12:30 20:15:00`.
pub fn cut_still(folder: String, doc: String, t: f64, to: String, taken: String) -> Result<FrameOf, String> {
    let cut = Cutting::read(&doc).map_err(|e| e.to_string())?;
    let plain = Recipe::read(PLAIN).map_err(|e| e.to_string())?;
    let mut stage = Stage::new(Path::new(&folder), cut, plain)?;
    let (frame, quarters, seen, piece) = stage.bare(t)?;
    let gpu = rooms::gpu().map_err(|e| e.to_string())?;
    let source = frame.source(&gpu, &mut Default::default()).map_err(|e| e.to_string())?;
    let look = yfcm_engine::Look::of(&gpu, &Recipe::read(PLAIN).map_err(|e| e.to_string())?);
    let turned = yfcm_engine::View::turned(quarters, false);
    let (w, h) = if quarters % 2 == 1 { (frame.high, frame.wide) } else { (frame.wide, frame.high) };
    let shot = yfcm_engine::Shot {
        view: turned,
        negative: yfcm_engine::Negative::new(turned, (w as f32, h as f32)),
        ..yfcm_engine::Shot::new(w, h, 1)
    };
    let p = yfcm_engine::Engine::with(gpu).develop(&source, &look, &shot).map_err(|e| e.to_string())?;
    let exif = yfcm_core::Exif {
        orientation: Some(1),
        taken: Some(taken).filter(|t| !t.is_empty()),
        software: Some("yfcm".into()),
        ..yfcm_core::Exif::default()
    };
    let data = yfcm_engine::jpeg(&p, 96, &exif).map_err(|e| e.to_string())?;
    yfcm_engine::save(Path::new(&to), &data)
        .map_err(|e| if e.kind() == std::io::ErrorKind::StorageFull { "full".into() } else { e.to_string() })?;
    let ratio = stage.ratio()?;
    let mut crop = piece.crop(seen.part, (w as f32, h as f32), ratio);
    if piece.whole {
        crop = Crop { quarters: crop.quarters, mirror: crop.mirror, ..Crop::default() };
    }
    let plain = crop.quarters == 0 && !crop.mirror && crop.angle == 0.0 && crop.wide > 0.999 && crop.high > 0.999;
    let crop = if plain { String::new() } else { serde_json::to_string(&crop).unwrap_or_default() };
    Ok(FrameOf { piece: seen.piece as u32, film: piece.film, time: seen.film, wide: w, high: h, crop })
}

/// Writes the picture at `t` as it is seen, with look, place and join, for the roll and for live photos. `longest` 0 is as
/// large as the film.
#[allow(clippy::too_many_arguments)]
pub fn cut_view(
    folder: String,
    doc: String,
    recipe: String,
    t: f64,
    longest: u32,
    to: String,
    quality: u8,
    taken: String,
) -> Result<(u32, u32), String> {
    let cut = Cutting::read(&doc).map_err(|e| e.to_string())?;
    let base = Recipe::read(&recipe).map_err(|e| e.to_string())?;
    let mut stage = Stage::new(Path::new(&folder), cut, base)?;
    let size = stage.size(longest)?;
    let texture = stage.draw(t, size)?;
    let mut f = Frame::default();
    stage.composer().read(&texture, &mut f).map_err(|e| e.to_string())?;
    let p = yfcm_engine::Picture { wide: f.wide, high: f.high, pixels: Pixels::Eight(f.rgba) };
    let exif = yfcm_core::Exif {
        taken: Some(taken).filter(|t| !t.is_empty()),
        software: Some("yfcm".into()),
        ..yfcm_core::Exif::default()
    };
    let data = yfcm_engine::jpeg(&p, quality, &exif).map_err(|e| e.to_string())?;
    yfcm_engine::save(Path::new(&to), &data).map_err(|e| e.to_string())?;
    Ok(size)
}

// ---- files

/// How a cut film becomes a file.
pub struct CutPack {
    /// `usual`, `avc`, `hevc`, `prores`, `jpeg` or `gif`.
    pub kind: String,
    /// 0 is as large as the film.
    pub longest: u32,
    /// Pictures in a second, 0 for those of the film.
    pub pace: f64,
    /// Millions of bits in a second, 0 for what suits the size.
    pub mbit: f32,
    /// `2026-12-30T20:15:00+05:30`
    pub taken: String,
    pub camera: String,
    pub place: Option<Vec<f64>>,
    pub live_id: Option<String>,
    pub live_still: f64,
}

impl CutPack {
    fn pack(self) -> Pack {
        if self.kind == "gif" {
            return Pack::Gif;
        }
        Pack::Film {
            kind: Kind::of(&self.kind),
            mbit: self.mbit,
            camera: self.camera,
            taken: self.taken,
            place: self.place.filter(|p| p.len() == 2).map(|p| (p[0], p[1])),
            live: self.live_id.map(|id| LiveMark { id, still: self.live_still }),
        }
    }
}

/// What a file will be.
pub struct CutSize {
    pub wide: u32,
    pub high: u32,
    pub pace: f64,
    pub seconds: f64,
    /// About so many bytes.
    pub bytes: f64,
}

fn guess(kind: &str, (wide, high): (u32, u32), pace: f64, seconds: f64, mbit: f32, sound: bool) -> CutSize {
    if kind == "gif" {
        let frames = (seconds * pace.min(25.0)).min(GIF_MOST as f64);
        let bytes = frames * f64::from(wide) * f64::from(high) * 0.62;
        return CutSize { wide, high, pace: pace.min(25.0), seconds: frames / pace.min(25.0), bytes };
    }
    let mut spec = Spec { wide, high, fps: pace, kind: Kind::of(kind), mbit, ..Spec::default() };
    let known = kinds();
    if spec.kind == Kind::Usual || !known.contains(&spec.kind) {
        spec.kind = known[0];
    }
    // Sound is packed by a codec, and plain in our own files.
    let heard = match (sound, spec.kind) {
        (false, _) => 0.0,
        (true, Kind::Jpeg | Kind::ProRes) => 1.536,
        (true, _) => 0.192,
    };
    CutSize { wide, high, pace, seconds, bytes: (f64::from(spec.mbit()) + heard) * 1e6 / 8.0 * seconds }
}

/// How large the file of a cut film will be.
pub fn cut_size(
    folder: String,
    doc: String,
    kind: String,
    longest: u32,
    pace: f64,
    mbit: f32,
) -> Result<CutSize, String> {
    let cut = Cutting::read(&doc).map_err(|e| e.to_string())?;
    let sound = cut.pieces.iter().any(|p| !p.mute) || !cut.music.is_empty();
    let mut stage = Stage::new(Path::new(&folder), cut, Recipe::read(PLAIN).map_err(|e| e.to_string())?)?;
    let size = stage.size(longest)?;
    let pace = if pace > 0.0 { pace } else { stage.pace()? };
    Ok(guess(&kind, size, pace, stage.long(), mbit, sound))
}

static EXPORTS: Mutex<Option<HashMap<u32, Export>>> = Mutex::new(None);

fn begun(e: Export) -> u32 {
    let id = NEXT.fetch_add(1, Ordering::Relaxed);
    hold(&EXPORTS).get_or_insert_default().insert(id, e);
    id
}

/// Begins to write a cut film. It goes on by itself; [`export_now`] says how far it is.
pub fn cut_export(folder: String, doc: String, recipe: String, to: String, pack: CutPack) -> Result<u32, String> {
    let (longest, pace) = (pack.longest, pack.pace);
    let make = move || {
        let cut = Cutting::read(&doc).map_err(|e| e.to_string())?;
        let base = Recipe::read(&recipe).map_err(|e| e.to_string())?;
        let mut show = Cut::new(Path::new(&folder), cut, base)?;
        let size = show.stage().size(longest)?;
        let pace = if pace > 0.0 { pace } else { show.stage().pace()? };
        Ok((Box::new(show) as _, size, pace))
    };
    Export::start(make, to.into(), pack.pack()).map(begun)
}

/// Begins to write photos as a show of slides. `doc` is JSON, see `Slides`. Music lies in `folder`.
pub fn slides_export(folder: String, doc: String, to: String, pack: CutPack) -> Result<u32, String> {
    let slides: Slides = serde_json::from_str(&doc).map_err(|e| e.to_string())?;
    let (longest, pace) =
        (if pack.longest > 0 { pack.longest } else { 1920 }, if pack.pace > 0.0 { pack.pace } else { 30.0 });
    let make = move || {
        let size = slides.size(longest);
        Ok((Box::new(SlideShow::new(Path::new(&folder), slides)?) as _, size, pace))
    };
    Export::start(make, to.into(), pack.pack()).map(begun)
}

/// The show that was looked at last, with the slides that lie in its tray.
static TRAY: Mutex<Option<(String, SlideShow)>> = Mutex::new(None);

/// One moment of a show of slides for the screen, with the slide in its place. The show stays ready for the next moment
/// until [`film_rest`].
pub fn slides_look(folder: String, doc: String, t: f64, longest: u32) -> Result<Small, String> {
    use crate::cutting::export::Show as _;
    let slides: Slides = serde_json::from_str(&doc).map_err(|e| e.to_string())?;
    let size = slides.size(longest);
    let key = format!("{folder}\n{doc}");
    let mut tray = hold(&TRAY);
    if tray.as_ref().is_none_or(|(k, _)| *k != key) {
        *tray = Some((key, SlideShow::new(Path::new(&folder), slides)?));
    }
    let Some((_, show)) = tray.as_mut() else { return Err("the tray is empty".into()) };
    let texture = show.draw(t, size)?;
    let mut f = Frame::default();
    show.read(&texture, &mut f)?;
    Ok(Small { wide: f.wide, high: f.high, rgba: f.rgba })
}

/// Begins to write a small film of a photo: `slide` is a line that runs over it, before and after, `grow` is the look that
/// goes onto it.
pub fn show_export(kind: String, d: Develop, to: String, pack: CutPack) -> Result<u32, String> {
    let make = move || {
        let (frames, order) = match kind.as_str() {
            "slide" => {
                let (a, b) = crate::api::many::both(&d)?;
                show::slide_at(&a, &b, 40).ok_or("the two do not fit")?
            }
            _ => {
                let steps = crate::api::many::grown(&d)?;
                show::grow_at(&steps, 24).ok_or("there is nothing to show")?
            }
        };
        let row = Row::new(frames, &order)?;
        let size = row.size();
        Ok((Box::new(row) as _, size, 25.0))
    };
    Export::start(make, to.into(), pack.pack()).map(begun)
}

/// Begins to write a page whose photos move. Its files lie in `folder`. `pace` and `round` are for photos that are several
/// pictures; films on it play as they are.
pub fn page_export(
    page: String,
    folder: String,
    to: String,
    pace: f64,
    round: bool,
    pack: CutPack,
) -> Result<u32, String> {
    let (longest, rate) = (pack.longest, pack.pace);
    let make = move || {
        let leaf = Leaf::new(Path::new(&folder), Page::read(&page)?, pace, round)?;
        let (size, own) = (leaf.size(longest), leaf.rate());
        Ok((Box::new(leaf) as _, size, if rate > 0.0 { rate } else { own }))
    };
    Export::start(make, to.into(), pack.pack()).map(begun)
}

/// Makes one file of a photo (JPEG) and its film, that phones with Android know as a photo that is alive. `still` is the
/// moment of the film that the photo shows.
pub fn alive_join(photo: String, film: String, still: f64, to: String) -> Result<(), String> {
    let read = |p: &str| std::fs::read(p).map_err(|e| e.to_string());
    let mime = if film.ends_with(".mov") { "video/quicktime" } else { "video/mp4" };
    let both = alive::join(&read(&photo)?, &read(&film)?, mime, still)?;
    yfcm_engine::save(Path::new(&to), &both)
        .map_err(|e| if e.kind() == std::io::ErrorKind::StorageFull { "full".into() } else { e.to_string() })
}

/// Writes the film of a photo that is alive into `to`, and gives the moment that the photo shows. Nothing when it is only a
/// photo.
pub fn alive_film(photo: String, to: String) -> Result<Option<f64>, String> {
    let file = std::fs::read(&photo).map_err(|e| e.to_string())?;
    let Some((film, still)) = alive::film_of(&file) else { return Ok(None) };
    yfcm_engine::save(Path::new(&to), film).map_err(|e| e.to_string())?;
    Ok(Some(still))
}

pub struct ExportNow {
    /// 0 to 1.
    pub done: f64,
    pub over: bool,
    /// `full`, `stopped`, `strange`, or words for the log.
    pub trouble: Option<String>,
    pub bytes: f64,
    pub seconds: f64,
    pub wide: u32,
    pub high: u32,
}

/// Nothing when nobody knows of it any more.
#[flutter_rust_bridge::frb(sync)]
pub fn export_now(id: u32) -> Option<ExportNow> {
    let n = hold(&EXPORTS).as_ref()?.get(&id)?.now();
    Some(ExportNow {
        done: n.done,
        over: n.over,
        trouble: n.trouble,
        bytes: n.bytes as f64,
        seconds: n.seconds,
        wide: n.wide,
        high: n.high,
    })
}

/// Stops it. What was written goes away.
#[flutter_rust_bridge::frb(sync)]
pub fn export_stop(id: u32) {
    if let Some(e) = hold(&EXPORTS).as_ref().and_then(|e| e.get(&id)) {
        e.stop();
    }
}

/// Forgets it after it is over.
#[flutter_rust_bridge::frb(sync)]
pub fn export_end(id: u32) {
    if let Some(e) = hold(&EXPORTS).as_mut() {
        e.remove(&id);
    }
}
