//! The private album. Files are packed with XChaCha20-Poly1305 in pieces of 64 KiB, each with a seal of its own, so that a
//! film needs little memory and a damaged file harms only itself. The key is thrown by the dice of the system and never
//! leaves this memory: it lies on the disk only locked, once with the code of the person (Argon2id), and once with a
//! secret that the key store of the system gives back after a face or a finger.
use std::{
    fs::File,
    io::{self, BufReader, BufWriter, Read, Write},
    path::{Path, PathBuf},
    sync::Mutex,
};

use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::{
    KeyInit, XChaCha20Poly1305, XNonce,
    aead::{Aead, Payload},
};
use serde_json::{Map, Value, json};
use zeroize::{Zeroize, Zeroizing};

use crate::rooms::hold;

const SIGN: &[u8; 6] = b"YFCMP1";
/// The first part of a nonce, new for each file. The rest counts the pieces and marks the last one, so pieces cannot be
/// left out, moved or taken from another file.
const FIRST: usize = 19;
const PIECE: usize = 1 << 16;
const SEAL: usize = 16;

pub type Key = Zeroizing<[u8; 32]>;

#[derive(Debug)]
pub enum Trouble {
    /// The album is locked.
    Locked,
    /// Cut off, changed, or no file of ours.
    Damaged,
    File(io::Error),
    /// The system gave no dice, or no memory for the code.
    System(String),
}
impl From<io::Error> for Trouble {
    fn from(e: io::Error) -> Self {
        Self::File(e)
    }
}
impl std::fmt::Display for Trouble {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Locked => f.write_str("locked"),
            Self::Damaged => f.write_str("damaged"),
            Self::File(e) if e.kind() == io::ErrorKind::StorageFull => f.write_str("full"),
            Self::File(e) => write!(f, "file: {:?}", e.kind()),
            Self::System(e) => write!(f, "system: {e}"),
        }
    }
}
type Done<T> = Result<T, Trouble>;

fn dice<const N: usize>() -> Done<[u8; N]> {
    let mut out = [0; N];
    getrandom::fill(&mut out).map_err(|e| Trouble::System(e.to_string()))?;
    Ok(out)
}

/// How hard it is made to try codes.
#[derive(Clone, Copy)]
pub struct Hard {
    pub kib: u32,
    pub rounds: u32,
}
impl Hard {
    /// A quarter of a second on a phone, with 64 MB each time.
    pub const USUAL: Self = Self { kib: 65_536, rounds: 3 };
}

fn from_code(code: &str, salt: &[u8], hard: Hard) -> Done<Key> {
    let wrong = |e: argon2::Error| Trouble::System(e.to_string());
    let how = Params::new(hard.kib, hard.rounds, 1, Some(32)).map_err(wrong)?;
    let mut key = Zeroizing::new([0; 32]);
    Argon2::new(Algorithm::Argon2id, Version::V0x13, how)
        .hash_password_into(code.as_bytes(), salt, &mut *key)
        .map_err(wrong)?;
    Ok(key)
}

fn cipher(key: &Key) -> Done<XChaCha20Poly1305> {
    XChaCha20Poly1305::new_from_slice(&key[..]).map_err(|e| Trouble::System(e.to_string()))
}

fn lock(with: &Key, what: &[u8], about: &[u8]) -> Done<Vec<u8>> {
    let nonce = dice::<24>()?;
    let sealed =
        cipher(with)?.encrypt(&XNonce::from(nonce), Payload { msg: what, aad: about }).map_err(|_| Trouble::Damaged)?;
    Ok([&nonce[..], &sealed].concat())
}

fn unlock(with: &Key, what: &[u8], about: &[u8]) -> Done<Option<Zeroizing<Vec<u8>>>> {
    let Some((nonce, sealed)) = what.split_first_chunk::<24>() else { return Err(Trouble::Damaged) };
    let open = cipher(with)?.decrypt(&XNonce::from(*nonce), Payload { msg: sealed, aad: about });
    Ok(open.ok().map(Zeroizing::new))
}

fn hex(b: &[u8]) -> String {
    b.iter().map(|v| format!("{v:02x}")).collect()
}
fn unhex(s: &str) -> Option<Vec<u8>> {
    (s.len().is_multiple_of(2) && s.is_ascii())
        .then(|| (0..s.len() / 2).map(|i| u8::from_str_radix(s.get(i * 2..i * 2 + 2)?, 16).ok()).collect())
        .flatten()
}

/// The book of the album: how the key is locked. It says nothing about what is inside.
struct Book {
    path: PathBuf,
    said: Map<String, Value>,
}
impl Book {
    fn read(path: &Path) -> Done<Self> {
        let said: Value = serde_json::from_slice(&std::fs::read(path)?).map_err(|_| Trouble::Damaged)?;
        let Value::Object(said) = said else { return Err(Trouble::Damaged) };
        Ok(Self { path: path.into(), said })
    }
    fn bytes(&self, name: &str) -> Done<Vec<u8>> {
        self.said.get(name).and_then(Value::as_str).and_then(unhex).ok_or(Trouble::Damaged)
    }
    fn number(&self, name: &str) -> Done<u32> {
        let n = self.said.get(name).and_then(Value::as_u64).and_then(|n| u32::try_from(n).ok());
        n.ok_or(Trouble::Damaged)
    }
    fn write(&self) -> Done<()> {
        let data = serde_json::to_vec_pretty(&self.said).map_err(|e| Trouble::System(e.to_string()))?;
        Ok(yfcm_engine::save(&self.path, &data)?)
    }
    fn code(&mut self, key: &Key, code: &str, hard: Hard) -> Done<()> {
        let salt = dice::<16>()?;
        let with = from_code(code, &salt, hard)?;
        self.said.insert("salt".into(), json!(hex(&salt)));
        self.said.insert("kib".into(), json!(hard.kib));
        self.said.insert("rounds".into(), json!(hard.rounds));
        self.said.insert("code".into(), json!(hex(&lock(&with, &key[..], b"code")?)));
        Ok(())
    }
    /// Whoever writes numbers into this file must not make the app take all the memory there is.
    fn hard(&self) -> Done<Hard> {
        let hard = Hard { kib: self.number("kib")?, rounds: self.number("rounds")? };
        if hard.kib > 1 << 20 || hard.rounds > 64 { Err(Trouble::Damaged) } else { Ok(hard) }
    }
}

fn key_of(open: Zeroizing<Vec<u8>>) -> Done<Key> {
    let mut key = Zeroizing::new([0; 32]);
    if open.len() != 32 {
        return Err(Trouble::Damaged);
    }
    key.copy_from_slice(&open);
    Ok(key)
}

/// A new album with a new key. One that is there already is never written over.
pub fn make(book: &Path, code: &str, hard: Hard) -> Done<Key> {
    if book.exists() {
        return Err(Trouble::File(io::Error::from(io::ErrorKind::AlreadyExists)));
    }
    if let Some(folder) = book.parent() {
        std::fs::create_dir_all(folder)?;
    }
    let key = Zeroizing::new(dice::<32>()?);
    let mut b = Book { path: book.into(), said: Map::new() };
    b.said.insert("version".into(), json!(1));
    b.code(&key, code, hard)?;
    b.write()?;
    Ok(key)
}

/// The key, when the code is right.
pub fn open(book: &Path, code: &str) -> Done<Option<Key>> {
    let b = Book::read(book)?;
    let with = from_code(code, &b.bytes("salt")?, b.hard()?)?;
    unlock(&with, &b.bytes("code")?, b"code")?.map(key_of).transpose()
}

pub fn change(book: &Path, key: &Key, code: &str, hard: Hard) -> Done<()> {
    let mut b = Book::read(book)?;
    b.code(key, code, hard)?;
    b.write()
}

/// Locks the key with a new secret as well, which the key store of the system keeps.
pub fn device_on(book: &Path, key: &Key) -> Done<Key> {
    let mut b = Book::read(book)?;
    let secret = Zeroizing::new(dice::<32>()?);
    b.said.insert("device".into(), json!(hex(&lock(&secret, &key[..], b"device")?)));
    b.write()?;
    Ok(secret)
}

pub fn device_off(book: &Path) -> Done<()> {
    let mut b = Book::read(book)?;
    b.said.remove("device");
    b.write()
}

pub fn has_device(book: &Path) -> bool {
    Book::read(book).is_ok_and(|b| b.said.contains_key("device"))
}

pub fn open_device(book: &Path, secret: &[u8]) -> Done<Option<Key>> {
    let b = Book::read(book)?;
    let secret = key_of(Zeroizing::new(secret.to_vec()))?;
    let Ok(sealed) = b.bytes("device") else { return Ok(None) };
    unlock(&secret, &sealed, b"device")?.map(key_of).transpose()
}

// ---- files

fn nonce(first: &[u8; FIRST], n: u32, last: bool) -> XNonce {
    let mut out = [0; 24];
    out[..FIRST].copy_from_slice(first);
    out[FIRST..23].copy_from_slice(&n.to_be_bytes());
    out[23] = u8::from(last);
    XNonce::from(out)
}

/// Reads until the piece is full or the file ends.
fn fill(from: &mut impl Read, piece: &mut [u8]) -> io::Result<usize> {
    let mut n = 0;
    while n < piece.len() {
        match from.read(&mut piece[n..])? {
            0 => break,
            more => n += more,
        }
    }
    Ok(n)
}

/// Packs what comes in. An empty file has one empty piece.
fn seal(key: &Key, mut from: impl Read, mut to: impl Write) -> Done<u64> {
    let cipher = cipher(key)?;
    let first = dice::<FIRST>()?;
    to.write_all(SIGN)?;
    to.write_all(&first)?;
    let mut now = Zeroizing::new(vec![0; PIECE]);
    let mut next = Zeroizing::new(vec![0; PIECE]);
    let mut many = fill(&mut from, &mut now)?;
    let mut all = 0;
    for n in 0.. {
        let more = if many == PIECE { fill(&mut from, &mut next)? } else { 0 };
        let last = more == 0;
        let sealed = cipher
            .encrypt(&nonce(&first, n, last), Payload { msg: &now[..many], aad: SIGN })
            .map_err(|_| Trouble::Damaged)?;
        to.write_all(&sealed)?;
        all += many as u64;
        if last {
            break;
        }
        std::mem::swap(&mut now, &mut next);
        many = more;
        if n == u32::MAX - 1 {
            return Err(Trouble::Damaged);
        }
    }
    Ok(all)
}

/// Opens a packed file and hands out what is in it, piece by piece. Nothing that was changed gets through.
fn unseal(key: &Key, mut from: impl Read, mut each: impl FnMut(&[u8]) -> io::Result<()>) -> Done<u64> {
    let cipher = cipher(key)?;
    let mut head = [0; SIGN.len() + FIRST];
    if fill(&mut from, &mut head)? < head.len() || !head.starts_with(SIGN) {
        return Err(Trouble::Damaged);
    }
    let mut first = [0; FIRST];
    first.copy_from_slice(&head[SIGN.len()..]);
    let (mut now, mut next) = (vec![0; PIECE + SEAL], vec![0; PIECE + SEAL]);
    let mut many = fill(&mut from, &mut now)?;
    let mut all = 0;
    for n in 0.. {
        let more = if many == now.len() { fill(&mut from, &mut next)? } else { 0 };
        let last = more == 0;
        let mut open = cipher
            .decrypt(&nonce(&first, n, last), Payload { msg: &now[..many], aad: SIGN })
            .map_err(|_| Trouble::Damaged)?;
        let done = each(&open);
        all += open.len() as u64;
        open.zeroize();
        done?;
        if last {
            break;
        }
        std::mem::swap(&mut now, &mut next);
        many = more;
    }
    Ok(all)
}

fn part_of(to: &Path) -> PathBuf {
    let mut p = to.as_os_str().to_owned();
    p.push(".part");
    p.into()
}

/// Writes through `work` under another name, puts it onto the disk, then gives it its right name.
fn whole(to: &Path, work: impl FnOnce(&mut BufWriter<File>) -> Done<u64>) -> Done<u64> {
    let part = part_of(to);
    let done = (|| {
        let mut out = BufWriter::new(File::create(&part)?);
        let n = work(&mut out)?;
        out.flush()?;
        out.get_ref().sync_all()?;
        std::fs::rename(&part, to)?;
        Ok(n)
    })();
    if done.is_err() {
        let _ = std::fs::remove_file(&part);
    }
    done
}

/// Packs a file and reads it once more, because the first one is deleted afterwards.
pub fn put(key: &Key, from: &Path, to: &Path) -> Done<u64> {
    let n = whole(to, |out| seal(key, BufReader::new(File::open(from)?), out))?;
    let mut first = BufReader::new(File::open(from)?);
    let mut same = true;
    let m = unseal(key, BufReader::new(File::open(to)?), |piece| {
        let mut was = vec![0; piece.len()];
        same &= fill(&mut first, &mut was)? == piece.len() && was == piece;
        Ok(())
    })?;
    if same && n == m { Ok(n) } else { Err(Trouble::Damaged) }
}

pub fn put_bytes(key: &Key, bytes: &[u8], to: &Path) -> Done<()> {
    whole(to, |out| seal(key, bytes, out)).map(|_| ())
}

pub fn get(key: &Key, from: &Path, to: &Path) -> Done<u64> {
    let from = BufReader::new(File::open(from)?);
    whole(to, |out| unseal(key, from, |piece| out.write_all(piece)))
}

pub fn get_bytes(key: &Key, from: &Path) -> Done<Vec<u8>> {
    let from = File::open(from)?;
    let mut out = Vec::with_capacity(from.metadata()?.len().min(1 << 28) as usize);
    unseal(key, BufReader::new(from), |piece| {
        out.extend_from_slice(piece);
        Ok(())
    })?;
    Ok(out)
}

// ---- the open album

static OPEN: Mutex<Option<Key>> = Mutex::new(None);

pub fn hold_open(key: Option<Key>) {
    *hold(&OPEN) = key;
}
pub fn is_open() -> bool {
    hold(&OPEN).is_some()
}
/// Runs something with the key while the album is open.
pub fn with_key<T>(work: impl FnOnce(&Key) -> Done<T>) -> Done<T> {
    // A copy, so that a long film does not keep the lock from being closed. It is wiped when this is done.
    let key = hold(&OPEN).clone().ok_or(Trouble::Locked)?;
    work(&key)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Trying codes must be quick in a test.
    const EASY: Hard = Hard { kib: 64, rounds: 1 };

    struct Room(PathBuf);
    impl Room {
        fn new(name: &str) -> Self {
            let f = std::env::temp_dir().join(format!("yfcm-vault-{name}-{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&f);
            std::fs::create_dir_all(&f).unwrap();
            Self(f)
        }
        fn at(&self, name: &str) -> PathBuf {
            self.0.join(name)
        }
    }
    impl Drop for Room {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    fn noise(n: usize) -> Vec<u8> {
        let mut v = 7u32;
        (0..n)
            .map(|_| {
                v = v.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                (v >> 24) as u8
            })
            .collect()
    }

    #[test]
    fn only_the_right_code_opens_it() {
        let room = Room::new("code");
        let book = room.at("book.json");
        let key = make(&book, "4711", EASY).unwrap();
        for wrong in ["4712", "", "471", "47110", " 4711"] {
            assert!(open(&book, wrong).unwrap().is_none(), "{wrong}");
        }
        assert_eq!(*open(&book, "4711").unwrap().unwrap(), *key);
        assert!(make(&book, "0000", EASY).is_err(), "one that is there is never written over");
        change(&book, &key, "a long sentence", EASY).unwrap();
        assert!(open(&book, "4711").unwrap().is_none());
        assert_eq!(*open(&book, "a long sentence").unwrap().unwrap(), *key);
        let said = std::fs::read_to_string(&book).unwrap();
        assert!(!said.contains(&hex(&key[..])) && !said.contains("sentence"));
    }

    #[test]
    fn the_secret_of_the_device_opens_it_until_it_is_switched_off() {
        let room = Room::new("device");
        let book = room.at("book.json");
        let key = make(&book, "4711", EASY).unwrap();
        assert!(!has_device(&book));
        let secret = device_on(&book, &key).unwrap();
        assert!(has_device(&book));
        assert_eq!(*open_device(&book, &secret[..]).unwrap().unwrap(), *key);
        assert!(open_device(&book, &[0; 32]).unwrap().is_none());
        assert!(open_device(&book, b"short").is_err());
        device_off(&book).unwrap();
        assert!(open_device(&book, &secret[..]).unwrap().is_none());
        assert!(open(&book, "4711").unwrap().is_some(), "the code is always the way back");
    }

    #[test]
    fn files_of_every_size_come_back_as_they_were() {
        let room = Room::new("sizes");
        let key = make(&room.at("book.json"), "1", EASY).unwrap();
        for n in [0, 1, PIECE - 1, PIECE, PIECE + 1, PIECE * 3, PIECE * 3 + 77] {
            let data = noise(n);
            std::fs::write(room.at("plain"), &data).unwrap();
            assert_eq!(put(&key, &room.at("plain"), &room.at("a")).unwrap(), n as u64);
            assert_eq!(get_bytes(&key, &room.at("a")).unwrap(), data, "{n}");
            get(&key, &room.at("a"), &room.at("back")).unwrap();
            assert_eq!(std::fs::read(room.at("back")).unwrap(), data);
            let packed = std::fs::read(room.at("a")).unwrap();
            assert_eq!(packed.len(), 25 + n + SEAL * (n.div_ceil(PIECE)).max(1));
            if n > 64 {
                assert!(!packed.windows(24).any(|w| w == &data[8..32]), "nothing of it is to be read");
            }
        }
    }

    #[test]
    fn a_wrong_key_opens_no_file() {
        let room = Room::new("key");
        let (a, b) = (make(&room.at("a.json"), "1", EASY).unwrap(), make(&room.at("b.json"), "1", EASY).unwrap());
        put_bytes(&a, b"a face", &room.at("x")).unwrap();
        assert!(matches!(get_bytes(&b, &room.at("x")), Err(Trouble::Damaged)));
        assert!(matches!(get(&b, &room.at("x"), &room.at("out")), Err(Trouble::Damaged)));
        assert!(!room.at("out").exists() && !room.at("out.part").exists());
    }

    #[test]
    fn a_cut_or_changed_file_harms_only_itself() {
        let room = Room::new("cut");
        let key = make(&room.at("book.json"), "1", EASY).unwrap();
        let data = noise(PIECE * 2 + 500);
        put_bytes(&key, &data, &room.at("a")).unwrap();
        put_bytes(&key, b"another one", &room.at("b")).unwrap();
        let whole = std::fs::read(room.at("a")).unwrap();
        let piece = PIECE + SEAL;
        // Cut in a piece, cut between two pieces, one bit turned, two pieces swapped, a piece left out, one more at the end.
        let mut turned = whole.clone();
        turned[25 + 70] ^= 1;
        let swapped =
            [&whole[..25], &whole[25 + piece..25 + piece * 2], &whole[25..25 + piece], &whole[25 + piece * 2..]]
                .concat();
        let left = [&whole[..25], &whole[25 + piece..]].concat();
        let more = [&whole[..], &whole[25 + piece * 2..]].concat();
        for bad in [
            &whole[..whole.len() - 9],
            &whole[..25 + piece],
            &whole[..25 + piece * 2],
            &whole[..10],
            b"",
            &turned,
            &swapped,
            &left,
            &more,
        ] {
            std::fs::write(room.at("a"), bad).unwrap();
            assert!(matches!(get_bytes(&key, &room.at("a")), Err(Trouble::Damaged)), "{} bytes", bad.len());
            assert_eq!(get_bytes(&key, &room.at("b")).unwrap(), b"another one");
        }
    }

    #[test]
    fn numbers_from_a_stranger_do_not_eat_the_memory() {
        let room = Room::new("numbers");
        let book = room.at("book.json");
        make(&book, "1", EASY).unwrap();
        let said = std::fs::read_to_string(&book).unwrap().replace("\"kib\": 64", "\"kib\": 4000000000");
        std::fs::write(&book, said).unwrap();
        assert!(matches!(open(&book, "1"), Err(Trouble::Damaged)));
        std::fs::write(&book, "[]").unwrap();
        assert!(matches!(open(&book, "1"), Err(Trouble::Damaged)));
    }

    #[test]
    fn a_locked_album_gives_nothing() {
        hold_open(None);
        assert!(matches!(with_key(|_| Ok(())), Err(Trouble::Locked)));
        hold_open(Some(Zeroizing::new([1; 32])));
        assert!(is_open() && with_key(|k| Ok(k[0])).unwrap() == 1);
        hold_open(None);
        assert!(!is_open());
    }
}
