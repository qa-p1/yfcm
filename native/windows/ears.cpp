#include "ears.h"

#include <flutter/event_stream_handler_functions.h>
#include <flutter/standard_method_codec.h>

#include <utility>

#include "words.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

template <typename T>
void Drop(T*& it) {
  if (it != nullptr) it->Release();
  it = nullptr;
}

ISpRecognizer* NewRecognizer() {
  ISpRecognizer* out = nullptr;
  if (FAILED(CoCreateInstance(CLSID_SpInprocRecognizer, nullptr, CLSCTX_INPROC_SERVER, IID_ISpRecognizer,
                              reinterpret_cast<void**>(&out)))) {
    return nullptr;
  }
  // Fails when no language with speech is installed.
  if (FAILED(out->SetRecognizer(nullptr))) Drop(out);
  return out;
}

std::string TextOf(const EncodableMap& map, const char* key) {
  const auto it = map.find(EncodableValue(key));
  const auto* text = it == map.end() ? nullptr : std::get_if<std::string>(&it->second);
  return text == nullptr ? "" : *text;
}

}  // namespace

Ears::Ears(flutter::PluginRegistrarWindows* registrar) {
  const auto* codec = &flutter::StandardMethodCodec::GetInstance();
  door_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(registrar->messenger(), "yfcm/senses", codec);
  door_->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "here") return result->NotImplemented();
    EncodableList all;
    ISpRecognizer* one = NewRecognizer();
    if (one != nullptr) all.push_back(EncodableValue("word"));
    Drop(one);
    result->Success(EncodableValue(std::move(all)));
  });
  felt_ = std::make_unique<flutter::EventChannel<EncodableValue>>(registrar->messenger(), "yfcm/senses/felt", codec);
  felt_->SetStreamHandler(std::make_unique<flutter::StreamHandlerFunctions<EncodableValue>>(
      [this](const EncodableValue* wish, std::unique_ptr<flutter::EventSink<EncodableValue>>&& sink)
          -> std::unique_ptr<flutter::StreamHandlerError<EncodableValue>> {
        sink_ = std::move(sink);
        const auto* map = wish == nullptr ? nullptr : std::get_if<EncodableMap>(wish);
        const std::string word = map == nullptr ? "" : TextOf(*map, "word");
        if (!word.empty() && !Listen(Wide(word))) {
          Stop();
          sink_->Error("refused");
        }
        return nullptr;
      },
      [this](const EncodableValue*) -> std::unique_ptr<flutter::StreamHandlerError<EncodableValue>> {
        Stop();
        sink_.reset();
        return nullptr;
      }));
}

Ears::~Ears() { Stop(); }

bool Ears::Listen(const std::wstring& word) {
  Stop();
  recognizer_ = NewRecognizer();
  if (recognizer_ == nullptr) return false;
  // The microphone that the person chose in Windows. It fails when there is none, or when programs may not listen.
  ISpAudio* sound = nullptr;
  if (FAILED(CoCreateInstance(CLSID_SpMMAudioIn, nullptr, CLSCTX_INPROC_SERVER, IID_ISpAudio,
                              reinterpret_cast<void**>(&sound)))) {
    return false;
  }
  const bool plugged = SUCCEEDED(recognizer_->SetInput(sound, TRUE));
  Drop(sound);
  if (!plugged || FAILED(recognizer_->CreateRecoContext(&context_))) return false;
  // It calls on the thread of the window.
  const ULONGLONG wanted = SPFEI(SPEI_RECOGNITION);
  if (FAILED(context_->SetNotifyCallbackFunction(&Ears::Notify, reinterpret_cast<WPARAM>(this), 0)) ||
      FAILED(context_->SetInterest(wanted, wanted)) || FAILED(context_->CreateGrammar(1, &grammar_))) {
    return false;
  }
  SPSTATEHANDLE rule = nullptr;
  return SUCCEEDED(grammar_->GetRule(L"word", 0, SPRAF_TopLevel | SPRAF_Active, TRUE, &rule)) &&
         SUCCEEDED(grammar_->AddWordTransition(rule, nullptr, word.c_str(), L" ", SPWT_LEXICAL, 1.0f, nullptr)) &&
         SUCCEEDED(grammar_->Commit(0)) && SUCCEEDED(grammar_->SetRuleState(nullptr, nullptr, SPRS_ACTIVE)) &&
         SUCCEEDED(recognizer_->SetRecoState(SPRST_ACTIVE));
}

void Ears::Stop() {
  if (context_ != nullptr) context_->SetNotifySink(nullptr);
  if (recognizer_ != nullptr) recognizer_->SetRecoState(SPRST_INACTIVE);
  Drop(grammar_);
  Drop(context_);
  Drop(recognizer_);
}

void __stdcall Ears::Notify(WPARAM self, LPARAM) { reinterpret_cast<Ears*>(self)->Heard(); }

void Ears::Heard() {
  SPEVENT event = {};
  ULONG count = 0;
  bool said = false;
  while (context_ != nullptr && context_->GetEvents(1, &event, &count) == S_OK && count == 1) {
    if (event.elParamType == SPET_LPARAM_IS_OBJECT) {
      if (event.eEventId == SPEI_RECOGNITION) {
        auto* result = reinterpret_cast<ISpRecoResult*>(event.lParam);
        SPPHRASE* phrase = nullptr;
        // With one word in its head it hears that word in many sounds, and says itself when it is not sure.
        if (SUCCEEDED(result->GetPhrase(&phrase)) && phrase != nullptr) {
          said = said || phrase->Rule.Confidence >= 0;
          CoTaskMemFree(phrase);
        }
      }
      reinterpret_cast<IUnknown*>(event.lParam)->Release();
    }
    event = {};
  }
  if (said && sink_) sink_->Success(EncodableValue(EncodableMap{{EncodableValue("word"), EncodableValue(true)}}));
}
