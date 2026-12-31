#include "webcam.h"

#include <windows.h>

#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <strmif.h>
#include <wrl/client.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>

#include "hands.h"
#include "words.h"
#include "yfcm.h"

using Microsoft::WRL::ComPtr;

namespace {

constexpr DWORD kVideo = static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM);

// The rooms of the system for this thread.
class Rooms {
 public:
  Rooms() {
    com_ = SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED));
    media_ = SUCCEEDED(MFStartup(MF_VERSION, MFSTARTUP_LITE));
  }
  ~Rooms() {
    if (media_) MFShutdown();
    if (com_) CoUninitialize();
  }
  Rooms(const Rooms&) = delete;
  Rooms& operator=(const Rooms&) = delete;

 private:
  bool com_ = false;
  bool media_ = false;
};

int Kind(const GUID& type) {
  if (type == MFVideoFormat_NV12) return 0;
  if (type == MFVideoFormat_YUY2) return 1;
  if (type == MFVideoFormat_MJPG) return 2;
  if (type == MFVideoFormat_UYVY) return 3;
  return -1;
}

std::string Text(IMFActivate* device, const GUID& key) {
  wchar_t* text = nullptr;
  UINT32 size = 0;
  if (FAILED(device->GetAllocatedString(key, &text, &size))) return "";
  std::string out = Utf8(text);
  CoTaskMemFree(text);
  return out;
}

template <typename Each>
void EachDevice(Each each) {
  ComPtr<IMFAttributes> which;
  if (FAILED(MFCreateAttributes(&which, 1))) return;
  which->SetGUID(MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE, MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID);
  IMFActivate** devices = nullptr;
  UINT32 count = 0;
  if (FAILED(MFEnumDeviceSources(which.Get(), &devices, &count))) return;
  for (UINT32 i = 0; i < count; i++) {
    each(devices[i]);
    devices[i]->Release();
  }
  CoTaskMemFree(devices);
}

HRESULT SourceOf(const std::string& id, ComPtr<IMFMediaSource>* out, std::string* name) {
  HRESULT said = MF_E_NOT_FOUND;
  EachDevice([&](IMFActivate* d) {
    if (Text(d, MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_SYMBOLIC_LINK) != id) return;
    *name = Text(d, MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME);
    said = d->ActivateObject(IID_PPV_ARGS(out->ReleaseAndGetAddressOf()));
  });
  return said;
}

const char* Why(HRESULT r) {
  if (r == E_ACCESSDENIED) return "refused";
  if (r == MF_E_NOT_FOUND || r == MF_E_VIDEO_RECORDING_DEVICE_INVALIDATED || r == HRESULT_FROM_WIN32(ERROR_DEVICE_NOT_CONNECTED) ||
      r == HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND)) {
    return "missing";
  }
  if (r == MF_E_HW_MFT_FAILED_START_STREAMING || r == MF_E_VIDEO_RECORDING_DEVICE_PREEMPTED ||
      r == HRESULT_FROM_WIN32(ERROR_SHARING_VIOLATION) || r == HRESULT_FROM_WIN32(ERROR_BUSY) ||
      r == HRESULT_FROM_WIN32(ERROR_NO_SYSTEM_RESOURCES)) {
    return "taken";
  }
  return "failed";
}

std::string Now() {
  SYSTEMTIME t;
  GetLocalTime(&t);
  char out[32];
  snprintf(out, sizeof(out), "%04u:%02u:%02u %02u:%02u:%02u", static_cast<unsigned>(t.wYear), static_cast<unsigned>(t.wMonth),
           static_cast<unsigned>(t.wDay), static_cast<unsigned>(t.wHour), static_cast<unsigned>(t.wMinute),
           static_cast<unsigned>(t.wSecond));
  return out;
}

struct Offer {
  YfcmFormat format{};
  ComPtr<IMFMediaType> type;
};

std::vector<Offer> Offers(IMFSourceReader* reader) {
  std::vector<Offer> out;
  for (DWORD i = 0; i < 512; i++) {
    ComPtr<IMFMediaType> type;
    if (FAILED(reader->GetNativeMediaType(kVideo, i, &type))) break;
    GUID kind = {};
    UINT32 wide = 0, high = 0, up = 0, down = 1;
    if (FAILED(type->GetGUID(MF_MT_SUBTYPE, &kind)) || Kind(kind) < 0) continue;
    if (FAILED(MFGetAttributeSize(type.Get(), MF_MT_FRAME_SIZE, &wide, &high))) continue;
    if (FAILED(MFGetAttributeRatio(type.Get(), MF_MT_FRAME_RATE, &up, &down)) || down == 0) up = 0, down = 1;
    Offer o;
    o.format = {static_cast<uint32_t>(Kind(kind)), wide, high, (up + down / 2) / down};
    o.type = type;
    out.push_back(o);
  }
  return out;
}

int32_t Best(const std::vector<Offer>& all, bool photo) {
  std::vector<YfcmFormat> formats;
  for (const Offer& o : all) formats.push_back(o.format);
  return yfcm_best_format(formats.data(), formats.size(), photo);
}

bool Brightness(IMFMediaSource* source, ComPtr<IAMVideoProcAmp>* amp, long* least, long* most, long* usual) {
  long step = 0, flags = 0;
  return SUCCEEDED(source->QueryInterface(IID_PPV_ARGS(amp->ReleaseAndGetAddressOf()))) &&
         SUCCEEDED((*amp)->GetRange(VideoProcAmp_Brightness, least, most, &step, usual, &flags)) && *most > *least;
}

}  // namespace

// The camera while it runs. Lives on its thread.
class Webcam::Work {
 public:
  HRESULT Open(const std::string& id) {
    HRESULT r = SourceOf(id, &source_, &name_);
    if (FAILED(r)) return r;
    r = MFCreateSourceReaderFromMediaSource(source_.Get(), nullptr, &reader_);
    if (FAILED(r)) return r;
    offers_ = Offers(reader_.Get());
    int32_t best = Best(offers_, false);
    if (best < 0) return MF_E_INVALIDMEDIATYPE;
    r = Use(static_cast<size_t>(best));
    if (FAILED(r)) return r;
    hands_.Begin(source_.Get());
    // The first picture shows whether somebody else has the camera.
    ComPtr<IMFSample> first;
    return Next(&first);
  }
  ~Work() {
    reader_.Reset();
    if (source_) {
      hands_.Apply(source_.Get(), Hand());
      source_->Shutdown();
    }
  }

  // Waits for a picture.
  HRESULT Next(ComPtr<IMFSample>* out) {
    // A camera that starts says a few times that there is nothing yet.
    for (int i = 0; i < 200; i++) {
      DWORD stream = 0, flags = 0;
      LONGLONG at = 0;
      HRESULT r = reader_->ReadSample(kVideo, 0, &stream, &flags, &at, out->ReleaseAndGetAddressOf());
      if (FAILED(r)) return r;
      if (flags & (MF_SOURCE_READERF_ERROR | MF_SOURCE_READERF_ENDOFSTREAM)) return MF_E_VIDEO_RECORDING_DEVICE_INVALIDATED;
      if (*out) return S_OK;
    }
    return E_FAIL;
  }

  // Hands the bytes of a picture to `with`.
  template <typename With>
  int32_t Read(IMFSample* sample, With with) {
    ComPtr<IMFMediaBuffer> buffer;
    BYTE* data = nullptr;
    DWORD most = 0, size = 0;
    if (FAILED(sample->ConvertToContiguousBuffer(&buffer)) || FAILED(buffer->Lock(&data, &most, &size))) return -1;
    // All rows are together in this buffer. How long one is follows from the size.
    uint32_t line = now.high == 0 ? 0 : now.kind == 0 ? static_cast<uint32_t>(uint64_t(size) * 2 / (uint64_t(now.high) * 3))
                                    : now.kind == 2   ? 0
                                                      : size / now.high;
    uint32_t least = now.kind == 0 ? now.wide : now.wide * 2;
    int32_t said = with(data, static_cast<size_t>(size), line < least ? 0 : line);
    buffer->Unlock();
    return said;
  }

  int32_t Show(IMFSample* sample, uint32_t live) {
    return Read(sample, [&](const uint8_t* data, size_t size, uint32_t line) {
      return yfcm_live_frame(live, now.kind, now.wide, now.high, data, size, line, matrix_, full_);
    });
  }

  std::string Photo(const std::string& path, uint32_t live) {
    // A larger size than the live picture has costs a moment, because the camera starts anew.
    int32_t best = Best(offers_, true);
    size_t before = used_;
    ComPtr<IMFSample> sample;
    bool other = false;
    if (best >= 0) {
      const YfcmFormat& f = offers_[static_cast<size_t>(best)].format;
      other = uint64_t(f.wide) * f.high > uint64_t(now.wide) * now.high * 14 / 10;
    }
    if (other && SUCCEEDED(Use(static_cast<size_t>(best)))) {
      // The first ones are too dark or too bright until the camera has measured.
      for (int i = 0; i < 8; i++) {
        ComPtr<IMFSample> next;
        if (FAILED(Next(&next))) break;
        sample = next;
      }
    }
    if (!sample) {
      if (other) Use(before);
      other = false;
      if (FAILED(Next(&sample))) return "failed";
    }
    int32_t r = Read(sample.Get(), [&](const uint8_t* data, size_t size, uint32_t line) {
      return yfcm_frame_save(now.kind, now.wide, now.high, data, size, line, matrix_, full_, path.c_str(), Now().c_str(),
                             name_.c_str());
    });
    if (other) {
      Use(before);
    } else {
      Show(sample.Get(), live);
    }
    return r == 1 ? "" : r == -2 ? "full" : "failed";
  }

  void Light(double ev) {
    ComPtr<IAMVideoProcAmp> amp;
    long least = 0, most = 0, usual = 0;
    if (!Brightness(source_.Get(), &amp, &least, &most, &usual)) return;
    // Half of what the camera has: the rest only washes the picture out.
    double by = ev / 3 * 0.6 * static_cast<double>(ev > 0 ? most - usual : usual - least);
    amp->Set(VideoProcAmp_Brightness, usual + std::lround(by), VideoProcAmp_Flags_Manual);
  }

  // Time, distance and white. The answer is what the camera says of them.
  Hand Hold(const Hand& ask) {
    hands_.Apply(source_.Get(), ask);
    return hands_.Now(source_.Get());
  }

  YfcmFormat now{};

 private:
  HRESULT Use(size_t i) {
    IMFMediaType* type = offers_[i].type.Get();
    HRESULT r = reader_->SetCurrentMediaType(kVideo, nullptr, type);
    if (FAILED(r)) return r;
    used_ = i;
    now = offers_[i].format;
    UINT32 said = 0;
    full_ = now.kind == 2 || (SUCCEEDED(type->GetUINT32(MF_MT_VIDEO_NOMINAL_RANGE, &said)) && said == MFNominalRange_0_255);
    said = 0;
    type->GetUINT32(MF_MT_YUV_MATRIX, &said);
    // Where nobody says it, it is the older one.
    matrix_ = now.kind != 2 && said == MFVideoTransferMatrix_BT709 ? uint8_t{1} : uint8_t{0};
    return S_OK;
  }

  ComPtr<IMFMediaSource> source_;
  ComPtr<IMFSourceReader> reader_;
  std::vector<Offer> offers_;
  Hands hands_;
  std::string name_;
  size_t used_ = 0;
  uint8_t matrix_ = 0;
  bool full_ = false;
};

std::vector<WebcamLens> Webcam::All() {
  std::vector<WebcamLens> out;
  // On a thread of its own, because the one of the window has other rooms.
  std::thread([&out] {
    Rooms rooms;
    EachDevice([&](IMFActivate* d) {
      WebcamLens l;
      l.id = Text(d, MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_SYMBOLIC_LINK);
      l.name = Text(d, MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME);
      ComPtr<IMFMediaSource> source;
      if (SUCCEEDED(d->ActivateObject(IID_PPV_ARGS(&source)))) {
        ComPtr<IAMVideoProcAmp> amp;
        long least = 0, most = 0, usual = 0;
        l.light = Brightness(source.Get(), &amp, &least, &most, &usual);
        amp.Reset();
        l.can = Hands::Can(source.Get());
        source->Shutdown();
        d->ShutdownObject();
      }
      if (!l.id.empty()) out.push_back(l);
    });
  }).join();
  return out;
}

std::vector<std::string> Webcam::Facts() {
  std::vector<std::string> out;
  std::thread([&out] {
    static const char* const kinds[] = {"NV12", "YUY2", "MJPEG", "UYVY"};
    Rooms rooms;
    EachDevice([&](IMFActivate* d) {
      out.push_back(Text(d, MF_DEVSOURCE_ATTRIBUTE_FRIENDLY_NAME));
      ComPtr<IMFMediaSource> source;
      ComPtr<IMFSourceReader> reader;
      if (FAILED(d->ActivateObject(IID_PPV_ARGS(&source)))) return;
      if (SUCCEEDED(MFCreateSourceReaderFromMediaSource(source.Get(), nullptr, &reader))) {
        for (const Offer& o : Offers(reader.Get())) {
          out.push_back("  " + std::to_string(o.format.wide) + "x" + std::to_string(o.format.high) + " " + kinds[o.format.kind] +
                        " " + std::to_string(o.format.fps) + " fps");
        }
      }
      reader.Reset();
      source->Shutdown();
      d->ShutdownObject();
    });
  }).join();
  return out;
}

void Webcam::Open(const std::string& id, uint32_t live, double zoom, double ev, const Hand& hand) {
  Close();
  stop_ = false;
  zoom_ = zoom;
  ev_ = ev;
  hand_ = hand;
  changed_ = true;
  thread_ = std::thread([this, id, live] { Run(id, live); });
}

void Webcam::Set(double zoom, double ev, const Hand& hand) {
  std::lock_guard<std::mutex> hold(lock_);
  changed_ = changed_ || zoom != zoom_ || ev != ev_ || hand != hand_;
  zoom_ = zoom;
  ev_ = ev;
  hand_ = hand;
}

std::string Webcam::Take(const std::string& folder) {
  std::unique_lock<std::mutex> hold(lock_);
  if (stop_ || !thread_.joinable()) return "failed";
  // One photo after the other.
  done_.wait(hold, [this] { return want_.empty() || stop_; });
  want_ = folder + "\\original.jpg";
  taken_ = false;
  done_.wait_for(hold, std::chrono::seconds(10), [this] { return taken_ || stop_; });
  std::string out = taken_ ? outcome_ : "failed";
  want_.clear();
  taken_ = false;
  done_.notify_all();
  return out;
}

void Webcam::Close() {
  {
    std::lock_guard<std::mutex> hold(lock_);
    stop_ = true;
  }
  done_.notify_all();
  if (thread_.joinable()) thread_.join();
}

void Webcam::Run(std::string id, uint32_t live) {
  Rooms rooms;
  State state;
  state.status = "opening";
  say_(state);
  {
    Work work;
    HRESULT r = work.Open(id);
    if (FAILED(r)) state.status = Why(r);
    while (SUCCEEDED(r) && !stop_) {
      std::string photo;
      bool changed = false;
      double ev = 0;
      Hand hand;
      {
        std::lock_guard<std::mutex> hold(lock_);
        if (!taken_) photo = want_;
        changed = changed_;
        changed_ = false;
        ev = ev_;
        hand = hand_;
        state.cut = std::max(1.0, zoom_);
      }
      if (changed) {
        work.Light(ev);
        state.now = work.Hold(hand);
        state.status = "running";
        state.wide = work.now.wide;
        state.high = work.now.high;
        say_(state);
      }
      if (!photo.empty()) {
        std::string outcome = work.Photo(photo, live);
        std::lock_guard<std::mutex> hold(lock_);
        outcome_ = outcome;
        taken_ = true;
        done_.notify_all();
        continue;
      }
      ComPtr<IMFSample> sample;
      r = work.Next(&sample);
      if (FAILED(r)) {
        // In the middle of the work an error nearly always means that the plug was pulled.
        state.status = std::string(Why(r)) == "failed" ? "missing" : Why(r);
        break;
      }
      work.Show(sample.Get(), live);
    }
  }
  std::lock_guard<std::mutex> hold(lock_);
  if (stop_) state.status = "closed";
  state.wide = state.high = 0;
  say_(state);
  stop_ = true;
  done_.notify_all();
}
