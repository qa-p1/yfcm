#include "opener.h"

#include <windows.h>

#include <propvarutil.h>
#include <shlwapi.h>
#include <wincodec.h>
#include <wrl/client.h>

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <memory>
#include <vector>

#include "words.h"
#include "yfcm.h"

using Microsoft::WRL::ComPtr;

namespace {

class Com {
 public:
  Com() : ok_(SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) {}
  ~Com() {
    if (ok_) CoUninitialize();
  }
  Com(const Com&) = delete;
  Com& operator=(const Com&) = delete;

 private:
  bool ok_;
};

struct Kept {
  std::vector<uint8_t> pixels;
  std::string exif;
};

// One value of a photo by the name that Windows has for it.
class Values {
 public:
  explicit Values(IWICBitmapFrameDecode* frame) { frame->GetMetadataQueryReader(&reader_); }

  double Number(const wchar_t* name, double usual) {
    PROPVARIANT v;
    PropVariantInit(&v);
    double out = usual;
    if (reader_ && SUCCEEDED(reader_->GetMetadataByName(name, &v)) && FAILED(PropVariantToDouble(v, &out))) out = usual;
    PropVariantClear(&v);
    return out;
  }
  std::string Text(const wchar_t* name) {
    PROPVARIANT v;
    PropVariantInit(&v);
    std::string out;
    wchar_t* text = nullptr;
    if (reader_ && SUCCEEDED(reader_->GetMetadataByName(name, &v)) && v.vt != VT_EMPTY &&
        SUCCEEDED(PropVariantToStringAlloc(v, &text))) {
      out = Utf8(text);
      CoTaskMemFree(text);
    }
    PropVariantClear(&v);
    return out;
  }
  // As a clock on the wall said it: 2026:12:30 20:15:00
  std::string Taken() {
    PROPVARIANT v;
    PropVariantInit(&v);
    std::string out;
    FILETIME utc = {}, local = {};
    SYSTEMTIME t = {};
    if (reader_ && SUCCEEDED(reader_->GetMetadataByName(L"System.Photo.DateTaken", &v)) && v.vt == VT_FILETIME) {
      utc = v.filetime;
      if (FileTimeToLocalFileTime(&utc, &local) && FileTimeToSystemTime(&local, &t)) {
        char text[32];
        snprintf(text, sizeof(text), "%04u:%02u:%02u %02u:%02u:%02u", static_cast<unsigned>(t.wYear),
                 static_cast<unsigned>(t.wMonth), static_cast<unsigned>(t.wDay), static_cast<unsigned>(t.wHour),
                 static_cast<unsigned>(t.wMinute), static_cast<unsigned>(t.wSecond));
        out = text;
      }
    }
    PropVariantClear(&v);
    return out;
  }

 private:
  ComPtr<IWICMetadataQueryReader> reader_;
};

void Add(std::string* json, const char* name, const std::string& text) {
  if (text.empty()) return;
  *json += *json == "{" ? "\"" : ",\"";
  *json += name;
  *json += "\":\"";
  for (char c : text) {
    if (c == '"' || c == '\\') *json += '\\';
    if (static_cast<unsigned char>(c) >= 0x20) *json += c;
  }
  *json += '"';
}
void Add(std::string* json, const char* name, double v, bool whole) {
  if (!(v > 0)) return;
  char text[48];
  snprintf(text, sizeof(text), whole ? "%.0f" : "%.8g", v);
  *json += *json == "{" ? "\"" : ",\"";
  *json += name;
  *json += "\":";
  *json += text;
}
std::string Exif(Values& v) {
  std::string j = "{";
  Add(&j, "taken", v.Taken());
  Add(&j, "make", v.Text(L"System.Photo.CameraManufacturer"));
  Add(&j, "model", v.Text(L"System.Photo.CameraModel"));
  Add(&j, "lens", v.Text(L"System.Photo.LensModel"));
  Add(&j, "copyright", v.Text(L"System.Copyright"));
  Add(&j, "shutter", v.Number(L"System.Photo.ExposureTime", 0), false);
  Add(&j, "aperture", v.Number(L"System.Photo.FNumber", 0), false);
  Add(&j, "iso", v.Number(L"System.Photo.ISOSpeed", 0), true);
  Add(&j, "focal", v.Number(L"System.Photo.FocalLength", 0), false);
  Add(&j, "focal35", v.Number(L"System.Photo.FocalLengthInFilm", 0), true);
  return j + "}";
}

// Brings colours that belong to another room, as the ones of new phones do, into sRGB. Without a profile nothing changes.
ComPtr<IWICBitmapSource> InSrgb(IWICImagingFactory* factory, IWICBitmapFrameDecode* frame, IWICBitmapSource* picture) {
  ComPtr<IWICBitmapSource> same(picture);
  UINT count = 0;
  if (FAILED(frame->GetColorContexts(0, nullptr, &count)) || count == 0) return same;
  std::vector<ComPtr<IWICColorContext>> own(count);
  std::vector<IWICColorContext*> raw(count);
  for (UINT i = 0; i < count; i++) {
    if (FAILED(factory->CreateColorContext(&own[i]))) return same;
    raw[i] = own[i].Get();
  }
  if (FAILED(frame->GetColorContexts(count, raw.data(), &count))) return same;
  ComPtr<IWICColorContext> from, to;
  for (UINT i = 0; i < count; i++) {
    WICColorContextType type = WICColorContextUninitialized;
    if (SUCCEEDED(raw[i]->GetType(&type)) && type == WICColorContextProfile) from = raw[i];
  }
  if (!from || FAILED(factory->CreateColorContext(&to)) || FAILED(to->InitializeFromExifColorSpace(1))) return same;
  ComPtr<IWICColorTransform> change;
  if (FAILED(factory->CreateColorTransformer(&change)) ||
      FAILED(change->Initialize(picture, from.Get(), to.Get(), GUID_WICPixelFormat32bppBGRA))) {
    return same;
  }
  ComPtr<IWICBitmapSource> out;
  change.As(&out);
  return out ? out : same;
}

// Puts a picture upright: `way` is 1 to 8 as cameras write it.
void Upright(std::vector<uint8_t>* pixels, UINT* wide, UINT* high, int way) {
  if (way < 2 || way > 8) return;
  const UINT w = *wide, h = *high;
  const bool turned = way > 4;
  const UINT ow = turned ? h : w, oh = turned ? w : h;
  std::vector<uint8_t> out(pixels->size());
  const auto* from = reinterpret_cast<const uint32_t*>(pixels->data());
  auto* to = reinterpret_cast<uint32_t*>(out.data());
  for (UINT y = 0; y < oh; y++) {
    for (UINT x = 0; x < ow; x++) {
      UINT sx = x, sy = y;
      switch (way) {
        case 2: sx = w - 1 - x; break;
        case 3: sx = w - 1 - x, sy = h - 1 - y; break;
        case 4: sy = h - 1 - y; break;
        case 5: sx = y, sy = x; break;
        case 6: sx = y, sy = h - 1 - x; break;
        case 7: sx = w - 1 - y, sy = h - 1 - x; break;
        default: sx = w - 1 - y, sy = x; break;
      }
      to[size_t(y) * ow + x] = from[size_t(sy) * w + sx];
    }
  }
  pixels->swap(out);
  *wide = ow;
  *high = oh;
}

bool Open(const char* path, uint32_t longest, YfcmOpened* out) {
  std::wstring file = Wide(path);
  // Rust reads the light of a DNG itself, which is better than a finished picture.
  if (_wcsicmp(PathFindExtensionW(file.c_str()), L".dng") == 0) return false;
  Com com;
  ComPtr<IWICImagingFactory> factory;
  ComPtr<IWICBitmapDecoder> decoder;
  ComPtr<IWICBitmapFrameDecode> frame;
  if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory))) ||
      FAILED(factory->CreateDecoderFromFilename(file.c_str(), nullptr, GENERIC_READ, WICDecodeMetadataCacheOnDemand, &decoder)) ||
      FAILED(decoder->GetFrame(0, &frame))) {
    return false;
  }
  UINT wide = 0, high = 0;
  if (FAILED(frame->GetSize(&wide, &high)) || wide == 0 || high == 0) return false;
  ComPtr<IWICBitmapSource> picture = frame;
  const UINT side = std::max(wide, high);
  if (longest > 0 && longest < side) {
    ComPtr<IWICBitmapScaler> smaller;
    const double k = double(longest) / side;
    const UINT w = std::max(1u, static_cast<UINT>(wide * k + 0.5)), h = std::max(1u, static_cast<UINT>(high * k + 0.5));
    if (SUCCEEDED(factory->CreateBitmapScaler(&smaller)) &&
        SUCCEEDED(smaller->Initialize(frame.Get(), w, h, WICBitmapInterpolationModeFant))) {
      picture = smaller;
      wide = w;
      high = h;
    }
  }
  picture = InSrgb(factory.Get(), frame.Get(), picture.Get());
  ComPtr<IWICFormatConverter> rgba;
  if (FAILED(factory->CreateFormatConverter(&rgba)) ||
      FAILED(rgba->Initialize(picture.Get(), GUID_WICPixelFormat32bppRGBA, WICBitmapDitherTypeNone, nullptr, 0,
                              WICBitmapPaletteTypeCustom))) {
    return false;
  }
  auto kept = std::make_unique<Kept>();
  const size_t bytes = size_t(wide) * high * 4;
  if (bytes > 0xFFFFFFFFu) return false;
  kept->pixels.resize(bytes);
  if (FAILED(rgba->CopyPixels(nullptr, wide * 4, static_cast<UINT>(bytes), kept->pixels.data()))) return false;
  Values values(frame.Get());
  kept->exif = Exif(values);
  // The codec for HEIF turns the picture itself.
  GUID container = {};
  decoder->GetContainerFormat(&container);
  const GUID heif = {0xE1E62521, 0x6787, 0x405B, {0xA3, 0x39, 0x50, 0x07, 0x15, 0xB5, 0x76, 0x3F}};
  if (container != heif) Upright(&kept->pixels, &wide, &high, static_cast<int>(values.Number(L"System.Photo.Orientation", 1)));
  out->wide = wide;
  out->high = high;
  out->kind = 0;
  out->pixels = kept->pixels.data();
  out->line = size_t(wide) * 4;
  out->exif = kept->exif.c_str();
  out->keep = kept.release();
  return true;
}

void End(YfcmOpened* out) {
  delete static_cast<Kept*>(out->keep);
  out->keep = nullptr;
}

}  // namespace

void OpenerStart() { yfcm_set_opener(Open, End); }

bool SavePng(HBITMAP bitmap, const std::wstring& path) {
  Com com;
  ComPtr<IWICImagingFactory> factory;
  ComPtr<IWICBitmap> picture;
  ComPtr<IWICStream> stream;
  ComPtr<IWICBitmapEncoder> encoder;
  ComPtr<IWICBitmapFrameEncode> frame;
  return SUCCEEDED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory))) &&
         SUCCEEDED(factory->CreateBitmapFromHBITMAP(bitmap, nullptr, WICBitmapIgnoreAlpha, &picture)) &&
         SUCCEEDED(factory->CreateStream(&stream)) && SUCCEEDED(stream->InitializeFromFilename(path.c_str(), GENERIC_WRITE)) &&
         SUCCEEDED(factory->CreateEncoder(GUID_ContainerFormatPng, nullptr, &encoder)) &&
         SUCCEEDED(encoder->Initialize(stream.Get(), WICBitmapEncoderNoCache)) &&
         SUCCEEDED(encoder->CreateNewFrame(&frame, nullptr)) && SUCCEEDED(frame->Initialize(nullptr)) &&
         SUCCEEDED(frame->WriteSource(picture.Get(), nullptr)) && SUCCEEDED(frame->Commit()) && SUCCEEDED(encoder->Commit());
}
