// `yfcm` in a terminal of a Mac. The app itself lives in the sandbox of the system and sees only files that a person chose in
// a window, so this small program beside it does the work of the command line, with the same library.
// Built by tool/mac_cli.sh into yfcm.app/Contents/Helpers/yfcm.
#include <dlfcn.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int count, char** words) {
  char said[PATH_MAX], path[PATH_MAX];
  uint32_t room = sizeof(said);
  // It may be started through a link in /usr/local/bin.
  if (_NSGetExecutablePath(said, &room) != 0 || realpath(said, path) == NULL) return 1;
  char* end = strstr(path, "/Contents/Helpers/");
  if (end == NULL) return 1;
  *end = 0;

  char library[PATH_MAX + 80];
  snprintf(library, sizeof(library), "%s/Contents/Frameworks/yfcm_native.framework/yfcm_native", path);
  void* lib = dlopen(library, RTLD_NOW);
  int32_t (*line)(int32_t, const char* const*) =
      lib == NULL ? NULL : (int32_t (*)(int32_t, const char* const*))dlsym(lib, "yfcm_native_command_line");
  if (line == NULL) {
    fprintf(stderr, "yfcm is not whole. Please install it again. %s\n", dlerror());
    return 1;
  }
  int32_t out = line(count, (const char* const*)words);
  if (out >= 0) return out;

  // The window, with the files that were named.
  char** open = calloc((size_t)count + 4, sizeof(char*));
  if (open == NULL) return 1;
  int n = 0;
  open[n++] = "/usr/bin/open";
  open[n++] = "-a";
  open[n++] = path;
  for (int i = 1; i < count; i++) {
    if (words[i][0] != '-') open[n++] = words[i];
  }
  execv(open[0], open);
  return 1;
}
