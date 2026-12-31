# Architecture

How yfcm is built, and the numbers it must meet.

## How it is built

```text
lib/        main.dart app.dart
  core/     log, errors, settings, files, words, near (the channel to another own device, the only sockets)
  camera/   the page, modes, controls, gestures, lens dial, buttons of the phone
  shelf/    cameras, frames, yours, the page of one camera
  body/     BodyPainter, parts, materials, body view
  roll/     photos, one photo, albums, private album
  edit/     all tools on a shot
  film/     video modes, cutting, sound
  booth/    booth, collage, wiggle, moving pictures
  steal/    stealing, own cameras, sharing looks
  desk/     computer layout, batches, keys
  around/   settings, links, widgets, the remote, over the lock, smile and word
rust/
  core/     cameras, recipes, colour tables, stealing, .cube, no graphics, no files
  engine/   wgpu, shaders, live, develop, film, thumbnails
  bridge/   what Dart sees, nothing else
native/     ios/ android/ macos/ windows/ linux/   capture only, one interface
packages/yf_kit/   assets/   reference/   tool/   integration_test/
```

`core` imports no other folder of `lib`. The feature folders do not import each other. `tool/check_imports.dart` proves it.

**Newest stable versions,** checked on the day you start and written down. For orientation, yfgo used Flutter 3.50.4, flutter_riverpod 3.5, go_router 18, drift 2.36, flutter_rust_bridge 2.13. Add a package only when it saves real work and its licence fits.

**One interface for capture,** the same on all systems: list lenses and what they can do, open, set, take, film, stop, and a stream of states. Each system has one implementation. A sixth one is the **fake camera**: with `YFCM_FAKE=1` it plays pictures and films from `test/scenes`, with lenses, focus, noise in the dark and a flash. The simulators and the test machines have no camera, so this is how every page is seen and tested.

**A shot on the disk**

```text
shots/2026/12/<id>/
  original.dng | .heic | .jpg | .mov     never changed
  recipe.json                            camera, numbers, edits, frame, seed, version
  view.jpg                               for the grid, can be made again
```

A shot can have more originals: `2.jpg`, `frame-001.jpg` and so on, named in the part `layers` of its recipe. A page (strip, collage, story, contact sheet) is a shot too. Its folder has `page.json`, copies of the photos on it with their recipes, and `page.jpg`, which stands for the original and is made again when it is missing. So a page outlives the photos that it was made of, and every part of the app that knows shots knows pages.

A way to shoot is one entry in `cameraModes` (`lib/camera/modes.dart`), a `ShootMode` with a word, an icon, what the shutter does, its few controls and what it draws on the picture. `words` names the modes and frames of cameras that switch it on. A thing to make out of photos is one entry in `boothTools` (`lib/booth/tools.dart`), and share in the roll offers it.

Write to a temporary name, sync, then rename. The database is only an index and can be rebuilt from the folders. `recipe.json` carries a version, and old ones always open. The finished picture is also saved to the photos of the system, in an album yfcm. What happens to originals is one setting: keep all, keep those with a heart, or keep 30 days. At first: keep all, with a clear number of how much room they take.

**How the person installs it on an iPhone.** An unsigned IPA from GitHub Actions goes into LiveContainer. Apps in there cannot have extensions: no Lock Screen camera, Control Center button, widget or share extension. So:

- Everything important works inside the app, and extensions are extra. The IPA holds them for people who sign it themselves.
- Receiving a photo works through "open in", paste and the file picker as well.
- Permissions belong to the container. Ask at the first real use, and handle "never asked", "refused" and "limited" without a dead end.
- Memory is shared with the container. Stay under the number in section 9.
- Updates come the same way. Settings and shots survive a new version. Test that.

**The Lock Screen camera** for signed builds is a separate small SwiftUI target on `LockedCameraCapture`. The extension point is `com.apple.securecapture`. It has no network, no shared folder and no shared settings, and the system closes it when no live picture is on screen. Its last look comes through the small app context of the capture intent.

**Android builds are signed with one key,** made once and kept as a secret of the repository, so that a new version installs over the old one. If there is no secret, make a key in the workflow, warn in the log, and write how to add one in `docs/release.md`.

## Numbers it must meet

Measured by tests where a machine can, and by a hidden page with real values on the phone. Slower than this is a bug.

- From tap to live picture: under 1.0 s on an iPhone 16 Pro, under 1.5 s on a middle Android phone.
- Live picture with any camera: 60 per second on an iPhone 16 Pro for 10 minutes, 30 on a middle Android phone. When it gets hot, lower the size of the live picture first, never the photo.
- Ready for the next shot: under 150 ms. 20 shots in a row lose none.
- 12 megapixels developed: under 1.0 s. 48: under 3.5 s. In the background, never in the way.
- Another camera on the live picture: under 100 ms. The shelf scrolls without a dropped frame.
- Stealing a look: under 0.5 s.
- Film with a look at 4K: 30 per second without a lost frame on an iPhone 16 Pro.
- Memory: under 400 MB while shooting, under 700 MB while developing 48 megapixels.
- The app: under 120 MB.
