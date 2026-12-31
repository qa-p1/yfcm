# yfcm_native

The camera of each system behind one interface, and the Rust library of yfcm built into the app.

- `yfcm.h` is what the camera code calls in Rust: hand over a frame, take the live picture.
- Each folder holds the capture code of one system and nothing else. What the app asks and what it hears back is in `lib/core/capture/` of the app, over the method channel `yfcm/capture`.
- On Android `native.rs` is called over JNI from `Native.kt`, not over `yfcm.h`.
- `cargokit/` builds the Rust library. It is a copy of the one in yfdm (MIT and Apache-2.0).
- On computers the same plugin also has the door `yfcm/desk`: files that are dropped or opened, the whole screen, a part of the screen. `lib/desk/door.dart` is its other side.
- `linux/webcam.cc` speaks V4L2, `windows/webcam.cpp` Media Foundation, `macos/Classes/CameraSession.swift` AVFoundation. Which format of a webcam is best is decided once for all, in `rust/bridge/src/feeds.rs`.
- `macos/cli.c` is the command `yfcm` for the terminal of a Mac. On Linux it is the app itself, on Windows `windows/runner/console.cpp` of the app.
- A webcam for tests on Linux: `cc -shared -fPIC -O2 -o /tmp/fakecam.so tool/fakecam.c -ldl`, then start yfcm with `LD_PRELOAD=/tmp/fakecam.so FAKECAM=/tmp/frame.jpg`. The file says what else it can play.
- Light, focus and white by hand: `ProControls.swift`, `ProControls.kt`, `linux/hands.cc` and `windows/hands.cpp`. `hands.h` has what the two for webcams share. `docs/progress/PRO.md` says more.
