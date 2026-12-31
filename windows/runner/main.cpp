#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <shellapi.h>

#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

// Another yfcm runs already. It gets the files of this start and comes to the front.
bool HandOver() {
  // One with a home of its own stands beside others, for tests.
  if (::GetEnvironmentVariableW(L"YFCM_HOME", nullptr, 0) > 0) return false;
  // Kept until this program ends.
  ::CreateMutexW(nullptr, FALSE, L"Local\\io.github.qap1.yfcm");
  if (::GetLastError() != ERROR_ALREADY_EXISTS) return false;
  HWND other = nullptr;
  // It may be starting at this moment.
  for (int i = 0; i < 50 && other == nullptr; i++) {
    other = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"yfcm");
    if (other == nullptr) ::Sleep(100);
  }
  if (other == nullptr) return false;

  std::wstring files;
  int count = 0;
  wchar_t** words = ::CommandLineToArgvW(::GetCommandLineW(), &count);
  for (int i = 1; words != nullptr && i < count; i++) {
    if (words[i][0] == L'-') continue;
    // A link of yfcm goes on as it is.
    if (::_wcsnicmp(words[i], L"yfcm:", 5) == 0) {
      files += std::wstring(words[i]) + L"\n";
      continue;
    }
    // Seen from the folder of this start.
    const DWORD need = ::GetFullPathNameW(words[i], 0, nullptr, nullptr);
    std::wstring path(need, L'\0');
    path.resize(::GetFullPathNameW(words[i], need, &path[0], nullptr));
    files += path + L"\n";
  }
  ::LocalFree(words);
  DWORD process = 0;
  ::GetWindowThreadProcessId(other, &process);
  ::AllowSetForegroundWindow(process);
  COPYDATASTRUCT send = {};
  send.dwData = 0x7966636D;  // yfcm
  send.cbData = static_cast<DWORD>(files.size() * sizeof(wchar_t));
  send.lpData = files.empty() ? nullptr : &files[0];
  DWORD_PTR said = 0;
  ::SendMessageTimeoutW(other, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&send), SMTO_ABORTIFHUNG, 5000, &said);
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  if (HandOver()) return EXIT_SUCCESS;

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1180, 800);
  if (!window.Create(L"yfcm", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
