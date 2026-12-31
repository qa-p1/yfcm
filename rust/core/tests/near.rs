//! Two devices that know the same few digits get the same keys, and nobody else does.
#![allow(clippy::unwrap_used)]
use yfcm_core::near::{Near, NearTrouble, Seal};

fn meet(a: &str, b: &str) -> Result<(Near, Near), NearTrouble> {
    let (mut guest, one) = Near::begin(a, true);
    let (mut host, two) = Near::begin(b, false);
    guest.hear(&two)?;
    host.hear(&one)?;
    // The guest proves first that it knows the code, so a stranger spends a try before learning anything.
    host.check(&guest.proof()?)?;
    guest.check(&host.proof()?)?;
    Ok((guest, host))
}

fn seals(n: Near) -> (Seal, Seal) {
    n.seals().unwrap()
}

#[test]
fn the_same_code_makes_a_channel_in_both_directions() {
    let (guest, host) = meet("482913", "482913").unwrap();
    let ((mut out, mut into), (mut back, mut get)) = (seals(guest), seals(host));
    for n in 0..5u8 {
        let word = vec![n; 3000 * n as usize];
        let closed = out.close(&word).unwrap();
        assert_eq!(closed.len(), word.len() + 16);
        assert!(word.is_empty() || !closed.windows(word.len()).any(|w| w == word));
        assert_eq!(get.open(&closed).unwrap(), word);
        let closed = back.close(&word).unwrap();
        assert_eq!(into.open(&closed).unwrap(), word);
    }
}

#[test]
fn another_code_opens_nothing() {
    assert_eq!(meet("482913", "482914").err(), Some(NearTrouble::WrongCode));
}

#[test]
fn a_proof_does_not_come_back_as_an_answer() {
    let (mut guest, one) = Near::begin("482913", true);
    let (mut host, two) = Near::begin("482913", false);
    guest.hear(&two).unwrap();
    host.hear(&one).unwrap();
    let mine = guest.proof().unwrap();
    assert_eq!(guest.check(&mine).err(), Some(NearTrouble::WrongCode));
}

#[test]
fn nothing_is_sealed_before_the_other_one_proved_the_code() {
    let (mut guest, _) = Near::begin("482913", true);
    let (_, two) = Near::begin("482913", false);
    guest.hear(&two).unwrap();
    guest.proof().unwrap();
    assert!(guest.seals().is_err());
}

#[test]
fn what_was_changed_repeated_or_left_out_is_refused() {
    let (guest, host) = meet("1", "1").unwrap();
    let ((mut out, _), (_, mut get)) = (seals(guest), seals(host));
    let one = out.close(b"one").unwrap();
    let two = out.close(b"two").unwrap();
    // One left out.
    assert!(get.open(&two).is_err());
    assert_eq!(get.open(&one).unwrap(), b"one");
    // One again.
    assert!(get.open(&one).is_err());
    let mut bent = two.clone();
    bent[1] ^= 1;
    assert!(get.open(&bent).is_err());
    assert!(get.open(b"short").is_err());
    assert_eq!(get.open(&two).unwrap(), b"two");
}

#[test]
fn rubbish_in_the_first_words_is_an_error_and_no_crash() {
    for wrong in [&b""[..], &[0; 4], &[0; 33], &[255; 33], &[7; 400]] {
        let (mut host, _) = Near::begin("1", false);
        assert!(host.hear(wrong).is_err(), "{wrong:?}");
        assert!(host.proof().is_err());
    }
}
