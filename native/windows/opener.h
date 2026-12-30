// Lets Windows open what Rust does not know: HEIF, WebP, TIFF, and the RAW files that its codecs know.
#pragma once
#include <string>

void OpenerStart();

struct HBITMAP__;
// Writes a bitmap as a PNG. For a part of the screen.
bool SavePng(HBITMAP__* bitmap, const std::wstring& path);
