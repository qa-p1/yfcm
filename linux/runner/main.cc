#include "my_application.h"

#include <yfcm_native/yfcm_native_plugin.h>

int main(int argc, char** argv) {
  // `yfcm develop photo.dng --camera ruby` needs no window and no screen.
  int said = yfcm_native_command_line(argc, argv);
  if (said >= 0) return said;
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
