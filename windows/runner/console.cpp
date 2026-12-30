// `yfcm` in a console: yfcm.com stands beside yfcm.exe, and Windows takes it first. A program with a window cannot write into
// the console it was started from and is not waited for. This one can, and opens the window when there is nothing else to do.
#include <windows.h>

#include <yfcm_native/yfcm_native_plugin.h>

#include <cstdlib>
#include <string>
#include <vector>

#include "utils.h"

int wmain(int count, wchar_t** words) {
  std::vector<std::string> own;
  std::vector<const char*> list;
  for (int i = 0; i < count; i++) own.push_back(Utf8FromUtf16(words[i]));
  for (const std::string& w : own) list.push_back(w.c_str());

  const UINT before = ::GetConsoleOutputCP();
  ::SetConsoleOutputCP(CP_UTF8);
  const int said = YfcmNativeCommandLine(count, list.data());
  if (before != 0) ::SetConsoleOutputCP(before);
  if (said >= 0) return said;

  // The same place with another ending, and the words as they came.
  std::vector<wchar_t> path(32768);
  const DWORD length = ::GetModuleFileNameW(nullptr, path.data(), static_cast<DWORD>(path.size()));
  std::wstring exe(path.data(), length);
  const size_t dot = exe.rfind(L'.');
  if (dot == std::wstring::npos) return EXIT_FAILURE;
  exe.replace(dot, std::wstring::npos, L".exe");
  std::wstring line = L"\"" + exe + L"\"";
  for (int i = 1; i < count; i++) line += L" \"" + std::wstring(words[i]) + L"\"";
  STARTUPINFOW start = {};
  start.cb = sizeof(start);
  PROCESS_INFORMATION made = {};
  if (!::CreateProcessW(exe.c_str(), &line[0], nullptr, nullptr, FALSE, DETACHED_PROCESS, nullptr, nullptr, &start, &made)) {
    return EXIT_FAILURE;
  }
  ::CloseHandle(made.hThread);
  ::CloseHandle(made.hProcess);
  return EXIT_SUCCESS;
}
