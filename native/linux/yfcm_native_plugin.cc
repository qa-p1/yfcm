// Shows the live picture in Flutter on Linux. Webcams come through the same door, see webcam.cc.
#include "include/yfcm_native/yfcm_native_plugin.h"

#include <atomic>
#include <cstring>
#include <map>
#include <memory>
#include <vector>

#include "photos.h"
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
};
G_DECLARE_FINAL_TYPE(YfcmNativePlugin, yfcm_native_plugin, YFCM, NATIVE_PLUGIN, GObject)
G_DEFINE_TYPE(YfcmNativePlugin, yfcm_native_plugin, g_object_get_type())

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
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

static void yfcm_native_plugin_dispose(GObject* object) {
  YfcmNativePlugin* self = YFCM_NATIVE_PLUGIN(object);
  if (self->lives != nullptr) {
    for (auto& [id, live] : *self->lives) yfcm_live_tell(live->id, nullptr, nullptr);
    delete self->lives;
    self->lives = nullptr;
  }
  G_OBJECT_CLASS(yfcm_native_plugin_parent_class)->dispose(object);
}
static void yfcm_native_plugin_class_init(YfcmNativePluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = yfcm_native_plugin_dispose;
}
static void yfcm_native_plugin_init(YfcmNativePlugin* self) {
  self->lives = new std::map<int64_t, std::unique_ptr<Live>>();
}

void yfcm_native_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  YfcmNativePlugin* plugin = YFCM_NATIVE_PLUGIN(g_object_new(yfcm_native_plugin_get_type(), nullptr));
  plugin->textures = fl_plugin_registrar_get_texture_registrar(registrar);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel =
      fl_method_channel_new(fl_plugin_registrar_get_messenger(registrar), "yfcm/capture", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, on_call, plugin, g_object_unref);
  yfcm_photos_register(registrar);
}
