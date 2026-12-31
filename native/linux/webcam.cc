#include "webcam.h"

#include <dirent.h>
#include <fcntl.h>
#include <linux/videodev2.h>
#include <poll.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <cstring>
#include <ctime>

namespace {

// A signal may come in between. Then the call is made again.
int Ask(int fd, unsigned long what, void* with) {
  int r;
  do {
    r = ioctl(fd, what, with);
  } while (r < 0 && errno == EINTR);
  return r;
}

int Kind(uint32_t fourcc) {
  switch (fourcc) {
    case V4L2_PIX_FMT_NV12: return 0;
    case V4L2_PIX_FMT_YUYV: return 1;
    case V4L2_PIX_FMT_MJPEG:
    case V4L2_PIX_FMT_JPEG: return 2;
    case V4L2_PIX_FMT_UYVY: return 3;
    default: return -1;
  }
}
uint32_t Fourcc(int fd, const YfcmFormat& f) {
  if (f.kind == 0) return V4L2_PIX_FMT_NV12;
  if (f.kind == 1) return V4L2_PIX_FMT_YUYV;
  if (f.kind == 3) return V4L2_PIX_FMT_UYVY;
  // Two names for the same thing.
  v4l2_fmtdesc d{};
  d.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  for (; Ask(fd, VIDIOC_ENUM_FMT, &d) == 0; d.index++) {
    if (d.pixelformat == V4L2_PIX_FMT_MJPEG) return V4L2_PIX_FMT_MJPEG;
  }
  return V4L2_PIX_FMT_JPEG;
}

// Whether a file is a camera. One device often has more files, for data that is no picture.
bool IsCamera(int fd, v4l2_capability* cap) {
  if (Ask(fd, VIDIOC_QUERYCAP, cap) < 0) return false;
  uint32_t can = cap->capabilities & V4L2_CAP_DEVICE_CAPS ? cap->device_caps : cap->capabilities;
  return (can & V4L2_CAP_VIDEO_CAPTURE) && (can & V4L2_CAP_STREAMING);
}

// The most pictures in a second at a size.
uint32_t Rate(int fd, uint32_t fourcc, uint32_t wide, uint32_t high) {
  double best = 0;
  v4l2_frmivalenum v{};
  v.pixel_format = fourcc;
  v.width = wide;
  v.height = high;
  for (; v.index < 64 && Ask(fd, VIDIOC_ENUM_FRAMEINTERVALS, &v) == 0; v.index++) {
    const v4l2_fract& f = v.type == V4L2_FRMIVAL_TYPE_DISCRETE ? v.discrete : v.stepwise.min;
    if (f.numerator > 0) best = std::max(best, double(f.denominator) / f.numerator);
    if (v.type != V4L2_FRMIVAL_TYPE_DISCRETE) break;
  }
  return static_cast<uint32_t>(best + 0.5);
}

std::vector<YfcmFormat> Formats(int fd) {
  std::vector<YfcmFormat> out;
  v4l2_fmtdesc d{};
  d.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  for (; d.index < 64 && Ask(fd, VIDIOC_ENUM_FMT, &d) == 0; d.index++) {
    int kind = Kind(d.pixelformat);
    if (kind < 0) continue;
    v4l2_frmsizeenum s{};
    s.pixel_format = d.pixelformat;
    for (; s.index < 128 && Ask(fd, VIDIOC_ENUM_FRAMESIZES, &s) == 0; s.index++) {
      if (s.type == V4L2_FRMSIZE_TYPE_DISCRETE) {
        out.push_back({static_cast<uint32_t>(kind), s.discrete.width, s.discrete.height,
                       Rate(fd, d.pixelformat, s.discrete.width, s.discrete.height)});
        continue;
      }
      // Any size up to a limit: a few that are usual, and the limit.
      const uint32_t usual[][2] = {{1280, 720}, {1280, 960}, {1920, 1080}, {s.stepwise.max_width, s.stepwise.max_height}};
      for (auto& u : usual) {
        if (u[0] > s.stepwise.max_width || u[1] > s.stepwise.max_height) continue;
        out.push_back({static_cast<uint32_t>(kind), u[0], u[1], Rate(fd, d.pixelformat, u[0], u[1])});
      }
      break;
    }
  }
  return out;
}

bool Range(int fd, uint32_t id, v4l2_queryctrl* q) {
  *q = {};
  q->id = id;
  return Ask(fd, VIDIOC_QUERYCTRL, q) == 0 && !(q->flags & (V4L2_CTRL_FLAG_DISABLED | V4L2_CTRL_FLAG_READ_ONLY)) &&
         q->maximum > q->minimum;
}
// Brighter and darker: how the camera measures, or if it cannot do that, its brightness.
uint32_t LightControl(int fd, v4l2_queryctrl* q) {
  if (Range(fd, V4L2_CID_AUTO_EXPOSURE_BIAS, q)) return V4L2_CID_AUTO_EXPOSURE_BIAS;
  if (Range(fd, V4L2_CID_BRIGHTNESS, q)) return V4L2_CID_BRIGHTNESS;
  return 0;
}

std::vector<std::string> Files() {
  std::vector<std::string> out;
  if (DIR* dir = opendir("/dev")) {
    while (dirent* e = readdir(dir)) {
      if (strncmp(e->d_name, "video", 5) == 0 && isdigit(e->d_name[5])) out.push_back(std::string("/dev/") + e->d_name);
    }
    closedir(dir);
  }
  // video2 before video10.
  std::sort(out.begin(), out.end(), [](auto& a, auto& b) { return a.size() != b.size() ? a.size() < b.size() : a < b; });
  return out;
}

std::string Name(const v4l2_capability& cap) {
  std::string n(reinterpret_cast<const char*>(cap.card), strnlen(reinterpret_cast<const char*>(cap.card), sizeof cap.card));
  // Many say their name twice: "HD Webcam: HD Webcam".
  size_t colon = n.find(": ");
  if (colon != std::string::npos && colon > 2) n.resize(colon);
  return n.empty() ? "Camera" : n;
}

std::string Now() {
  char out[32];
  time_t t = time(nullptr);
  tm local{};
  localtime_r(&t, &local);
  strftime(out, sizeof out, "%Y:%m:%d %H:%M:%S", &local);
  return out;
}

}  // namespace

std::vector<WebcamLens> Webcam::All() {
  std::vector<WebcamLens> out;
  for (const std::string& path : Files()) {
    int fd = open(path.c_str(), O_RDWR | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) {
      // It is there and not for this person: said when it is opened.
      if (errno == EACCES) out.push_back({path, "Camera", false, {}});
      continue;
    }
    v4l2_capability cap{};
    v4l2_queryctrl q{};
    if (IsCamera(fd, &cap) && !Formats(fd).empty()) {
      out.push_back({path, Name(cap), LightControl(fd, &q) != 0, Hands::Can(fd)});
    }
    close(fd);
  }
  return out;
}

std::vector<std::string> Webcam::Facts() {
  static const char* kinds[] = {"NV12", "YUYV", "MJPEG", "UYVY"};
  std::vector<std::string> out;
  for (const std::string& path : Files()) {
    int fd = open(path.c_str(), O_RDWR | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) {
      out.push_back(path + ": " + strerror(errno));
      continue;
    }
    v4l2_capability cap{};
    if (IsCamera(fd, &cap)) {
      out.push_back(path + ": " + Name(cap));
      for (const YfcmFormat& f : Formats(fd)) {
        out.push_back("  " + std::to_string(f.wide) + "x" + std::to_string(f.high) + " " + kinds[f.kind] + " " +
                      std::to_string(f.fps) + " fps");
      }
    }
    close(fd);
  }
  return out;
}

void Webcam::Open(const std::string& path, uint32_t live, double zoom, double ev, const Hand& hand) {
  Close();
  stop_ = false;
  zoom_ = zoom;
  ev_ = ev;
  hand_ = hand;
  changed_ = true;
  thread_ = std::thread([this, path, live] { Run(path, live); });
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
  if (!thread_.joinable() || stop_) return "failed";
  // One photo after the other.
  done_.wait(hold, [this] { return want_.empty() || stop_; });
  want_ = folder + "/original.jpg";
  taken_ = false;
  bool in_time = done_.wait_for(hold, std::chrono::seconds(8), [this] { return taken_ || stop_; });
  std::string out = in_time && taken_ ? outcome_ : "failed";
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

void Webcam::Tell(const char* status) {
  double zoom;
  {
    std::lock_guard<std::mutex> hold(lock_);
    zoom = zoom_;
  }
  say_({status, now_.wide, now_.high, std::max(1.0, zoom), set_});
}

bool Webcam::Start(const YfcmFormat& wanted) {
  v4l2_format f{};
  f.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  f.fmt.pix.width = wanted.wide;
  f.fmt.pix.height = wanted.high;
  f.fmt.pix.pixelformat = Fourcc(fd_, wanted);
  f.fmt.pix.field = V4L2_FIELD_ANY;
  if (Ask(fd_, VIDIOC_S_FMT, &f) < 0 || Kind(f.fmt.pix.pixelformat) < 0) return false;
  // The camera may have chosen something near.
  now_ = {static_cast<uint32_t>(Kind(f.fmt.pix.pixelformat)), f.fmt.pix.width, f.fmt.pix.height, wanted.fps};
  high = now_.high;
  fps = now_.fps;
  line_ = f.fmt.pix.bytesperline;
  uint32_t enc = f.fmt.pix.ycbcr_enc, space = f.fmt.pix.colorspace;
  matrix_ = enc == V4L2_YCBCR_ENC_601 ? 0
            : enc == V4L2_YCBCR_ENC_BT2020 ? 2
            : enc == V4L2_YCBCR_ENC_709 ? 1
            // Not said: small old cameras and those that speak of sRGB mean the older one.
            : (space == V4L2_COLORSPACE_REC709 ? 1 : 0);
  full_ = f.fmt.pix.quantization == V4L2_QUANTIZATION_FULL_RANGE;
  if (now_.kind == 2) {
    matrix_ = 0;
    full_ = true;
  }
  if (wanted.fps > 0) {
    v4l2_streamparm p{};
    p.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    p.parm.capture.timeperframe = {1, wanted.fps};
    Ask(fd_, VIDIOC_S_PARM, &p);
  }
  v4l2_requestbuffers want{};
  want.count = 4;
  want.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  want.memory = V4L2_MEMORY_MMAP;
  if (Ask(fd_, VIDIOC_REQBUFS, &want) < 0 || want.count == 0) return false;
  for (uint32_t i = 0; i < want.count; i++) {
    v4l2_buffer b{};
    b.type = want.type;
    b.memory = want.memory;
    b.index = i;
    if (Ask(fd_, VIDIOC_QUERYBUF, &b) < 0) return false;
    void* at = mmap(nullptr, b.length, PROT_READ | PROT_WRITE, MAP_SHARED, fd_, b.m.offset);
    if (at == MAP_FAILED) return false;
    buffers_.push_back({at, b.length});
    if (Ask(fd_, VIDIOC_QBUF, &b) < 0) return false;
  }
  int type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  return Ask(fd_, VIDIOC_STREAMON, &type) == 0;
}

void Webcam::Stop() {
  int type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  Ask(fd_, VIDIOC_STREAMOFF, &type);
  for (const Buffer& b : buffers_) munmap(b.data, b.size);
  buffers_.clear();
  v4l2_requestbuffers none{};
  none.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  none.memory = V4L2_MEMORY_MMAP;
  Ask(fd_, VIDIOC_REQBUFS, &none);
}

void Webcam::Give(uint32_t index) {
  v4l2_buffer b{};
  b.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  b.memory = V4L2_MEMORY_MMAP;
  b.index = index;
  Ask(fd_, VIDIOC_QBUF, &b);
}

bool Webcam::Next(int ms, uint32_t* index, uint32_t* bytes) {
  bool have = false;
  while (!stop_) {
    v4l2_buffer b{};
    b.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    b.memory = V4L2_MEMORY_MMAP;
    if (Ask(fd_, VIDIOC_DQBUF, &b) == 0) {
      // Older ones that waited meanwhile go back. A damaged one counts as none.
      if (b.index >= buffers_.size()) return have;
      if ((b.flags & V4L2_BUF_FLAG_ERROR) || b.bytesused == 0) {
        Give(b.index);
        continue;
      }
      if (have) Give(*index);
      *index = b.index;
      *bytes = std::min<uint32_t>(b.bytesused, buffers_[b.index].size);
      have = true;
      continue;
    }
    if (errno != EAGAIN) {
      if (errno == ENODEV || errno == EIO) gone_ = true;
      return have;
    }
    if (have) return true;
    pollfd p{fd_, POLLIN, 0};
    int r = poll(&p, 1, std::min(ms, 100));
    if (r < 0 && errno != EINTR) return false;
    if (r > 0 && (p.revents & (POLLHUP | POLLNVAL))) {
      gone_ = true;
      return false;
    }
    if (r == 0 && (ms -= 100) <= 0) return false;
  }
  return false;
}

void Webcam::Apply() {
  double ev;
  Hand hand;
  {
    std::lock_guard<std::mutex> hold(lock_);
    ev = ev_;
    hand = hand_;
    changed_ = false;
  }
  v4l2_queryctrl q{};
  if (uint32_t id = LightControl(fd_, &q)) {
    double up = q.maximum - q.default_value, down = q.default_value - q.minimum;
    // Half of what the camera has: the rest only washes the picture out.
    double by = ev / 3 * (ev > 0 ? up : down) * (id == V4L2_CID_BRIGHTNESS ? 0.6 : 1);
    v4l2_control c{id, static_cast<int32_t>(std::lround(q.default_value + by))};
    Ask(fd_, VIDIOC_S_CTRL, &c);
  }
  hands_.Apply(fd_, hand);
  set_ = hands_.Now(fd_);
  Tell("running");
}

std::string Webcam::Photo(const std::string& path) {
  uint32_t index = 0, bytes = 0;
  // A larger size than the live picture has costs a moment, because the camera has to be started anew.
  int32_t best = yfcm_best_format(formats_.data(), formats_.size(), true);
  const YfcmFormat feed = now_;
  bool other = best >= 0 && uint64_t(formats_[best].wide) * formats_[best].high > uint64_t(feed.wide) * feed.high * 14 / 10;
  bool got = false;
  if (other) {
    Stop();
    if (Start(formats_[best])) {
      // The first ones are too dark or too bright until the camera has measured.
      for (int i = 0; i < 8; i++) {
        uint32_t next, size;
        if (!Next(2500, &next, &size)) break;
        if (got) Give(index);
        index = next;
        bytes = size;
        got = true;
      }
    }
    if (!got && !gone_) {
      // It does not do what it promised. The size of the live picture works.
      Stop();
      other = false;
      if (!Start(feed)) gone_ = true;
    }
  }
  if (!got && !gone_) got = Next(2500, &index, &bytes);
  std::string outcome = "failed";
  if (got && !gone_) {
    int32_t r = yfcm_frame_save(now_.kind, now_.wide, now_.high, static_cast<uint8_t*>(buffers_[index].data), bytes, line_,
                                matrix_, full_, path.c_str(), Now().c_str(), name_.c_str());
    outcome = r == 1 ? "" : r == -2 ? "full" : "failed";
    if (!other) {
      yfcm_live_frame(live_now_, now_.kind, now_.wide, now_.high, static_cast<uint8_t*>(buffers_[index].data), bytes, line_,
                      matrix_, full_);
      Give(index);
    }
  }
  if (other) {
    Stop();
    if (!Start(feed)) gone_ = true;
  }
  return outcome;
}

void Webcam::Run(std::string path, uint32_t live) {
  live_now_ = live;
  gone_ = false;
  now_ = {};
  Tell("opening");
  fd_ = open(path.c_str(), O_RDWR | O_NONBLOCK | O_CLOEXEC);
  if (fd_ < 0) {
    Tell(errno == EACCES || errno == EPERM ? "refused" : errno == EBUSY ? "taken" : "missing");
    return;
  }
  v4l2_capability cap{};
  bool ok = IsCamera(fd_, &cap);
  name_ = ok ? Name(cap) : "";
  formats_ = ok ? Formats(fd_) : std::vector<YfcmFormat>();
  int32_t best = yfcm_best_format(formats_.data(), formats_.size(), false);
  errno = 0;
  if (best < 0 || !Start(formats_[best])) {
    // Another program that uses a camera keeps its format and its buffers.
    Tell(errno == EBUSY ? "taken" : "failed");
  } else {
    hands_.Begin(fd_);
    Apply();
    while (!stop_ && !gone_) {
      std::string photo;
      bool changed;
      {
        std::lock_guard<std::mutex> hold(lock_);
        if (!taken_) photo = want_;
        changed = changed_;
      }
      if (changed) Apply();
      if (!photo.empty()) {
        std::string outcome = Photo(photo);
        std::lock_guard<std::mutex> hold(lock_);
        outcome_ = outcome;
        taken_ = true;
        done_.notify_all();
        continue;
      }
      uint32_t index, bytes;
      if (!Next(3000, &index, &bytes)) {
        if (stop_) break;
        // Three seconds without a picture: somebody pulled the plug, or the camera hangs.
        if (!gone_) Tell("failed");
        gone_ = true;
        break;
      }
      yfcm_live_frame(live, now_.kind, now_.wide, now_.high, static_cast<uint8_t*>(buffers_[index].data), bytes, line_, matrix_,
                      full_);
      Give(index);
    }
    if (!stop_ && access(path.c_str(), F_OK) != 0) Tell("missing");
    if (!gone_) hands_.End(fd_);
  }
  Stop();
  close(fd_);
  fd_ = -1;
  std::lock_guard<std::mutex> hold(lock_);
  if (stop_) {
    say_({"closed", 0, 0, 1, {}});
  } else {
    stop_ = true;
    done_.notify_all();
  }
}
