use crate::EngineError;

/// Light of a picture: width, height, and red, green, blue and one unused half float for each pixel.
pub type Light = (u32, u32, Vec<half::f16>);

/// Reads a Radiance picture (`.hdr`). It holds real light and not a finished picture.
pub fn read_hdr(data: &[u8]) -> Result<Light, EngineError> {
    let bad = |s: &str| EngineError::Size(format!("this is not a whole .hdr picture: {s}"));
    let head = data.windows(2).position(|w| w == b"\n\n").ok_or_else(|| bad("no end of the head"))? + 2;
    let end = head + data[head..].iter().position(|b| *b == b'\n').ok_or_else(|| bad("no size"))?;
    let size = std::str::from_utf8(&data[head..end]).map_err(|_| bad("no size"))?;
    let [_, high, _, wide] = size.split(' ').collect::<Vec<_>>()[..] else { return Err(bad("no size")) };
    let (Ok(w), Ok(h)) = (wide.parse::<usize>(), high.parse::<usize>()) else { return Err(bad("no size")) };
    if w == 0 || h == 0 || w > 32_767 || h > 32_767 {
        return Err(bad("a strange size"));
    }
    let mut bytes = data[end + 1..].iter().copied();
    let mut next = || bytes.next().ok_or_else(|| bad("it ends too early"));
    let mut out = vec![half::f16::ONE; w * h * 4];
    let mut line = vec![0u8; w * 4];
    for y in 0..h {
        if (next()?, next()?) != (2, 2) {
            return Err(bad("an old way of packing"));
        }
        next()?;
        next()?;
        let mut i = 0;
        while i < line.len() {
            let n = usize::from(next()?);
            let (same, n) = if n > 128 { (true, n - 128) } else { (false, n) };
            let part = line.get_mut(i..i + n).ok_or_else(|| bad("a line is too long"))?;
            if same {
                part.fill(next()?);
            } else {
                for v in part {
                    *v = next()?;
                }
            }
            i += n;
        }
        for x in 0..w {
            let e = 2f32.powi(i32::from(line[3 * w + x]) - 136);
            for c in 0..3 {
                out[(y * w + x) * 4 + c] = half::f16::from_f32(f32::from(line[c * w + x]) * e);
            }
        }
    }
    Ok((w as u32, h as u32, out))
}

#[cfg(test)]
mod tests {
    use super::read_hdr;

    #[test]
    fn a_broken_file_is_an_error() {
        let whole = include_bytes!("../../../test/scenes/day.hdr");
        assert_eq!(read_hdr(whole).map(|l| (l.0, l.1, l.2.len())), Ok((480, 360, 480 * 360 * 4)));
        for part in [&whole[..0], &whole[..20], &whole[..60], &whole[..5000]] {
            assert!(read_hdr(part).is_err());
        }
        let mut long = whole.to_vec();
        let first = long.len() - 480 * 4;
        long[first..].fill(255);
        assert!(read_hdr(&long).is_err());
    }
}
