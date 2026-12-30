//! The old JPEG that loses nothing (ITU T.81, process 14). DNG files pack the numbers of the sensor with it.

#[derive(Debug, PartialEq)]
pub enum Wrong {
    /// A JPEG of another kind.
    Other,
    Broken,
}

/// For the next 16 bits: how many of them belong to the code, and what it says.
struct Codes(Vec<(u8, u8)>);
impl Codes {
    fn read(counts: &[u8], values: &[u8]) -> Option<Self> {
        let mut fast = vec![(0, 0); 1 << 16];
        let (mut code, mut next) = (0usize, 0);
        for (i, &n) in counts.iter().enumerate() {
            let left = 15 - i;
            for _ in 0..n {
                let from = code << left;
                fast.get_mut(from..from + (1 << left))?.fill((i as u8 + 1, *values.get(next)?));
                code += 1;
                next += 1;
            }
            code <<= 1;
        }
        Some(Self(fast))
    }
}

struct Bits<'a> {
    b: &'a [u8],
    at: usize,
    hold: u64,
    have: u32,
}
impl Bits<'_> {
    /// Makes sure that 32 bits are there. After the end come zeros.
    fn fill(&mut self) {
        while self.have <= 56 - 8 {
            let v = self.b.get(self.at).copied().unwrap_or(0);
            if v == 0xFF {
                if self.b.get(self.at + 1) == Some(&0) {
                    self.at += 2;
                } else {
                    // The next word of the file. The numbers end here.
                    self.hold <<= 8;
                    self.have += 8;
                    continue;
                }
            } else {
                self.at += 1;
            }
            self.hold = self.hold << 8 | u64::from(v);
            self.have += 8;
        }
    }

    /// How far the next number is from what was expected.
    fn step(&mut self, codes: &Codes) -> Option<i32> {
        self.fill();
        let (len, size) = codes.0[(self.hold >> (self.have - 16)) as usize & 0xFFFF];
        if len == 0 || size > 16 {
            return None;
        }
        self.have -= u32::from(len);
        match size {
            0 => Some(0),
            16 => Some(32_768),
            _ => {
                self.have -= u32::from(size);
                let v = (self.hold >> self.have) as i32 & ((1 << size) - 1);
                Some(if v < 1 << (size - 1) { v - (1 << size) + 1 } else { v })
            }
        }
    }
}

/// Reads `want` numbers. How the file says they are spread over rows and colours does not matter: a mosaic often comes as
/// two colours in half the width.
pub fn unpack(b: &[u8], want: usize) -> Result<Vec<u16>, Wrong> {
    let two = |at: usize| Some(usize::from(*b.get(at)?) << 8 | usize::from(*b.get(at + 1)?));
    if !b.starts_with(&[0xFF, 0xD8]) {
        return Err(Wrong::Broken);
    }
    let mut tables: [Option<Codes>; 4] = [None, None, None, None];
    let mut size = None;
    let mut at = 2;
    loop {
        while b.get(at + 1) == Some(&0xFF) {
            at += 1;
        }
        let (word, len) = (two(at).ok_or(Wrong::Broken)?, two(at + 2).ok_or(Wrong::Broken)?);
        let part = b.get(at + 4..at + 2 + len.max(2)).ok_or(Wrong::Broken)?;
        match word {
            0xFFC4 => {
                let mut rest = part;
                while let Some((head, more)) = rest.split_at_checked(17) {
                    let n = head[1..].iter().map(|v| usize::from(*v)).sum::<usize>();
                    let values = more.get(..n).ok_or(Wrong::Broken)?;
                    let place = tables.get_mut(usize::from(head[0] & 15)).ok_or(Wrong::Broken)?;
                    *place = Some(Codes::read(&head[1..], values).ok_or(Wrong::Broken)?);
                    rest = &more[n..];
                }
            }
            0xFFC3 => {
                let n = usize::from(*part.get(5).ok_or(Wrong::Broken)?);
                let (high, wide) = (two(at + 5).ok_or(Wrong::Broken)?, two(at + 7).ok_or(Wrong::Broken)?);
                // Colours in less than full size do not come up in a RAW.
                if part.len() < 6 + n * 3 || (0..n).any(|i| part[7 + i * 3] != 0x11) {
                    return Err(Wrong::Other);
                }
                size = Some((part[0], high, wide, n));
            }
            0xFFC0..=0xFFCF => return Err(Wrong::Other),
            // Points to start anew are allowed and nobody writes them.
            0xFFDD if part.iter().any(|v| *v != 0) => return Err(Wrong::Other),
            0xFFDA => {
                let (deep, high, wide, n) = size.ok_or(Wrong::Broken)?;
                if part.len() < 4 + n * 2
                    || usize::from(part[0]) != n
                    || !(1..=4).contains(&n)
                    || !(2..=16).contains(&deep)
                {
                    return Err(Wrong::Broken);
                }
                let (guess, shift) = (part[1 + n * 2], part[3 + n * 2] & 15);
                let mut codes = Vec::new();
                for i in 0..n {
                    let t = tables.get(usize::from(part[2 + i * 2] >> 4)).and_then(Option::as_ref);
                    codes.push(t.ok_or(Wrong::Broken)?);
                }
                let row = wide * n;
                if row == 0 || row.checked_mul(high) != Some(want) || !(1..=7).contains(&guess) || shift >= deep {
                    return Err(Wrong::Broken);
                }
                let mut bits = Bits { b, at: at + 2 + len, hold: 0, have: 0 };
                return numbers(&mut bits, &codes, (row, want), guess, 1 << (deep - shift - 1))
                    .map(|v| if shift > 0 { v.iter().map(|v| v << shift).collect() } else { v })
                    .ok_or(Wrong::Broken);
            }
            0xFFD9 => return Err(Wrong::Broken),
            _ => {}
        }
        at += 2 + len;
    }
}

fn numbers(
    bits: &mut Bits<'_>,
    codes: &[&Codes],
    (row, want): (usize, usize),
    guess: u8,
    middle: i32,
) -> Option<Vec<u16>> {
    let n = codes.len();
    let mut out = vec![0u16; want];
    for y in 0..want / row {
        let (above, now) = out.split_at_mut(y * row);
        let above = above.get(y.wrapping_sub(1).wrapping_mul(row)..).unwrap_or(&[]);
        for x in 0..row {
            let left = |now: &[u16]| i32::from(now[x - n]);
            let expected = if y == 0 {
                if x < n { middle } else { left(now) }
            } else if x < n {
                i32::from(above[x])
            } else {
                let (a, b, c) = (left(now), i32::from(above[x]), i32::from(above[x - n]));
                match guess {
                    1 => a,
                    2 => b,
                    3 => c,
                    4 => a + b - c,
                    5 => a + ((b - c) >> 1),
                    6 => b + ((a - c) >> 1),
                    _ => (a + b) >> 1,
                }
            };
            now[x] = (expected + bits.step(codes[x % n])?) as u16;
        }
    }
    Some(out)
}

#[cfg(test)]
pub mod tests {
    use super::*;

    /// Packs numbers of 16 bits, with one plain table: each size has a code of 5 bits.
    pub fn pack(v: &[u16], wide: usize, high: usize, n: usize, guess: u8) -> Vec<u8> {
        let mut out = vec![0xFF, 0xD8, 0xFF, 0xC3, 0, (8 + n * 3) as u8, 16];
        out.extend([(high >> 8) as u8, high as u8, (wide >> 8) as u8, wide as u8, n as u8]);
        (0..n).for_each(|i| out.extend([i as u8, 0x11, 0]));
        out.extend([0xFF, 0xC4, 0, 19 + 17, 0, 0, 0, 0, 0, 17, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
        out.extend(0..17u8);
        out.extend([0xFF, 0xDA, 0, (6 + n * 2) as u8, n as u8]);
        (0..n).for_each(|i| out.extend([i as u8, 0]));
        out.extend([guess, 0, 0]);
        let (mut hold, mut have) = (0u64, 0);
        let mut put = |v: u64, len: u32| {
            hold = hold << len | v;
            have += len;
            while have >= 8 {
                have -= 8;
                let b = (hold >> have) as u8;
                out.push(b);
                if b == 0xFF {
                    out.push(0);
                }
            }
        };
        let row = wide * n;
        for (i, now) in v.iter().enumerate() {
            let (x, y) = (i % row, i / row);
            let at = |i: usize| i32::from(v[i]);
            let expected = match (y, x < n) {
                (0, true) => 1 << 15,
                (0, false) => at(i - n),
                (_, true) => at(i - row),
                _ => {
                    let (a, b, c) = (at(i - n), at(i - row), at(i - row - n));
                    [a, b, c, a + b - c, a + ((b - c) >> 1), b + ((a - c) >> 1), (a + b) >> 1][usize::from(guess) - 1]
                }
            };
            let far = i32::from((i32::from(*now) - expected) as i16);
            if far == -32_768 {
                put(16, 5);
                continue;
            }
            let size = 32 - far.unsigned_abs().leading_zeros();
            put(u64::from(size), 5);
            if size > 0 {
                let bits = if far < 0 { far + (1 << size) - 1 } else { far };
                put(bits as u64, size);
            }
        }
        put(0, 7);
        out.extend([0xFF, 0xD9]);
        out
    }

    #[test]
    fn numbers_come_back_with_every_guess() {
        let mut seed = 7u32;
        let v: Vec<u16> = (0..40 * 30)
            .map(|i| {
                seed = seed.wrapping_mul(1_103_515_245).wrapping_add(12_345);
                // Smooth, and wild now and then.
                if i % 11 == 0 { (seed >> 16) as u16 } else { 3000 + (i % 40) as u16 * 50 + (seed >> 28) as u16 }
            })
            .collect();
        for guess in 1..=7 {
            assert_eq!(unpack(&pack(&v, 40, 30, 1, guess), 1200).as_ref(), Ok(&v), "guess {guess}");
            assert_eq!(unpack(&pack(&v, 20, 30, 2, guess), 1200).as_ref(), Ok(&v), "two colours, guess {guess}");
        }
    }

    #[test]
    fn another_size_or_kind_is_refused() {
        let whole = pack(&[5; 64], 8, 8, 1, 1);
        assert_eq!(unpack(&whole, 63), Err(Wrong::Broken));
        let mut other = whole.clone();
        other[3] = 0xC0;
        assert_eq!(unpack(&other, 64), Err(Wrong::Other));
        for n in 0..whole.len() {
            let _ = unpack(&whole[..n], 64);
        }
    }
}
