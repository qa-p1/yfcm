#include "roll_doors.h"

#include <windows.h>

#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <shlwapi.h>

#include <locale>
#include <sstream>
#include <string>
#include <utility>

#include "words.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

const EncodableValue* Said(const flutter::MethodCall<EncodableValue>& call, const char* key) {
  const auto* args = call.arguments() == nullptr ? nullptr : std::get_if<EncodableMap>(call.arguments());
  if (args == nullptr) return nullptr;
  const auto it = args->find(EncodableValue(key));
  return it == args->end() ? nullptr : &it->second;
}

// The program of another yf app, or an empty text. Each writes its own kind of link into the registry.
std::wstring Program(const std::wstring& name) {
  wchar_t path[MAX_PATH + 1] = {};
  DWORD size = MAX_PATH;
  if (AssocQueryStringW(ASSOCF_NONE, ASSOCSTR_EXECUTABLE, name.c_str(), L"open", path, &size) != S_OK) return L"";
  // For a link that nobody knows, newer Windows names its own window to choose a program.
  std::wstring file(PathFindFileNameW(path));
  for (auto& c : file) c = static_cast<wchar_t>(towlower(c));
  return file == name + L".exe" && PathFileExistsW(path) ? std::wstring(path) : L"";
}

bool Start(const std::wstring& program, const std::wstring& word) {
  if (program.empty() || word.empty() || word.find(L'"') != std::wstring::npos) return false;
  const std::wstring words = L"\"" + word + L"\"";
  return reinterpret_cast<INT_PTR>(ShellExecuteW(nullptr, L"open", program.c_str(), words.c_str(), nullptr, SW_SHOWNORMAL)) > 32;
}

bool Give(const flutter::MethodCall<EncodableValue>& call) {
  const auto* to = Said(call, "to");
  const auto* name = to == nullptr ? nullptr : std::get_if<std::string>(to);
  if (name == nullptr || (*name != "yfvp" && *name != "yfgo" && *name != "yfme")) return false;
  std::wstring word;
  if (*name == "yfgo") {
    const auto* north = Said(call, "north");
    const auto* east = Said(call, "east");
    if (north == nullptr || east == nullptr) return false;
    const auto* n = std::get_if<double>(north);
    const auto* e = std::get_if<double>(east);
    if (n == nullptr || e == nullptr) return false;
    std::wostringstream link;
    // A point, also where people write a comma.
    link.imbue(std::locale::classic());
    link.precision(9);
    link << L"geo:" << *n << L"," << *e;
    word = link.str();
  } else {
    const auto* path = Said(call, "path");
    const auto* text = path == nullptr ? nullptr : std::get_if<std::string>(path);
    if (text == nullptr) return false;
    word = Wide(*text);
  }
  return Start(Program(Wide(*name)), word);
}

}  // namespace

RollDoors::RollDoors(flutter::PluginRegistrarWindows* registrar) : registrar_(registrar) {
  const auto* codec = &flutter::StandardMethodCodec::GetInstance();
  const auto door = [&](const char* name) {
    doors_.push_back(std::make_unique<flutter::MethodChannel<EncodableValue>>(registrar_->messenger(), name, codec));
    return doors_.back().get();
  };

  door("yfcm/private")->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "can") {
      // Windows knows a face and a finger, but gives no program a key that only they open. So there is only the code.
      result->Success();
    } else if (call.method_name() == "curtain") {
      const auto* on = Said(call, "on");
      const auto* hide = on == nullptr ? nullptr : std::get_if<bool>(on);
      flutter::FlutterView* view = registrar_->GetView();
      if (view != nullptr) {
        HWND window = GetAncestor(view->GetNativeWindow(), GA_ROOT);
        // Pictures and recordings of the screen show nothing of the window. Older Windows shows it black.
        constexpr DWORD kNotThere = 0x11;
        if (hide != nullptr && *hide) {
          if (!SetWindowDisplayAffinity(window, kNotThere)) SetWindowDisplayAffinity(window, WDA_MONITOR);
        } else {
          SetWindowDisplayAffinity(window, WDA_NONE);
        }
      }
      result->Success();
    } else {
      result->NotImplemented();
    }
  });

  door("yfcm/sight")->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "charging") return result->NotImplemented();
    SYSTEM_POWER_STATUS now = {};
    // Without a battery it says the same as with a cable.
    result->Success(EncodableValue(GetSystemPowerStatus(&now) != 0 && now.ACLineStatus == 1));
  });

  door("yfcm/friends")->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() == "there") {
      EncodableList out;
      for (const char* name : {"yfvp", "yfgo", "yfme"}) {
        if (!Program(Wide(name)).empty()) out.push_back(EncodableValue(name));
      }
      result->Success(EncodableValue(std::move(out)));
    } else if (call.method_name() == "give") {
      result->Success(EncodableValue(Give(call)));
    } else {
      result->NotImplemented();
    }
  });
}

RollDoors::~RollDoors() {
  for (const auto& d : doors_) d->SetMethodCallHandler(nullptr);
}
