// What the camera code of each system calls in Rust (rust/bridge/src/native.rs).
#pragma once
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

// Calls `call` with `user` from any thread when a new live picture is there. A null `call` ends it.
void yfcm_live_tell(uint32_t id, void (*call)(void*), void* user);
// Copies the newest live picture (RGBA) and says how large it is. Returns its bytes. Copies nothing when room_for is smaller.
size_t yfcm_live_copy(uint32_t id, uint8_t* into, size_t room_for, uint32_t* wide, uint32_t* high);

#ifdef __cplusplus
}
#endif
