# Progress of A, Android

What each task of this group left behind: commit, tests, numbers, and what the next person must know.

## A1 the camera, first build

Nothing of this has run on a phone yet. The steps for that are in `docs/device-tests.md`.

**Where things are.** Kotlin is in `native/android/src/main/kotlin/io/github/qap1/yfcm_native`:

- `YfcmNativePlugin` is the door to Dart, with the same words as on iOS, and asks for permissions.
- `CameraSession` runs CameraX on the main thread. `Shot` is one press of the shutter until its files are whole.
- `Cameras` asks the phone about its lenses. `Lenses.kt` and `Turns.kt` only compute, and are tested.
- `LiveTexture` takes a surface from Flutter and gives it to Rust. `Native` has the calls into Rust, `Opener` is what Rust calls.
- `Files.kt` has the photos of the phone and the sheet for sharing, `Motion.kt` the level and how the phone is held, `Keys` the volume keys, which `MainActivity` hands over.

In Rust: `rust/bridge/src/native.rs`, part `android`, has the calls, `screen.rs` draws into the surface, `planes.rs` puts the colour planes into the order of the engine.

**How a frame goes.** One thread, `yfcm.paint`, takes the newest frame, brings its colours into order and draws it. While it is busy CameraX keeps only the newest one. The feed is 1440 by 1080, the largest that every phone can do together with the largest photo.

**How a photo goes.** Up to 17 megapixels, four to three. Where the phone keeps its last pictures, the photo shows the moment of the press. Files get the name `.part`, go onto the disk, then get their right name. Closing the camera and changing the lens wait until all photos on their way are there.

**What differs from the iPhone**

- The original is a JPEG with the turn written into its data, not a HEIC. The engine turns it.
- The phone decides whether several photos are joined in the dark. `dark` only says that it is dark.
- Natural takes RAW as DNG with the usual lens, or with a lens that is a camera of its own. For a lens behind a joined camera there is only a JPEG, because nobody says which lens a RAW came from.
- The curve of the feed is not measured. A DNG is opened as linear light by our own reader.
- A tapped place is let go when the phone turns away by about 25 degrees, or when the phone itself says that the scene changed.
- A camera that is asked for and refused is asked for once in each start of the app. After that the way goes over the settings.
- While the camera is open the volume keys belong to the shutter, also when another page lies over the camera.
- The release has no ACCESS_NETWORK_STATE, even when a library asks for it. INTERNET is there for the channel between two devices, see `docs/findings.md`.
- The volume keys belong to the shutter while the camera page is in front, and to the sound on all other pages.
- The release has neither INTERNET nor ACCESS_NETWORK_STATE, even when a library asks for them.

**Tests.** 13 in Kotlin (`native/android/src/test`), 5 in Rust for the colour planes. After an APK was built, `cd android && ./gradlew :yfcm_native:testReleaseUnitTest` runs those in Kotlin.
