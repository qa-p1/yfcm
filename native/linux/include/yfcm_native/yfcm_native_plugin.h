#pragma once
#include <flutter_linux/flutter_linux.h>

G_BEGIN_DECLS

#ifdef FLUTTER_PLUGIN_IMPL
#define FLUTTER_PLUGIN_EXPORT __attribute__((visibility("default")))
#else
#define FLUTTER_PLUGIN_EXPORT
#endif

FLUTTER_PLUGIN_EXPORT void yfcm_native_plugin_register_with_registrar(FlPluginRegistrar* registrar);

// `yfcm develop` and the other words of the command line, without a window. -1 when the window should open.
FLUTTER_PLUGIN_EXPORT int yfcm_native_command_line(int argc, char** argv);

G_END_DECLS
