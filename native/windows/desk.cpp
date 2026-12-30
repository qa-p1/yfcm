#include "desk.h"

#include <windows.h>

#include <flutter/event_stream_handler_functions.h>
#include <flutter/standard_method_codec.h>
#include <ole2.h>
#include <shellapi.h>
#include <shlobj.h>

#include <utility>

#include "opener.h"
#include "words.h"

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

// The files that are held over the window or dropped on it.
std::vector<std::string> PathsOf(IDataObject* data) {
  std::vector<std::string> out;
  FORMATETC want = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
  STGMEDIUM got = {};
  if (data == nullptr || FAILED(data->GetData(&want, &got))) return out;
  auto drop = static_cast<HDROP>(got.hGlobal);
  const UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
  for (UINT i = 0; i < count; i++) {
    std::wstring path(DragQueryFileW(drop, i, nullptr, 0) + 1, L'\0');
    DragQueryFileW(drop, i, &path[0], static_cast<UINT>(path.size()));
    out.push_back(Utf8(path.c_str()));
  }
  ReleaseStgMedium(&got);
  return out;
}

bool HasFiles(IDataObject* data) {
  FORMATETC want = {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
  return data != nullptr && data->QueryGetData(&want) == S_OK;
}

}  // namespace

class DropTarget : public IDropTarget {
 public:
  explicit DropTarget(Desk* desk) : desk_(desk) {}
  virtual ~DropTarget() = default;

  // The window is closing. The system may still hold this for a moment.
  void Forget() { desk_ = nullptr; }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** out) override {
    if (id == IID_IUnknown || id == IID_IDropTarget) {
      *out = static_cast<IDropTarget*>(this);
      AddRef();
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return static_cast<ULONG>(InterlockedIncrement(&count_)); }
  ULONG STDMETHODCALLTYPE Release() override {
    const LONG left = InterlockedDecrement(&count_);
    if (left == 0) delete this;
    return static_cast<ULONG>(left);
  }

  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data, DWORD, POINTL, DWORD* effect) override {
    files_ = HasFiles(data);
    *effect = files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    if (files_ && desk_ != nullptr) desk_->Drag(true);
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE DragOver(DWORD, POINTL, DWORD* effect) override {
    *effect = files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE DragLeave() override {
    if (desk_ != nullptr) desk_->Drag(false);
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data, DWORD, POINTL, DWORD* effect) override {
    *effect = files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    if (desk_ != nullptr) {
      desk_->Drag(false);
      desk_->Files(PathsOf(data));
    }
    return S_OK;
  }

 private:
  Desk* desk_;
  LONG count_ = 1;
  bool files_ = false;
};

Desk::Desk(flutter::PluginRegistrarWindows* registrar, MainThread* main) : registrar_(registrar), main_(main) {
  const auto* codec = &flutter::StandardMethodCodec::GetInstance();
  door_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(registrar->messenger(), "yfcm/desk", codec);
  door_->SetMethodCallHandler([this](const auto& call, auto result) { Call(call, std::move(result)); });
  events_ = std::make_unique<flutter::EventChannel<EncodableValue>>(registrar->messenger(), "yfcm/desk/events", codec);
  events_->SetStreamHandler(std::make_unique<flutter::StreamHandlerFunctions<EncodableValue>>(
      [this](const EncodableValue*, std::unique_ptr<flutter::EventSink<EncodableValue>>&& sink)
          -> std::unique_ptr<flutter::StreamHandlerError<EncodableValue>> {
        sink_ = std::move(sink);
        return nullptr;
      },
      [this](const EncodableValue*) -> std::unique_ptr<flutter::StreamHandlerError<EncodableValue>> {
        sink_.reset();
        return nullptr;
      }));
  delegate_ = registrar->RegisterTopLevelWindowProcDelegate(
      [this](HWND hwnd, UINT message, WPARAM w, LPARAM l) { return Message(hwnd, message, w, l); });
  if (registrar->GetView() == nullptr) return;
  view_ = registrar->GetView()->GetNativeWindow();
  OleInitialize(nullptr);
  target_ = new DropTarget(this);
  RegisterDragDrop(view_, target_);
}

Desk::~Desk() {
  registrar_->UnregisterTopLevelWindowProcDelegate(delegate_);
  if (target_ == nullptr) return;
  RevokeDragDrop(view_);
  target_->Forget();
  target_->Release();
  OleUninitialize();
}

void Desk::Say(const char* key, EncodableValue value) {
  if (sink_) sink_->Success(EncodableValue(EncodableMap{{EncodableValue(key), std::move(value)}}));
}

void Desk::Files(const std::vector<std::string>& paths) {
  if (paths.empty()) return;
  if (!sink_) {
    waiting_.insert(waiting_.end(), paths.begin(), paths.end());
    return;
  }
  EncodableList list;
  for (const std::string& p : paths) list.push_back(EncodableValue(p));
  Say("files", EncodableValue(std::move(list)));
}

void Desk::Drag(bool over) {
  if (over == over_) return;
  over_ = over;
  Say("drag", EncodableValue(over));
}

void Desk::Cameras() { Say("cameras", EncodableValue(true)); }

std::optional<LRESULT> Desk::Message(HWND hwnd, UINT message, WPARAM, LPARAM l) {
  if (message == WM_COPYDATA) {
    // A second start of yfcm hands its files over: UTF-16, one in each line. An empty text only brings the window up.
    const auto* sent = reinterpret_cast<const COPYDATASTRUCT*>(l);
    if (sent == nullptr || sent->dwData != 0x7966636D) return std::nullopt;
    std::wstring all(static_cast<const wchar_t*>(sent->lpData), sent->cbData / sizeof(wchar_t));
    std::vector<std::string> paths;
    size_t from = 0;
    while (from < all.size()) {
      size_t to = all.find(L'\n', from);
      if (to == std::wstring::npos) to = all.size();
      if (to > from) paths.push_back(Utf8(all.substr(from, to - from).c_str()));
      from = to + 1;
    }
    if (IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
    SetForegroundWindow(hwnd);
    Files(paths);
    return TRUE;
  }
  // The place of the window is remembered when it closes, and that must not be the whole screen.
  if (message == WM_CLOSE && full_) Full(false);
  return std::nullopt;
}

void Desk::Full(bool full) {
  if (window_ == nullptr) window_ = GetAncestor(view_, GA_ROOT);
  if (window_ == nullptr || full == full_) return;
  if (full) {
    MONITORINFO screen = {};
    screen.cbSize = sizeof(screen);
    before_.length = sizeof(before_);
    if (!GetWindowPlacement(window_, &before_) ||
        !GetMonitorInfoW(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST), &screen)) {
      return;
    }
    style_ = GetWindowLongPtrW(window_, GWL_STYLE);
    SetWindowLongPtrW(window_, GWL_STYLE, style_ & ~static_cast<LONG_PTR>(WS_OVERLAPPEDWINDOW));
    const RECT& r = screen.rcMonitor;
    SetWindowPos(window_, HWND_TOP, r.left, r.top, r.right - r.left, r.bottom - r.top, SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    SetWindowLongPtrW(window_, GWL_STYLE, style_);
    SetWindowPlacement(window_, &before_);
    SetWindowPos(window_, nullptr, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  }
  full_ = full;
  Say("full", EncodableValue(full));
}

void Desk::Region(std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  // Windows has its own way to cut a part out of the screen. The picture then lies on the clipboard.
  const DWORD before = GetClipboardSequenceNumber();
  if (region_) region_->Success();
  region_ = std::move(result);
  const auto opened = reinterpret_cast<INT_PTR>(ShellExecuteW(nullptr, L"open", L"ms-screenclip:", nullptr, nullptr, SW_SHOWNORMAL));
  if (opened <= 32) {
    region_->Success();
    region_.reset();
    return;
  }
  auto steps = std::make_shared<int>(0);
  auto back = std::make_shared<int>(0);
  main_->Every(250, [this, before, steps, back]() -> bool {
    if (!region_) return false;
    std::string path;
    if (GetClipboardSequenceNumber() != before && IsClipboardFormatAvailable(CF_BITMAP) && OpenClipboard(nullptr)) {
      wchar_t folder[MAX_PATH + 1] = {};
      GetTempPathW(MAX_PATH, folder);
      const std::wstring file = std::wstring(folder) + L"yfcm-screen-" + std::to_wstring(GetTickCount64()) + L".png";
      auto bitmap = static_cast<HBITMAP>(GetClipboardData(CF_BITMAP));
      if (bitmap != nullptr && SavePng(bitmap, file)) path = Utf8(file.c_str());
      CloseClipboard();
    } else {
      // Nobody says when a person changed their mind. The window of yfcm is in front again, or a minute is over.
      const bool here = GetForegroundWindow() == GetAncestor(view_, GA_ROOT);
      *back = here ? *back + 1 : 0;
      if (++*steps < 12 || (*steps < 240 && *back < 6)) return true;
    }
    if (path.empty()) {
      region_->Success();
    } else {
      region_->Success(EncodableValue(path));
    }
    region_.reset();
    return false;
  });
}

void Desk::Call(const flutter::MethodCall<EncodableValue>& call, std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  const std::string& name = call.method_name();
  if (name == "waiting") {
    EncodableList list;
    for (const std::string& p : waiting_) list.push_back(EncodableValue(p));
    waiting_.clear();
    result->Success(EncodableValue(std::move(list)));
  } else if (name == "full") {
    Full(!full_);
    result->Success();
  } else if (name == "canRegion") {
    // The part of Windows that cuts pictures out can be removed.
    HKEY key = nullptr;
    const bool there = RegOpenKeyExW(HKEY_CLASSES_ROOT, L"ms-screenclip", 0, KEY_READ, &key) == ERROR_SUCCESS;
    if (key != nullptr) RegCloseKey(key);
    result->Success(EncodableValue(there));
  } else if (name == "region") {
    Region(std::move(result));
  } else {
    result->NotImplemented();
  }
}
