// What Windows offers around the app: links that begin with yfcm:, the list behind the icon in the task bar, what yfcm may
// use, and pages of the system. Dart asks over yfcm/around. A link comes to Dart like a file, through desk.cpp.
#pragma once
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>

#include <memory>
#include <string>
#include <vector>

class Around {
 public:
  explicit Around(flutter::PluginRegistrarWindows* registrar);
  Around(const Around&) = delete;
  Around& operator=(const Around&) = delete;

 private:
  void Call(const flutter::MethodCall<flutter::EncodableValue>& call,
            std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> door_;
};
