// What the camera code of each system calls in Rust (rust/bridge/src/native.rs).
// ios/Classes and macos/Classes hold copies of this file, because a pod cannot look outside its folder.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

// Calls `call` with `user` from any thread when a new live picture is in memory. A null `call` ends it.
void yfcm_live_tell(uint32_t live, void (*call)(void*), void* user);
// Copies the newest live picture (RGBA) and says how large it is. Returns its bytes. Copies nothing when room_for is smaller.
size_t yfcm_live_copy(uint32_t live, uint8_t* into, size_t room_for, uint32_t* wide, uint32_t* high);
// The size that the live picture wants to be drawn in. False when it is closed.
bool yfcm_live_size(uint32_t live, uint32_t* wide, uint32_t* high);

// Draws a frame out of memory: brightness, and colour in half size with blue and red beside each other (NV12).
// matrix: 0 is BT.601, 1 is BT.709, 2 is BT.2020. Returns 1 when drawn, 0 when left out, -1 when it failed.
int32_t yfcm_live_feed(uint32_t live, uint32_t wide, uint32_t high, const uint8_t* y, uint32_t y_line, const uint8_t* c,
                       uint32_t c_line, uint8_t matrix, bool full);

// How the device stands: a quaternion that brings its own axes (right, up, out of the screen) to those of the world.
// Long light lays frames on each other with it. It may come from any thread, some fifty times a second.
void yfcm_live_motion(uint32_t live, float x, float y, float z, float w);

// How far away things are in the frames that come now: one over metres for each cell, and no number where nothing is
// known. The cells lie as the frames do, line is bytes from row to row. NULL means that nothing is known any more.
void yfcm_live_depth(uint32_t live, uint32_t wide, uint32_t high, const float* values, uint32_t line);

// One thing that a webcam can do. kind: 0 is NV12, 1 is Y U Y V, 2 is JPEG, 3 is U Y V Y. fps 0 is not known.
typedef struct {
  uint32_t kind;
  uint32_t wide;
  uint32_t high;
  uint32_t fps;
} YfcmFormat;
// The place of the best one for the live picture, or for a photo. -1 when there is none.
int32_t yfcm_best_format(const YfcmFormat* all, size_t n, bool photo);
// Draws a frame of a webcam. line is from row to row, 0 without space between them. The answer is as in yfcm_live_feed.
int32_t yfcm_live_frame(uint32_t live, uint32_t kind, uint32_t wide, uint32_t high, const uint8_t* data, size_t bytes,
                        uint32_t line, uint8_t matrix, bool full);
// Writes a frame as an original (JPEG). taken is 2026:12:30 20:15:00. Returns 1, -2 when the disk is full, else -1.
int32_t yfcm_frame_save(uint32_t kind, uint32_t wide, uint32_t high, const uint8_t* data, size_t bytes, uint32_t line,
                        uint8_t matrix, bool full, const char* path, const char* taken, const char* model);

// What `yfcm develop` and the other words of the command line do. The words are UTF-8 and the first one is the program.
// Returns the exit code, or -1 when these words are not for the command line and the window should open.
int32_t yfcm_cli(int32_t count, const char* const* words);

// A photo that the system opened, upright. kind 0: RGBA bytes in sRGB. kind 1: RGBA half floats, linear light in the colours
// of sRGB, middle grey at 0.18. exif is JSON as in rust/core/src/exif.rs, or null. keep is for the system.
typedef struct {
  uint32_t wide;
  uint32_t high;
  uint32_t kind;
  const uint8_t* pixels;
  size_t line;
  const char* exif;
  void* keep;
} YfcmOpened;
// How the system opens files that Rust does not know. `open` gets a path and the longest side that is needed (0 is all).
void yfcm_set_opener(bool (*open)(const char* path, uint32_t longest, YfcmOpened* out), void (*end)(YfcmOpened* out));

#ifdef __APPLE__
// The id<MTLDevice> that all textures must be made on. Do not release it.
void* yfcm_metal_device(void);
// Draws a frame from textures (id<MTLTexture>) into `out` (BGRA) and waits until it is there. With `deep` they have 16 bits.
int32_t yfcm_live_metal(uint32_t live, void* y, void* c, void* out, uint8_t matrix, bool full, bool log, bool deep);
#endif

#ifdef __cplusplus
}
#endif
