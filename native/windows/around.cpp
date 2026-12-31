#include "around.h"

#include <windows.h>

#include <flutter/standard_method_codec.h>
#include <objbase.h>
#include <propsys.h>
#include <propvarutil.h>
#include <shellapi.h>
#include <shlobj.h>

#include <utility>

#include "words.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

// The title of an entry, PKEY_Title. Its name in the headers comes from another library on each compiler.
constexpr PROPERTYKEY kTitle = {{0xF29F85E0, 0x4FF9, 0x1068, {0xAB, 0x91, 0x08, 0x00, 0x2B, 0x27, 0xB3, 0xD9}}, 2};
constexpr wchar_t kLink[] = L"Software\\Classes\\yfcm";

std::wstring OwnPath() {
  std::wstring path(32768, L'\0');
  path.resize(GetModuleFileNameW(nullptr, &path[0], static_cast<DWORD>(path.size())));
  return path;
}

// Empty when it is not there.
std::wstring Read(const std::wstring& key, const wchar_t* name) {
  DWORD size = 0;
  if (RegGetValueW(HKEY_CURRENT_USER, key.c_str(), name, RRF_RT_REG_SZ, nullptr, nullptr, &size) != ERROR_SUCCESS) return L"";
  std::wstring value(size / sizeof(wchar_t) + 1, L'\0');
  size = static_cast<DWORD>(value.size() * sizeof(wchar_t));
  if (RegGetValueW(HKEY_CURRENT_USER, key.c_str(), name, RRF_RT_REG_SZ, nullptr, &value[0], &size) != ERROR_SUCCESS) return L"";
  return value.c_str();
}

void Write(const std::wstring& key, const wchar_t* name, const std::wstring& value) {
  RegSetKeyValueW(HKEY_CURRENT_USER, key.c_str(), name, REG_SZ, value.c_str(),
                  static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
}

// The installer writes the same. This is for the files that are only unpacked, and for a folder that was moved. A yfcm that is
// still where the links lead keeps them.
void TakeLinks() {
  // One with a home of its own is only there to be tried.
  if (GetEnvironmentVariableW(L"YFCM_HOME", nullptr, 0) > 0) return;
  const std::wstring command = std::wstring(kLink) + L"\\shell\\open\\command";
  const std::wstring now = Read(command, nullptr);
  if (now.size() > 2 && now[0] == L'"') {
    const std::wstring program = now.substr(1, now.find(L'"', 1) - 1);
    if (GetFileAttributesW(program.c_str()) != INVALID_FILE_ATTRIBUTES) return;
  }
  const std::wstring own = OwnPath();
  Write(kLink, nullptr, L"URL:yfcm");
  Write(kLink, L"URL Protocol", L"");
  Write(std::wstring(kLink) + L"\\DefaultIcon", nullptr, own + L",0");
  Write(command, nullptr, L"\"" + own + L"\" \"%1\"");
}

// "yes", "no", or nothing while Windows does not say it.
std::string Allowed(const wchar_t* what) {
  const std::wstring key = std::wstring(L"Software\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore\\") + what;
  const std::wstring all = Read(key, L"Value");
  // Programs that do not come from the shop have a switch of their own.
  const std::wstring plain = Read(key + L"\\NonPackaged", L"Value");
  if (all == L"Deny" || plain == L"Deny") return "no";
  return all.empty() ? "" : "yes";
}

bool Open(const std::wstring& address) {
  return reinterpret_cast<INT_PTR>(ShellExecuteW(nullptr, L"open", address.c_str(), nullptr, nullptr, SW_SHOWNORMAL)) > 32;
}

template <typename T>
class Held {
 public:
  ~Held() {
    if (it_ != nullptr) it_->Release();
  }
  T** operator&() { return &it_; }
  T* operator->() const { return it_; }
  T* get() const { return it_; }

 private:
  T* it_ = nullptr;
};

bool AddTask(IObjectCollection* to, const std::wstring& title, const std::wstring& link) {
  Held<IShellLinkW> one;
  if (FAILED(CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&one)))) return false;
  const std::wstring own = OwnPath();
  one->SetPath(own.c_str());
  one->SetArguments(link.c_str());
  one->SetIconLocation(own.c_str(), 0);
  Held<IPropertyStore> about;
  if (FAILED(one->QueryInterface(IID_PPV_ARGS(&about)))) return false;
  PROPVARIANT name;
  if (FAILED(InitPropVariantFromString(title.c_str(), &name))) return false;
  const bool ok = SUCCEEDED(about->SetValue(kTitle, name)) && SUCCEEDED(about->Commit());
  PropVariantClear(&name);
  return ok && SUCCEEDED(to->AddObject(one.get()));
}

// The list that opens with the right button on the icon in the task bar.
void ShowList(const std::vector<std::pair<std::wstring, std::wstring>>& entries) {
  Held<ICustomDestinationList> list;
  if (FAILED(CoCreateInstance(CLSID_DestinationList, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&list)))) return;
  UINT room = 0;
  Held<IObjectArray> removed;
  if (FAILED(list->BeginList(&room, IID_PPV_ARGS(&removed)))) return;
  Held<IObjectCollection> tasks;
  if (FAILED(CoCreateInstance(CLSID_EnumerableObjectCollection, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&tasks)))) return;
  for (const auto& e : entries) AddTask(tasks.get(), e.first, e.second);
  Held<IObjectArray> all;
  if (SUCCEEDED(tasks->QueryInterface(IID_PPV_ARGS(&all))) && SUCCEEDED(list->AddUserTasks(all.get()))) list->CommitList();
}

const std::string* Text(const EncodableValue* v) { return v == nullptr ? nullptr : std::get_if<std::string>(v); }

}  // namespace

Around::Around(flutter::PluginRegistrarWindows* registrar) {
  door_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(registrar->messenger(), "yfcm/around",
                                                                   &flutter::StandardMethodCodec::GetInstance());
  door_->SetMethodCallHandler([this](const auto& call, auto result) { Call(call, std::move(result)); });
  TakeLinks();
}

void Around::Call(const flutter::MethodCall<EncodableValue>& call,
                  std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  const std::string& name = call.method_name();
  if (name == "allowed") {
    EncodableMap out;
    const std::string camera = Allowed(L"webcam"), microphone = Allowed(L"microphone");
    if (!camera.empty()) out[EncodableValue("camera")] = EncodableValue(camera);
    if (!microphone.empty()) out[EncodableValue("microphone")] = EncodableValue(microphone);
    result->Success(EncodableValue(std::move(out)));
  } else if (name == "openAllowed") {
    const std::string* what = Text(call.arguments());
    Open(what != nullptr && *what == "microphone" ? L"ms-settings:privacy-microphone" : L"ms-settings:privacy-webcam");
    result->Success();
  } else if (name == "open") {
    // Only pages, and never a program or a file.
    const std::string* address = Text(call.arguments());
    if (address != nullptr && address->rfind("https://", 0) == 0 && Open(Wide(*address))) {
      result->Success();
    } else {
      result->Error("open");
    }
  } else if (name == "menu") {
    std::vector<std::pair<std::wstring, std::wstring>> entries;
    if (const auto* all = call.arguments() == nullptr ? nullptr : std::get_if<EncodableList>(call.arguments())) {
      for (const EncodableValue& e : *all) {
        const auto* pair = std::get_if<EncodableList>(&e);
        if (pair == nullptr || pair->size() != 2) continue;
        const std::string *title = Text(&(*pair)[0]), *link = Text(&(*pair)[1]);
        if (title != nullptr && link != nullptr) entries.emplace_back(Wide(*title), Wide(*link));
      }
    }
    ShowList(entries);
    result->Success();
  } else {
    result->NotImplemented();
  }
}
