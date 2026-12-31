//! What encoders of phones give (units behind `00 00 01`) in the form that a film file wants.

/// The units in a stream, without the marks between them.
fn units(b: &[u8]) -> Vec<&[u8]> {
    let mut marks = Vec::new();
    let mut i = 0;
    while i + 3 <= b.len() {
        if b[i] == 0 && b[i + 1] == 0 && b[i + 2] == 1 {
            marks.push(i);
            i += 3;
        } else {
            i += 1;
        }
    }
    (marks.iter().enumerate())
        .map(|(n, m)| {
            let end = marks.get(n + 1).copied().unwrap_or(b.len());
            let u = &b[m + 3..end];
            // Zeros at the end belong to the next mark.
            &u[..u.iter().rposition(|b| *b != 0).map_or(0, |e| e + 1)]
        })
        .filter(|u| !u.is_empty())
        .collect()
}

/// Puts the length of each unit in front of it, and leaves out the units that stand in the head of the film.
pub fn lengths(b: &[u8], hevc: bool, out: &mut Vec<u8>) {
    out.clear();
    for u in units(b) {
        let head = if hevc { (32..=35).contains(&(u[0] >> 1 & 0x3F)) } else { matches!(u[0] & 0x1F, 7..=9) };
        if !head {
            out.extend((u.len() as u32).to_be_bytes());
            out.extend(u);
        }
    }
}

/// `avcC` out of the setup of an H.264 encoder.
pub fn avcc(setup: &[u8]) -> Option<Vec<u8>> {
    let all = units(setup);
    let sps = all.iter().find(|u| u[0] & 0x1F == 7 && u.len() > 3)?;
    let pps = all.iter().find(|u| u[0] & 0x1F == 8)?;
    let mut out = vec![1, sps[1], sps[2], sps[3], 0xFF, 0xE1];
    out.extend((sps.len() as u16).to_be_bytes());
    out.extend(*sps);
    out.push(1);
    out.extend((pps.len() as u16).to_be_bytes());
    out.extend(*pps);
    if matches!(sps[1], 100 | 110 | 122 | 144) {
        // Four to two to nought, 8 bits.
        out.extend([0xFD, 0xF8, 0xF8, 0]);
    }
    Some(out)
}

/// Bits of a unit, without the bytes that only keep marks apart.
struct Bits {
    b: Vec<u8>,
    at: usize,
}
impl Bits {
    fn new(u: &[u8]) -> Self {
        let mut b = Vec::with_capacity(u.len());
        let mut zeros = 0;
        for x in u {
            if zeros >= 2 && *x == 3 {
                zeros = 0;
                continue;
            }
            zeros = if *x == 0 { zeros + 1 } else { 0 };
            b.push(*x);
        }
        Self { b, at: 0 }
    }
    fn bits(&mut self, n: usize) -> u32 {
        (0..n).fold(0, |v, _| {
            let bit = self.b.get(self.at / 8).map_or(0, |b| b >> (7 - self.at % 8) & 1);
            self.at += 1;
            v << 1 | u32::from(bit)
        })
    }
    /// A number that is as long as it is large.
    fn grown(&mut self) -> u32 {
        let mut n = 0;
        while n < 32 && self.bits(1) == 0 {
            n += 1;
        }
        if n >= 32 { 0 } else { (1u32 << n) - 1 + self.bits(n) }
    }
}

/// `hvcC` out of the setup of an HEVC encoder.
pub fn hvcc(setup: &[u8]) -> Option<Vec<u8>> {
    let all = units(setup);
    let of = |kind: u8| all.iter().filter(|u| u[0] >> 1 & 0x3F == kind && u.len() > 2).copied().collect::<Vec<_>>();
    let sets = [(32u8, of(32)), (33, of(33)), (34, of(34))];
    let sps = *sets[1].1.first()?;
    let mut b = Bits::new(sps);
    b.bits(16 + 4);
    let layers = b.bits(3);
    let nested = b.bits(1);
    // General profile, compatibility, constraints and level lie at a byte here.
    let general: Vec<u8> = b.b.get(b.at / 8..b.at / 8 + 12)?.to_vec();
    b.at += 96;
    let has: Vec<(u32, u32)> = (0..layers).map(|_| (b.bits(1), b.bits(1))).collect();
    if layers > 0 {
        b.bits(2 * (8 - layers as usize));
    }
    for (profile, level) in has {
        b.at += profile as usize * 88 + level as usize * 8;
    }
    b.grown();
    let chroma = b.grown();
    if chroma == 3 {
        b.bits(1);
    }
    b.grown();
    b.grown();
    if b.bits(1) == 1 {
        for _ in 0..4 {
            b.grown();
        }
    }
    let (light, colour) = (b.grown(), b.grown());
    let mut out = vec![1];
    out.extend(general);
    out.extend([0xF0, 0, 0xFC, 0xFC | chroma as u8 & 3, 0xF8 | light as u8 & 7, 0xF8 | colour as u8 & 7, 0, 0]);
    out.push(((layers as u8 + 1) << 3) | (nested as u8) << 2 | 3);
    out.push(sets.iter().filter(|s| !s.1.is_empty()).count() as u8);
    for (kind, units) in sets.iter().filter(|s| !s.1.is_empty()) {
        out.push(0x80 | kind);
        out.extend((units.len() as u16).to_be_bytes());
        for u in units {
            out.extend((u.len() as u16).to_be_bytes());
            out.extend(*u);
        }
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn units_lose_their_marks() {
        let b = [0, 0, 0, 1, 0x67, 66, 0, 30, 0, 0, 1, 0x68, 5, 0, 0, 0, 1, 0x65, 9, 9, 0, 0, 3, 1];
        assert_eq!(units(&b), [&[0x67, 66, 0, 30][..], &[0x68, 5], &[0x65, 9, 9, 0, 0, 3, 1]]);
        let mut out = Vec::new();
        lengths(&b, false, &mut out);
        assert_eq!(out, [0, 0, 0, 7, 0x65, 9, 9, 0, 0, 3, 1]);
        assert_eq!(avcc(&b).unwrap(), [1, 66, 0, 30, 255, 225, 0, 4, 0x67, 66, 0, 30, 1, 0, 2, 0x68, 5]);
        assert_eq!(avcc(&b[..9]), None);
        assert_eq!(hvcc(&b), None);
    }
}
