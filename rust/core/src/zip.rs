//! Files out of a ZIP, for folders of colour tables. Only what those need: stored and deflated files, no passwords.

/// The most that one file may have. A table of 65 steps has about eight megabytes.
const MOST: usize = 64 << 20;

fn n(b: &[u8], at: usize, len: usize) -> Option<usize> {
    let b = b.get(at..at + len)?;
    Some(b.iter().rev().fold(0, |v, x| v << 8 | *x as usize))
}

/// Names and contents of the files whose name `wanted` likes. `None` when it is no ZIP.
pub fn unzip(data: &[u8], wanted: impl Fn(&str) -> bool) -> Option<Vec<(String, Vec<u8>)>> {
    // The list of files stands at the end, before a remark that nobody writes.
    let from = data.len().saturating_sub(66_000);
    let end = data[from..].windows(4).rposition(|w| w == b"PK\x05\x06")? + from;
    let (count, mut at) = (n(data, end + 10, 2)?, n(data, end + 16, 4)?);
    let mut out = Vec::new();
    for _ in 0..count {
        if data.get(at..at + 4)? != b"PK\x01\x02" {
            break;
        }
        let (flags, how) = (n(data, at + 8, 2)?, n(data, at + 10, 2)?);
        let (packed, size) = (n(data, at + 20, 4)?, n(data, at + 24, 4)?);
        let (name, more, remark) = (n(data, at + 28, 2)?, n(data, at + 30, 2)?, n(data, at + 32, 2)?);
        let local = n(data, at + 42, 4)?;
        let title = String::from_utf8_lossy(data.get(at + 46..at + 46 + name)?).into_owned();
        at += 46 + name + more + remark;
        // A Mac puts a shadow of each file beside it.
        let shadow = title.starts_with("__MACOSX/") || title.rsplit('/').next().is_some_and(|f| f.starts_with("._"));
        if title.ends_with('/') || shadow || flags & 1 == 1 || size > MOST || !wanted(&title) {
            continue;
        }
        let Some(start) = n(data, local + 26, 2).zip(n(data, local + 28, 2)).map(|(a, b)| local + 30 + a + b) else {
            continue;
        };
        let Some(raw) = data.get(start..start + packed) else { continue };
        let whole = match how {
            0 => Some(raw.to_vec()),
            8 => miniz_oxide::inflate::decompress_to_vec_with_limit(raw, MOST).ok(),
            _ => None,
        };
        out.extend(whole.map(|w| (title, w)));
    }
    Some(out)
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    /// A ZIP of our own, for the tests.
    pub fn zip(files: &[(&str, &[u8], bool)]) -> Vec<u8> {
        let (mut out, mut list) = (Vec::new(), Vec::new());
        for (name, data, packed) in files {
            let at = out.len() as u32;
            let body = if *packed { miniz_oxide::deflate::compress_to_vec(data, 6) } else { data.to_vec() };
            let how = if *packed { 8u16 } else { 0 };
            let sizes = [body.len() as u32, data.len() as u32].map(u32::to_le_bytes).concat();
            out.extend([b"PK\x03\x04\x14\0\0\0".as_slice(), &how.to_le_bytes(), &[0; 8], &sizes].concat());
            out.extend([(name.len() as u16).to_le_bytes(), [0, 0]].concat());
            out.extend([name.as_bytes(), &body].concat());
            list.extend([b"PK\x01\x02\x14\0\x14\0\0\0".as_slice(), &how.to_le_bytes(), &[0; 8], &sizes].concat());
            list.extend(
                [(name.len() as u16).to_le_bytes().as_slice(), &[0; 12], &at.to_le_bytes(), name.as_bytes()].concat(),
            );
        }
        let (at, long, count) = (out.len() as u32, list.len() as u32, files.len() as u16);
        out.extend(list);
        out.extend([b"PK\x05\x06\0\0\0\0".as_slice(), &count.to_le_bytes(), &count.to_le_bytes()].concat());
        out.extend([&long.to_le_bytes()[..], &at.to_le_bytes(), &[0, 0]].concat());
        out
    }

    #[test]
    fn files_come_out_as_they_went_in() {
        let long = "0.5 0.25 1\n".repeat(500);
        let z = zip(&[
            ("a/one.cube", long.as_bytes(), true),
            ("two.cube", b"x", false),
            ("a/._one.cube", b"y", false),
            ("read.txt", b"z", true),
        ]);
        let got = unzip(&z, |n| n.ends_with(".cube")).unwrap();
        assert_eq!(got, [("a/one.cube".to_owned(), long.into_bytes()), ("two.cube".to_owned(), b"x".to_vec())]);
        assert_eq!(unzip(b"no zip at all", |_| true), None);
        assert!(unzip(&z[..z.len() - 40], |_| true).is_none());
    }
}
