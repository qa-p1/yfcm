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
## The shelf and the body view

- On OpenGL a gradient that covers more than about 250 px breaks off: its numbers do not fit into the half floats of the shader (seen with Flutter 3.50 on Linux, software card). Bodies are drawn in units of their own and are safe. A large light is drawn 32 units wide and made large by the canvas, see `_Lit` in `lib/shelf/sample_view.dart`.
- A colour filter on a picture and an opacity around it do not go together on the same card, so an instant photo comes out of the camera without fading.
- When a mouse moves, a parent that waits for a horizontal pull loses against a child that waits for any pull. So the live picture tells the body view of a swipe.
- Samples come from pictures of Poly Haven as they are in the repository of three.js, some with a second picture inside that says how bright each place really was. So lamps and the sun keep their light. Food and an animal are from scikit-image. All are CC0.
- A sample uses the settings of its camera and nothing that was chosen for the next shot, or a frame would lie around every camera on the shelf.
- Two cameras are mixed by their numbers and not by laying two pictures over each other, which doubles edges and costs twice the time.
- A roll that was begun is developed when a photo is taken on a roll of another size. Going through the choices alone develops nothing. A full roll is taken apart at once, or deleting one of its photos would hide the others again.
- Waiting hides only the showing. The original and the picture for the screen are on the disk at once, and only the copy for the photos of the system is made when the wait is over.
- A version of a camera gets an id that never comes back after it is removed, because photos name it.
- Rows of a camera button have more favourites than fit under a thumb, so at the edge of the page the row goes on by itself.
## Editing, looks from photos and import

- Photos of the phone are copied into yfcm when they are chosen, not only shown (roll-2 says without copying). A photo of the library can be changed or deleted by others at any time, and on Android the right to read it ends. With the copy an edit can be opened again years later. The picker of the system needs no permission at all, and this is why no question comes.
- Haze is taken away only as far as the darkest colour of a place allows. The usual way drew a black rim around trees against a night sky. At full strength a faint light rim stays above such trees.
- Highlights and shadows follow a guide made from the picture and not a plain blur, because a blur always drew light around roofs. It costs five small passes, and only when one of these sliders is used.
- The guide is made of the whole negative on each drawing, also for a cut or a band. It is 512 px, so this costs nearly nothing, and seams cannot come up.
- HEIF is written by the system on iPhone and Mac only. HEIF needs HEVC, whose free encoders are GPL, and Android has no writer that takes 10 bits and an own profile without another package. The button is not there on the others.
- A person is found by the system on iPhone and Mac only. On Android it would need a package with a model of its own, which was not worth its size here. The sky is found by yfcm on every system, by looking for an even bright area that touches the upper edge.
- The lamp for a face needs a picture of depth. Only portrait photos of an iPhone bring one along, so the tool is hidden for all other photos. Own shots of yfcm carry none yet.
- A camera with a colour table goes on as `.cube`. The smallest useful table has 15 kB, a QR code holds under 3.
- The sign of our links is `yfcm:look/`, not `yfcm://look/`: the same in both systems, and two letters fewer in a code. Both are read.
- The look of an album is a switch in the sheet of albums. yfcm never offers it by itself.
- Coloured slider lines jump on the software graphics of the build machine. The same drawing with a real card was not seen.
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
## Controls by hand

- An iPhone lets an app hold ISO and time only together, and only with one lens and not with the camera that joins them. So a wheel changes to the single lens, and when only one of the two is held, yfcm follows the light with the other. Android 16 has such a priority of its own on some phones, and there the phone does it.
- Android says how bright a picture should be only while it finds the light itself. By hand yfcm measures the frames on its own and holds on to what the phone found last.
- A long exposure is used for the photo only. The live picture of an Android phone shows at most a fifth of a second with more ISO, or it would stand still.
- Kelvin on Android needs what the maker measured of the sensor (its colour tables). Phones without them have no wheel for white, unless Android 16 takes kelvin directly.
- Before iOS 26 an iPhone measures light at a point, not in an area. "Centre" and "Spot" are shown only where areas are possible. A tap measures at its place on all of them.
- No sure way was found to get a HEIF with 10 bits from the camera of an iPhone itself. It is made from the RAW by the system. When yfcm develops it, the system hands it over with 8 bits. Android has no writer for it, so it is not offered there.
- Night: an iPhone joins several pictures by itself when quality is asked for. Apps do not get the long night mode of its own camera. Android joins nothing for an app, so yfcm takes six and joins them.
- The size of 24 megapixels of newer iPhones comes minutes later and only through the photos of the system. It is left out.
- The sharpest sensors of Android phones (50 megapixels and more) are often closed to apps, or open only in another mode that CameraX does not know. The sizes that are offered are the ones that the phone promises.
- An iPhone takes only a few pictures of a bracket with one press, so 5 and 7 come in parts right after one another.
- Macs give an app no numbers for any camera, not even for an iPhone that serves as one. There are no wheels on a Mac.
- Webcams on Linux and Windows have time, focus and kelvin where the camera has them. Their gain is no ISO and has no unit, so it is not shown. While a webcam finds a number itself, many go on to say the last one that was set, so yfcm writes "Auto" instead. On Windows time goes in whole steps.
- Volume keys on iPhones before iOS 17.2 stay with the sound: the only way around it is a trick with a hidden slider of the system, which was left out.
- The button of a wired headset reaches an Android app. That of a Bluetooth headset goes to the app that played music last, so remotes that act as a keyboard or as volume keys are the ones that work.
- The lens for close things comes by itself on iPhones by the system. On Android yfcm changes to the wide lens when the usual one stands as near as it can and finds nothing sharp.
