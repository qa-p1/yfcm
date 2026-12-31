# Progress of SYS, around the app

What the part for the system, settings and other devices left behind, and what the next person must know.

## Done, seen, open

Seen in the running app on Linux: settings, links, the remote with two instances, the camera over the lock and the photo for another app (`YFCM_ERRAND=locked` or `one-photo`), the signs and settings for smile, hand and word with made up senses (`YFCM_SENSES=smile:3,hand:8,word:14`), the camera of the day on the shelf.

Written and not seen, because it needs a device: everything in Swift, Kotlin and C++ for Windows. The Kotlin was compiled against the public API of Android 16, the C++ was checked with mingw against the headers of Flutter and Windows, the Swift was only read and its syntax parsed. `docs/device-tests.md` has the steps.

Open: nothing of the task. The words of the native parts (names of widgets, shortcuts, the camera of the Lock Screen, the watch) are English until languages come.

## What is where

- `lib/around/settings_page.dart` and `settings.dart`; each folder names its own settings, `lib/main.dart` joins them.
- `lib/core/links.dart` reads a link, `lib/around/follow.dart` follows it. Widgets, tiles, shortcuts, menus and other apps all send the same links. `docs/automation.md` lists them.
- `lib/around/glance.dart` writes the folder `glance` for widgets four seconds after something changed, and the menu of a computer. Android reads it in `Widgets.kt`, iPhones in `ios/Widgets/Glance.swift`.
- `ios/`: `Shared` is built into the app and its extensions, `Widgets` has widgets and controls, `Capture` the camera of the Lock Screen, `Watch` the app for the watch, `Runner/Intents.swift` the shortcuts. A new Swift file in one of these folders goes into the project with `python3 tool/ios_targets.py`.
- `android/app/src/main/kotlin`: `Outside.kt` (over the lock, for other apps), `Widgets.kt`, `ChooseCameraActivity.kt`, `CameraTile.kt`. In `native/android`: `Around.kt`, `Senses.kt`, and the words for automation in `Photos.kt`.
- `lib/core/errand.dart` says why yfcm was opened. In an errand `Shots` begins empty and writes no index, and the router sends every other page to `/since` or `/closed`. A new page is closed there by itself.
- `lib/around/remote/` is the remote. A watch is one more `RemoteLine` (`watch.dart`, `Wrist.swift`).
- `lib/around/hands_free/`: `senses.dart` is what the device sees and hears, `Judge` in `hands_free.dart` decides, `sign.dart` shows it. It works only while the page of the camera is on top.
- `native/windows/around.cpp` and `ears.cpp`, `native/macos/Classes/Around.swift`, `Senses.swift` (the same file as on iPhones).

## The channel between two devices

`lib/core/near/` with `near.dart` as its door, `rust/core/src/near.rs` for the keys, `rust/bridge/src/api/near.rs` between them.

- The device that waits: `final host = await NearHost.open(purpose: 'photos', name: ...)`. Show `host.code.value.typed` and a picture of `host.code.value.link`, and listen to `host.code`, because it changes after five wrong tries. `host.guests` gives a `NearChannel` for each device that came. Close the host with the page.
- The device that comes: `NearCode.read(text)` for typed digits and for a scanned picture, null when it is neither, then `joinNear(code, purpose: 'photos', name: ...)`. It throws a `YfTrouble` with a sentence to show.
- `channel.send({'kind': ...}, bytes: ...)` and `await for (final m in channel.messages)`. The kind `near` belongs to the channel. A message has room for 4 MB. Waiting for `send` keeps the memory small, and a reader that is busy slows the sender down.
- `sendFile(channel, file, about: {...})` and, when a message of the kind `file` comes, `takeFile(iterator, to)`. A file is there whole or not at all. The name in it is only a word of the other device, so choose the path yourself.
- `channel.ended` and the end of `messages` say that the line is gone, at the latest after 14 seconds of silence. The guest can come back with `channel.again()` while the host is open.
- `Rust.loaded()` is the library without the graphics card.

Tests: `rust/core/tests/near.rs`, `test/near/near_test.dart` with real sockets on this machine.
