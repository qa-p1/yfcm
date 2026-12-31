//! One file with everything that yfcm keeps: a ZIP with the folders as they are, nothing packed smaller, so that any
//! program can open it. It can be broken off and goes on where it was. Bringing one back adds what is missing and never
//! deletes or changes a file that is there.
use std::{
    collections::{HashMap, HashSet},
    fs::{self, File},
    io::{self, BufReader, Read, Seek, SeekFrom, Write},
    path::{Component, Path, PathBuf},
    time::SystemTime,
};

use crc32fast::Hasher;

/// Where the work is. Bytes of all files together.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Step {
    pub done: u64,
    pub all: u64,
    pub files: u32,
    /// The file is written and is read once more, to compare its sums.
    pub checking: bool,
}

#[derive(Debug)]
pub enum Trouble {
    /// The person said stop. What was done so far is used the next time.
    Stopped,
    /// Not a backup, or a damaged one.
    Damaged(String),
    File(io::Error),
}
impl From<io::Error> for Trouble {
    fn from(e: io::Error) -> Self {
        match e.kind() {
            io::ErrorKind::UnexpectedEof => Self::Damaged("it ends too soon".into()),
            _ => Self::File(e),
        }
    }
}
type Done<T> = Result<T, Trouble>;

/// Told how far it is. `false` stops the work.
pub type Watch<'a> = &'a mut dyn FnMut(&Step) -> bool;

/// Says what this file is, for people who open it without yfcm.
const ABOUT: &str = "yfcm-backup.json";
pub const SETTINGS: &str = "settings.json";
const LOCAL: u32 = 0x0403_4B50;
const CENTRAL: u32 = 0x0201_4B50;
const END: u32 = 0x0605_4B50;
const END_64: u32 = 0x0606_4B50;
const WAY_64: u32 = 0x0706_4B50;
const BIG: u64 = 0xFFFF_FFFF;
const PIECE: usize = 1 << 18;

/// One file inside.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Entry {
    name: String,
    size: u64,
    sum: u32,
    time: u32,
    /// Where its header starts.
    at: u64,
}

/// Date and time as a ZIP has them, in steps of two seconds. World time, because nobody reads it but us.
fn time_of(t: SystemTime) -> u32 {
    let s = t.duration_since(SystemTime::UNIX_EPOCH).map_or(0, |d| d.as_secs()) as i64;
    let (days, rest) = (s.div_euclid(86_400), s.rem_euclid(86_400));
    // Days since 1970 to a date, after Howard Hinnant.
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let (day, month) = (doy - (153 * mp + 2) / 5 + 1, if mp < 10 { mp + 3 } else { mp - 9 });
    let year = yoe + era * 400 + i64::from(month <= 2);
    let date = ((year - 1980).clamp(0, 127) << 9 | month << 5 | day) as u32;
    date << 16 | ((rest / 3600) << 11 | (rest / 60 % 60) << 5 | (rest % 60 / 2)) as u32
}

struct Pen(Vec<u8>);
impl Pen {
    fn two(&mut self, v: u16) {
        self.0.extend(v.to_le_bytes());
    }
    fn four(&mut self, v: u32) {
        self.0.extend(v.to_le_bytes());
    }
    fn eight(&mut self, v: u64) {
        self.0.extend(v.to_le_bytes());
    }
}
fn small(v: u64) -> u32 {
    v.min(BIG) as u32
}

impl Entry {
    /// What stands before the file. Its length depends only on the name and the size.
    fn header(&self) -> Vec<u8> {
        let large = self.size >= BIG;
        let mut p = Pen(Vec::new());
        p.four(LOCAL);
        // Names are UTF-8, and nothing is packed.
        [if large { 45 } else { 20 }, 0x0800, 0].into_iter().for_each(|v| p.two(v));
        p.four(self.time);
        p.four(self.sum);
        p.four(small(self.size));
        p.four(small(self.size));
        p.two(self.name.len() as u16);
        p.two(if large { 20 } else { 0 });
        p.0.extend(self.name.as_bytes());
        if large {
            p.two(1);
            p.two(16);
            p.eight(self.size);
            p.eight(self.size);
        }
        p.0
    }

    /// Its line in the list at the end.
    fn line(&self) -> Vec<u8> {
        let mut more = Pen(Vec::new());
        if self.size >= BIG {
            more.eight(self.size);
            more.eight(self.size);
        }
        if self.at >= BIG {
            more.eight(self.at);
        }
        let large = !more.0.is_empty();
        let mut p = Pen(Vec::new());
        p.four(CENTRAL);
        [45, if large { 45 } else { 20 }, 0x0800, 0].into_iter().for_each(|v| p.two(v));
        p.four(self.time);
        p.four(self.sum);
        p.four(small(self.size));
        p.four(small(self.size));
        p.two(self.name.len() as u16);
        p.two(if large { more.0.len() as u16 + 4 } else { 0 });
        [0, 0, 0].into_iter().for_each(|v| p.two(v));
        p.four(0);
        p.four(small(self.at));
        p.0.extend(self.name.as_bytes());
        if large {
            p.two(1);
            p.two(more.0.len() as u16);
            p.0.extend(more.0);
        }
        p.0
    }
}

struct Book<'a>(&'a [u8]);
impl Book<'_> {
    fn n(&self, at: usize, len: usize) -> Done<u64> {
        let s = self.0.get(at..at + len).ok_or_else(|| Trouble::Damaged("it ends too soon".into()))?;
        Ok(s.iter().rev().fold(0, |n, v| n << 8 | u64::from(*v)))
    }
}

/// Reads the header at a place. `None` when there is none, because the work was broken off here.
fn read_header(f: &mut File, at: u64) -> Done<Option<(Entry, u64)>> {
    f.seek(SeekFrom::Start(at))?;
    let mut head = [0; 30];
    if f.read_exact(&mut head).is_err() || !head.starts_with(&LOCAL.to_le_bytes()) {
        return Ok(None);
    }
    let b = Book(&head);
    let (name, more) = (b.n(26, 2)? as usize, b.n(28, 2)? as usize);
    let mut rest = vec![0; name + more];
    if f.read_exact(&mut rest).is_err() {
        return Ok(None);
    }
    let mut size = b.n(18, 4)?;
    if size == BIG {
        size = Book(&rest).n(name + 4, 8)?;
    }
    let Ok(text) = String::from_utf8(rest[..name].to_vec()) else { return Ok(None) };
    let e = Entry { name: text, size, sum: b.n(14, 4)? as u32, time: b.n(10, 4)? as u32, at };
    Ok(Some((e, at + 30 + (name + more) as u64)))
}

/// Everything that belongs to a person, by its name inside. What can be made again, what is half written and what makes sense
/// only on this computer stays out.
fn everything(home: &Path) -> io::Result<Vec<(String, PathBuf, u64, u32)>> {
    let mut out = Vec::new();
    let mut open = vec![(String::new(), home.to_path_buf())];
    while let Some((before, folder)) = open.pop() {
        for e in fs::read_dir(&folder)? {
            let e = e?;
            let Ok(name) = e.file_name().into_string() else { continue };
            let kind = e.file_type()?;
            let top = before.is_empty();
            let ours = !(name.starts_with('.') || name.ends_with(".part"))
                && !(top
                    && matches!(
                        name.as_str(),
                        "cache" | "pictures" | "coming" | "index.json" | "window.ini" | "watch.json" | ABOUT
                    ));
            if !ours || kind.is_symlink() {
                continue;
            }
            let inside = format!("{before}{name}");
            if kind.is_dir() {
                open.push((inside + "/", e.path()));
            } else if inside.len() < 60_000 {
                let m = e.metadata()?;
                out.push((inside, e.path(), m.len(), time_of(m.modified().unwrap_or(SystemTime::UNIX_EPOCH))));
            }
        }
    }
    out.sort();
    Ok(out)
}

/// The sum of the next `size` bytes.
fn sum_of(from: &mut impl Read, size: u64, mut each: impl FnMut(&[u8]) -> Done<()>) -> Done<u32> {
    let mut sum = Hasher::new();
    let mut piece = vec![0; PIECE];
    let mut left = size;
    while left > 0 {
        let n = from.read(&mut piece[..left.min(PIECE as u64) as usize])?;
        if n == 0 {
            return Err(io::Error::from(io::ErrorKind::UnexpectedEof).into());
        }
        sum.update(&piece[..n]);
        each(&piece[..n])?;
        left -= n as u64;
    }
    Ok(sum.finalize())
}

fn part_of(to: &Path) -> PathBuf {
    let mut p = to.as_os_str().to_owned();
    p.push(".part");
    p.into()
}

fn go_on(step: &Step, watch: Watch<'_>) -> Done<()> {
    if watch(step) { Ok(()) } else { Err(Trouble::Stopped) }
}

/// Puts everything of `home` into the file `to`. A run that was broken off is taken up again.
pub fn write(home: &Path, to: &Path, watch: Watch<'_>) -> Done<Step> {
    let files = everything(home)?;
    let mut step = Step { all: files.iter().map(|f| f.2).sum(), ..Step::default() };
    go_on(&step, watch)?;
    let mut open = File::options();
    open.read(true).write(true).create(true).truncate(false);
    // A Mac lets an app write into the file that a person named, and into none beside it. Then that file grows itself.
    let part = Some(part_of(to)).filter(|p| open.open(p).is_ok());
    let mut out = open.open(part.as_deref().unwrap_or(to))?;

    // What an earlier run did and what did not change since.
    let known: HashMap<&str, (u64, u32)> = files.iter().map(|f| (f.0.as_str(), (f.2, f.3))).collect();
    let mut ready: Vec<Entry> = Vec::new();
    let mut done = HashSet::new();
    let mut end = 0;
    while let Some((e, data)) = read_header(&mut out, end)? {
        let same = known.get(e.name.as_str()) == Some(&(e.size, e.time));
        let whole = sum_of(&mut (&out), e.size, |_| Ok(())).is_ok_and(|s| s == e.sum);
        if !whole {
            break;
        }
        end = data + e.size;
        if same && done.insert(e.name.clone()) {
            step.done += e.size;
            step.files += 1;
            go_on(&step, watch)?;
            ready.push(e);
        }
    }
    out.set_len(end)?;
    out.seek(SeekFrom::Start(end))?;

    for (name, path, _, time) in &files {
        if done.contains(name) {
            continue;
        }
        let mut from = match File::open(path) {
            Ok(f) => f,
            // Deleted while this was running.
            Err(e) if e.kind() == io::ErrorKind::NotFound => continue,
            Err(e) => return Err(e.into()),
        };
        let size = from.metadata()?.len();
        let mut e = Entry { name: name.clone(), size, sum: 0, time: *time, at: end };
        let head = e.header().len() as u64;
        // The header comes last. Until then there are zeros, and the next run sees that this one is not whole.
        out.write_all(&vec![0; head as usize])?;
        e.sum = sum_of(&mut from, size, |b| {
            out.write_all(b)?;
            step.done += b.len() as u64;
            go_on(&step, watch)
        })?;
        out.seek(SeekFrom::Start(end))?;
        out.write_all(&e.header())?;
        end += head + size;
        out.seek(SeekFrom::Start(end))?;
        step.files += 1;
        ready.push(e);
    }

    let about = serde_json::json!({
        "what": "Everything that yfcm keeps: each folder in shots is one photo with its original.",
        "version": 1,
        "files": ready.len(),
    });
    let about = serde_json::to_vec_pretty(&about).unwrap_or_default();
    let mut sum = Hasher::new();
    sum.update(&about);
    let time = time_of(SystemTime::now());
    let e = Entry { name: ABOUT.into(), size: about.len() as u64, sum: sum.finalize(), time, at: end };
    let head = e.header();
    out.write_all(&head)?;
    out.write_all(&about)?;
    end += (head.len() + about.len()) as u64;
    ready.push(e);
    out.write_all(&list(&ready, end))?;
    out.sync_all()?;

    // Read once more. A stick that forgets is found today and not in the hour of need.
    step = Step { done: 0, checking: true, ..step };
    for e in &ready {
        check(&mut out, e, |n| {
            step.done += n;
            go_on(&step, watch)
        })?;
    }
    drop(out);
    if let Some(part) = part {
        fs::rename(&part, to)?;
    }
    if let Some(Ok(folder)) = to.parent().map(File::open) {
        let _ = folder.sync_all();
    }
    Ok(step)
}

/// The list at the end, from which programs open a ZIP.
fn list(all: &[Entry], at: u64) -> Vec<u8> {
    let mut p = Pen(all.iter().flat_map(Entry::line).collect());
    let (size, n) = (p.0.len() as u64, all.len() as u64);
    if n >= 0xFFFF || at >= BIG {
        let here = at + size;
        p.four(END_64);
        p.eight(44);
        p.two(45);
        p.two(45);
        p.eight(0);
        [n, n, size, at].into_iter().for_each(|v| p.eight(v));
        p.four(WAY_64);
        p.four(0);
        p.eight(here);
        p.four(1);
    }
    p.four(END);
    p.four(0);
    [n, n].into_iter().for_each(|v: u64| p.two(v.min(0xFFFF) as u16));
    p.four(small(size));
    p.four(small(at));
    p.two(0);
    p.0
}

fn check(f: &mut File, e: &Entry, mut each: impl FnMut(u64) -> Done<()>) -> Done<()> {
    let damaged = || Trouble::Damaged(e.name.clone());
    let (there, _) = read_header(f, e.at)?.ok_or_else(damaged)?;
    let sum = sum_of(f, e.size, |b| each(b.len() as u64))?;
    if there.name == e.name && sum == e.sum { Ok(()) } else { Err(damaged()) }
}

/// The files inside of a backup, from the list at its end.
fn open(from: &Path) -> Done<(File, Vec<Entry>)> {
    let strange = |why: &str| Trouble::Damaged(why.to_owned());
    let mut f = File::open(from)?;
    let len = f.metadata()?.len();
    // After the end there may be a few words of another program.
    let tail = len.min(66_000);
    f.seek(SeekFrom::Start(len - tail))?;
    let mut last = vec![0; tail as usize];
    f.read_exact(&mut last)?;
    let end = last.windows(4).rposition(|w| w == END.to_le_bytes()).ok_or_else(|| strange("it has no end"))?;
    let b = Book(&last[end..]);
    let (mut n, mut size, mut at) = (b.n(10, 2)?, b.n(12, 4)?, b.n(16, 4)?);
    if (n == 0xFFFF || at == BIG || size == BIG) && end >= 20 {
        let way = Book(&last[end - 20..end]);
        if way.n(0, 4)? == u64::from(WAY_64) {
            f.seek(SeekFrom::Start(way.n(8, 8)?))?;
            let mut more = [0; 56];
            f.read_exact(&mut more)?;
            let more = Book(&more);
            if more.n(0, 4)? != u64::from(END_64) {
                return Err(strange("its end is damaged"));
            }
            (n, size, at) = (more.n(32, 8)?, more.n(40, 8)?, more.n(48, 8)?);
        }
    }
    if size > len || at > len - size {
        return Err(strange("its list is damaged"));
    }
    f.seek(SeekFrom::Start(at))?;
    let mut lines = vec![0; size as usize];
    f.read_exact(&mut lines)?;
    let b = Book(&lines);
    let (mut out, mut at) = (Vec::new(), 0);
    for _ in 0..n {
        if b.n(at, 4)? != u64::from(CENTRAL) {
            return Err(strange("its list is damaged"));
        }
        let (name, more, note) = (b.n(at + 28, 2)? as usize, b.n(at + 30, 2)? as usize, b.n(at + 32, 2)? as usize);
        let (mut size, mut start) = (b.n(at + 24, 4)?, b.n(at + 42, 4)?);
        let text = lines.get(at + 46..at + 46 + name).ok_or_else(|| strange("its list is damaged"))?;
        let text = String::from_utf8_lossy(text).into_owned();
        // Numbers that do not fit stand behind the name.
        let (mut i, stop) = (at + 46 + name, at + 46 + name + more);
        while i + 4 <= stop {
            let (id, len) = (b.n(i, 2)?, b.n(i + 2, 2)? as usize);
            if id == 1 {
                let mut j = i + 4;
                if size == BIG {
                    size = b.n(j, 8)?;
                    j += 16;
                }
                if start == BIG {
                    start = b.n(j, 8)?;
                }
            }
            i += 4 + len;
        }
        if b.n(at + 10, 2)? != 0 && !text.ends_with('/') {
            return Err(strange("another program packed it again. Unpack it and pack it without making it smaller"));
        }
        if !text.ends_with('/') {
            out.push(Entry {
                name: text,
                size,
                sum: b.n(at + 16, 4)? as u32,
                time: b.n(at + 12, 4)? as u32,
                at: start,
            });
        }
        at = stop + note;
    }
    if !out.iter().any(|e| e.name == ABOUT) {
        return Err(strange("yfcm did not make this file"));
    }
    Ok((f, out))
}

/// The settings inside of a backup.
pub fn settings(from: &Path) -> Done<Option<String>> {
    let (mut f, all) = open(from)?;
    let Some(e) = all.iter().find(|e| e.name == SETTINGS && e.size < 1 << 26) else { return Ok(None) };
    check(&mut f, e, |_| Ok(()))?;
    let (_, data) = read_header(&mut f, e.at)?.ok_or_else(|| Trouble::Damaged(e.name.clone()))?;
    f.seek(SeekFrom::Start(data))?;
    let mut out = String::new();
    f.take(e.size).read_to_string(&mut out)?;
    Ok(Some(out))
}

/// What bringing back a backup did.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Back {
    /// Files that were missing and are there now.
    pub new: u32,
    /// Files that were there already, the same as in the backup.
    pub same: u32,
    /// Files that are another version here. They were left alone.
    pub kept: u32,
}

/// Where a file belongs. `None` when its name leads out of the folder.
fn place(home: &Path, name: &str) -> Option<PathBuf> {
    if name.contains(['\\', ':', '\0']) {
        return None;
    }
    let p = Path::new(name);
    let plain = p.components().all(|c| matches!(c, Component::Normal(_)));
    (plain && !name.is_empty()).then(|| home.join(p))
}

/// Brings back what is missing in `home`. The settings stay in the backup, see [`settings`].
pub fn read(from: &Path, home: &Path, watch: Watch<'_>) -> Done<Back> {
    let (mut f, all) = open(from)?;
    let mut step = Step { all: all.iter().map(|e| e.size).sum(), ..Step::default() };
    let mut back = Back::default();
    go_on(&step, watch)?;
    for e in all.iter().filter(|e| e.name != ABOUT && e.name != SETTINGS) {
        let to = place(home, &e.name).ok_or_else(|| Trouble::Damaged(e.name.clone()))?;
        if let Ok(m) = fs::metadata(&to) {
            let same = m.len() == e.size && sum_of(&mut BufReader::new(File::open(&to)?), e.size, |_| Ok(()))? == e.sum;
            if same {
                back.same += 1
            } else {
                back.kept += 1
            }
            step.done += e.size;
            step.files += 1;
            go_on(&step, watch)?;
            continue;
        }
        let (there, data) = read_header(&mut f, e.at)?.ok_or_else(|| Trouble::Damaged(e.name.clone()))?;
        f.seek(SeekFrom::Start(data))?;
        if let Some(folder) = to.parent() {
            fs::create_dir_all(folder)?;
        }
        let part = part_of(&to);
        let done = (|| {
            let mut out = File::create(&part)?;
            let sum = sum_of(&mut f, e.size, |b| {
                out.write_all(b)?;
                step.done += b.len() as u64;
                go_on(&step, watch)
            })?;
            if sum != e.sum || there.name != e.name {
                return Err(Trouble::Damaged(e.name.clone()));
            }
            out.sync_all()?;
            Ok(())
        })();
        if let Err(e) = done {
            let _ = fs::remove_file(&part);
            return Err(e);
        }
        fs::rename(&part, &to)?;
        back.new += 1;
        step.files += 1;
    }
    Ok(back)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU32, Ordering};

    struct Home(PathBuf);
    impl Home {
        fn new() -> Self {
            static N: AtomicU32 = AtomicU32::new(0);
            let n = N.fetch_add(1, Ordering::Relaxed);
            let p = std::env::temp_dir().join(format!("yfcm-backup-{}-{n}", std::process::id()));
            fs::create_dir_all(&p).unwrap();
            Self(p)
        }
        fn put(&self, name: &str, data: &[u8]) -> PathBuf {
            let p = self.0.join(name);
            fs::create_dir_all(p.parent().unwrap()).unwrap();
            fs::write(&p, data).unwrap();
            p
        }
        fn get(&self, name: &str) -> Option<Vec<u8>> {
            fs::read(self.0.join(name)).ok()
        }
    }
    impl Drop for Home {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    fn filled() -> Home {
        let h = Home::new();
        h.put("shots/2026/12/a/original.jpg", &vec![7; 700_000]);
        h.put("shots/2026/12/a/recipe.json", b"{}");
        h.put("shots/2026/12/b/original.dng", &(0..300_000u32).map(|v| v as u8).collect::<Vec<_>>());
        h.put("shots/2026/12/b/original.dng.part", b"half");
        h.put("frames/f\u{fc}r mich.png", b"png");
        h.put("settings.json", b"{\"camera\":\"ruby\"}");
        h.put("index.json", b"{}");
        h.put("cache/x", b"x");
        // Photos of another device that had not arrived.
        h.put("coming/x", b"x");
        h
    }
    fn go(_: &Step) -> bool {
        true
    }

    #[test]
    fn everything_goes_in_and_comes_back() {
        let (h, away, other) = (filled(), Home::new(), Home::new());
        let zip = away.0.join("all.zip");
        let step = write(&h.0, &zip, &mut go).unwrap();
        assert_eq!((step.files, step.done >= step.all), (5, true));
        assert!(!part_of(&zip).exists());

        let back = read(&zip, &other.0, &mut go).unwrap();
        assert_eq!(back, Back { new: 4, same: 0, kept: 0 });
        for name in ["shots/2026/12/a/original.jpg", "shots/2026/12/b/original.dng", "frames/f\u{fc}r mich.png"] {
            assert_eq!(h.get(name), other.get(name), "{name}");
        }
        assert_eq!(
            other.get("cache/x").or(other.get("coming/x")).or(other.get("index.json")).or(other.get("settings.json")),
            None
        );
        assert_eq!(settings(&zip).unwrap().as_deref(), Some("{\"camera\":\"ruby\"}"));
    }

    #[test]
    fn other_programs_open_it() {
        let (h, away) = (filled(), Home::new());
        let zip = away.0.join("all.zip");
        write(&h.0, &zip, &mut go).unwrap();
        // Python is on every machine that builds yfcm. Without it this says nothing.
        let ask = "import sys,zipfile; z=zipfile.ZipFile(sys.argv[1]); print(z.testzip(), len(z.namelist()))";
        if let Ok(o) = std::process::Command::new("python3").args(["-I", "-c", ask]).arg(&zip).output() {
            assert_eq!(String::from_utf8_lossy(&o.stdout).trim(), "None 6", "{}", String::from_utf8_lossy(&o.stderr));
        }
    }

    #[test]
    fn a_broken_off_one_goes_on() {
        let (h, away) = (filled(), Home::new());
        let zip = away.0.join("all.zip");
        let half = write(&h.0, &zip, &mut |s| s.done < 800_000);
        assert!(matches!(half, Err(Trouble::Stopped)));
        assert!(!zip.exists() && part_of(&zip).exists());
        // One file changes and one goes meanwhile.
        fs::remove_file(h.0.join("frames/f\u{fc}r mich.png")).unwrap();
        let (mut last, mut jump) = (0, 0);
        write(&h.0, &zip, &mut |s| {
            jump = jump.max(s.done.saturating_sub(last));
            last = s.done;
            true
        })
        .unwrap();
        assert!(jump >= 700_000, "the large file was not written again");
        let other = Home::new();
        assert_eq!(read(&zip, &other.0, &mut go).unwrap().new, 3);
        assert_eq!(h.get("shots/2026/12/b/original.dng"), other.get("shots/2026/12/b/original.dng"));
    }

    #[test]
    fn without_a_place_beside_it_the_file_itself_grows() {
        let (h, away) = (filled(), Home::new());
        let zip = away.0.join("all.zip");
        // Something that cannot be opened as a file, as the sandbox of a Mac answers.
        fs::create_dir(part_of(&zip)).unwrap();
        assert!(matches!(write(&h.0, &zip, &mut |s| s.done < 800_000), Err(Trouble::Stopped)));
        assert!(zip.exists());
        write(&h.0, &zip, &mut go).unwrap();
        assert_eq!(read(&zip, &Home::new().0, &mut go).unwrap().new, 4);
        // Over a whole one, after a shot is gone and one came.
        fs::remove_dir_all(h.0.join("shots/2026/12/b")).unwrap();
        h.put("shots/2027/01/c/original.jpg", b"new");
        write(&h.0, &zip, &mut go).unwrap();
        let other = Home::new();
        assert_eq!(read(&zip, &other.0, &mut go).unwrap().new, 4);
        assert_eq!(other.get("shots/2026/12/b/original.dng"), None);
        assert_eq!(other.get("shots/2027/01/c/original.jpg").unwrap(), b"new");
    }

    #[test]
    fn nothing_that_is_there_is_changed() {
        let (h, away) = (filled(), Home::new());
        let zip = away.0.join("all.zip");
        write(&h.0, &zip, &mut go).unwrap();
        h.put("shots/2026/12/a/recipe.json", b"{\"camera\":\"ink\"}");
        h.put("shots/2027/01/c/original.jpg", b"new");
        fs::remove_dir_all(h.0.join("shots/2026/12/b")).unwrap();
        let back = read(&zip, &h.0, &mut go).unwrap();
        assert_eq!(back, Back { new: 1, same: 2, kept: 1 });
        assert_eq!(h.get("shots/2026/12/a/recipe.json").unwrap(), b"{\"camera\":\"ink\"}");
        assert_eq!(h.get("shots/2027/01/c/original.jpg").unwrap(), b"new");
    }

    #[test]
    fn a_damaged_one_is_noticed() {
        let (h, away, other) = (filled(), Home::new(), Home::new());
        let zip = away.0.join("all.zip");
        write(&h.0, &zip, &mut go).unwrap();
        let mut data = fs::read(&zip).unwrap();
        data[400_000] ^= 1;
        fs::write(&zip, &data).unwrap();
        assert!(matches!(read(&zip, &other.0, &mut go), Err(Trouble::Damaged(_))));
        assert_eq!(other.get("shots/2026/12/a/original.jpg"), None, "nothing damaged is left behind");
        for n in [0, 10, 1000, data.len() - 30] {
            fs::write(&zip, &data[..n]).unwrap();
            assert!(matches!(read(&zip, &other.0, &mut go), Err(Trouble::Damaged(_))), "{n}");
        }
    }

    #[test]
    fn no_file_leaves_the_folder() {
        let home = Path::new("/home/me/yfcm");
        for bad in ["../x", "/etc/passwd", "a/../../x", "C:\\x", "a\\..\\x", ""] {
            assert_eq!(place(home, bad), None, "{bad}");
        }
        assert_eq!(place(home, "shots/a"), Some(home.join("shots/a")));
    }

    #[test]
    fn numbers_that_are_too_large_stand_behind_the_name() {
        let e = Entry { name: "film.mov".into(), size: 5 << 32, sum: 9, time: 1, at: 6 << 32 };
        let all = list(std::slice::from_ref(&e), 11 << 32);
        // What `open` reads, without a file of that size.
        assert_eq!(Book(&all).n(24, 4).unwrap(), BIG);
        assert_eq!(Book(&all).n(46 + 8 + 4, 8).unwrap(), 5 << 32);
        assert_eq!(Book(&all).n(46 + 8 + 20, 8).unwrap(), 6 << 32);
        assert!(all.windows(4).any(|w| w == WAY_64.to_le_bytes()));
        assert_eq!(e.header().len(), 30 + 8 + 20);
    }

    #[test]
    fn a_time_is_the_one_on_the_calendar() {
        let t = |s| time_of(SystemTime::UNIX_EPOCH + std::time::Duration::from_secs(s));
        // 30 December 2026, 14:45:00
        assert_eq!(t(1_798_641_900), (46 << 9 | 12 << 5 | 30) << 16 | 14 << 11 | 45 << 5);
        assert_eq!(t(1_709_164_800) >> 16, 44 << 9 | 2 << 5 | 29, "a leap day");
    }
}
