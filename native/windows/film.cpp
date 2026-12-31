#include "film.h"

#include <windows.h>

#include <codecapi.h>
#include <combaseapi.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "words.h"
#include "yfcm_film.h"

using Microsoft::WRL::ComPtr;

namespace {

// The system counts time in tenths of a millionth.
constexpr double kSecond = 10'000'000.0;

// Rust calls from threads of its own, so the rooms of the system are kept open for all of them.
bool Rooms() {
  static const bool open = [] {
    CO_MTA_USAGE_COOKIE cookie;
    CoIncrementMTAUsage(&cookie);
    return SUCCEEDED(MFStartup(MF_VERSION, MFSTARTUP_LITE));
  }();
  return open;
}

// A number out of the few words that Rust sends. They come in one line, each name once.
double Number(const std::string& spec, const char* name, double usual) {
  size_t at = spec.find("\"" + std::string(name) + "\":");
  if (at == std::string::npos) return usual;
  const char* from = spec.c_str() + at + strlen(name) + 3;
  char* end = nullptr;
  double v = strtod(from, &end);
  return end == from ? usual : v;
}

int32_t Said(HRESULT hr) {
  if (SUCCEEDED(hr)) return 1;
  return hr == HRESULT_FROM_WIN32(ERROR_DISK_FULL) || hr == HRESULT_FROM_WIN32(ERROR_HANDLE_DISK_FULL) ? -2 : -1;
}

struct Film {
  ComPtr<IMFSinkWriter> writer;
  DWORD pictures = 0;
  DWORD ears = 0;
  bool sound = false;
  uint32_t wide = 0, high = 0;
  uint32_t rate = 48000, channels = 1;
  uint64_t heard = 0;
  LONGLONG each = 0;
  bool begun = false;
};

ComPtr<IMFMediaType> Picture(const GUID& kind, const Film& f, double fps) {
  ComPtr<IMFMediaType> t;
  if (FAILED(MFCreateMediaType(&t))) return nullptr;
  t->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  t->SetGUID(MF_MT_SUBTYPE, kind);
  t->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
  MFSetAttributeSize(t.Get(), MF_MT_FRAME_SIZE, f.wide, f.high);
  MFSetAttributeRatio(t.Get(), MF_MT_FRAME_RATE, static_cast<UINT32>(std::lround(fps * 1000)), 1000);
  MFSetAttributeRatio(t.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
  t->SetUINT32(MF_MT_YUV_MATRIX, MFVideoTransferMatrix_BT709);
  t->SetUINT32(MF_MT_VIDEO_PRIMARIES, MFVideoPrimaries_BT709);
  t->SetUINT32(MF_MT_TRANSFER_FUNCTION, MFVideoTransFunc_709);
  t->SetUINT32(MF_MT_VIDEO_NOMINAL_RANGE, MFNominalRange_16_235);
  return t;
}

ComPtr<IMFMediaType> Sound(const GUID& kind, const Film& f) {
  ComPtr<IMFMediaType> t;
  if (FAILED(MFCreateMediaType(&t))) return nullptr;
  t->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  t->SetGUID(MF_MT_SUBTYPE, kind);
  t->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
  t->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, f.rate);
  t->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, f.channels);
  return t;
}

HRESULT Open(Film* f, const std::string& path, const std::string& spec) {
  double fps = std::max(1.0, Number(spec, "fps", 30));
  f->wide = static_cast<uint32_t>(Number(spec, "wide", 0));
  f->high = static_cast<uint32_t>(Number(spec, "high", 0));
  f->sound = spec.find("\"sound\":{") != std::string::npos;
  f->rate = static_cast<uint32_t>(Number(spec, "rate", 48000));
  f->channels = static_cast<uint32_t>(Number(spec, "channels", 1));
  f->each = static_cast<LONGLONG>(std::llround(kSecond / fps));
  bool hevc = spec.find("\"kind\":\"hevc") != std::string::npos;

  ComPtr<IMFAttributes> how;
  HRESULT hr = MFCreateAttributes(&how, 2);
  if (FAILED(hr)) return hr;
  how->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, TRUE);
  // In pieces, so that the file is a film also when the app is gone the next moment.
  how->SetGUID(MF_TRANSCODE_CONTAINERTYPE, MFTranscodeContainerType_FMPEG4);
  hr = MFCreateSinkWriterFromURL(Wide(path).c_str(), nullptr, how.Get(), &f->writer);
  if (FAILED(hr)) return hr;

  ComPtr<IMFMediaType> out = Picture(hevc ? MFVideoFormat_HEVC : MFVideoFormat_H264, *f, fps);
  if (!out) return E_OUTOFMEMORY;
  out->SetUINT32(MF_MT_AVG_BITRATE, static_cast<UINT32>(std::min(Number(spec, "mbit", 8) * 1e6, 4e8)));
  if (!hevc) out->SetUINT32(MF_MT_MPEG2_PROFILE, eAVEncH264VProfile_High);
  // A picture that stands alone each second.
  out->SetUINT32(MF_MT_MAX_KEYFRAME_SPACING, static_cast<UINT32>(std::ceil(fps)));
  hr = f->writer->AddStream(out.Get(), &f->pictures);
  if (FAILED(hr)) return hr;
  ComPtr<IMFMediaType> in = Picture(MFVideoFormat_NV12, *f, fps);
  if (!in) return E_OUTOFMEMORY;
  in->SetUINT32(MF_MT_DEFAULT_STRIDE, f->wide);
  hr = f->writer->SetInputMediaType(f->pictures, in.Get(), nullptr);
  if (FAILED(hr)) return hr;

  if (f->sound) {
    out = Sound(MFAudioFormat_AAC, *f);
    if (!out) return E_OUTOFMEMORY;
    out->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, f->channels > 1 ? 24000 : 16000);
    hr = f->writer->AddStream(out.Get(), &f->ears);
    if (FAILED(hr)) return hr;
    in = Sound(MFAudioFormat_PCM, *f);
    if (!in) return E_OUTOFMEMORY;
    in->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, f->channels * 2);
    in->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, f->rate * f->channels * 2);
    hr = f->writer->SetInputMediaType(f->ears, in.Get(), nullptr);
    if (FAILED(hr)) return hr;
  }
  hr = f->writer->BeginWriting();
  f->begun = SUCCEEDED(hr);
  return hr;
}

// Hands `bytes` bytes over that `fill` writes.
template <typename Fill>
HRESULT Give(Film* f, DWORD stream, DWORD bytes, LONGLONG at, LONGLONG length, Fill fill) {
  ComPtr<IMFMediaBuffer> buffer;
  HRESULT hr = MFCreateMemoryBuffer(bytes, &buffer);
  if (FAILED(hr)) return hr;
  BYTE* to = nullptr;
  hr = buffer->Lock(&to, nullptr, nullptr);
  if (FAILED(hr)) return hr;
  fill(to);
  buffer->Unlock();
  buffer->SetCurrentLength(bytes);
  ComPtr<IMFSample> sample;
  hr = MFCreateSample(&sample);
  if (FAILED(hr)) return hr;
  sample->AddBuffer(buffer.Get());
  sample->SetSampleTime(at);
  sample->SetSampleDuration(length);
  return f->writer->WriteSample(stream, sample.Get());
}

void* Begin(const char* path, const char* spec) {
  if (path == nullptr || spec == nullptr || !Rooms()) return nullptr;
  auto* f = new Film();
  if (FAILED(Open(f, path, spec))) {
    delete f;
    DeleteFileW(Wide(path).c_str());
    return nullptr;
  }
  return f;
}

int32_t Frame(void* film, double time, const uint8_t* y, uint32_t y_line, const uint8_t* c, uint32_t c_line) {
  auto* f = static_cast<Film*>(film);
  uint32_t rows = f->high / 2;
  return Said(Give(f, f->pictures, f->wide * (f->high + rows), std::llround(time * kSecond), f->each, [&](BYTE* to) {
    for (uint32_t i = 0; i < f->high; i++, to += f->wide) memcpy(to, y + size_t{i} * y_line, f->wide);
    for (uint32_t i = 0; i < rows; i++, to += f->wide) memcpy(to, c + size_t{i} * c_line, f->wide);
  }));
}

int32_t Hear(void* film, const float* samples, uint32_t count) {
  auto* f = static_cast<Film*>(film);
  if (!f->sound || count < f->channels) return 1;
  uint64_t moments = count / f->channels;
  auto at = static_cast<LONGLONG>(f->heard * 10'000'000 / f->rate);
  auto end = static_cast<LONGLONG>((f->heard + moments) * 10'000'000 / f->rate);
  f->heard += moments;
  auto numbers = static_cast<uint32_t>(moments * f->channels);
  return Said(Give(f, f->ears, numbers * 2, at, end - at, [&](BYTE* to) {
    auto* out = reinterpret_cast<int16_t*>(to);
    for (uint32_t i = 0; i < numbers; i++) {
      out[i] = static_cast<int16_t>(std::lround(std::clamp(samples[i], -1.0f, 1.0f) * 32767.0f));
    }
  }));
}

int32_t End(void* film, double seconds) {
  auto* f = static_cast<Film*>(film);
  // Without a picture there is nothing to write an end for.
  HRESULT hr = f->begun && seconds > 0 ? f->writer->Finalize() : S_OK;
  delete f;
  return Said(hr);
}

bool Has(const GUID& kind) {
  MFT_REGISTER_TYPE_INFO out = {MFMediaType_Video, kind};
  IMFActivate** found = nullptr;
  UINT32 count = 0;
  HRESULT hr = MFTEnumEx(MFT_CATEGORY_VIDEO_ENCODER, MFT_ENUM_FLAG_ALL | MFT_ENUM_FLAG_SORTANDFILTER, nullptr, &out, &found, &count);
  if (FAILED(hr)) return false;
  for (UINT32 i = 0; i < count; i++) found[i]->Release();
  CoTaskMemFree(found);
  return count > 0;
}

}  // namespace

void FilmStart() {
  if (!Rooms()) return;
  std::string kinds;
  if (Has(MFVideoFormat_H264)) kinds = "avc";
  if (Has(MFVideoFormat_HEVC)) kinds += kinds.empty() ? "hevc" : ",hevc";
  if (kinds.empty()) return;
  YfcmFilms films = {kinds.c_str(), Begin, Frame, Hear, End};
  yfcm_set_films(&films);
}
