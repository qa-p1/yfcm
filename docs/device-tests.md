# Tests on a device

What only a person with a real phone or computer can try, with the exact steps. Nothing here was tried yet.

## Android: the camera (A1)

On a phone with Android 8 or newer. Best on two: a good one with several lenses and a cheap one. `adb logcat -s yfcm` shows what the camera code says when something fails.

**Opening**

1. Install the APK anew and open it. The question for the camera comes at once, and no other question. Allow it: the picture is there, upright, not stretched, colours right (red is red, blue is blue), nothing mirrored with the back camera.
2. Close the app and open it again. Count from the tap to the picture: under 1.5 seconds.
3. `adb shell dumpsys package io.github.qap1.yfcm | grep permission` lists CAMERA, RECORD_AUDIO and INTERNET, which Android asks for the way to another device in the same room, and no ACCESS_NETWORK_STATE.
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
## The editor, import and looks from photos (N1 to N4)

On an iPhone, a Mac and an Android phone, unless a step names one.

**Editor**

1. Take a photo, open it in the roll, tap the pencil. Move Highlights, Shadows and Clarity from end to end: the picture follows without a jump, and nothing light grows around roofs or hair.
2. Open a portrait of a person from near. Detail, Skin at full: pores stay, eyes and mouth stay as they are.
3. Zoom to the pixels, then hold to compare. Both pictures stand in the same place.
4. Close the app from the list of apps in the middle of an edit. Open the photo again: every step is in the history and can be taken back.
5. iPhone and Mac: Places, Add person on a photo with a person. The person is marked, hair may be soft. Then Background. On a photo without a person a sentence says that none was found.
6. iPhone: bring in a portrait photo of the camera app. Lamp is among the tools. Move it over the face. On a photo without depth the tool is not there.

**Import**

1. Photos, plus, Photo library. No question for a permission comes. Choose 30 photos at once, among them a RAW, a portrait and one that is only in the cloud. All arrive, or a sentence names those that did not.
2. Copy a photo in another app, then plus, Clipboard. On iOS the system may ask once.
3. In the files app hold a photo, a DNG, a `.cube` and a `.yfcm`, choose Open in or Share, then yfcm. Try it with yfcm closed and with yfcm open. For photos it asks whether to bring them into the roll or steal the look. The others are among your own cameras, and a sentence says so.
4. Look at the photo library afterwards: nothing in it has changed.
5. Android: do step 3 from two different file managers, with one photo and with several.

**Export**

1. iPhone and Mac: export as HEIF. The file opens in the photos app with the right colours, time and lens. On Android HEIF is not offered.
2. Export with "Colours for wide screens" and without. A red flower looks stronger with it on a good screen, and never dull.
3. Turn the place off, export, and look at the data of the file in another app: no place.
4. TIFF and PNG open in a program on a computer.

**Looks**

1. Steal a look from a photo, keep it, and photograph with it. The live picture and the photo look alike.
2. Show its code on one phone, scan it with another. Then print the code 4 cm wide and scan that.
3. Send the link through a messenger as text, copy the whole message, and paste it on the page of own cameras. Then write `yfcm:look/` and the rest into the notes app and tap it, if the system makes a link of it.
4. Switch "Remember its camera" on for an album, choose a camera, open another album, change the camera, go back: the first camera is there again.

**Windows and Linux**

1. Linux with X11 and with Wayland: copy a picture in a browser, then plus, Clipboard.
2. Double click a `.yfcm` file once the installer knows the ending.

## Modes (X2)

On a phone with two lenses at the back, and once with only one.

1. Pull the strip under the shutter, then swipe over the picture. Every mode can be reached, and the names stand still when one lets go. Choose a camera with a half frame, then one with a wiggle, then marigold: the mode comes and goes with it.
2. Double: take a person against the sky, then leaves. The first is seen through while taking the second and lies in the same place on the photo. Change the mix after the first. Then start from an old photo.
3. Wiggle: stand 1 m from a person, tap the face, press and move the phone 10 cm to the right in a second. The face stands still and the background swings. Hold it badly on purpose: it must say so or leave a view out, never jump.
4. Wide: 180 degrees of a street with straight house edges, by day and in the evening. Look at the joints at full size. Then a tower upwards. Then with a person who walks through. Pull too fast: it says so.
5. Four in one in 1 and in 10 seconds, nine in one, half frame lying and upright, clone with three places from a stand.
6. Slit and line for 5 seconds each, holding still, then with a passing tram. Look at the time of a frame: under 16 ms on an iPhone 16 Pro.
7. Open each of them in the roll, choose another camera and go back. The originals are all there.

## Booth and pages (X3)

1. Booth with the front camera: the countdown is seen from 2 m, the light of the screen is even, four photos are not mirrored in another way than single photos are. Each of the three sizes, and once as a GIF.
2. Lock it for a party with a number. Turn the phone, press volume, swipe from all edges, close the app and open it again: only the booth is there. Leave it for 30 minutes: the screen stays on, and the phone does not get too hot. Android: allow pinning. iPhone: turn on Guided Access as the page says.
3. Collage with nine photos of 48 megapixels: pull and zoom each, change the layout, keep it. Note the time until it is sharp and the memory.
4. Contact sheet of 36 photos. Draw with a finger and with a pencil for tablets. The line must follow without a gap.
5. Send a GIF to three messengers and look whether it moves there.

## Paper (X3)

Needs a printer with paper of 10 by 15 cm. `PaperDoor.swift` and `PaperDoor.kt` have never run.

1. Print one photo without a border from an iPhone, an iPad and an Android phone. The window of the system must offer 10 by 15 and show the photo whole. On the iPad the window opens and can be closed again.
2. Print two strips of the booth on one paper. Measure: each is 5 cm wide, and the cut is in the middle. Then passport photos of 35 by 45 mm: each measures 35 by 45, give or take half a millimetre.
3. Cancel the window: no message about an error, and the page is as before.
4. Computers: the button opens the PDF. Print it at 100 percent and measure again.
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

## The roll (ROLL)

`Library`, `PrivateDoor`, `Sight`, `PlaceDoor` and `Friends`, in Swift and in Kotlin, and `roll_doors.cpp` have never run on a device.

**Photos of the phone.** On an iPhone and on phones with Android 10, 13 and 14 or newer.

1. Open the roll, Phone. The question comes only there. Choose "some photos": they stand there, and a button chooses more. Change it to all in the settings of the system and come back: all are there without a new start.
2. With more than ten thousand photos: the page is there in a second, and the grid scrolls without a pause. Films have a sign.
3. Take a photo with the camera of the system, come back: it is at the top.
4. Tap one, then edit. Only now a copy stands in the roll. A photo that lies only in the cloud takes a moment.
5. Say no: one sentence and a button to the settings. No question comes by itself again.

**Private album.**

1. Make one, put three photos in. The system asks once whether their finished copies may be deleted. They are gone from its photos. On an iPhone look into Recently Deleted: yfcm has said so.
2. Turn on the face or the finger. Lock, open with it. Hold the phone away: the code still opens. Add another finger in the settings of the phone: only the code works, and the switch can be turned on again.
3. While it is open, look at the list of open apps: a curtain on the iPhone, an empty page on Android. Go away for a moment and come back: it is locked.
4. Android and Windows: a screenshot shows nothing. iPhone: record the screen, the album is covered.
5. A Mac with Touch ID and the app from the dmg: the switch is either not there, or it works.

**Places.** Turn them on in Places. Take a photo outside, wait half a minute: details name the town, and the map shows it. Turn off the location of the whole phone: yfcm says it in a sentence. Turn places off: the arrow of the system in the status bar goes.

**Search on Apple.** Leave the phone on its cable for ten minutes with yfcm open, then search for "dog", "food" or "beach". On Android search for "face".

**Between devices.** Phone and computer in the same Wi-Fi. On the computer: menu, Photos from your phone, Photos come here. On the phone: choose twenty photos and a film, Share, To another device, scan the code. The iPhone asks once about the local network. All arrive with their looks, and once more sends nothing. Pull the Wi-Fi in the middle: both say so within 15 seconds, and nothing half is in the roll. Then the other way round, and between iPhone and Android.

**Share.** Story shape with a blurred photo around it into an app for stories: nothing is cut. Send one with the place and one without to yourself, and look at the data of both.

**The yf apps.** With yfgo installed: Share, Show in yfgo, on all five systems. It opens at the place. With yfvp on Android, Mac, Windows or Linux: a film opens there. With yfme: a new note holds the photo. Without them the rows are not there.

**Backup from a phone.** Collections, Backup, save one: the sheet of the system opens with the ZIP. Bring it back on a computer.
