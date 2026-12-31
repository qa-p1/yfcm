# Progress of D, computers

What each task of this group left behind: commit, tests, numbers, and what the next person must know.

## D1 the computer

**Where things are**

- `lib/desk/shell.dart` stands around all pages on a computer: dropped files, keys that work everywhere, the menu of a Mac, the small sign while photos are made. `door.dart` is its way to the system (`yfcm/desk`), `files.dart` decides what happens to a file however it came.
- `lib/core/keys.dart` has every key once. Pages bind them with `KeyBinds`, and the page of keys (`?`) shows the same list. A test fails when a key is listed and bound nowhere, or when two mean the same in one place.
- `lib/desk/batch.dart` makes many photos one after the other, `watch.dart` looks after one folder, `compare_page.dart` shows two or four versions, `backup.dart` is everything in one file.
- `lib/core/files/bring.dart` puts a photo from elsewhere into the roll.
- Rust: `rust/bridge/src/feeds.rs` (frames of webcams, which format is best, a frame as an original), `batch.rs` (which files are photos, their names, their head), `cli.rs` (the command line), `backup.rs` (the ZIP), `rust/engine/src/files/raw.rs` (DNG, and the built-in picture of other RAW files).
- Cameras: `native/linux/webcam.cc`, `native/windows/webcam.cpp`, `native/macos/Classes/CameraSession.swift`, all behind the interface of the phones.
- Packages: `linux/pack.sh`, `macos/pack.sh`, `windows/installer.iss`, and the jobs of `.github/workflows/build.yml`.

**What the next person must know**

- A photo that a watched folder brings has a look of its own and is made at once. Photos that a person dropped wait until the person starts them. `BatchItem.look` is the difference.
- What a watched folder brought and what was not finished when yfcm was closed comes again: `watch.json` names a photo only when it is made.
- A Mac app lives in the sandbox. It may write into a file that a person named, and into none beside it, so a backup grows in the file itself when there is no place for its `.part`. A folder that was chosen is kept open with a mark of the system (`remember`, `enter`).
- `Places.many` is only there on a Mac: single photos go into its library, many at once into the folder yfcm in the pictures. The entitlement for that folder is set.
- The system says how its folder for pictures is called (`places` of the plugin), because it has another name in each language and the cloud of Windows moves it.
- Taking a look from the screen (desk-5) needs `stealFromProvider`, and looks, recipes and films that are dropped need `openersProvider`, both in `lib/core/slots.dart`. Until `main.dart` fills them, the menu does not show the first and a dropped film gets a sentence.

**How it was tried here**

- Linux, with software graphics and no screen: every page at 1280x800, 1920x1080 and 900x600, light and dark (`GSETTINGS_BACKEND=keyfile` with `color-scheme='prefer-dark'` makes it dark). A folder dragged from another window. A photo handed over by a second start. A watched folder. A backup through the window of the system, opened again with Python.
- The camera code of Linux against `tool/fakecam.c`, which stands between yfcm and the kernel: MJPEG, YUYV, a larger size for photos, taken by another program, pulled out.
- The C++ for Windows was compiled and linked with MinGW against the headers and the library of Flutter 3.50.4, with empty stand-ins for Rust. That finds wrong types and missing libraries. It does not run anything, and the compiler of Microsoft is another one.
- The Rust library was checked with clippy for Windows and for both kinds of Mac, and built for a Mac with Apple silicon, so the list of system libraries it asks for is known: nothing outside of `yfcm_native.podspec`.
- The C++ for Linux was compiled with clang 14 as well, the one on the build machine. It is stricter in one place than the newer one here.
- Swift was read and compared with Apple's documentation, call by call. Three of its files are the ones of the iPhone or nearly so, and those did compile on GitHub.
