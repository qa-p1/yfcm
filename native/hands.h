// What of a webcam a person can hold by hand, for Linux and Windows. Less than 0 is up to the camera, or not there.
// Webcams have a gain too, but it is no ISO and has no number that means anything, so it is left to them.
#pragma once

struct HandCan {
  // Seconds, and kelvin.
  double shutter_low = -1, shutter_high = -1;
  double kelvin_low = -1, kelvin_high = -1;
  bool focus = false;
  bool shutter() const { return shutter_high > shutter_low && shutter_low > 0; }
  bool kelvin() const { return kelvin_high > kelvin_low && kelvin_low > 0; }
};

struct Hand {
  double shutter = -1;
  // 0 is far, 1 is near.
  double focus = -1;
  double kelvin = -1;
  bool operator==(const Hand& o) const { return shutter == o.shutter && focus == o.focus && kelvin == o.kelvin; }
  bool operator!=(const Hand& o) const { return !(*this == o); }
};
