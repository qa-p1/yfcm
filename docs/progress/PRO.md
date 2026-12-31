# Controls by hand (PRO)

What this part left behind, for whoever goes on: light, focus and white by hand, scopes, two points, rows, photos by the clock, sets, the data of a photo, and the buttons of phones.

## Where things are

- `lib/core/capture/pro.dart` has the words between Dart and the cameras: `ProCan` (what a lens can do), `ProAsk` (what a person set), `ProNow` (where it stands), `ProCapture` (rows, grey card, keys, the camera button). What is null in `ProCan` is not shown.
- `lib/core/pro/`: `by_hand` (what is held; it ends with the app), `presets` (sets with a name), `rows` (bracket, focus row, night), `interval`, `steady`, `scope`.
- `lib/camera/pro/`: wheels, scopes and stripes, points, the tools of the group "By hand", `buttons.dart`. The modes `bracket` and `interval` are in `lib/camera/modes/pro_modes.dart`.
- `lib/core/noted.dart` and `lib/roll/data_page.dart`: the data of a photo. What a person wrote is the part `data` of the recipe (`rust/core/src/parts/noted.rs`) and goes into the finished file. The original keeps its own.
- `rust/engine/src/scope.rs` and `scope.wgsl` count on the graphics card. `rust/engine/src/join/bracket.rs` and `focus.rs` join rows.
- iPhone: `ProControls.swift` (light, focus, white, what a lens can do, settings of a photo), `PhotoRow.swift`, `CameraButton.swift` (sliders of the camera button), `DeepPhoto.swift` (HEIF with 10 bits), `Sway.swift`. The hooks are in `CameraSession`.
- Android: `ProControls.kt` (`Hands` is what a camera can do), `PhotoRow.kt` with `Sway`, and `White.kt`, `Exposure.kt` that only compute and are tested.
- Webcams: `native/hands.h`, `native/linux/hands.cc`, `native/windows/hands.cpp`.

## Seen working with the fake camera on Linux

Wheels, histogram, colours, waveform, false colour, stripes, golden grid, level, focus and light apart, loupe, bracket of light, focus row, night of six pictures, photos by the clock with the dark screen, the bar that a person fills, details and the data page. At 390x844, 320x568 and 1280x800.

The wheels for time, focus and white also with a webcam that is not there (`tool/fakecam.c`, `FAKECAM_SAYS=1` prints each control that is set).

## Numbers

- Six pictures of a night keep about a quarter of the noise of one in a smooth sky (22.3 to 5.9 in the test).
- The free one of ISO and time is followed about 14 times a second on both phones.

## What was checked how

- Kotlin was compiled here against the real classes of Android 16 (from Maven Central) and against stubs of CameraX made from its published API files. 23 tests ran. Nothing of it ran on a phone.
- Swift was compared line by line with the headers and the Swift interface of iOS 26.1. It was not compiled.
- The Windows files passed a syntax check with a cross compiler. They were not run.

## Good to know

- A row that a camera takes in one go cannot be stopped, so `ModeRun.ends` is false and the shutter shows no square.
- RAW, natural and 10 bits always use one lens. Natural and RAW alone keep only the DNG, and the photo is developed from it.
- With ISO or time held, Android opens the camera anew once, because photos kept from before the press would have another light.
