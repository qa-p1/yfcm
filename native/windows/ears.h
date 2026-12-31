// The word that shoots, heard by the speech recognition that every Windows brings along (SAPI). It knows only that one word and
// works on this computer alone. Windows finds no smiles and no hands. lib/around/hands_free/senses.dart is the other side.
#pragma once
#include <windows.h>

#include <flutter/event_channel.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
// sapi.h needs it and does not say so.
#include <mmsystem.h>

#include <sapi.h>

#include <memory>
#include <string>

class Ears {
 public:
  explicit Ears(flutter::PluginRegistrarWindows* registrar);
  ~Ears();
  Ears(const Ears&) = delete;
  Ears& operator=(const Ears&) = delete;

 private:
  bool Listen(const std::wstring& word);
  void Stop();
  void Heard();
  static void __stdcall Notify(WPARAM self, LPARAM);

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> door_;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> felt_;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> sink_;
  ISpRecognizer* recognizer_ = nullptr;
  ISpRecoContext* context_ = nullptr;
  ISpRecoGrammar* grammar_ = nullptr;
};
