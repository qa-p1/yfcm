# Findings

What outside things turned out to be like while yfcm was built, and what was chosen because of it. Newest at the end of each part.

## Pictures

- Poly Haven (CC0) could not be reached from the machine where yfcm was started. Some of its round pictures are in the three.js repository, `examples/textures/equirectangular`. The three test scenes are cut out of those by `reference/scenes.py`.

## Android

- The Android SDK cannot be fetched where this was written, so the Kotlin was only checked by the Kotlin compiler against stand-ins: Flutter's own `flutter.jar`, CameraX and ExifInterface made out of the published API files of AndroidX, and the classes of Android written down by hand from memory. That finds wrong types and misspelled names of CameraX. It does not prove a name of Android itself, and nothing of it has run.
- CameraX 1.7.0 (18 November 2026) is the newest stable one. Its new `Camera2Interop` needs no opt-in: requests for the feed are set on `SessionConfig`, and changes on `CameraControl` add up instead of replacing each other.
- CameraX, not plain Camera2, because it knows the faults of many phones: flash that comes late, sessions that must be made anew, cameras taken by other apps. The lenses themselves are read with Camera2, which needs no permission and is quicker.
- Up to CameraX 1.7, some phones mix up blue and red in the feed when they keep the last pictures for a photo without delay (fixed in 1.8). `CameraSession.WRONG_COLOURS` leaves that off for them. When CameraX goes up, this list can go. Also only 1.8 fixes that the second RAW photo in a row carries the exposure data of the first. The JPEG beside it is right.
- CameraX writes JPEG and RAW, but no HEIF. So the original on Android is a JPEG.
- A picture that is taken from a Vulkan surface and then not shown never comes back in wgpu 31. So `Live::is_due` is asked first, and a picture is shown even after an error.
- The backup of Android in the cloud holds 25 MB, and saves nothing at all when there is more. So settings go into it, and the shots go along only from phone to phone.
- Android decodes RAW files into a finished picture, not into linear light as an iPhone does. So a curve of the feed cannot be measured on Android yet. That needs a RAW decoder of our own in Rust.
## Bodies

- A back is not the real back of a camera turned by 90 degrees, because then the screen would be small and the buttons out of reach. It is the same camera thought anew for one hand and a phone that stands: the picture above, the parts that work below.
- A drawn key that does nothing would be a dead button, so a back shows only parts that work. Letters of the keyboard phone are printed on one mat, not on keys.
- Phones lie on the shelf twice, with their back and their face, because the face is what one knows them by and the back has the camera.
- A picture made with `toImage` waits for the graphics thread. One after the other, a shelf filled at the pace of the frames; six at a time are quick, also with the live picture behind.
