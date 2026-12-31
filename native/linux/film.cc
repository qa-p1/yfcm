#include "film.h"

#include <dlfcn.h>
#include <sys/statvfs.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "yfcm_film.h"

namespace {

// ---- ALSA, as far as it is there. It is opened by its name, so yfcm also starts on a computer without sound. ----

struct Pcm;
void quiet(const char*, int, const char*, int, const char*, ...) {}
constexpr int kPlay = 0, kHear = 1;
// SND_PCM_FORMAT_FLOAT_LE and SND_PCM_ACCESS_RW_INTERLEAVED.
constexpr int kFloat = 14, kRows = 3;

struct Alsa {
  int (*open)(Pcm**, const char*, int, int) = nullptr;
  int (*set)(Pcm*, int, int, unsigned, unsigned, int, unsigned) = nullptr;
  long (*read)(Pcm*, void*, unsigned long) = nullptr;
  long (*write)(Pcm*, const void*, unsigned long) = nullptr;
  int (*recover)(Pcm*, int, int) = nullptr;
  int (*close)(Pcm*) = nullptr;
  int (*hint)(int, const char*, void***) = nullptr;
  char* (*word)(const void*, const char*) = nullptr;
  int (*unhint)(void**) = nullptr;
  using Quiet = void (*)(const char*, int, const char*, int, const char*, ...);
  int (*errors)(Quiet) = nullptr;
  bool there = false;

  Alsa() {
    void* lib = dlopen("libasound.so.2", RTLD_NOW);
    if (lib == nullptr) return;
    there = Find(lib, "snd_pcm_open", &open) && Find(lib, "snd_pcm_set_params", &set) &&
            Find(lib, "snd_pcm_readi", &read) && Find(lib, "snd_pcm_writei", &write) &&
            Find(lib, "snd_pcm_recover", &recover) && Find(lib, "snd_pcm_close", &close) &&
            Find(lib, "snd_device_name_hint", &hint) && Find(lib, "snd_device_name_get_hint", &word) &&
            Find(lib, "snd_device_name_free_hint", &unhint);
    // It writes every small thing to the console.
    if (Find(lib, "snd_lib_error_set_handler", &errors)) {
      errors(quiet);
    }
  }
  template <typename F>
  static bool Find(void* lib, const char* name, F* to) {
    *to = reinterpret_cast<F>(dlsym(lib, name));
    return *to != nullptr;
  }
};
Alsa& alsa() {
  static Alsa one;
  return one;
}

constexpr unsigned kRate = 48000;

// Sound that goes in or out on a thread of its own until it is told to stop.
class Runs {
 public:
  ~Runs() { Stop(); }
  // False when the system has no such thing.
  bool Start(int way, const std::string& name) {
    Stop();
    if (!alsa().there) return false;
    Pcm* pcm = nullptr;
    if (alsa().open(&pcm, name.empty() ? "default" : name.c_str(), way, 0) < 0) return false;
    // A microphone has one side or two. The system makes the speed fit.
    unsigned channels = 2;
    if (alsa().set(pcm, kFloat, kRows, channels, kRate, 1, 60000) < 0) {
      channels = 1;
      if (way == kPlay || alsa().set(pcm, kFloat, kRows, channels, kRate, 1, 60000) < 0) {
        alsa().close(pcm);
        return false;
      }
    }
    on_ = true;
    thread_ = std::thread([this, pcm, way, channels] {
      constexpr unsigned long kPiece = 480;
      std::vector<float> x(kPiece * channels);
      while (on_) {
        long n;
        if (way == kHear) {
          n = alsa().read(pcm, x.data(), kPiece);
          if (n > 0) yfcm_sound(x.data(), static_cast<uint32_t>(n), static_cast<uint16_t>(channels), kRate);
        } else {
          yfcm_listen(x.data(), kPiece);
          n = alsa().write(pcm, x.data(), kPiece);
        }
        if (n < 0 && alsa().recover(pcm, static_cast<int>(n), 1) < 0) break;
      }
      alsa().close(pcm);
    });
    return true;
  }
  void Stop() {
    on_ = false;
    if (thread_.joinable()) thread_.join();
  }

 private:
  std::atomic<bool> on_{false};
  std::thread thread_;
};

struct State {
  std::function<FeedNow()> feed;
  Runs ears, speaker;
  bool listens = false;
  int plays = 0;
};

FlValue* ears() {
  FlValue* out = fl_value_new_list();
  auto add = [out](const char* id, const char* name) {
    FlValue* m = fl_value_new_map();
    fl_value_set_string_take(m, "id", fl_value_new_string(id));
    fl_value_set_string_take(m, "name", fl_value_new_string(name));
    fl_value_append_take(out, m);
  };
  add("", "Usual");
  void** all = nullptr;
  if (!alsa().there || alsa().hint(-1, "pcm", &all) < 0) return out;
  for (void** h = all; *h != nullptr; h++) {
    char* id = alsa().word(*h, "NAME");
    char* says = alsa().word(*h, "DESC");
    char* way = alsa().word(*h, "IOID");
    // Each microphone comes in many forms. This one makes speed and channels fit.
    if (id != nullptr && strncmp(id, "plughw:", 7) == 0 && (way == nullptr || strcmp(way, "Input") == 0)) {
      std::string name = says == nullptr ? id : says;
      name = name.substr(0, name.find('\n'));
      add(id, name.c_str());
    }
    free(id);
    free(says);
    free(way);
  }
  alsa().unhint(all);
  return out;
}

// 0 to 100, or -1 for a computer without a battery.
int battery() {
  g_autoptr(GDir) all = g_dir_open("/sys/class/power_supply", 0, nullptr);
  if (all == nullptr) return -1;
  while (const gchar* name = g_dir_read_name(all)) {
    if (!g_str_has_prefix(name, "BAT")) continue;
    g_autofree gchar* path = g_strdup_printf("/sys/class/power_supply/%s/capacity", name);
    g_autofree gchar* said = nullptr;
    if (g_file_get_contents(path, &said, nullptr, nullptr)) return std::clamp(atoi(said), 0, 100);
  }
  return -1;
}

// A tone of a tenth of a second, beside everything else.
void beep() {
  std::thread([] {
    Pcm* pcm = nullptr;
    if (!alsa().there || alsa().open(&pcm, "default", kPlay, 0) < 0) return;
    if (alsa().set(pcm, kFloat, kRows, 1, kRate, 1, 60000) == 0) {
      std::vector<float> x(kRate / 5, 0.f);
      for (size_t i = 0; i < kRate / 10; i++) x[i] = 0.4f * std::sin(static_cast<float>(i) * 0.1309f);
      alsa().write(pcm, x.data(), x.size());
      g_usleep(300000);
    }
    alsa().close(pcm);
  }).detach();
}

const char* word(FlValue* args, const char* key) {
  FlValue* v = fl_value_get_type(args) == FL_VALUE_TYPE_MAP ? fl_value_lookup_string(args, key) : nullptr;
  return v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_STRING ? fl_value_get_string(v) : "";
}
bool yes(FlValue* args, const char* key) {
  FlValue* v = fl_value_get_type(args) == FL_VALUE_TYPE_MAP ? fl_value_lookup_string(args, key) : nullptr;
  return v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_BOOL && fl_value_get_bool(v);
}

FlValue* can(const State& s) {
  FeedNow now = s.feed();
  if (now.fps == 0) now.fps = 30;
  if (now.high == 0) now.high = 720;
  FlValue* fastest = fl_value_new_map();
  for (uint32_t size : {480u, 720u, 1080u, 1440u, 2160u}) {
    // The smallest one is always there. Nothing is made larger than the camera saw it, but for a little.
    if (size > 480 && size > now.high * 11 / 10) break;
    fl_value_set_string_take(fastest, std::to_string(size).c_str(), fl_value_new_int(now.fps));
  }
  FlValue* m = fl_value_new_map();
  fl_value_set_string_take(m, "fastest", fastest);
  fl_value_set_string_take(m, "disk", fl_value_new_bool(true));
  fl_value_set_string_take(m, "listens", fl_value_new_bool(alsa().there));
  return m;
}

void on_call(FlMethodChannel*, FlMethodCall* call, gpointer user) {
  State* s = static_cast<State*>(user);
  const gchar* name = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  g_autoptr(FlValue) out = nullptr;
  auto speaker = [s] {
    if (!s->listens && s->plays <= 0) {
      s->speaker.Stop();
    } else {
      s->speaker.Start(kPlay, "");
    }
  };
  if (strcmp(name, "can") == 0) {
    out = can(*s);
  } else if (strcmp(name, "ears") == 0) {
    out = ears();
  } else if (strcmp(name, "hear") == 0) {
    bool on = s->ears.Start(kHear, word(args, "ear"));
    // The one that was chosen may be unplugged.
    if (!on && *word(args, "ear") != 0) on = s->ears.Start(kHear, "");
    s->listens = on && yes(args, "listen");
    yfcm_listens(s->listens);
    speaker();
    out = fl_value_new_string(on ? "yes" : "none");
  } else if (strcmp(name, "deaf") == 0) {
    s->ears.Stop();
    s->listens = false;
    yfcm_listens(false);
    speaker();
  } else if (strcmp(name, "speaker") == 0) {
    bool on = fl_value_get_type(args) == FL_VALUE_TYPE_BOOL && fl_value_get_bool(args);
    s->plays = std::max(0, s->plays + (on ? 1 : -1));
    speaker();
  } else if (strcmp(name, "battery") == 0) {
    int full = battery();
    if (full >= 0) out = fl_value_new_int(full);
  } else if (strcmp(name, "room") == 0) {
    struct statvfs v;
    if (fl_value_get_type(args) == FL_VALUE_TYPE_STRING && statvfs(fl_value_get_string(args), &v) == 0) {
      out = fl_value_new_float(static_cast<double>(v.f_bavail) * static_cast<double>(v.f_frsize));
    }
  } else if (strcmp(name, "beep") == 0) {
    beep();
  } else if (strcmp(name, "ready") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, out, nullptr);
}

}  // namespace

void film_start(FlPluginRegistrar* registrar, std::function<FeedNow()> feed) {
  auto state = new State();
  state->feed = std::move(feed);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* door =
      fl_method_channel_new(fl_plugin_registrar_get_messenger(registrar), "yfcm/film", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(door, on_call, state, [](gpointer s) { delete static_cast<State*>(s); });
}
