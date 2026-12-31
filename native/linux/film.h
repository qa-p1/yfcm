// What a computer does for films beside its camera: microphone, sound, battery, room on a disk. Dart asks over `yfcm/film`.
#pragma once
#include <flutter_linux/flutter_linux.h>

#include <cstdint>
#include <functional>

// The size and speed that the camera in use gives now, 0 when none runs.
struct FeedNow {
  uint32_t high = 0, fps = 0;
};
void film_start(FlPluginRegistrar* registrar, std::function<FeedNow()> feed);
