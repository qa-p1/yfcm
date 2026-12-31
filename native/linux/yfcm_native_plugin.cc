// The door between Dart and Linux: the live picture as a texture, webcams, and in desk.cc what belongs to a desktop.
#include "include/yfcm_native/yfcm_native_plugin.h"

#include <gio/gio.h>

#include <unistd.h>

#include <atomic>
#include <cstdio>
#include <cstring>
#include <functional>
#include <map>
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "photos.h"
#include "desk.h"
#include "film.h"
#include "opener.h"
#include "webcam.h"
#include "yfcm.h"

// ---- the picture as a texture ----

struct Live {
  uint32_t id = 0;
  std::vector<uint8_t> pixels;
  FlTextureRegistrar* registrar = nullptr;
  FlTexture* texture = nullptr;
  std::atomic<bool> open{true};
};

G_DECLARE_FINAL_TYPE(LiveTexture, live_texture, YFCM, LIVE_TEXTURE, FlPixelBufferTexture)
struct _LiveTexture {
  FlPixelBufferTexture parent_instance;
  Live* live;
};
G_DEFINE_TYPE(LiveTexture, live_texture, fl_pixel_buffer_texture_get_type())

static gboolean copy_pixels(FlPixelBufferTexture* texture, const uint8_t** out, uint32_t* wide, uint32_t* high,
                            GError** error) {
  Live* live = YFCM_LIVE_TEXTURE(texture)->live;
  size_t need = yfcm_live_copy(live->id, live->pixels.data(), live->pixels.size(), wide, high);
  if (need != live->pixels.size()) {
    // The picture changed its size.
    live->pixels.resize(need);
    need = yfcm_live_copy(live->id, live->pixels.data(), live->pixels.size(), wide, high);
  }
  if (need == 0 || need != live->pixels.size()) {
    static const uint8_t black[4] = {0, 0, 0, 255};
    *out = black;
    *wide = *high = 1;
    return TRUE;
  }
  *out = live->pixels.data();
  return TRUE;
}
static void live_texture_class_init(LiveTextureClass* klass) {
  FL_PIXEL_BUFFER_TEXTURE_CLASS(klass)->copy_pixels = copy_pixels;
}
static void live_texture_init(LiveTexture*) {}

// ---- the door ----

struct _YfcmNativePlugin {
  GObject parent_instance;
  FlTextureRegistrar* textures;
  std::map<int64_t, std::unique_ptr<Live>>* lives;
  FlEventChannel* states;
  bool listening;
  Webcam* webcam;
  GFileMonitor* dev;
  guint changed;
};
G_DECLARE_FINAL_TYPE(YfcmNativePlugin, yfcm_native_plugin, YFCM, NATIVE_PLUGIN, GObject)
G_DEFINE_TYPE(YfcmNativePlugin, yfcm_native_plugin, g_object_get_type())

// Runs `what` on the main thread.
static void on_main(std::function<void()> what) {
  g_idle_add_full(
      G_PRIORITY_DEFAULT,
      [](gpointer f) -> gboolean {
        (*static_cast<std::function<void()>*>(f))();
        return G_SOURCE_REMOVE;
      },
      new std::function<void()>(std::move(what)), [](gpointer f) { delete static_cast<std::function<void()>*>(f); });
}

// ---- webcams ----

static void tell(YfcmNativePlugin* self, const Webcam::State& s) {
  // The window is closing.
  if (self->lives == nullptr) return;
  g_object_ref(self);
  on_main([self, s] {
    if (self->listening) {
      g_autoptr(FlValue) m = fl_value_new_map();
      fl_value_set_string_take(m, "status", fl_value_new_string(s.status.c_str()));
      if (s.wide > 0) {
        fl_value_set_string_take(m, "wide", fl_value_new_int(s.wide));
        fl_value_set_string_take(m, "high", fl_value_new_int(s.high));
        fl_value_set_string_take(m, "quarters", fl_value_new_int(0));
        // The camera has no zoom of its own that is worth it. The engine cuts.
        fl_value_set_string_take(m, "cut", fl_value_new_float(s.cut));
        FlValue* pro = fl_value_new_map();
        fl_value_set_string_take(pro, "focus", s.now.focus < 0 ? fl_value_new_null() : fl_value_new_float(s.now.focus));
        fl_value_set_string_take(pro, "kelvin", s.now.kelvin < 0 ? fl_value_new_null() : fl_value_new_float(s.now.kelvin));
        fl_value_set_string_take(m, "pro", pro);
        // It is said that nothing is known, or the last number would stay on the screen.
        fl_value_set_string_take(m, "shutter", s.now.shutter > 0 ? fl_value_new_float(s.now.shutter) : fl_value_new_null());
      }
      fl_event_channel_send(self->states, m, nullptr, nullptr);
    }
    g_object_unref(self);
  });
}

// A camera was plugged in or pulled out. The kernel makes and allows several files one after the other.
static void on_dev(GFileMonitor*, GFile* file, GFile*, GFileMonitorEvent, gpointer user) {
  g_autofree gchar* name = g_file_get_basename(file);
  if (name == nullptr || !g_str_has_prefix(name, "video")) return;
  YfcmNativePlugin* self = YFCM_NATIVE_PLUGIN(user);
  if (self->changed != 0) g_source_remove(self->changed);
  self->changed = g_timeout_add(
      400,
      [](gpointer user) -> gboolean {
        YFCM_NATIVE_PLUGIN(user)->changed = 0;
        g_autoptr(FlValue) yes = fl_value_new_bool(TRUE);
        FlValue* m = fl_value_new_map();
        fl_value_set_string(m, "cameras", yes);
        desk_say(m);
        return G_SOURCE_REMOVE;
      },
      self);
}

static double number(FlValue* args, const char* key, double usual) {
  FlValue* v = fl_value_get_type(args) == FL_VALUE_TYPE_MAP ? fl_value_lookup_string(args, key) : nullptr;
  if (v == nullptr) return usual;
  if (fl_value_get_type(v) == FL_VALUE_TYPE_INT) return static_cast<double>(fl_value_get_int(v));
  return fl_value_get_type(v) == FL_VALUE_TYPE_FLOAT ? fl_value_get_float(v) : usual;
}
static std::string text(FlValue* args, const char* key) {
  FlValue* v = fl_value_get_type(args) == FL_VALUE_TYPE_MAP ? fl_value_lookup_string(args, key) : nullptr;
  return v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_STRING ? fl_value_get_string(v) : "";
}
static double last_zoom = 1, last_ev = 0;
static Hand last_hand;

// What is held by hand. It is said only when it has changed.
static void hand(FlValue* args) {
  FlValue* pro = fl_value_get_type(args) == FL_VALUE_TYPE_MAP ? fl_value_lookup_string(args, "pro") : nullptr;
  if (pro == nullptr || fl_value_get_type(pro) != FL_VALUE_TYPE_MAP) return;
  last_hand.shutter = number(pro, "shutter", -1);
  last_hand.focus = number(pro, "focus", -1);
  last_hand.kelvin = number(pro, "kelvin", -1);
}

static void pair(FlValue* into, const char* name, double low, double high) {
  FlValue* both = fl_value_new_list();
  fl_value_append_take(both, fl_value_new_float(low));
  fl_value_append_take(both, fl_value_new_float(high));
  fl_value_set_string_take(into, name, both);
}

static FlValue* lenses() {
  FlValue* out = fl_value_new_list();
  for (const WebcamLens& l : Webcam::All()) {
    FlValue* m = fl_value_new_map();
    fl_value_set_string_take(m, "id", fl_value_new_string(l.id.c_str()));
    fl_value_set_string_take(m, "name", fl_value_new_string(l.name.c_str()));
    fl_value_set_string_take(m, "side", fl_value_new_string("outside"));
    fl_value_set_string_take(m, "factor", fl_value_new_float(1));
    fl_value_set_string_take(m, "maxZoom", fl_value_new_float(4));
    fl_value_set_string_take(m, "light", fl_value_new_bool(l.light));
    FlValue* pro = fl_value_new_map();
    if (l.can.shutter()) pair(pro, "shutter", l.can.shutter_low, l.can.shutter_high);
    if (l.can.kelvin()) pair(pro, "kelvin", l.can.kelvin_low, l.can.kelvin_high);
    fl_value_set_string_take(pro, "focus", fl_value_new_bool(l.can.focus));
    fl_value_set_string_take(m, "pro", pro);
    fl_value_append_take(out, m);
  }
  return out;
}

// A photo takes a moment, so it is waited for beside the main thread.
static void take(YfcmNativePlugin* self, FlMethodCall* call) {
  std::string folder = text(fl_method_call_get_args(call), "folder");
  g_object_ref(self);
  g_object_ref(call);
  std::thread([self, call, folder] {
    std::string why = self->webcam->Take(folder);
    on_main([self, call, folder, why] {
      if (why.empty()) {
        g_autoptr(FlValue) m = fl_value_new_map();
        fl_value_set_string_take(m, "path", fl_value_new_string((folder + "/original.jpg").c_str()));
        fl_value_set_string_take(m, "quarters", fl_value_new_int(0));
        fl_method_call_respond_success(call, m, nullptr);
      } else {
        fl_method_call_respond_error(call, why.c_str(), nullptr, nullptr, nullptr);
      }
      g_object_unref(call);
      g_object_unref(self);
    });
  }).detach();
}

// Megabytes that belong to this program alone.
static double memory() {
  long all = 0, here = 0, shared = 0;
  if (FILE* f = fopen("/proc/self/statm", "r")) {
    if (fscanf(f, "%ld %ld %ld", &all, &here, &shared) != 3) here = shared = 0;
    fclose(f);
  }
  return static_cast<double>(here - shared) * static_cast<double>(sysconf(_SC_PAGESIZE)) / 1048576.0;
}

static void new_picture(void* user) {
  Live* live = static_cast<Live*>(user);
  if (live->open) fl_texture_registrar_mark_texture_frame_available(live->registrar, live->texture);
}

static void on_call(FlMethodChannel*, FlMethodCall* call, gpointer user_data) {
  YfcmNativePlugin* self = YFCM_NATIVE_PLUGIN(user_data);
  const gchar* name = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(name, "texture") == 0) {
    auto live = std::make_unique<Live>();
    live->id = static_cast<uint32_t>(fl_value_get_int(args));
    live->registrar = self->textures;
    LiveTexture* texture = YFCM_LIVE_TEXTURE(g_object_new(live_texture_get_type(), nullptr));
    texture->live = live.get();
    live->texture = FL_TEXTURE(texture);
    fl_texture_registrar_register_texture(self->textures, live->texture);
    yfcm_live_tell(live->id, new_picture, live.get());
    int64_t id = fl_texture_get_id(live->texture);
    (*self->lives)[id] = std::move(live);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(fl_value_new_int(id)));
  } else if (strcmp(name, "textureEnd") == 0) {
    auto it = self->lives->find(fl_value_get_int(args));
    if (it != self->lives->end()) {
      it->second->open = false;
      yfcm_live_tell(it->second->id, nullptr, nullptr);
      fl_texture_registrar_unregister_texture(self->textures, it->second->texture);
      g_object_unref(it->second->texture);
      self->lives->erase(it);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(name, "lenses") == 0) {
    g_autoptr(FlValue) all = lenses();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(all));
  } else if (strcmp(name, "open") == 0) {
    last_zoom = number(args, "zoom", 1);
    last_ev = number(args, "ev", 0);
    hand(args);
    self->webcam->Open(text(args, "lens"), static_cast<uint32_t>(number(args, "live", 0)), last_zoom, last_ev, last_hand);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(name, "set") == 0) {
    last_zoom = number(args, "zoom", last_zoom);
    last_ev = number(args, "ev", last_ev);
    hand(args);
    self->webcam->Set(last_zoom, last_ev, last_hand);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(name, "take") == 0) {
    return take(self, call);
  } else if (strcmp(name, "close") == 0) {
    self->webcam->Close();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(name, "facts") == 0) {
    g_autoptr(FlValue) all = fl_value_new_list();
    for (const std::string& f : Webcam::Facts()) fl_value_append_take(all, fl_value_new_string(f.c_str()));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(all));
  } else if (strcmp(name, "places") == 0) {
    g_autoptr(FlValue) m = fl_value_new_map();
    const gchar* pictures = g_get_user_special_dir(G_USER_DIRECTORY_PICTURES);
    if (pictures != nullptr) fl_value_set_string_take(m, "pictures", fl_value_new_string(pictures));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(m));
  } else if (strcmp(name, "memory") == 0) {
    g_autoptr(FlValue) mb = fl_value_new_float(memory());
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(mb));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

static void yfcm_native_plugin_dispose(GObject* object) {
  YfcmNativePlugin* self = YFCM_NATIVE_PLUGIN(object);
  if (self->lives != nullptr) {
    for (auto& one : *self->lives) yfcm_live_tell(one.second->id, nullptr, nullptr);
    delete self->lives;
    self->lives = nullptr;
  }
  delete self->webcam;
  self->webcam = nullptr;
  if (self->changed != 0) g_source_remove(self->changed);
  self->changed = 0;
  g_clear_object(&self->dev);
  G_OBJECT_CLASS(yfcm_native_plugin_parent_class)->dispose(object);
}
static void yfcm_native_plugin_class_init(YfcmNativePluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = yfcm_native_plugin_dispose;
}
static void yfcm_native_plugin_init(YfcmNativePlugin* self) {
  self->lives = new std::map<int64_t, std::unique_ptr<Live>>();
  self->webcam = new Webcam([self](const Webcam::State& s) { tell(self, s); });
}

void yfcm_native_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  YfcmNativePlugin* plugin = YFCM_NATIVE_PLUGIN(g_object_new(yfcm_native_plugin_get_type(), nullptr));
  plugin->textures = fl_plugin_registrar_get_texture_registrar(registrar);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel =
      fl_method_channel_new(fl_plugin_registrar_get_messenger(registrar), "yfcm/capture", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, on_call, plugin, g_object_unref);
  yfcm_photos_register(registrar);
  plugin->states =
      fl_event_channel_new(fl_plugin_registrar_get_messenger(registrar), "yfcm/states", FL_METHOD_CODEC(codec));
  fl_event_channel_set_stream_handlers(
      plugin->states,
      [](FlEventChannel*, FlValue*, gpointer self) -> FlMethodErrorResponse* {
        YFCM_NATIVE_PLUGIN(self)->listening = true;
        return nullptr;
      },
      [](FlEventChannel*, FlValue*, gpointer self) -> FlMethodErrorResponse* {
        YFCM_NATIVE_PLUGIN(self)->listening = false;
        return nullptr;
      },
      plugin, nullptr);
  g_autoptr(GFile) dev = g_file_new_for_path("/dev");
  plugin->dev = g_file_monitor_directory(dev, G_FILE_MONITOR_NONE, nullptr, nullptr);
  if (plugin->dev != nullptr) g_signal_connect(plugin->dev, "changed", G_CALLBACK(on_dev), plugin);
  opener_start();
  desk_start(registrar);
  film_start(registrar, [plugin]() -> FeedNow {
    if (plugin->webcam == nullptr) return {};
    return {plugin->webcam->high.load(), plugin->webcam->fps.load()};
  });
}

int yfcm_native_command_line(int argc, char** argv) {
  if (argc < 2) return -1;
  opener_start();
  return yfcm_cli(argc, argv);
}
