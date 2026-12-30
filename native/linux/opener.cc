#include "opener.h"

#include <gdk-pixbuf/gdk-pixbuf.h>
#include <strings.h>

#include <algorithm>
#include <cstdlib>
#include <cstring>

#include "yfcm.h"

namespace {

// These are TIFF files as well, and the library would only find their thumbnail. Rust opens them.
bool IsRaw(const char* path) {
  const char* end = strrchr(path, '.');
  if (end == nullptr) return false;
  for (const char* r : {"dng", "arw", "cr2", "cr3", "nef", "nrw", "orf", "pef", "raf", "rw2", "srw"}) {
    if (strcasecmp(end + 1, r) == 0) return true;
  }
  return false;
}

bool Open(const char* path, uint32_t longest, YfcmOpened* out) {
  if (IsRaw(path)) return false;
  int wide = 0, high = 0;
  // Some loaders of the library say nothing before they opened it all.
  bool known = gdk_pixbuf_get_file_info(path, &wide, &high) != nullptr && wide > 0 && high > 0;
  int side = static_cast<int>(longest);
  GdkPixbuf* first = known && side > 0 && std::max(wide, high) > side
                         ? gdk_pixbuf_new_from_file_at_scale(path, side, side, TRUE, nullptr)
                         : gdk_pixbuf_new_from_file(path, nullptr);
  if (first == nullptr) return false;
  GdkPixbuf* p = gdk_pixbuf_apply_embedded_orientation(first);
  g_object_unref(first);
  if (p == nullptr) return false;
  if (!gdk_pixbuf_get_has_alpha(p)) {
    GdkPixbuf* four = gdk_pixbuf_add_alpha(p, FALSE, 0, 0, 0);
    g_object_unref(p);
    if (four == nullptr) return false;
    p = four;
  }
  if (gdk_pixbuf_get_n_channels(p) != 4 || gdk_pixbuf_get_bits_per_sample(p) != 8) {
    g_object_unref(p);
    return false;
  }
  *out = {static_cast<uint32_t>(gdk_pixbuf_get_width(p)),
          static_cast<uint32_t>(gdk_pixbuf_get_height(p)),
          0,
          gdk_pixbuf_read_pixels(p),
          static_cast<size_t>(gdk_pixbuf_get_rowstride(p)),
          nullptr,
          p};
  return true;
}

void End(YfcmOpened* out) {
  if (out->keep != nullptr) g_object_unref(out->keep);
  out->keep = nullptr;
}

}  // namespace

void opener_start() { yfcm_set_opener(Open, End); }
