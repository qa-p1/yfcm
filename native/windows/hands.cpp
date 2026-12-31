#include "hands.h"

#include <windows.h>

#include <strmif.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>

using Microsoft::WRL::ComPtr;

namespace {

struct Span {
  long least = 0;
  long most = 0;
  long step = 1;
  long usual = 0;
  long how = 0;
};

bool Of(IAMCameraControl* c, long what, Span* s) {
  return c != nullptr && SUCCEEDED(c->GetRange(what, &s->least, &s->most, &s->step, &s->usual, &s->how)) && s->most > s->least;
}
bool Of(IAMVideoProcAmp* c, long what, Span* s) {
  return c != nullptr && SUCCEEDED(c->GetRange(what, &s->least, &s->most, &s->step, &s->usual, &s->how)) && s->most > s->least;
}

// The nearest number that the camera takes.
long Fit(const Span& s, double value) {
  const double step = static_cast<double>(std::max(s.step, 1L));
  const double low = static_cast<double>(s.least);
  const double to = low + std::round((value - low) / step) * step;
  return std::lround(std::clamp(to, low, static_cast<double>(s.most)));
}

// Both doors use the same two numbers: 1 is by itself, 2 is by hand.
constexpr long kItself = CameraControl_Flags_Auto;
constexpr long kHand = CameraControl_Flags_Manual;
constexpr long kBoth = kItself | kHand;

ComPtr<IAMCameraControl> Lens(IMFMediaSource* source) {
  ComPtr<IAMCameraControl> c;
  if (source != nullptr) source->QueryInterface(IID_PPV_ARGS(&c));
  return c;
}
ComPtr<IAMVideoProcAmp> Picture(IMFMediaSource* source) {
  ComPtr<IAMVideoProcAmp> c;
  if (source != nullptr) source->QueryInterface(IID_PPV_ARGS(&c));
  return c;
}

}  // namespace

HandCan Hands::Can(IMFMediaSource* source) {
  HandCan can;
  const auto lens = Lens(source);
  const auto picture = Picture(source);
  Span s;
  if (Of(lens.Get(), CameraControl_Exposure, &s) && (s.how & kBoth) == kBoth) {
    can.shutter_low = std::exp2(static_cast<double>(s.least));
    can.shutter_high = std::min(std::exp2(static_cast<double>(s.most)), 2.0);
  }
  can.focus = Of(lens.Get(), CameraControl_Focus, &s) && (s.how & kBoth) == kBoth;
  if (Of(picture.Get(), VideoProcAmp_WhiteBalance, &s) && (s.how & kBoth) == kBoth && s.least >= 1000 && s.most <= 20000) {
    can.kelvin_low = static_cast<double>(s.least);
    can.kelvin_high = static_cast<double>(s.most);
  }
  return can;
}

void Hands::Begin(IMFMediaSource* source) {
  can_ = Can(source);
  // Windows keeps what the last program has set, also when that was hours ago. So all three are given back first.
  told_.shutter = told_.focus = told_.kelvin = 0;
  Apply(source, Hand());
}

void Hands::Apply(IMFMediaSource* source, const Hand& ask) {
  const auto lens = Lens(source);
  const auto picture = Picture(source);
  Span s;
  if (ask.shutter != told_.shutter && can_.shutter() && Of(lens.Get(), CameraControl_Exposure, &s)) {
    if (ask.shutter < 0) {
      lens->Set(CameraControl_Exposure, s.usual, kItself);
    } else {
      lens->Set(CameraControl_Exposure, Fit(s, std::log2(std::max(ask.shutter, 1e-6))), kHand);
    }
  }
  if (ask.focus != told_.focus && can_.focus && Of(lens.Get(), CameraControl_Focus, &s)) {
    if (ask.focus < 0) {
      lens->Set(CameraControl_Focus, s.usual, kItself);
    } else {
      lens->Set(CameraControl_Focus, Fit(s, static_cast<double>(s.least) + static_cast<double>(s.most - s.least) * ask.focus), kHand);
    }
  }
  if (ask.kelvin != told_.kelvin && can_.kelvin() && Of(picture.Get(), VideoProcAmp_WhiteBalance, &s)) {
    if (ask.kelvin < 0) {
      picture->Set(VideoProcAmp_WhiteBalance, s.usual, kItself);
    } else {
      picture->Set(VideoProcAmp_WhiteBalance, Fit(s, ask.kelvin), kHand);
    }
  }
  told_ = ask;
}

Hand Hands::Now(IMFMediaSource* source) const {
  Hand now;
  const auto lens = Lens(source);
  const auto picture = Picture(source);
  Span s;
  long value = 0;
  long how = 0;
  // While the camera finds a number itself, many go on to say the one that was set last. That would be a lie.
  if (told_.shutter >= 0 && can_.shutter() && lens && SUCCEEDED(lens->Get(CameraControl_Exposure, &value, &how))) {
    now.shutter = std::exp2(static_cast<double>(value));
  }
  if (told_.focus >= 0 && can_.focus && Of(lens.Get(), CameraControl_Focus, &s) &&
      SUCCEEDED(lens->Get(CameraControl_Focus, &value, &how))) {
    now.focus = static_cast<double>(value - s.least) / static_cast<double>(s.most - s.least);
  }
  if (told_.kelvin >= 0 && can_.kelvin() && picture && SUCCEEDED(picture->Get(VideoProcAmp_WhiteBalance, &value, &how))) {
    now.kelvin = static_cast<double>(value);
  }
  return now;
}
