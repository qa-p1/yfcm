// What a desktop has and a phone has not, for Windows: dropped files, files of a second start, the whole screen, a part of the
// screen as a picture. The same words as native/linux/desk.cc.
#pragma once
#include <flutter/event_channel.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>

#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "main_thread.h"

class DropTarget;

class Desk {
 public:
  Desk(flutter::PluginRegistrarWindows* registrar, MainThread* main);
  ~Desk();
  Desk(const Desk&) = delete;
  Desk& operator=(const Desk&) = delete;

  void Files(const std::vector<std::string>& paths);
  void Drag(bool over);
  void Cameras();

 private:
  void Call(const flutter::MethodCall<flutter::EncodableValue>& call,
            std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void Say(const char* key, flutter::EncodableValue value);
  void Full(bool full);
  void Region(std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  std::optional<LRESULT> Message(HWND hwnd, UINT message, WPARAM w, LPARAM l);

  flutter::PluginRegistrarWindows* registrar_;
  MainThread* main_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> door_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> events_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> sink_;
  std::vector<std::string> waiting_;
  HWND view_ = nullptr;
  HWND window_ = nullptr;
  DropTarget* target_ = nullptr;
  bool over_ = false;
  bool full_ = false;
  LONG_PTR style_ = 0;
  WINDOWPLACEMENT before_ = {};
  int delegate_ = 0;
  std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> region_;
};
