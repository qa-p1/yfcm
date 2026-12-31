// What the roll asks Windows for: a curtain before other programs, whether the computer hangs on a cable, and the other
// yf apps. The same words as RollDoors on phones and the Mac.
#pragma once
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>

#include <memory>
#include <vector>

class RollDoors {
 public:
  explicit RollDoors(flutter::PluginRegistrarWindows* registrar);
  ~RollDoors();
  RollDoors(const RollDoors&) = delete;
  RollDoors& operator=(const RollDoors&) = delete;

 private:
  flutter::PluginRegistrarWindows* registrar_;
  std::vector<std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>> doors_;
};
