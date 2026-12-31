//! The private album for Dart. The key stays in Rust; Dart sees only whether it is open.
use std::path::Path;

use crate::vault::{self as v, Hard};

fn said<T>(r: Result<T, v::Trouble>) -> Result<T, String> {
    r.map_err(|e| e.to_string())
}

/// Makes the album with a code, and leaves it open.
pub fn vault_make(book: String, code: String) -> Result<(), String> {
    let key = said(v::make(Path::new(&book), &code, Hard::USUAL))?;
    v::hold_open(Some(key));
    Ok(())
}

/// False when the code is wrong.
pub fn vault_open(book: String, code: String) -> Result<bool, String> {
    let key = said(v::open(Path::new(&book), &code))?;
    let ok = key.is_some();
    if ok {
        v::hold_open(key);
    }
    Ok(ok)
}

/// The same with the secret that the system kept.
pub fn vault_open_device(book: String, secret: Vec<u8>) -> Result<bool, String> {
    let key = said(v::open_device(Path::new(&book), &secret))?;
    let ok = key.is_some();
    if ok {
        v::hold_open(key);
    }
    Ok(ok)
}

pub fn vault_code(book: String, code: String) -> Result<(), String> {
    said(v::with_key(|k| v::change(Path::new(&book), k, &code, Hard::USUAL)))
}

/// A new secret for the key store of the system. The one before opens nothing any more.
pub fn vault_device(book: String) -> Result<Vec<u8>, String> {
    said(v::with_key(|k| v::device_on(Path::new(&book), k))).map(|s| s.to_vec())
}

pub fn vault_device_off(book: String) -> Result<(), String> {
    said(v::device_off(Path::new(&book)))
}

#[flutter_rust_bridge::frb(sync)]
pub fn vault_has_device(book: String) -> bool {
    v::has_device(Path::new(&book))
}

#[flutter_rust_bridge::frb(sync)]
pub fn vault_lock() {
    v::hold_open(None);
}

#[flutter_rust_bridge::frb(sync)]
pub fn vault_is_open() -> bool {
    v::is_open()
}

/// Packs a file and compares it with the first one.
pub fn vault_put(from: String, to: String) -> Result<u64, String> {
    said(v::with_key(|k| v::put(k, Path::new(&from), Path::new(&to))))
}

pub fn vault_put_bytes(bytes: Vec<u8>, to: String) -> Result<(), String> {
    said(v::with_key(|k| v::put_bytes(k, &bytes, Path::new(&to))))
}

pub fn vault_get(from: String, to: String) -> Result<u64, String> {
    said(v::with_key(|k| v::get(k, Path::new(&from), Path::new(&to))))
}

pub fn vault_bytes(from: String) -> Result<Vec<u8>, String> {
    said(v::with_key(|k| v::get_bytes(k, Path::new(&from))))
}
