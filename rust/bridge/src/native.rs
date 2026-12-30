//! The C side, for the camera code of each system. The declarations are in `native/yfcm.h`.
use std::ffi::c_void;

use crate::rooms::{Tell, hold, room};

/// Calls `call` with `user` from any thread each time a new live picture is there. A null `call` ends it.
///
/// # Safety
/// `call` and `user` must stay usable from any thread until this is called again with a null `call`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_live_tell(id: u32, call: Option<extern "C" fn(*mut c_void)>, user: *mut c_void) {
    if let Some(r) = room(id) {
        *hold(&r.tell) = call.map(|call| Tell { call, user });
    }
}

/// Copies the newest live picture, four bytes for each pixel, and says how large it is. Returns how many bytes it has.
/// Nothing is copied when `room_for` is smaller than that, so ask with 0 first.
///
/// # Safety
/// `into` must have space for `room_for` bytes, `wide` and `high` must point to a number each.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn yfcm_live_copy(
    id: u32,
    into: *mut u8,
    room_for: usize,
    wide: *mut u32,
    high: *mut u32,
) -> usize {
    let Some(r) = room(id) else { return 0 };
    let front = hold(&r.front);
    // SAFETY: the caller gives two places for the size.
    unsafe {
        *wide = front.wide;
        *high = front.high;
    }
    if !into.is_null() && room_for >= front.rgba.len() {
        // SAFETY: the caller has room for that many bytes, and the picture is ours.
        unsafe { std::ptr::copy_nonoverlapping(front.rgba.as_ptr(), into, front.rgba.len()) };
    }
    front.rgba.len()
}
