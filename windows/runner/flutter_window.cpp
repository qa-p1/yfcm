#include "flutter_window.h"

#include <flutter_windows.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {

// How the window stood when it was closed.
constexpr const wchar_t kKey[] = L"Software\\yfcm";
constexpr const wchar_t kValue[] = L"window";

bool ReadPlacement(WINDOWPLACEMENT* out) {
  DWORD size = sizeof(*out);
  if (::RegGetValueW(HKEY_CURRENT_USER, kKey, kValue, RRF_RT_REG_BINARY,
                     nullptr, out, &size) != ERROR_SUCCESS ||
      size != sizeof(*out) || out->length != sizeof(*out)) {
    return false;
  }
  // Its screen may be gone. Then it starts where windows start.
  const RECT& r = out->rcNormalPosition;
  return r.right - r.left >= 320 && r.bottom - r.top >= 320 &&
         ::MonitorFromRect(&r, MONITOR_DEFAULTTONULL) != nullptr;
}

void WritePlacement(HWND window) {
  WINDOWPLACEMENT now = {};
  now.length = sizeof(now);
  if (!::GetWindowPlacement(window, &now)) {
    return;
  }
  ::RegSetKeyValueW(HKEY_CURRENT_USER, kKey, kValue, REG_BINARY, &now,
                    sizeof(now));
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    WINDOWPLACEMENT before = {};
    if (ReadPlacement(&before)) {
      // It never starts as an icon.
      const bool largest = before.showCmd == SW_SHOWMAXIMIZED ||
                           (before.showCmd == SW_SHOWMINIMIZED &&
                            (before.flags & WPF_RESTORETOMAXIMIZED) != 0);
      before.showCmd = largest ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
      ::SetWindowPlacement(GetHandle(), &before);
    } else {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_CLOSE:
      WritePlacement(hwnd);
      break;
    case WM_GETMINMAXINFO: {
      const UINT dpi = FlutterDesktopGetDpiForHWND(hwnd);
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize.x = ::MulDiv(340, static_cast<int>(dpi), 96);
      info->ptMinTrackSize.y = ::MulDiv(460, static_cast<int>(dpi), 96);
      return 0;
    }
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
