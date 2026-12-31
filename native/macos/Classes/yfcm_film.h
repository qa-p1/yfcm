// How the system writes films for Rust (rust/bridge/src/film/system.rs), and what the camera tells about sound.
// ios/Classes and macos/Classes hold copies of this file, because a pod cannot look outside its folder.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

// The codecs of the system. One film is written from one thread at a time. Answers: 1 is good, -2 is a full disk, -1 all else.
typedef struct {
  // What it can pack, the best one first: "avc,hevc,hevc10,prores".
  const char* kinds;
  // Opens a file that is good up to its last second at any moment. spec is JSON as `Spec` in rust/film/src/spec.rs, with
  // mbit always set. Null when it cannot be done.
  void* (*begin)(const char* path, const char* spec);
  // The next picture (NV12, BT.709, 16 to 235), time in seconds since the first one. Waits while the codec is busy.
  int32_t (*frame)(void* film, double time, const uint8_t* y, uint32_t y_line, const uint8_t* c, uint32_t c_line);
  // The next sound, count numbers from -1 to 1, channels beside each other.
  int32_t (*sound)(void* film, const float* samples, uint32_t count);
  // Writes the end, seconds after the first picture, and lets go of everything.
  int32_t (*end)(void* film, double seconds);
} YfcmFilms;
void yfcm_set_films(const YfcmFilms* films);

// Sound of the microphone that ended just now: moments numbers from -1 to 1 for each channel, channels beside each other. It
// may have any speed, and may come from any thread.
void yfcm_sound(const float* samples, uint32_t moments, uint16_t channels, uint32_t rate);
// Sound for headphones, 48000 moments in a second with two channels, silence where there is none.
void yfcm_listen(float* into, uint32_t moments);
// Whether the sound of the microphone goes to headphones too.
void yfcm_listens(bool on);

#ifdef __cplusplus
}
#endif
