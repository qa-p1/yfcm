// Time, distance and white of a webcam by hand, over the two old doors of Windows for the numbers of a camera. Time is in
// whole steps there: each one is twice the light. White is in kelvin, and of the distance most cameras say more for nearer.
#pragma once
#include <mfidl.h>

#include "../hands.h"

class Hands {
 public:
  static HandCan Can(IMFMediaSource* source);
  void Begin(IMFMediaSource* source);
  // Sets what differs from the last time.
  void Apply(IMFMediaSource* source, const Hand& ask);
  // What the camera says of itself, as far as it is held.
  Hand Now(IMFMediaSource* source) const;

 private:
  HandCan can_;
  Hand told_;
};
