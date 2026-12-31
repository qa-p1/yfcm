#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  // How the window stands, for the next start.
  int x, y, wide, high;
  gboolean largest, full;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// ---- where the window stood ----

static gchar* window_file() {
  const gchar* own = g_getenv("YFCM_HOME");
  if (own != nullptr) return g_build_filename(own, "window.ini", nullptr);
  return g_build_filename(g_get_user_data_dir(), "yfcm", "window.ini", nullptr);
}

static void window_read(MyApplication* self) {
  self->x = self->y = -1;
  self->wide = 1180;
  self->high = 800;
  g_autofree gchar* path = window_file();
  g_autoptr(GKeyFile) file = g_key_file_new();
  if (!g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr)) return;
  int wide = g_key_file_get_integer(file, "window", "wide", nullptr);
  int high = g_key_file_get_integer(file, "window", "high", nullptr);
  if (wide < 320 || high < 320 || wide > 16000 || high > 16000) return;
  self->wide = wide;
  self->high = high;
  self->largest = g_key_file_get_boolean(file, "window", "largest", nullptr);
  // Its old place may be on a screen that is gone. Then the desktop finds a new one.
  int x = g_key_file_get_integer(file, "window", "x", nullptr);
  int y = g_key_file_get_integer(file, "window", "y", nullptr);
  GdkDisplay* display = gdk_display_get_default();
  for (int i = 0; display != nullptr && i < gdk_display_get_n_monitors(display); i++) {
    GdkRectangle r;
    gdk_monitor_get_workarea(gdk_display_get_monitor(display, i), &r);
    if (x >= r.x - 40 && y >= r.y && x < r.x + r.width - 80 && y < r.y + r.height - 80) {
      self->x = x;
      self->y = y;
    }
  }
}

static void window_write(MyApplication* self) {
  g_autofree gchar* path = window_file();
  g_autofree gchar* folder = g_path_get_dirname(path);
  g_mkdir_with_parents(folder, 0700);
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_key_file_set_integer(file, "window", "x", self->x);
  g_key_file_set_integer(file, "window", "y", self->y);
  g_key_file_set_integer(file, "window", "wide", self->wide);
  g_key_file_set_integer(file, "window", "high", self->high);
  g_key_file_set_boolean(file, "window", "largest", self->largest);
  g_key_file_save_to_file(file, path, nullptr);
}

static gboolean on_configure(GtkWidget* widget, GdkEventConfigure*, gpointer user) {
  MyApplication* self = MY_APPLICATION(user);
  if (!self->largest && !self->full) {
    gtk_window_get_size(GTK_WINDOW(widget), &self->wide, &self->high);
    gtk_window_get_position(GTK_WINDOW(widget), &self->x, &self->y);
  }
  return FALSE;
}
static gboolean on_state(GtkWidget*, GdkEventWindowState* event, gpointer user) {
  MyApplication* self = MY_APPLICATION(user);
  self->largest = (event->new_window_state & GDK_WINDOW_STATE_MAXIMIZED) != 0;
  self->full = (event->new_window_state & GDK_WINDOW_STATE_FULLSCREEN) != 0;
  return FALSE;
}
static gboolean on_close(GtkWidget*, GdkEvent*, gpointer user) {
  window_write(MY_APPLICATION(user));
  return FALSE;
}
static void on_gone(GtkWidget*, gpointer user) { MY_APPLICATION(user)->window = nullptr; }

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  // yfcm was started a second time: the window that is there comes to the front.
  if (self->window != nullptr) {
    gtk_window_present(self->window);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  window_read(self);
  // Tests set the size of the window.
  int wide = self->wide, high = self->high;
  const gchar* size = g_getenv("YFCM_SIZE");
  if (size != nullptr) sscanf(size, "%dx%d", &wide, &high);
  gtk_window_set_default_size(window, wide, high);
  if (size != nullptr) {
    gtk_window_set_decorated(window, FALSE);
  } else {
    if (self->x >= 0) gtk_window_move(window, self->x, self->y);
    if (self->largest) gtk_window_maximize(window);
  }
  GdkGeometry least = {};
  least.min_width = 320;
  least.min_height = 420;
  gtk_window_set_geometry_hints(window, nullptr, &least, GDK_HINT_MIN_SIZE);
  g_signal_connect(window, "configure-event", G_CALLBACK(on_configure), self);
  g_signal_connect(window, "window-state-event", G_CALLBACK(on_state), self);
  g_signal_connect(window, "delete-event", G_CALLBACK(on_close), self);
  g_signal_connect(window, "destroy", G_CALLBACK(on_gone), self);
  gtk_window_set_title(window, "yfcm");
  gtk_window_set_icon_name(window, APPLICATION_ID);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::open: files of a second start. The plugin hears of them too and tells Dart.
static void my_application_open(GApplication* application, GFile**, gint, const gchar*) {
  g_application_activate(application);
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // The first word is the name of the program. The others are files, seen from the folder of this start.
  g_autoptr(GPtrArray) files = g_ptr_array_new_with_free_func(g_object_unref);
  g_autoptr(GPtrArray) paths = g_ptr_array_new();
  for (gchar** a = *arguments + 1; *a != nullptr; a++) {
    if ((*a)[0] == '-') continue;
    GFile* file = g_file_new_for_commandline_arg(*a);
    // A link of yfcm has no path and goes on as it is.
    gchar* path = g_str_has_prefix(*a, "yfcm:") ? g_strdup(*a) : g_file_get_path(file);
    g_ptr_array_add(files, file);
    if (path != nullptr) g_ptr_array_add(paths, path);
  }
  g_ptr_array_add(paths, nullptr);
  self->dart_entrypoint_arguments =
      reinterpret_cast<char**>(g_ptr_array_free(g_steal_pointer(&paths), FALSE));

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  // yfcm runs already. It gets the files, and this start ends.
  if (g_application_get_is_remote(application) && files->len > 0) {
    g_application_open(application, reinterpret_cast<GFile**>(files->pdata), files->len, "");
  } else {
    g_application_activate(application);
  }
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->open = my_application_open;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  // One window for all starts. Only a yfcm with a home of its own stands beside another one, for tests.
  int flags = G_APPLICATION_HANDLES_OPEN;
  if (g_getenv("YFCM_HOME") != nullptr) flags |= G_APPLICATION_NON_UNIQUE;
  return MY_APPLICATION(g_object_new(my_application_get_type(), "application-id", APPLICATION_ID, "flags", flags, nullptr));
}
