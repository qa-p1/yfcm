#pragma once
#include <flutter_plugin_registrar.h>

#ifdef FLUTTER_PLUGIN_IMPL
#define FLUTTER_PLUGIN_EXPORT __declspec(dllexport)
#else
#define FLUTTER_PLUGIN_EXPORT __declspec(dllimport)
#endif

#if defined(__cplusplus)
extern "C" {
#endif

FLUTTER_PLUGIN_EXPORT void YfcmNativePluginRegisterWithRegistrar(FlutterDesktopPluginRegistrarRef registrar);

// `yfcm develop` and the other words of the command line, without a window. The words are UTF-8, the first is the program.
// -1 when the window should open.
FLUTTER_PLUGIN_EXPORT int YfcmNativeCommandLine(int count, const char* const* words);

#if defined(__cplusplus)
}  // extern "C"
#endif
