#include "webcam.h"

#include <linux/videodev2.h>
#include <sys/ioctl.h>

#include <algorithm>
#include <cerrno>
#include <cmath>

// The kernel has the numbers of a webcam as controls: time in steps of 100 microseconds, white in kelvin, and a distance
// without a unit, where more is nearer.

namespace {

int Ask(int fd, unsigned long what, void* with) {
  int r;
  do {
    r = ioctl(fd, what, with);
  } while (r < 0 && errno == EINTR);
  return r;
}

// A control that waits for its automatic to be turned off is there all the same.
bool There(int fd, uint32_t id, v4l2_queryctrl* q) {
  *q = {};
  q->id = id;
  return Ask(fd, VIDIOC_QUERYCTRL, q) == 0 && !(q->flags & (V4L2_CTRL_FLAG_DISABLED | V4L2_CTRL_FLAG_READ_ONLY));
}
bool Range(int fd, uint32_t id, v4l2_queryctrl* q) { return There(fd, id, q) && q->maximum > q->minimum; }

int32_t Get(int fd, uint32_t id, int32_t usual) {
  v4l2_control c{id, 0};
  return Ask(fd, VIDIOC_G_CTRL, &c) == 0 ? c.value : usual;
}
bool Put(int fd, uint32_t id, int32_t value) {
  v4l2_control c{id, value};
  return Ask(fd, VIDIOC_S_CTRL, &c) == 0;
}
bool PutIn(int fd, const v4l2_queryctrl& q, double value) {
  double step = std::max(q.step, 1);
  double to = q.minimum + std::round((value - q.minimum) / step) * step;
  return Put(fd, q.id, static_cast<int32_t>(std::max<double>(q.minimum, std::min<double>(to, q.maximum))));
}

// Whether the time can be taken from the camera and given back to it.
bool Modes(int fd) {
  v4l2_queryctrl q{};
  if (!There(fd, V4L2_CID_EXPOSURE_AUTO, &q)) return false;
  v4l2_querymenu m{};
  m.id = V4L2_CID_EXPOSURE_AUTO;
  m.index = V4L2_EXPOSURE_MANUAL;
  return Ask(fd, VIDIOC_QUERYMENU, &m) == 0;
}

// The camera finds the light. Most know only the second way: they hold a lens that has one opening and find the time.
void Free(int fd, int32_t before) {
  if (before != V4L2_EXPOSURE_MANUAL && before >= 0 && Put(fd, V4L2_CID_EXPOSURE_AUTO, before)) return;
  if (!Put(fd, V4L2_CID_EXPOSURE_AUTO, V4L2_EXPOSURE_APERTURE_PRIORITY)) Put(fd, V4L2_CID_EXPOSURE_AUTO, V4L2_EXPOSURE_AUTO);
}

}  // namespace

HandCan Hands::Can(int fd) {
  HandCan can;
  v4l2_queryctrl q{};
  if (Modes(fd) && Range(fd, V4L2_CID_EXPOSURE_ABSOLUTE, &q)) {
    can.shutter_low = std::max(q.minimum, 1) / 1e4;
    // Some promise minutes. More than two seconds of a webcam is nothing that anybody can use.
    can.shutter_high = std::min(q.maximum / 1e4, 2.0);
  }
  v4l2_queryctrl own{};
  can.focus = There(fd, V4L2_CID_FOCUS_AUTO, &own) && Range(fd, V4L2_CID_FOCUS_ABSOLUTE, &q);
  if (There(fd, V4L2_CID_AUTO_WHITE_BALANCE, &own) && Range(fd, V4L2_CID_WHITE_BALANCE_TEMPERATURE, &q) && q.minimum >= 1000 &&
      q.maximum <= 20000) {
    can.kelvin_low = q.minimum;
    can.kelvin_high = q.maximum;
  }
  return can;
}

void Hands::Begin(int fd) {
  can_ = Can(fd);
  told_ = Hand();
  before_ = can_.shutter() ? Get(fd, V4L2_CID_EXPOSURE_AUTO, -1) : -1;
  // Another program may have left it by hand, and nobody would know why the picture is dark.
  if (before_ == V4L2_EXPOSURE_MANUAL) Free(fd, -1);
}

void Hands::Apply(int fd, const Hand& ask) {
  v4l2_queryctrl q{};
  if (ask.shutter != told_.shutter && can_.shutter()) {
    if (ask.shutter < 0) {
      Free(fd, before_);
    } else if (Put(fd, V4L2_CID_EXPOSURE_AUTO, V4L2_EXPOSURE_MANUAL) && Range(fd, V4L2_CID_EXPOSURE_ABSOLUTE, &q)) {
      PutIn(fd, q, ask.shutter * 1e4);
    }
  }
  if (ask.focus != told_.focus && can_.focus) {
    Put(fd, V4L2_CID_FOCUS_AUTO, ask.focus < 0 ? 1 : 0);
    if (ask.focus >= 0 && Range(fd, V4L2_CID_FOCUS_ABSOLUTE, &q)) PutIn(fd, q, q.minimum + (q.maximum - q.minimum) * ask.focus);
  }
  if (ask.kelvin != told_.kelvin && can_.kelvin()) {
    Put(fd, V4L2_CID_AUTO_WHITE_BALANCE, ask.kelvin < 0 ? 1 : 0);
    if (ask.kelvin >= 0 && Range(fd, V4L2_CID_WHITE_BALANCE_TEMPERATURE, &q)) PutIn(fd, q, ask.kelvin);
  }
  told_ = ask;
}

Hand Hands::Now(int fd) const {
  Hand now;
  v4l2_queryctrl q{};
  // While the camera finds a number itself, many go on to say the one that was set last. That would be a lie.
  if (told_.shutter >= 0) now.shutter = Get(fd, V4L2_CID_EXPOSURE_ABSOLUTE, -1) / 1e4;
  if (told_.kelvin >= 0) now.kelvin = Get(fd, V4L2_CID_WHITE_BALANCE_TEMPERATURE, -1);
  if (told_.focus >= 0 && Range(fd, V4L2_CID_FOCUS_ABSOLUTE, &q)) {
    now.focus = double(Get(fd, V4L2_CID_FOCUS_ABSOLUTE, q.minimum) - q.minimum) / (q.maximum - q.minimum);
  }
  return now;
}

void Hands::End(int fd) { Apply(fd, Hand()); }
