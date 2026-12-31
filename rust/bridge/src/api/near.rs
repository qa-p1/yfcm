//! The secret channel between two devices of one person. Dart has the sockets, this has the keys.
use std::{sync::Mutex, time::Duration};

use flutter_rust_bridge::frb;
use yfcm_core::near::{Near, Seal};

use super::own::Code;
use crate::rooms::{self, hold};

/// One end of a channel, from the first words to the last packet.
#[frb(opaque)]
pub struct NearKeys {
    meet: Mutex<Option<Near>>,
    words: Vec<u8>,
    out: Mutex<Option<Seal>>,
    into: Mutex<Option<Seal>>,
}
impl NearKeys {
    /// `guest` is the device that comes to the one that shows the code.
    #[frb(sync)]
    pub fn begin(code: String, guest: bool) -> NearKeys {
        let (near, words) = Near::begin(&code, guest);
        NearKeys { meet: Mutex::new(Some(near)), words, out: Mutex::new(None), into: Mutex::new(None) }
    }

    /// What the other one must hear first.
    #[frb(sync)]
    pub fn words(&self) -> Vec<u8> {
        self.words.clone()
    }

    #[frb(sync)]
    pub fn hear(&self, words: Vec<u8>) -> Result<(), String> {
        hold(&self.meet).as_mut().ok_or(LATE)?.hear(&words).map_err(|e| e.to_string())
    }

    #[frb(sync)]
    pub fn proof(&self) -> Result<Vec<u8>, String> {
        Ok(hold(&self.meet).as_ref().ok_or(LATE)?.proof().map_err(|e| e.to_string())?.to_vec())
    }

    /// Whether the other one knows the code.
    #[frb(sync)]
    pub fn check(&self, proof: Vec<u8>) -> bool {
        hold(&self.meet).as_mut().is_some_and(|n| n.check(&proof).is_ok())
    }

    /// Both are sure of each other. From now on there are packets.
    #[frb(sync)]
    pub fn ready(&self) -> Result<(), String> {
        let near = hold(&self.meet).take().ok_or(LATE)?;
        let (out, into) = near.seals().map_err(|e| e.to_string())?;
        *hold(&self.out) = Some(out);
        *hold(&self.into) = Some(into);
        Ok(())
    }

    /// Closes a packet. One after the other, in the order in which they go out.
    pub fn close_packet(&self, open: Vec<u8>) -> Result<Vec<u8>, String> {
        hold(&self.out).as_mut().ok_or(LATE)?.close(&open).map_err(|e| e.to_string())
    }

    pub fn open_packet(&self, closed: Vec<u8>) -> Result<Vec<u8>, String> {
        hold(&self.into).as_mut().ok_or(LATE)?.open(&closed).map_err(|e| e.to_string())
    }
}

const LATE: &str = "not in this order";

/// A text as a picture of squares, for the code of a device.
#[frb(sync)]
pub fn near_code(text: String) -> Option<Code> {
    yfcm_core::own::code(&text)
        .map(|(side, dark)| Code { side: side as u32, dark: dark.into_iter().map(u8::from).collect() })
}

/// The live picture as it is on the screen, small and as a JPEG, for the screen of another device. Fails when no frame comes
/// within two seconds.
pub fn live_glimpse(id: u32, longest: u32, quality: u8) -> Result<Vec<u8>, String> {
    let room = rooms::room(id).ok_or("the live picture is closed")?;
    let (tell, told) = std::sync::mpsc::channel();
    *hold(&room.glimpse) = Some((longest.clamp(64, 1600), tell));
    drop(room);
    let p = told.recv_timeout(Duration::from_secs(2)).map_err(|_| "no frame came")?.map_err(|e| e.to_string())?;
    yfcm_engine::jpeg(&p, quality.clamp(20, 95), &yfcm_core::Exif::default()).map_err(|e| e.to_string())
}
