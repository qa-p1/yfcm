// A photo from the clipboard on Linux.
#include "photos.h"

#include <cstring>
#include <string>

namespace {

struct Ask {
  FlMethodCall* call;
  std::string folder;
};

void answer(Ask* ask, const char* path) {
  g_autoptr(FlValue) said = path == nullptr ? fl_value_new_null() : fl_value_new_string(path);
  g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(fl_method_success_response_new(said));
  fl_method_call_respond(ask->call, response, nullptr);
  g_object_unref(ask->call);
  delete ask;
}

void got_image(GtkClipboard*, GdkPixbuf* image, gpointer data) {
  Ask* ask = static_cast<Ask*>(data);
  if (image == nullptr) return answer(ask, nullptr);
  g_mkdir_with_parents(ask->folder.c_str(), 0700);
  std::string to = ask->folder + "/clipboard-" + std::to_string(g_get_real_time()) + ".png";
  g_autoptr(GError) error = nullptr;
  gboolean ok = gdk_pixbuf_save(image, to.c_str(), "png", &error, "compression", "1", nullptr);
  answer(ask, ok ? to.c_str() : nullptr);
}

// A file that was copied in the file manager comes with all of its data, so it is asked for first.
void got_files(GtkClipboard* board, gchar** uris, gpointer data) {
  Ask* ask = static_cast<Ask*>(data);
  g_autofree gchar* path = uris == nullptr || uris[0] == nullptr ? nullptr : g_filename_from_uri(uris[0], nullptr, nullptr);
  if (path != nullptr) return answer(ask, path);
  gtk_clipboard_request_image(board, got_image, ask);
}

void on_call(FlMethodChannel*, FlMethodCall* call, gpointer) {
  if (strcmp(fl_method_call_get_name(call), "pastePhoto") != 0) {
    g_autoptr(FlMethodResponse) response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
    fl_method_call_respond(call, response, nullptr);
    return;
  }
  FlValue* args = fl_method_call_get_args(call);
  FlValue* folder = args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP
                        ? fl_value_lookup_string(args, "folder")
                        : nullptr;
  const bool named = folder != nullptr && fl_value_get_type(folder) == FL_VALUE_TYPE_STRING;
  Ask* ask = new Ask{FL_METHOD_CALL(g_object_ref(call)), named ? fl_value_get_string(folder) : g_get_tmp_dir()};
  gtk_clipboard_request_uris(gtk_clipboard_get(GDK_SELECTION_CLIPBOARD), got_files, ask);
}

}  // namespace

void yfcm_photos_register(FlPluginRegistrar* registrar) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  // It stays for as long as the program runs.
  FlMethodChannel* channel =
      fl_method_channel_new(fl_plugin_registrar_get_messenger(registrar), "yfcm/photos", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, on_call, nullptr, nullptr);
}
