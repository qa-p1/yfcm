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
## Modes, booth and paper

- A page in the roll is a shot with copies of its photos. It takes more room than links would, but deleting a photo never makes a hole in a page. Shots that are themselves joined from several go onto a page as a finished picture of full quality.
- Share in the roll opens a sheet first, because one photo can now become a collage, a page, a GIF or a print. The first and largest button still sends it as it is.
- The lock of a party ends by itself after 12 hours, so nobody is locked out of their own phone by a number they forgot. It also needs no secret: it keeps guests out of the menus, not thieves out of the phone.
- On an iPhone no app may lock the phone to itself. Guided Access does it, and only a person can turn it on, so the booth says how. On Android the app can pin itself, and the system asks.
- Wiggle as a film or a live photo waits for film writing. `writeFilmProvider` in `lib/core/moving.dart` is empty until then, and so nothing of it is seen. The same goes for films on pages. Depth movement waits for depth and is not seen either.
- Somebody close by goes across a fifth of the picture when the phone moves by a hand's width. A plain comparison of squares then follows the wall behind and not the person. So the search looks at how much of a square is the same and lets the rest differ, with a larger square around it for shirts with stripes.
- A long picture shows the whole view of the lens in the finder and leaves out the shape of the camera, because the height is what is lost while pulling.
- A GIF has 256 colours. One palette for the whole film flickers less than one for each picture. It is made from all of them, with a dither that stands still.
- The usual sheet of film has six pictures in a row. On a page for an iPhone they would be as small as a fingernail, so a roll of upright photos gets upright gates and the sheet is cut to the number of its photos.
- Paper called 10 by 15 is 102 by 152 mm. The PDF has the true size, or a printer would scale it. Printers of phones may still add a margin when the paper is not set to photo paper in their own window.
- Linux and Windows get the PDF opened in the viewer for PDF, which prints it. A window for printing of our own would need GTK or a package for each.
