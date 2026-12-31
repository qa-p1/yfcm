# The plan

The tasks of yfcm in the order they are done, one box for each. What a finished task left behind is in [progress](progress/).

A tick means: written, tested and seen on a computer. What only a phone can show is in [the device tests](device-tests.md), and the tasks without a tick wait for that.

Each task ends with its tests, all checks, a commit and a push. **At every checkpoint** run the iOS and Android builds on GitHub Actions, open the app in the simulator with the fake camera, walk through it, and leave the IPA and APK as files of that run. Send the person one line with the link and what to try, and go on without waiting. If they answer, their word comes first.

## F: the ground

- [x] **F1** Repository, documents, kit, brand, icon, five empty projects, import check, CI for tests.
- [x] **F2** `rust/core`: read the cameras, recipes with version, colour tables, `.cube` in and out, stealing. Tests against the reference.
- [x] **F3** `rust/engine`: all steps on test pictures without a screen. The test over 88 cameras. Look at every picture yourself, in one large sheet by day and by night.
- [x] **F4** The capture interface and the fake camera. Live picture in Flutter on Linux.

## E: a real camera on the phone

- [ ] **E1** iPhone: feed, engine, texture, one camera, shutter, saved photo. Answer the question about Log and RAW from section 6. Measure frames, heat and memory with the hidden page. If `wgpu` cannot hold the numbers on iOS, write the same steps in Metal behind the same interface, with the same tests.
- [x] **E2** The camera page as in section 4, with lenses, focus, light, zoom dial, timer, flash, turning, buttons of the phone.
- [x] **E3** Safe saving, the roll, one photo, share.
- [ ] **Checkpoint 1: it can replace the camera app for a day.**

## S: the shelf

- [x] **S1** `BodyPainter` with parts and materials.
- [x] **S2** All 88 bodies, front and back.
- [x] **S3** Shelf, camera pages, favourites, samples.
- [x] **S4** Dates, frames, lenses, flashes and light leaks.
- [x] **S5** Body view.
- [ ] **Checkpoint 2: everything the vintage apps sell for photos.**

## N: the negative

- [x] **N1** Developing again with any camera.
- [x] **N2** All edit tools.
- [x] **N3** Copy to many, batches, import from the photos.
- [x] **N4** Steal, own cameras, share by file and QR.
- [ ] **Checkpoint 3.**

## V: film

- [x] **V1** Film with a look, sound, steadiness.
- [x] **V2** The eleven video cameras with their sounds and faults.
- [ ] **V3** Pro film: log, tables, meters, formats.
- [x] **V4** Slow, time lapse, stop motion, cutting.
- [ ] **Checkpoint 4.**

## X: more ways to shoot

- [x] **X1** Long exposure, night, stars, light trails.
- [x] **X2** Double exposure, wiggle, four in one, wide.
- [x] **X3** Booth, collage, moving pictures.
- [x] **X4** Portrait and blur shapes.
- [x] **X5** Pro controls and scopes.
- [ ] **Checkpoint 5.**

## A: Android

- [ ] **A1** The same on Android phones, with the list of what differs.

## D: computers

- [x] **D1** Layout, keys, webcam, files, batches.
- [ ] **Checkpoint 6.**

## Z: system

- [ ] **Z1** Lock Screen camera, Control Center, widgets, shortcuts, watch, private album, backup, languages.

## R: the release

- [x] **R1** Every page at 320 px, large text, landscape, screen reader, reduced motion, no permission, full disk.
- [ ] **R2** Every number in section 9, written down.
- [x] **R3** Go through section 7 from the first to the last number in the running app, and take back each tick that is not true.
- [x] **R4** Look for faults as if somebody else wrote it: crashes, lost shots, wrong colours, dead buttons. Fix them all.
- [x] **R5** README with real pictures, notices, changelog, `docs/device-tests.md`.
- [ ] **R6** The draft `v1.0.0` with all files from one green run and `SHA256SUMS.txt`.

## Which task builds which features

shoot in E2 and X, roll in E3, Z and N3, cam in S and N1, film, lens and frame in S4, edit and steal in N, video and cut in V, pro, long, multi, booth and port in X, share in E3 and Z, sys and fun in Z, desk in D. When a group ends, all its boxes are ticked or the reason stands in `docs/findings.md`.

## Keep the build machines cheap

Tests on Linux for each push. iOS and macOS only at checkpoints and for the release, or when their own code changed. Cache Rust, Gradle, pods and Flutter. A newer push stops the older run. Text changes start nothing.

## The files

`yfcm-<version>-ios-unsigned.ipa`, `yfcm-<version>-android-arm64.apk` and the other two kinds, `yfcm-<version>-macos.dmg`, `yfcm-<version>-windows-x64.zip` and installer, `yfcm-<version>-linux-x64.deb` and `.AppImage`. The bundle is `io.github.qap1.yfcm`.

## Numbers

Measured on a shared machine of 4 cores without a graphics card, so all of these are upper bounds. No phone has measured anything yet.

- 12 megapixels developed from file to file, with the start of the program: 1.5 to 2.3 s, 466 MB.
- 48 megapixels: 4.0 s, 739 MB. The goals of 3.5 s and 700 MB are for a phone with a graphics card.
- A look from one photo: 0.13 to 0.31 s.
- The program for Linux, unpacked: 54 MB.
