// A webcam that is not there, to try the camera code of Linux on machines without one:
//   cc -shared -fPIC -o /tmp/fakecam.so tool/fakecam.c -ldl
//   FAKECAM=/tmp/frame.jpg YFCM_FAKE= LD_PRELOAD=/tmp/fakecam.so tool/try.sh OUT.png 1280x800
// It stands between yfcm and the kernel and answers for /dev/video0: MJPEG at 1280x720 and YUYV at 640x480, 30 a second.
// FAKECAM is the picture (1280x720, JPEG). FAKECAM_PLAIN=1 has no MJPEG in more than 640x480, FAKECAM_LARGE=1 promises a larger
// size for photos, FAKECAM_BUSY=1 lets another program have it, FAKECAM_GONE=N pulls it out after N pictures.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/videodev2.h>
#include <poll.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define COUNT 4
static const char* PATH = "/dev/video0";
static int fd = -1, given, streaming;
static struct v4l2_pix_format now;
static unsigned char* memory[COUNT];
static size_t each, mapped;
static int queue[COUNT], waiting;
static unsigned char* picture;
static size_t bytes;
static double next_at;
static int brightness = 128;
// Time by the camera (3) or by hand (1), time in 100 microseconds, white and focus by themselves, and their numbers.
static int hand_time = 3, hundredths = 156, own_white = 1, kelvin = 4600, own_focus = 1, focus = 30;
static struct { unsigned id; int low, high, usual, step, *now; } knobs[] = {
    {V4L2_CID_BRIGHTNESS, 0, 255, 128, 1, &brightness},
    {V4L2_CID_EXPOSURE_AUTO, 0, 3, 3, 1, &hand_time},
    {V4L2_CID_EXPOSURE_ABSOLUTE, 3, 2047, 156, 1, &hundredths},
    {V4L2_CID_AUTO_WHITE_BALANCE, 0, 1, 1, 1, &own_white},
    {V4L2_CID_WHITE_BALANCE_TEMPERATURE, 2800, 6500, 4600, 10, &kelvin},
    {V4L2_CID_FOCUS_AUTO, 0, 1, 1, 1, &own_focus},
    {V4L2_CID_FOCUS_ABSOLUTE, 0, 250, 30, 5, &focus},
};

static double clock_now(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec + t.tv_nsec / 1e9;
}
static int gone(void) {
  const char* n = getenv("FAKECAM_GONE");
  return n && given > atoi(n);
}
static int is_ours(const char* path) { return !strcmp(path, PATH) && getenv("FAKECAM"); }

static int open_it(void) {
  FILE* f = fopen(getenv("FAKECAM"), "rb");
  if (!f) return errno = ENOENT, -1;
  fseek(f, 0, SEEK_END);
  bytes = ftell(f);
  rewind(f);
  picture = realloc(picture, bytes);
  if (fread(picture, 1, bytes, f) != bytes) bytes = 0;
  fclose(f);
  // A real number that nobody else uses.
  return fd = memfd_create("fakecam", 0);
}

#define REAL(name) ((__typeof__(&name))dlsym(RTLD_NEXT, #name))
int open(const char* path, int flags, ...) {
  if (is_ours(path)) return open_it();
  va_list a;
  va_start(a, flags);
  int mode = va_arg(a, int);
  va_end(a);
  return REAL(open)(path, flags, mode);
}
int open64(const char* path, int flags, ...) {
  if (is_ours(path)) return open_it();
  va_list a;
  va_start(a, flags);
  int mode = va_arg(a, int);
  va_end(a);
  return REAL(open64)(path, flags, mode);
}
int access(const char* path, int mode) {
  if (is_ours(path)) return gone() ? (errno = ENOENT, -1) : 0;
  return REAL(access)(path, mode);
}

// The folder /dev has one name more.
#include <dirent.h>
static DIR* dev;
static int told;
DIR* opendir(const char* path) {
  DIR* d = REAL(opendir)(path);
  if (!strcmp(path, "/dev") && getenv("FAKECAM") && !gone()) dev = d, told = 0;
  return d;
}
struct dirent* readdir(DIR* d) {
  static struct dirent e;
  if (d == dev && !told) {
    told = 1;
    strcpy(e.d_name, "video0");
    return &e;
  }
  return REAL(readdir)(d);
}
struct dirent64* readdir64(DIR* d) {
  static struct dirent64 e;
  if (d == dev && !told) {
    told = 1;
    strcpy(e.d_name, "video0");
    return &e;
  }
  return REAL(readdir64)(d);
}

static const int sizes[][2] = {{640, 480}, {1280, 720}, {3840, 2160}};
static void fill(unsigned char* to, struct v4l2_buffer* b) {
  if (now.pixelformat == V4L2_PIX_FMT_MJPEG) {
    memcpy(to, picture, bytes < each ? bytes : each);
    b->bytesused = bytes;
    return;
  }
  // Bars that wander, as bright as the control says.
  for (unsigned y = 0; y < now.height; y++) {
    for (unsigned x = 0; x < now.width; x += 2) {
      unsigned char* p = to + y * now.bytesperline + x * 2;
      int bar = ((x + given * 4) / 80) % 8;
      double light = (16 + bar * 20 + brightness / 4) * (hand_time == 1 ? hundredths / 156.0 : 1);
      int warm = own_white ? 0 : (kelvin - 4600) / 60;
      p[0] = p[2] = light > 235 ? 235 : light;
      p[1] = 60 + bar * 18 - warm;
      p[3] = 200 - bar * 18 + warm;
    }
  }
  b->bytesused = now.sizeimage;
}

static int answer(unsigned long what, void* with) {
  if (gone()) return errno = ENODEV, -1;
  switch (what) {
    case VIDIOC_QUERYCAP: {
      struct v4l2_capability* c = with;
      memset(c, 0, sizeof *c);
      strcpy((char*)c->card, "Test webcam: Test webcam");
      c->capabilities = V4L2_CAP_DEVICE_CAPS | V4L2_CAP_VIDEO_CAPTURE | V4L2_CAP_STREAMING;
      c->device_caps = V4L2_CAP_VIDEO_CAPTURE | V4L2_CAP_STREAMING;
      return 0;
    }
    case VIDIOC_ENUM_FMT: {
      struct v4l2_fmtdesc* d = with;
      if (d->index > 1) break;
      d->pixelformat = d->index ? V4L2_PIX_FMT_YUYV : V4L2_PIX_FMT_MJPEG;
      return 0;
    }
    case VIDIOC_ENUM_FRAMESIZES: {
      struct v4l2_frmsizeenum* s = with;
      unsigned most = s->pixel_format != V4L2_PIX_FMT_MJPEG || getenv("FAKECAM_PLAIN") ? 1 : getenv("FAKECAM_LARGE") ? 3 : 2;
      if (s->index >= most) break;
      s->type = V4L2_FRMSIZE_TYPE_DISCRETE;
      s->discrete.width = sizes[s->index][0];
      s->discrete.height = sizes[s->index][1];
      return 0;
    }
    case VIDIOC_ENUM_FRAMEINTERVALS: {
      struct v4l2_frmivalenum* v = with;
      if (v->index) break;
      v->type = V4L2_FRMIVAL_TYPE_DISCRETE;
      v->discrete.numerator = 1;
      v->discrete.denominator = 30;
      return 0;
    }
    case VIDIOC_QUERYCTRL: {
      struct v4l2_queryctrl* q = with;
      for (unsigned i = 0; i < sizeof knobs / sizeof *knobs; i++) {
        if (q->id != knobs[i].id) continue;
        q->flags = 0;
        q->minimum = knobs[i].low;
        q->maximum = knobs[i].high;
        q->default_value = knobs[i].usual;
        q->step = knobs[i].step;
        return 0;
      }
      break;
    }
    case VIDIOC_QUERYMENU: {
      // As nearly all webcams: by hand, or the camera finds the time.
      unsigned i = ((struct v4l2_querymenu*)with)->index;
      if (i == 1 || i == 3) return 0;
      break;
    }
    case VIDIOC_G_CTRL:
    case VIDIOC_S_CTRL: {
      struct v4l2_control* c = with;
      for (unsigned i = 0; i < sizeof knobs / sizeof *knobs; i++) {
        if (c->id != knobs[i].id) continue;
        if (what == VIDIOC_G_CTRL) return c->value = *knobs[i].now, 0;
        if (c->value < knobs[i].low || c->value > knobs[i].high) return errno = ERANGE, -1;
        if (c->id == V4L2_CID_EXPOSURE_AUTO && c->value != 1 && c->value != 3) return errno = EINVAL, -1;
        *knobs[i].now = c->value;
        if (getenv("FAKECAM_SAYS")) fprintf(stderr, "webcam control %x is %d\n", c->id, c->value);
        return 0;
      }
      break;
    }
    case VIDIOC_S_FMT: {
      struct v4l2_format* f = with;
      if (getenv("FAKECAM_BUSY")) return errno = EBUSY, -1;
      now = f->fmt.pix;
      now.bytesperline = now.pixelformat == V4L2_PIX_FMT_YUYV ? now.width * 2 : 0;
      now.sizeimage = now.width * now.height * 2;
      now.colorspace = V4L2_COLORSPACE_SRGB;
      now.ycbcr_enc = now.quantization = 0;
      f->fmt.pix = now;
      return 0;
    }
    case VIDIOC_S_PARM: return 0;
    case VIDIOC_REQBUFS: {
      struct v4l2_requestbuffers* r = with;
      if (r->count > COUNT) r->count = COUNT;
      waiting = 0;
      each = (now.sizeimage + 4095) & ~4095ul;
      if (r->count && ftruncate(fd, each * COUNT)) return -1;
      return 0;
    }
    case VIDIOC_QUERYBUF: {
      struct v4l2_buffer* b = with;
      b->length = each;
      b->m.offset = b->index * each;
      return 0;
    }
    case VIDIOC_QBUF: {
      struct v4l2_buffer* b = with;
      queue[waiting++] = b->index;
      return 0;
    }
    case VIDIOC_STREAMON:
      streaming = 1;
      for (int i = 0; i < COUNT; i++) {
        // The size of before, or memory of others goes with it.
        if (memory[i]) munmap(memory[i], mapped);
        memory[i] = mmap(0, each, PROT_READ | PROT_WRITE, MAP_SHARED, fd, i * each);
      }
      mapped = each;
      next_at = clock_now();
      return 0;
    case VIDIOC_STREAMOFF: streaming = 0; return 0;
    case VIDIOC_DQBUF: {
      struct v4l2_buffer* b = with;
      if (!streaming || !waiting || clock_now() < next_at) return errno = EAGAIN, -1;
      next_at += 1 / 30.0;
      b->index = queue[0];
      b->flags = 0;
      memmove(queue, queue + 1, sizeof(int) * --waiting);
      fill(memory[b->index], b);
      given++;
      return 0;
    }
  }
  return errno = EINVAL, -1;
}
int ioctl(int f, unsigned long what, ...) {
  va_list a;
  va_start(a, what);
  void* with = va_arg(a, void*);
  va_end(a);
  if (f == fd && fd >= 0) return answer(what, with);
  return REAL(ioctl)(f, what, with);
}
int poll(struct pollfd* p, nfds_t n, int ms) {
  if (n != 1 || fd < 0 || p[0].fd != fd) return REAL(poll)(p, n, ms);
  if (gone()) return p->revents = POLLHUP, 1;
  double left = next_at - clock_now();
  if (left > ms / 1000.0) return usleep(ms * 1000), 0;
  if (left > 0) usleep(left * 1e6);
  return p->revents = POLLIN, 1;
}
int close(int f) {
  if (f == fd && fd >= 0) fd = -1;
  return REAL(close)(f);
}
