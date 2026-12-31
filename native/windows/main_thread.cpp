#include "main_thread.h"

#include <dbt.h>

#include <memory>
#include <utility>

namespace {
constexpr UINT kWork = WM_APP + 1;
constexpr UINT_PTR kCameras = 1;
constexpr UINT_PTR kEvery = 2;
constexpr wchar_t kClass[] = L"yfcm.main";
// All cameras (KSCATEGORY_CAPTURE).
constexpr GUID kCapture = {0x65E8773D, 0x8F56, 0x11D0, {0xA3, 0xB9, 0x00, 0xA0, 0xC9, 0x22, 0x31, 0x96}};
}  // namespace

MainThread::MainThread(std::function<void()> cameras) : cameras_(std::move(cameras)) {
  WNDCLASSW c = {};
  c.lpfnWndProc = Proc;
  c.hInstance = GetModuleHandleW(nullptr);
  c.lpszClassName = kClass;
  RegisterClassW(&c);
  hwnd_ = CreateWindowExW(0, kClass, L"", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, c.hInstance, nullptr);
  if (hwnd_ == nullptr) return;
  SetWindowLongPtrW(hwnd_, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));
  DEV_BROADCAST_DEVICEINTERFACE_W which = {};
  which.dbcc_size = sizeof(which);
  which.dbcc_devicetype = DBT_DEVTYP_DEVICEINTERFACE;
  which.dbcc_classguid = kCapture;
  notice_ = RegisterDeviceNotificationW(hwnd_, &which, DEVICE_NOTIFY_WINDOW_HANDLE);
}

MainThread::~MainThread() {
  if (notice_ != nullptr) UnregisterDeviceNotification(static_cast<HDEVNOTIFY>(notice_));
  if (hwnd_ == nullptr) return;
  SetWindowLongPtrW(hwnd_, GWLP_USERDATA, 0);
  DestroyWindow(hwnd_);
}

void MainThread::Post(std::function<void()> what) {
  auto* work = new std::function<void()>(std::move(what));
  if (!PostMessageW(hwnd_, kWork, 0, reinterpret_cast<LPARAM>(work))) delete work;
}

void MainThread::Every(UINT ms, std::function<bool()> what) {
  every_ = std::move(what);
  SetTimer(hwnd_, kEvery, ms, nullptr);
}

LRESULT CALLBACK MainThread::Proc(HWND hwnd, UINT message, WPARAM w, LPARAM l) {
  auto* self = reinterpret_cast<MainThread*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (message == kWork) {
    std::unique_ptr<std::function<void()>> work(reinterpret_cast<std::function<void()>*>(l));
    if (self != nullptr) (*work)();
    return 0;
  }
  if (self != nullptr && message == WM_DEVICECHANGE) {
    // One camera is told several times, and is not ready at once.
    if (w == DBT_DEVICEARRIVAL || w == DBT_DEVICEREMOVECOMPLETE) SetTimer(hwnd, kCameras, 600, nullptr);
    return TRUE;
  }
  if (self != nullptr && message == WM_TIMER) {
    if (w == kCameras) {
      KillTimer(hwnd, kCameras);
      self->cameras_();
    } else if (w == kEvery && !self->every_()) {
      KillTimer(hwnd, kEvery);
    }
    return 0;
  }
  return DefWindowProcW(hwnd, message, w, l);
}
