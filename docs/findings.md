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
## Glass, flashes, dates and frames

- There is no depth yet. So the light of a flash falls off from the middle to the corners, and ovals and bubbles grow by place and brightness. With depth both can become true later.
- The flash of a camera shows on a photo when the lamp is on or always on, or when a person chose a flash look. With "auto" nobody knows before the shot whether it fires, so then it does not.
- A polariser cannot be added afterwards. `polar` deepens blue skies and calms pale glare, and brings back nothing that the glare has covered.
- The finder shows the picture and not the paper, or it would become tiny. While the editor of frames is open, the whole paper is shown.
- Lens, light and time in a line are known only when the photo is made, so the finder shows the words without them.
- A pair, a contact sheet and a grid of four repeat the one picture until `others` names more. Booth and roll can fill that.
- Handwriting is Caveat and the text of a recorder is Share Tech Mono, both under the OFL. Neither has Devanagari. Letters that they lack are left out in typed words. Writing with a finger works in every script.
- When passes follow the last step of the engine, its dither is turned off. With it, colours of a small palette flipped to their neighbour.
- One shader with eighteen places that read the light took 11 seconds to compile on a software card. With one loop over a list it takes 0.4.
- Own frames and cut-outs come in as PNG through `file_selector` (BSD). yfcm does not cut a person out of a photo by itself yet, so frame-8 takes a PNG that is cut out already.

## Computers

- Linux: V4L2 is spoken directly, so no GStreamer or PipeWire has to be there. A camera that only PipeWire knows, like one in a sandboxed package, is not found.
- A photo with a webcam is the frame of the press in the size of the live picture. Only when the camera has pictures that are at least 1.4 times as large does it change its format for the shot, because that takes half a second.
- The sizes that webcams promise are often not kept. `yfcm_best_format` wants 24 frames in a second first and size second, and takes JPEG over raw frames where the cable is too slow for them.
- DNG is read by our own code in `rust/engine/src/files/raw.rs`: plain and lossless JPEG data, tiles and strips, Bayer patterns. Other RAW files give their built-in picture on Linux. RAW decoders with a free licence that suits (MIT, Apache) and more cameras were not found; the known ones are LGPL or GPL. Windows and macOS decode RAW themselves.
- HEIF, WebP and TIFF on Linux go through gdk-pixbuf, which asks for loaders of the system. Where one is missing, yfcm says that it does not know the file.
- The command `yfcm` is the app itself on Linux: it reads the words before GTK is touched, so it works without a screen. Windows cannot do both in one program, so `yfcm.com` stands beside `yfcm.exe`, and a console finds it first. On a Mac the app lives in the sandbox and may not read files that are only named, so a small helper, `yfcm.app/Contents/Helpers/yfcm`, loads the same library outside of it.
- A part of the screen (desk-5) is cut out by the system itself: through the desktop portal on Linux, where there is one, and with the snipping tool on Windows. A sandboxed Mac app may not start one, so the button is not there on a Mac. A picture that the person cut out themselves can be dropped.
- A backup is a ZIP without compression, because photos do not get smaller. Any program opens it, a stopped one goes on where it was, and every file is read back and compared by its sum. Bringing back adds what is missing and never replaces or deletes. The settings of before are kept beside.
- A Mac gives an app no hand on the light of a camera, so there is no slider for it. The engine makes the zoom on all three systems.
- appimagetool has no fixed version. `linux/pack.sh` writes its sum into the log. When somebody has checked one, it can be compared there.
- The mac files are signed for one machine only ("ad hoc"), as there is no paid account. The first start needs a right click and "Open", or the button in the settings under Privacy and Security.
- GitHub took macos-14 away in the autumn of 2026. On macos-15 with Apple silicon and with Intel the iPhone app was built with Xcode 26.3, both on 30 December 2026.
- Flutter builds a Mac app for both kinds of processor on either machine. It warns that this ends with a later version.
- ubuntu-22.04 stays the build machine for Linux, because files made there run on older systems. It goes in April 2027. Its clang 14 takes C++14 where the newer one takes 17, and the build stops at each warning.
