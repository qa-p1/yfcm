#include "words.h"

#include <windows.h>

std::string Utf8(const wchar_t* text) {
  if (text == nullptr || *text == 0) return "";
  int need = WideCharToMultiByte(CP_UTF8, 0, text, -1, nullptr, 0, nullptr, nullptr);
  if (need <= 1) return "";
  std::string out(static_cast<size_t>(need), '\0');
  WideCharToMultiByte(CP_UTF8, 0, text, -1, &out[0], need, nullptr, nullptr);
  out.resize(static_cast<size_t>(need) - 1);
  return out;
}

std::wstring Wide(const std::string& text) {
  if (text.empty()) return L"";
  int size = static_cast<int>(text.size());
  int need = MultiByteToWideChar(CP_UTF8, 0, text.data(), size, nullptr, 0);
  std::wstring out(static_cast<size_t>(need), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.data(), size, &out[0], need);
  return out;
}
