// What a desktop has and a phone has not: files that are dropped or opened with yfcm, the whole screen, a part of the screen
// as a picture. Dart asks over `yfcm/desk` and hears over `yfcm/desk/events`.
#pragma once
#include <flutter_linux/flutter_linux.h>

void desk_start(FlPluginRegistrar* registrar);

// Says something to Dart, from the main thread. Takes `what`.
void desk_say(FlValue* what);
