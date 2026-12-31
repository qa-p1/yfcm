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

## The shelf, games and the body view (S3, S5)

1. Open the shelf on a phone right after installing it. The first cards show their bodies at once and their samples within a second. Scroll through all 88 quickly: no frame over 16 ms in a profile build, and the live picture above goes on. Take a photo while samples are made: it is not later than usual.
2. Hold the camera button and slide. Each click is felt, the look runs over the picture without a stop, and lifting the finger keeps it. With ten favourites, slide to the edge of the page and wait: the row goes on.
3. Compare two cameras and pull the line for ten seconds. Look at the hidden page: the time of a frame may double, and must be back to normal when comparing ends.
4. Controls, Instant, on. Choose peel, take a photo, and shake the phone as one shakes a print. Each shake is felt and the photo hurries. Walking with the phone in the hand must not count as shaking. Then put the phone on a table: it is there after 80 seconds.
5. Controls, Develop, in an hour. Take a photo, close the app, look into the photos of the phone: nothing there. Open the app after an hour: the photo is on the roll and in the photos.
6. Controls, Roll of film, 12. Take 12 photos and end the app after the sixth. The number goes on where it was, and with the twelfth all appear.
7. Controls, Same again. Choose a photo of a building and stand where it was taken. The lines fit when the place is right, also with a photo that was taken lying.
8. Body view on. Every part must be easy to hit with the thumb, and each click of a dial must be felt once. Turn the light dial and swipe on the picture: neither does the work of the other. Hold the phone lying: the body stays upright, and the photo lies.
9. The front camera with Mirror on and off: the saved photo is what the screen showed.
10. With VoiceOver or TalkBack: open the shelf, search for "night", use the first one, and take a photo in the body view.
