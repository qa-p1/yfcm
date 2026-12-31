// Text between Windows (UTF-16) and everything else (UTF-8).
#pragma once
#include <string>

std::string Utf8(const wchar_t* text);
std::wstring Wide(const std::string& text);
