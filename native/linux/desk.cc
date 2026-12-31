#include "desk.h"

#include <gio/gio.h>
#include <gtk/gtk.h>

#include <cstring>
#include <string>
#include <vector>

namespace {

FlEventChannel* events = nullptr;
bool listening = false;
// What was opened before Dart listened.
std::vector<std::string> waiting;
GtkWindow* window = nullptr;
bool full = false;
bool over = false;

FlValue* Said(const char* key, FlValue* value) {
  FlValue* m = fl_value_new_map();
  fl_value_set_string_take(m, key, value);
  return m;
}

void Files(const std::vector<std::string>& paths) {
  if (paths.empty()) return;
  if (!listening) {
    waiting.insert(waiting.end(), paths.begin(), paths.end());
    return;
  }
  FlValue* list = fl_value_new_list();
  for (auto& p : paths) fl_value_append_take(list, fl_value_new_string(p.c_str()));
  desk_say(Said("files", list));
}

void Drag(bool now) {
  if (now == over) return;
  over = now;
  desk_say(Said("drag", fl_value_new_bool(now)));
}

// ---- dropping ----

gboolean on_motion(GtkWidget*, GdkDragContext* context, gint, gint, guint time, gpointer) {
  Drag(true);
  gdk_drag_status(context, GDK_ACTION_COPY, time);
  return TRUE;
}
// It is told before each drop as well, so it waits for a moment.
gboolean leave_later(gpointer) {
  Drag(false);
  return G_SOURCE_REMOVE;
}
void on_leave(GtkWidget*, GdkDragContext*, guint, gpointer) { g_timeout_add(60, leave_later, nullptr); }

gboolean on_drop(GtkWidget* widget, GdkDragContext* context, gint, gint, guint time, gpointer) {
  GdkAtom kind = gtk_drag_dest_find_target(widget, context, nullptr);
  if (kind == GDK_NONE) return FALSE;
  gtk_drag_get_data(widget, context, kind, time);
  return TRUE;
}
void on_data(GtkWidget*, GdkDragContext* context, gint, gint, GtkSelectionData* data, guint, guint time, gpointer) {
  std::vector<std::string> paths;
  gchar** uris = gtk_selection_data_get_uris(data);
  for (gchar** u = uris; u != nullptr && *u != nullptr; u++) {
    g_autofree gchar* path = g_filename_from_uri(*u, nullptr, nullptr);
    if (path != nullptr) paths.push_back(path);
  }
  g_strfreev(uris);
  gtk_drag_finish(context, !paths.empty(), FALSE, time);
  Drag(false);
  Files(paths);
}

// ---- opened with yfcm while it runs ----

void on_open(GApplication*, GFile** files, gint count, const gchar*, gpointer) {
  std::vector<std::string> paths;
  for (gint i = 0; i < count; i++) {
    g_autofree gchar* path = g_file_get_path(files[i]);
    if (path != nullptr) {
      paths.push_back(path);
      continue;
    }
    // A link of yfcm, from a browser or from the menu of the icon.
    g_autofree gchar* link = g_file_get_uri(files[i]);
    if (link != nullptr && g_str_has_prefix(link, "yfcm:")) paths.push_back(link);
  }
  Files(paths);
}

gboolean on_state(GtkWidget*, GdkEventWindowState* e, gpointer) {
  bool now = (e->new_window_state & GDK_WINDOW_STATE_FULLSCREEN) != 0;
  if (now != full) {
    full = now;
    desk_say(Said("full", fl_value_new_bool(full)));
  }
  return FALSE;
}

// ---- a part of the screen ----

// The desktop itself lets the person choose the part, so yfcm sees nothing else (org.freedesktop.portal.Screenshot).
const char kPortal[] = "org.freedesktop.portal.Desktop";
const char kPath[] = "/org/freedesktop/portal/desktop";

struct Region {
  FlMethodCall* call;
  GDBusConnection* bus;
  guint signal;
};
void answer(FlMethodCall* call, FlValue* value) {
  g_autoptr(FlValue) v = value;
  fl_method_call_respond_success(call, v, nullptr);
}
void region_end(Region* r, FlValue* value) {
  answer(r->call, value);
  if (r->signal != 0) g_dbus_connection_signal_unsubscribe(r->bus, r->signal);
  g_object_unref(r->call);
  g_object_unref(r->bus);
  delete r;
}
void on_region(GDBusConnection*, const gchar*, const gchar*, const gchar*, const gchar*, GVariant* said, gpointer user) {
  guint32 code = 2;
  g_autoptr(GVariant) results = nullptr;
  g_variant_get(said, "(u@a{sv})", &code, &results);
  const gchar* uri = nullptr;
  g_autofree gchar* path = nullptr;
  if (code == 0 && g_variant_lookup(results, "uri", "&s", &uri)) path = g_filename_from_uri(uri, nullptr, nullptr);
  region_end(static_cast<Region*>(user), path == nullptr ? fl_value_new_null() : fl_value_new_string(path));
}
void on_region_asked(GObject* bus, GAsyncResult* result, gpointer user) {
  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) said = g_dbus_connection_call_finish(G_DBUS_CONNECTION(bus), result, &error);
  // Otherwise the answer comes by the signal.
  if (said == nullptr) region_end(static_cast<Region*>(user), fl_value_new_null());
}
void region(FlMethodCall* call) {
  GDBusConnection* bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return answer(call, fl_value_new_null());
  static int count = 0;
  g_autofree gchar* token = g_strdup_printf("yfcm%d", ++count);
  // The place of the answer is known before the question, so nothing is missed.
  std::string me = g_dbus_connection_get_unique_name(bus) + 1;
  for (char& c : me) {
    if (c == '.') c = '_';
  }
  std::string path = std::string(kPath) + "/request/" + me + "/" + token;
  Region* r = new Region{FL_METHOD_CALL(g_object_ref(call)), bus, 0};
  r->signal = g_dbus_connection_signal_subscribe(bus, kPortal, "org.freedesktop.portal.Request", "Response", path.c_str(), nullptr,
                                                 G_DBUS_SIGNAL_FLAGS_NONE, on_region, r, nullptr);
  GVariantBuilder options;
  g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
  g_variant_builder_add(&options, "{sv}", "handle_token", g_variant_new_string(token));
  g_variant_builder_add(&options, "{sv}", "interactive", g_variant_new_boolean(TRUE));
  g_dbus_connection_call(bus, kPortal, kPath, "org.freedesktop.portal.Screenshot", "Screenshot",
                         g_variant_new("(sa{sv})", "", &options), nullptr, G_DBUS_CALL_FLAGS_NONE, -1, nullptr, on_region_asked, r);
}
void on_version(GObject* bus, GAsyncResult* result, gpointer user) {
  g_autoptr(GVariant) said = g_dbus_connection_call_finish(G_DBUS_CONNECTION(bus), result, nullptr);
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(user);
  answer(call, fl_value_new_bool(said != nullptr));
}
void can_region(FlMethodCall* call) {
  g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return answer(call, fl_value_new_bool(FALSE));
  g_dbus_connection_call(bus, kPortal, kPath, "org.freedesktop.DBus.Properties", "Get",
                         g_variant_new("(ss)", "org.freedesktop.portal.Screenshot", "version"), nullptr, G_DBUS_CALL_FLAGS_NONE,
                         3000, nullptr, on_version, g_object_ref(call));
}

void on_call(FlMethodChannel*, FlMethodCall* call, gpointer) {
  const gchar* name = fl_method_call_get_name(call);
  if (strcmp(name, "waiting") == 0) {
    FlValue* list = fl_value_new_list();
    for (auto& p : waiting) fl_value_append_take(list, fl_value_new_string(p.c_str()));
    waiting.clear();
    answer(call, list);
  } else if (strcmp(name, "full") == 0) {
    if (window != nullptr) (full ? gtk_window_unfullscreen : gtk_window_fullscreen)(window);
    answer(call, fl_value_new_null());
  } else if (strcmp(name, "canRegion") == 0) {
    can_region(call);
  } else if (strcmp(name, "region") == 0) {
    region(call);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

FlMethodErrorResponse* on_listen(FlEventChannel*, FlValue*, gpointer) {
  listening = true;
  return nullptr;
}
FlMethodErrorResponse* on_cancel(FlEventChannel*, FlValue*, gpointer) {
  listening = false;
  return nullptr;
}

}  // namespace

void desk_say(FlValue* what) {
  g_autoptr(FlValue) v = what;
  if (listening) fl_event_channel_send(events, v, nullptr, nullptr);
}

void desk_start(FlPluginRegistrar* registrar) {
  FlBinaryMessenger* messenger = fl_plugin_registrar_get_messenger(registrar);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  events = fl_event_channel_new(messenger, "yfcm/desk/events", FL_METHOD_CODEC(codec));
  fl_event_channel_set_stream_handlers(events, on_listen, on_cancel, nullptr, nullptr);
  FlMethodChannel* door = fl_method_channel_new(messenger, "yfcm/desk", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(door, on_call, nullptr, nullptr);

  if (GApplication* app = g_application_get_default()) g_signal_connect(app, "open", G_CALLBACK(on_open), nullptr);
  FlView* view = fl_plugin_registrar_get_view(registrar);
  GtkWidget* top = view == nullptr ? nullptr : gtk_widget_get_toplevel(GTK_WIDGET(view));
  if (top == nullptr || !GTK_IS_WINDOW(top)) return;
  window = GTK_WINDOW(top);
  gtk_drag_dest_set(top, static_cast<GtkDestDefaults>(0), nullptr, 0, GDK_ACTION_COPY);
  gtk_drag_dest_add_uri_targets(top);
  g_signal_connect(top, "drag-motion", G_CALLBACK(on_motion), nullptr);
  g_signal_connect(top, "drag-leave", G_CALLBACK(on_leave), nullptr);
  g_signal_connect(top, "drag-drop", G_CALLBACK(on_drop), nullptr);
  g_signal_connect(top, "drag-data-received", G_CALLBACK(on_data), nullptr);
  g_signal_connect(top, "window-state-event", G_CALLBACK(on_state), nullptr);
}
