//! Colour as Android hands it over: blue and red in planes of their own, with any distance between two numbers and with
//! space at the end of the rows. The engine takes them beside each other, blue first (NV12).

/// The two colour planes of a frame. Both have rows of `line` bytes with a number each `step` bytes, and the last row
/// may end with its last number.
#[derive(Clone, Copy, Debug)]
pub struct Colours<'a> {
    pub blue: &'a [u8],
    pub red: &'a [u8],
    pub line: usize,
    pub step: usize,
}

impl Colours<'_> {
    /// Red follows each blue in the same memory, which is what the engine wants already.
    pub fn is_ready(&self) -> bool {
        self.step == 2 && self.red.as_ptr() as usize == self.blue.as_ptr() as usize + 1
    }

    /// Puts blue and red beside each other, `size` pairs across and down, without space at the end of the rows.
    /// `false` when the planes are too small for that.
    pub fn beside(&self, size: (usize, usize), out: &mut Vec<u8>) -> bool {
        let (wide, high) = size;
        if wide == 0 || high == 0 || self.step == 0 {
            return false;
        }
        let row = (wide - 1) * self.step + 1;
        let need = self.line * (high - 1) + row;
        if self.line < row || self.blue.len() < need || self.red.len() < need {
            return false;
        }
        out.resize(wide * high * 2, 0);
        // Most phones have red before blue in one memory (NV21). Then each pair only changes places, which is quick.
        let swapped = self.step == 2 && self.blue.as_ptr() as usize == self.red.as_ptr() as usize + 1;
        for (y, pairs) in out.chunks_exact_mut(wide * 2).enumerate() {
            let at = y * self.line;
            let (blue, red) = (&self.blue[at..at + row], &self.red[at..at + row]);
            let pairs = pairs.as_chunks_mut::<2>().0;
            if swapped {
                // The last blue lies one byte behind the end of the red row, so the last pair is made by itself.
                for (to, from) in pairs.iter_mut().zip(red.as_chunks::<2>().0) {
                    *to = [from[1], from[0]];
                }
                pairs[wide - 1] = [blue[row - 1], red[row - 1]];
            } else {
                for (to, (b, r)) in
                    pairs.iter_mut().zip(blue.iter().step_by(self.step).zip(red.iter().step_by(self.step)))
                {
                    *to = [*b, *r];
                }
            }
        }
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 3 by 2 pairs: blue is 10, 11, 12 and 20, 21, 22, red is a hundred more.
    const WANT: [u8; 12] = [10, 110, 11, 111, 12, 112, 20, 120, 21, 121, 22, 122];

    fn joined(c: Colours<'_>) -> Vec<u8> {
        let mut out = vec![7; 99];
        assert!(c.beside((3, 2), &mut out));
        out
    }

    #[test]
    fn planes_of_their_own_with_space_at_the_end() {
        let blue = [10, 11, 12, 0, 0, 20, 21, 22];
        let red = [110, 111, 112, 0, 0, 120, 121, 122];
        let c = Colours { blue: &blue, red: &red, line: 5, step: 1 };
        assert!(!c.is_ready());
        assert_eq!(joined(c), WANT);
    }

    #[test]
    fn red_before_blue_in_one_memory() {
        // NV21 with two bytes of space. The plane of blue starts one byte later and both end with their last number.
        let all = [110, 10, 111, 11, 112, 12, 0, 0, 120, 20, 121, 21, 122, 22];
        let c = Colours { blue: &all[1..], red: &all[..13], line: 8, step: 2 };
        assert!(!c.is_ready());
        assert_eq!(joined(c), WANT);
    }

    #[test]
    fn blue_before_red_in_one_memory_is_ready() {
        let all = [10, 110, 11, 111, 12, 112, 0, 0, 20, 120, 21, 121, 22, 122];
        let c = Colours { blue: &all[..13], red: &all[1..], line: 8, step: 2 };
        assert!(c.is_ready());
        assert_eq!(joined(c), WANT);
    }

    #[test]
    fn numbers_far_from_each_other_in_two_memories() {
        let blue = [10, 9, 11, 9, 12, 9, 20, 9, 21, 9, 22];
        let red = [110, 9, 111, 9, 112, 9, 120, 9, 121, 9, 122];
        assert_eq!(joined(Colours { blue: &blue, red: &red, line: 6, step: 2 }), WANT);
    }

    #[test]
    fn too_small_planes_are_refused() {
        let mut out = Vec::new();
        let c = |n: usize, line| Colours { blue: &[0; 20][..n], red: &[0; 20], line, step: 2 };
        assert!(c(13, 8).beside((3, 2), &mut out));
        assert!(!c(12, 8).beside((3, 2), &mut out));
        assert!(!c(20, 4).beside((3, 2), &mut out), "rows shorter than their numbers");
        assert!(!c(20, 8).beside((0, 2), &mut out));
    }
}
