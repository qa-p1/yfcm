//! A secret channel between two devices of one person, out of a few digits that both know. No sockets here.
//!
//! SPAKE2 turns the digits into a strong key without giving anybody who listens a chance to try all digits at home.
//! Then both prove that they have the same key, the guest first, and everything after that goes through
//! ChaCha20-Poly1305 with a key for each direction and a number for each packet.
use chacha20poly1305::{
    ChaCha20Poly1305, KeyInit, Nonce,
    aead::{Aead, Payload},
};
use hkdf::Hkdf;
use sha2::Sha256;
use spake2::{Ed25519Group, Identity, Password, Spake2};
use subtle::ConstantTimeEq;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum NearTrouble {
    /// The other one has another code, or is somebody else.
    WrongCode,
    /// The words came in a wrong order, or something was changed on the way.
    Broken,
}
impl std::fmt::Display for NearTrouble {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(match self {
            Self::WrongCode => "another code",
            Self::Broken => "broken",
        })
    }
}
impl std::error::Error for NearTrouble {}

const GUEST: &[u8] = b"yfcm near 1 guest";
const HOST: &[u8] = b"yfcm near 1 host";

struct Keys {
    /// What proves each side, then the key of each direction. The guest is the first of both.
    proofs: [[u8; 32]; 2],
    ways: [[u8; 32]; 2],
}
impl Keys {
    fn of(shared: &[u8]) -> Result<Self, NearTrouble> {
        let from = Hkdf::<Sha256>::new(Some(b"yfcm near 1"), shared);
        let part = |name: &[u8]| {
            let mut out = [0; 32];
            from.expand(name, &mut out).map(|()| out).map_err(|_| NearTrouble::Broken)
        };
        Ok(Self {
            proofs: [part(b"proof of the guest")?, part(b"proof of the host")?],
            ways: [part(b"guest to host")?, part(b"host to guest")?],
        })
    }
}

/// One side while the two get to know each other: `hear` the first words of the other, then `proof` and `check`.
pub struct Near {
    guest: bool,
    begun: Option<Spake2<Ed25519Group>>,
    keys: Option<Keys>,
    sure: bool,
}
impl Near {
    /// The guest is the one that comes, the host the one that shows the code. Gives the first words for the other one.
    pub fn begin(code: &str, guest: bool) -> (Self, Vec<u8>) {
        let (code, a, b) = (Password::new(code.as_bytes()), Identity::new(GUEST), Identity::new(HOST));
        let (begun, words) = if guest {
            Spake2::<Ed25519Group>::start_a(&code, &a, &b)
        } else {
            Spake2::<Ed25519Group>::start_b(&code, &a, &b)
        };
        (Self { guest, begun: Some(begun), keys: None, sure: false }, words)
    }

    pub fn hear(&mut self, words: &[u8]) -> Result<(), NearTrouble> {
        let begun = self.begun.take().ok_or(NearTrouble::Broken)?;
        let shared = begun.finish(words).map_err(|_| NearTrouble::Broken)?;
        self.keys = Some(Keys::of(&shared)?);
        Ok(())
    }

    /// What shows the other one that this one knows the code.
    pub fn proof(&self) -> Result<[u8; 32], NearTrouble> {
        self.keys.as_ref().map(|k| k.proofs[usize::from(!self.guest)]).ok_or(NearTrouble::Broken)
    }

    pub fn check(&mut self, proof: &[u8]) -> Result<(), NearTrouble> {
        let keys = self.keys.as_ref().ok_or(NearTrouble::Broken)?;
        self.sure = bool::from(keys.proofs[usize::from(self.guest)].ct_eq(proof));
        if self.sure { Ok(()) } else { Err(NearTrouble::WrongCode) }
    }

    /// What closes packets for the other one, and what opens those that come. Only after a good [`Self::check`].
    pub fn seals(self) -> Result<(Seal, Seal), NearTrouble> {
        let keys = self.keys.filter(|_| self.sure).ok_or(NearTrouble::Broken)?;
        let (out, into) = if self.guest { (0, 1) } else { (1, 0) };
        Ok((Seal::new(&keys.ways[out]), Seal::new(&keys.ways[into])))
    }
}

/// One direction. Packets are counted, so one that was left out, repeated or changed does not open.
pub struct Seal {
    key: ChaCha20Poly1305,
    count: u64,
}
impl Seal {
    /// What a packet gets on top.
    pub const MORE: usize = 16;

    fn new(key: &[u8; 32]) -> Self {
        Self { key: ChaCha20Poly1305::new(key.into()), count: 0 }
    }

    fn nonce(&self) -> Nonce {
        let mut n = [0; 12];
        n[4..].copy_from_slice(&self.count.to_le_bytes());
        n.into()
    }

    pub fn close(&mut self, words: &[u8]) -> Result<Vec<u8>, NearTrouble> {
        let out = self.key.encrypt(&self.nonce(), Payload::from(words)).map_err(|_| NearTrouble::Broken)?;
        self.count = self.count.checked_add(1).ok_or(NearTrouble::Broken)?;
        Ok(out)
    }

    pub fn open(&mut self, closed: &[u8]) -> Result<Vec<u8>, NearTrouble> {
        let out = self.key.decrypt(&self.nonce(), Payload::from(closed)).map_err(|_| NearTrouble::Broken)?;
        self.count = self.count.checked_add(1).ok_or(NearTrouble::Broken)?;
        Ok(out)
    }
}
