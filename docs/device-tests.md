# Tests on a device

What only a person with a real phone or computer can try, with the exact steps. Nothing here was tried yet.

## Android: the camera (A1)

On a phone with Android 8 or newer. Best on two: a good one with several lenses and a cheap one. `adb logcat -s yfcm` shows what the camera code says when something fails.

**Opening**

1. Install the APK anew and open it. The question for the camera comes at once, and no other question. Allow it: the picture is there, upright, not stretched, colours right (red is red, blue is blue), nothing mirrored with the back camera.
2. Close the app and open it again. Count from the tap to the picture: under 1.5 seconds.
3. `adb shell dumpsys package io.github.qap1.yfcm | grep permission` lists CAMERA and RECORD_AUDIO, and no INTERNET.
4. Clear the data of the app, open it, refuse the camera. A sentence and a way to the settings are there, and the question does not come back by itself. Allow it in the settings and return: the picture comes.

**Picture**

1. Once there is a page of numbers (it asks `NativeCapture.facts` and `LivePicture.numbers`), open it. It names the graphics card with `Vulkan`, or `Gl` on an old phone, and must not say `pixels copied`. Write down the mean and the worst time, and the frames in a minute.
2. Change the shape of the picture and the camera a few times. No black flash longer than a blink, no stretched picture that stays.
3. Go to the home screen and back, ten times, also after five minutes and with the screen off and on. Never a black picture.
4. Open the camera of the phone, then come back over the list of apps. Then, on a tablet or in a split screen, let another app use the camera at the same time: yfcm says that the camera is taken, and the picture comes back when the other one lets go.
5. Leave it open for ten minutes. When the phone gets hot the picture gets smaller, the photos do not.

**Lenses and light**

1. The dial shows the lenses that the phone has. Zoom slowly from the widest to the farthest and back. The picture does not jump by more than the phone's own camera does.
2. Tap a corner that is dark, then one that is bright. Focus and light follow the tapped place, with the front camera too. Turn away: the mark goes.
3. Hold to lock, move the light up and down, turn to a window: the light stays.
4. Lamp on, off, change the lens, go home and come back: the lamp is as it was set.

**Photos**

1. Take one photo each held upright, turned left, turned right and upside down, with both cameras. All stand upright in yfcm and in the photos of the phone, in the album yfcm.
2. Press 20 times as quickly as you can. There are 20 shots, in order.
3. Press and go to the home screen at once. The shot is there.
4. Photograph a running clock with flash off. The time in the photo is the one of the press, give or take a tenth of a second.
5. Flash on and auto in a dark room: the photo is lit and not too bright.
6. Natural on, take three photos by day: each folder has `original.jpg` and `original.dng`, and both stand upright. The page of a photo says that there is a RAW.
7. Fill the storage until a few megabytes are left, take a photo: a plain sentence says that there is no room, and earlier shots are whole.
8. Volume up and down take photos, holding one takes only one. With the camera refused they change the volume. A wired headset button takes a photo.

**Files**

1. Share one photo and then three to a messenger. They arrive.
2. On Android 8 or 9, the first finished photo asks for the storage. Refuse it: the shot stays in yfcm and a sentence says why it is not among the photos.
3. Turn the phone slowly with the level on: it is level when the phone is, in all four ways to hold it.
## Bodies (S1, S2)

1. Open the shelf on a phone, set to "All", and pull through all 88 cards twice. The first time bodies fade in, the second time they are there at once. No frame may take longer than 16 ms (Flutter's performance overlay in a profile build).
2. Look at the camera button at arm's length: one can tell which camera is in use.
## Glass, flashes, dates and frames

1. Open the controls, then Glass. Turn on star, mist, tilt and a prism together. The live picture must stay smooth. Look at the hidden page for the time of a frame: under 16 ms on an iPhone 16 Pro, under 33 ms on a middle Android phone.
2. Move the prism, the tilt line and the date on the live picture with a finger. They must follow without a jump, also in landscape and with the front camera.
3. Turn the flash on, choose a camera with a hard flash, and photograph a person two metres away in a dark room. The light must fall off to the corners and must not look doubled with the light of the real flash. Turn down "Strength" under Flash look if it does, and note the value.
4. Frame, Your own: choose a PNG with a hole from Files on iOS and from the documents on Android. It must come back after the app was closed and opened.
5. Frame, Write: write a word with a finger on an instant frame, then take a photo. The writing on the photo must be where it was in the editor, and sharp when zoomed in.
6. With a real front lens that presses the picture together, set "Unsqueeze" to its number. A coin in the middle must be round, live and on the photo.
7. Take a 48 megapixel photo with a frame, leaks and paper. Write down how long the darkroom takes and how much memory it needs.

## Computers

**Linux, with a real webcam**

1. Open yfcm. The picture is there in under two seconds, upright, with right colours. Pull the cable: the start page comes. Put it back: the picture comes by itself.
2. Open the camera in another program first, then yfcm: it says that another program has it. Close the other one and try again.
3. Take a photo. Compare its size with the largest one that `v4l2-ctl --list-formats-ext` names.
4. On GNOME with Wayland, KDE and one of the small desktops: drop a folder from the file manager, take a part of the screen, press F11, close and open. The window is where it was, except under Wayland, which does not allow it.
5. Install the deb, right click a photo, "Open with", yfcm. While it is open do it again with another photo: no second window.
6. Start the AppImage on a system that is not Debian.

**Windows 10 and 11**

1. Run the installer without admin rights. Start yfcm. The picture of the camera is there, not upside down, with right colours. Try a second camera with W, and a virtual one.
2. Turn the camera off under Settings, Privacy. yfcm says that it is not allowed, and its button opens that page. Let another program hold the camera: yfcm says so.
3. Open a HEIC photo and a RAW file. They look like in Photos, only with the camera on it. RAW needs the RAW extension of Microsoft.
4. In a terminal: `yfcm version`, `yfcm develop photo.jpg --camera ruby --out out.jpg`, `echo %ERRORLEVEL%`. The words stand in the console and the prompt waits for the end. `yfcm photo.jpg` opens the window.
5. Drop files and folders onto the window. "Open with" while yfcm is open brings that window to the front with the photo.
6. Move and grow the window, also onto a second screen, close it, open it. Unplug that screen and open it once more.
7. Take a part of the screen. Uninstall: the shots in `%LOCALAPPDATA%\yfcm` stay.

**Mac with macOS 13 or newer, one with Apple silicon and one with Intel**

1. Open the dmg, drag yfcm to the applications, open it. Allow the camera: the picture is there and the colours are right.
2. Hold an iPhone near it. It appears among the cameras (W). Take a photo with it and look at its size.
3. Buttons and sliders all over the window take clicks, the wheel zooms, and files dropped from Finder open. The view that catches drops lies over the page, so this must be seen.
4. Save to the photos: the question comes once. Refuse it, a sentence says what to do.
5. Many photos: choose a folder to watch, close yfcm, put a photo in, open yfcm. It is developed without a question. Then choose a folder for finished photos, close and open yfcm, and develop one more into it. Without a choice they lie in Pictures, yfcm.
   Save a backup onto the desktop, stop it in the middle, choose the same file again. It goes on, and a third time says that it is checked.
6. `/Applications/yfcm.app/Contents/Helpers/yfcm develop photo.heic --camera ruby --out out.jpg`, also through a link in `/usr/local/bin`.
7. Share a photo: the list of the system opens at the lower edge. All entries of the menu work.
