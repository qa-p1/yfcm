// The door between Dart and Windows: the live picture as a texture, webcams, and in desk.cpp what belongs to a desktop.
#include "include/yfcm_native/yfcm_native_plugin.h"

#include <windows.h>

#include <flutter/event_channel.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <psapi.h>
#include <shellapi.h>
#include <shlobj.h>

#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "around.h"
#include "desk.h"
#include "ears.h"
#include "film.h"
#include "main_thread.h"
#include "opener.h"
#include "roll_doors.h"
#include "webcam.h"
#include "words.h"
#include "yfcm.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using Result = std::unique_ptr<flutter::MethodResult<EncodableValue>>;

namespace {

// ---- the live picture ----

// Flutter takes the newest picture when it draws, on a thread of its own.
class LiveTexture {
 public:
  LiveTexture(uint32_t live, flutter::TextureRegistrar* registrar) : live_(live), registrar_(registrar) {
    texture_ = std::make_unique<flutter::TextureVariant>(
        flutter::PixelBufferTexture([this](size_t, size_t) -> const FlutterDesktopPixelBuffer* { return Copy(); }));
    id_ = registrar->RegisterTexture(texture_.get());
    yfcm_live_tell(live, New, this);
  }
  LiveTexture(const LiveTexture&) = delete;
  LiveTexture& operator=(const LiveTexture&) = delete;

  int64_t id() const { return id_; }

  // It must live until Flutter says that it is not used any more.
  static void End(std::unique_ptr<LiveTexture> t) {
    yfcm_live_tell(t->live_, nullptr, nullptr);
    LiveTexture* raw = t.release();
    raw->registrar_->UnregisterTexture(raw->id_, [raw]() { delete raw; });
  }

 private:
  static void New(void* user) {
    auto* self = static_cast<LiveTexture*>(user);
    self->registrar_->MarkTextureFrameAvailable(self->id_);
  }

  const FlutterDesktopPixelBuffer* Copy() {
    std::lock_guard<std::mutex> hold(lock_);
    uint32_t wide = 0, high = 0;
    size_t need = yfcm_live_copy(live_, pixels_.data(), pixels_.size(), &wide, &high);
    if (need != pixels_.size()) {
      // The picture changed its size.
      pixels_.resize(need);
      need = yfcm_live_copy(live_, pixels_.data(), pixels_.size(), &wide, &high);
    }
    if (need == 0 || need != pixels_.size()) return nullptr;
    buffer_.buffer = pixels_.data();
    buffer_.width = wide;
    buffer_.height = high;
    return &buffer_;
  }

  uint32_t live_;
  flutter::TextureRegistrar* registrar_;
  std::unique_ptr<flutter::TextureVariant> texture_;
  int64_t id_ = -1;
  std::mutex lock_;
  std::vector<uint8_t> pixels_;
  FlutterDesktopPixelBuffer buffer_ = {};
};

// ---- what Dart sends ----

const EncodableValue* In(const EncodableValue* args, const char* key) {
  const auto* m = args == nullptr ? nullptr : std::get_if<EncodableMap>(args);
  if (m == nullptr) return nullptr;
  const auto it = m->find(EncodableValue(key));
  return it == m->end() ? nullptr : &it->second;
}
int64_t Whole(const EncodableValue* v, int64_t usual) {
  if (v == nullptr) return usual;
  if (const auto* narrow = std::get_if<int32_t>(v)) return *narrow;
  if (const auto* large = std::get_if<int64_t>(v)) return *large;
  return usual;
}
double Number(const EncodableValue* v, double usual) {
  if (v == nullptr) return usual;
  if (const auto* d = std::get_if<double>(v)) return *d;
  return static_cast<double>(Whole(v, static_cast<int64_t>(usual)));
}
std::string Text(const EncodableValue* v) {
  const auto* s = v == nullptr ? nullptr : std::get_if<std::string>(v);
  return s == nullptr ? std::string() : *s;
}

// What is held by hand. It is said only when it has changed.
void Held(const EncodableValue* pro, Hand* hand) {
  if (pro == nullptr) return;
  hand->shutter = Number(In(pro, "shutter"), -1);
  hand->focus = Number(In(pro, "focus"), -1);
  hand->kelvin = Number(In(pro, "kelvin"), -1);
}
EncodableValue Can(const HandCan& can) {
  EncodableMap out{{EncodableValue("focus"), EncodableValue(can.focus)}};
  const auto both = [](double low, double high) { return EncodableValue(EncodableList{EncodableValue(low), EncodableValue(high)}); };
  if (can.shutter()) out[EncodableValue("shutter")] = both(can.shutter_low, can.shutter_high);
  if (can.kelvin()) out[EncodableValue("kelvin")] = both(can.kelvin_low, can.kelvin_high);
  return EncodableValue(std::move(out));
}

double Memory() {
  PROCESS_MEMORY_COUNTERS_EX m = {};
  m.cb = sizeof(m);
  if (!GetProcessMemoryInfo(GetCurrentProcess(), reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&m), sizeof(m))) return 0;
  return static_cast<double>(m.PrivateUsage) / 1048576.0;
}

// The folder for pictures, also when the cloud of Windows moved it.
EncodableValue Places() {
  EncodableMap out;
  wchar_t* path = nullptr;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Pictures, KF_FLAG_DEFAULT, nullptr, &path))) {
    out[EncodableValue("pictures")] = EncodableValue(Utf8(path));
  }
  CoTaskMemFree(path);
  return EncodableValue(std::move(out));
}

// Opens the folder of a file, with the file chosen in it.
bool ShowFile(const std::string& path) {
  PIDLIST_ABSOLUTE item = nullptr;
  if (FAILED(SHParseDisplayName(Wide(path).c_str(), nullptr, &item, 0, nullptr))) return false;
  const bool shown = SUCCEEDED(SHOpenFolderAndSelectItems(item, 0, nullptr, 0));
  CoTaskMemFree(item);
  return shown;
}

class YfcmNativePlugin : public flutter::Plugin {
 public:
  explicit YfcmNativePlugin(flutter::PluginRegistrarWindows* registrar)
      : textures_(registrar->texture_registrar()),
        main_([this] {
          if (desk_) desk_->Cameras();
        }) {
    const auto* codec = &flutter::StandardMethodCodec::GetInstance();
    door_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(registrar->messenger(), "yfcm/capture", codec);
    door_->SetMethodCallHandler([this](const auto& call, auto result) { Call(call, std::move(result)); });
    states_ = std::make_unique<flutter::EventChannel<EncodableValue>>(registrar->messenger(), "yfcm/states", codec);
    states_->SetStreamHandler(std::make_unique<flutter::StreamHandlerFunctions<EncodableValue>>(
        [this](const EncodableValue*, std::unique_ptr<flutter::EventSink<EncodableValue>>&& sink)
            -> std::unique_ptr<flutter::StreamHandlerError<EncodableValue>> {
          sink_ = std::move(sink);
          return nullptr;
        },
        [this](const EncodableValue*) -> std::unique_ptr<flutter::StreamHandlerError<EncodableValue>> {
          sink_.reset();
          return nullptr;
        }));
    desk_ = std::make_unique<Desk>(registrar, &main_);
    roll_ = std::make_unique<RollDoors>(registrar);
    around_ = std::make_unique<Around>(registrar);
    ears_ = std::make_unique<Ears>(registrar);
    webcam_ = std::make_unique<Webcam>([this](const Webcam::State& s) { Tell(s); });
    OpenerStart();
    FilmStart();
  }

  ~YfcmNativePlugin() override {
    webcam_->Close();
    if (taking_.joinable()) taking_.join();
    for (auto& t : lives_) LiveTexture::End(std::move(t.second));
  }

 private:
  // From the thread of the camera.
  void Tell(const Webcam::State& s) {
    main_.Post([this, s] {
      if (!sink_) return;
      EncodableMap m{{EncodableValue("status"), EncodableValue(s.status)}};
      if (s.wide > 0) {
        m[EncodableValue("wide")] = EncodableValue(static_cast<int32_t>(s.wide));
        m[EncodableValue("high")] = EncodableValue(static_cast<int32_t>(s.high));
        m[EncodableValue("quarters")] = EncodableValue(0);
        // The camera has no zoom of its own that is worth it. The engine cuts.
        m[EncodableValue("cut")] = EncodableValue(s.cut);
        const auto said = [](double v) { return v < 0 ? EncodableValue() : EncodableValue(v); };
        // It is said that nothing is known, or the last number would stay on the screen.
        m[EncodableValue("shutter")] = said(s.now.shutter);
        m[EncodableValue("pro")] = EncodableValue(EncodableMap{
            {EncodableValue("focus"), said(s.now.focus)},
            {EncodableValue("kelvin"), said(s.now.kelvin)},
        });
      }
      sink_->Success(EncodableValue(std::move(m)));
    });
  }

  // Runs `what` beside the window and brings its answer back.
  void Beside(std::function<EncodableValue()> what, Result result) {
    std::shared_ptr<flutter::MethodResult<EncodableValue>> r = std::move(result);
    std::thread([this, what = std::move(what), r] {
      EncodableValue v = what();
      main_.Post([r, v = std::move(v)] { r->Success(v); });
    }).detach();
  }

  void Take(std::string folder, Result result) {
    std::shared_ptr<flutter::MethodResult<EncodableValue>> r = std::move(result);
    // A photo takes a moment, and the next one may be asked for meanwhile. It waits for the one before, and the window does
    // not wait at all.
    taking_ = std::thread([this, before = std::move(taking_), folder = std::move(folder), r]() mutable {
      if (before.joinable()) before.join();
      const std::string why = webcam_->Take(folder);
      main_.Post([r, folder, why] {
        if (!why.empty()) return r->Error(why);
        r->Success(EncodableValue(EncodableMap{
            {EncodableValue("path"), EncodableValue(folder + "\\original.jpg")},
            {EncodableValue("quarters"), EncodableValue(0)},
        }));
      });
    });
  }

  void Call(const flutter::MethodCall<EncodableValue>& call, Result result) {
    const std::string& name = call.method_name();
    const EncodableValue* args = call.arguments();
    if (name == "texture") {
      auto live = std::make_unique<LiveTexture>(static_cast<uint32_t>(Whole(args, 0)), textures_);
      const int64_t id = live->id();
      lives_[id] = std::move(live);
      result->Success(EncodableValue(id));
    } else if (name == "textureEnd") {
      const auto it = lives_.find(Whole(args, -1));
      if (it != lives_.end()) {
        LiveTexture::End(std::move(it->second));
        lives_.erase(it);
      }
      result->Success();
    } else if (name == "lenses") {
      Beside(
          [] {
            EncodableList out;
            for (const WebcamLens& l : Webcam::All()) {
              out.push_back(EncodableValue(EncodableMap{
                  {EncodableValue("id"), EncodableValue(l.id)},
                  {EncodableValue("name"), EncodableValue(l.name)},
                  {EncodableValue("side"), EncodableValue("outside")},
                  {EncodableValue("factor"), EncodableValue(1.0)},
                  {EncodableValue("maxZoom"), EncodableValue(4.0)},
                  {EncodableValue("light"), EncodableValue(l.light)},
                  {EncodableValue("pro"), Can(l.can)},
              }));
            }
            return EncodableValue(std::move(out));
          },
          std::move(result));
    } else if (name == "open") {
      zoom_ = Number(In(args, "zoom"), 1);
      ev_ = Number(In(args, "ev"), 0);
      Held(In(args, "pro"), &hand_);
      webcam_->Open(Text(In(args, "lens")), static_cast<uint32_t>(Whole(In(args, "live"), 0)), zoom_, ev_, hand_);
      result->Success();
    } else if (name == "set") {
      zoom_ = Number(In(args, "zoom"), zoom_);
      ev_ = Number(In(args, "ev"), ev_);
      Held(In(args, "pro"), &hand_);
      webcam_->Set(zoom_, ev_, hand_);
      result->Success();
    } else if (name == "take") {
      Take(Text(In(args, "folder")), std::move(result));
    } else if (name == "close") {
      webcam_->Close();
      result->Success();
    } else if (name == "facts") {
      Beside(
          [] {
            EncodableList out;
            for (const std::string& f : Webcam::Facts()) out.push_back(EncodableValue(f));
            return EncodableValue(std::move(out));
          },
          std::move(result));
    } else if (name == "memory") {
      result->Success(EncodableValue(Memory()));
    } else if (name == "places") {
      result->Success(Places());
    } else if (name == "share") {
      const EncodableValue* paths = In(args, "paths");
      const auto* list = paths == nullptr ? nullptr : std::get_if<EncodableList>(paths);
      if (list != nullptr && !list->empty() && ShowFile(Text(&list->front()))) {
        result->Success();
      } else {
        result->Error("failed");
      }
    } else if (name == "settings") {
      ShellExecuteW(nullptr, L"open", L"ms-settings:privacy-webcam", nullptr, nullptr, SW_SHOWNORMAL);
      result->Success();
    } else {
      result->NotImplemented();
    }
  }

  flutter::TextureRegistrar* textures_;
  MainThread main_;
  std::unique_ptr<flutter::MethodChannel<EncodableValue>> door_;
  std::unique_ptr<flutter::EventChannel<EncodableValue>> states_;
  std::unique_ptr<flutter::EventSink<EncodableValue>> sink_;
  std::unique_ptr<Desk> desk_;
  std::unique_ptr<RollDoors> roll_;
  std::unique_ptr<Around> around_;
  std::unique_ptr<Ears> ears_;
  std::unique_ptr<Webcam> webcam_;
  std::thread taking_;
  std::map<int64_t, std::unique_ptr<LiveTexture>> lives_;
  double zoom_ = 1;
  double ev_ = 0;
  Hand hand_;
};

}  // namespace

void YfcmNativePluginRegisterWithRegistrar(FlutterDesktopPluginRegistrarRef registrar) {
  auto* r = flutter::PluginRegistrarManager::GetInstance()->GetRegistrar<flutter::PluginRegistrarWindows>(registrar);
  r->AddPlugin(std::make_unique<YfcmNativePlugin>(r));
}

int YfcmNativeCommandLine(int count, const char* const* words) {
  if (count < 2) return -1;
  OpenerStart();
  return yfcm_cli(count, words);
}
