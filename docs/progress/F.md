# Progress of F, the ground

What each task of this group left behind: commit, tests, numbers, and what the next person must know.

## F1 the project

- Flutter project for five systems, bundle `io.github.qap1.yfcm`. `packages/yf_kit` is the copy of yfdm with the brand `YfBrand.yfcm` added and stamped, nothing else changed: its 37 tests pass.
- Versions, checked on 30 December 2026: Flutter 3.50.4, Dart 3.14.4, Rust 1.100, flutter_riverpod 3.5.0, go_router 18.2.1, wgpu 31.0.1, flutter_rust_bridge 2.13.0.
- `tool/icons.py` draws every icon from `assets/icon/icon.svg`. `tool/check_imports.dart` proves who may import whom, and that nothing prints, talks to the network, brings a colour of its own or speaks of money.
- `.github/workflows/test.yml` runs every check on Linux.
- The kit imports `package:material_ui/material_ui.dart`, not `package:flutter/material.dart`. So does the app.

## F2 the core

- `rust/core`: cameras, recipes with a version, colour tables, `.cube` in and out, stealing. 17 tests.
- `reference/golden.py` writes the numbers of the Python reference to `rust/core/tests/golden`. All 88 cameras are within 0.002 of them on 54 colours, stolen looks within 0.004.
- A recipe keeps the numbers of its camera, so an old shot does not change when a camera does. What a newer yfcm wrote is kept.
- Not here yet: grain, glow and dark edges of a stolen look. They are measured with the engine at hand, in N4.

## F3 the engine

- `rust/engine`: `Gpu` (the card, pipelines, grain), `Source` (light), `Look` (a camera ready to use), `Shot` (size, part, dice), `Engine` (draws). One shader file, `src/yfcm.wgsl`, in the order of `docs/engine.md`.
- `Engine::paint` draws a live frame into a texture. `Engine::develop` makes a photo in bands of 3 million pixels, so a large one needs little memory; `develop_deep` has more than 8 bits, `develop_bands` hands out rows for an encoder.
- A camera with few pixels works at the size of its sensor from the first step, so it is also the quickest one live.
- `tests/reference.rs`: all 88 cameras on three scenes, without what is thrown like dice, against `reference/engine.py`. Mean difference 0.0020, farthest 0.0134 (pocket 4 by day, dots of its pattern). The limit is 0.015. It runs `reference/render.py` once and keeps the pictures in `rust/target/reference`; `YFCM_PYTHON` names another Python.
- `tests/steps.rs`: no seams between bands, small and large look the same, an old photo without a look comes out as it went in, turning and cutting, grain as strong as in the reference and fixed by its seed, more than 8 bits, wrong sizes are errors.
- All 88 were looked at on two sheets, day and night: `cargo run --example sheet -p yfcm-engine -- day out.ppm`.
- Where it differs from the reference on purpose: the reference reads a sensor half a pixel beside its middle, the engine does not. Lines of a tape and spots of colour grain grow with the picture, in the reference they had a fixed size in pixels.
- Speed says nothing yet: the machine here draws in software.

## F4 capture and the fake camera

- `lib/core/capture/capture.dart` is the one interface: lenses, open, set, take, close, and a stream of states. `fake.dart` is the camera for machines without one, with `YFCM_FAKE=1`. It plays the scenes of `test/scenes` as a finished 8 bit feed with noise in the dark, as a phone would, and writes real JPEG originals.
- `rust/bridge` is what Dart sees (`src/api`, made ready by `flutter_rust_bridge_codegen generate --no-dart-fix`, version 2.13.0) and what the camera code of each system calls (`src/native.rs`, declared in `native/yfcm.h`).
- `native/` is a plugin with one folder for each system. It also builds the Rust library with cargokit. On Linux the live picture reaches Flutter as pixels.
- `lib/core/live.dart` opens a live picture and shows it.
- `tool/try.sh OUT.png` runs the app without a screen and takes a picture. Seen: the live picture with marigold on it, moving.
- `test/core/engine_test.dart` goes the whole way from Dart to the engine: live frames, a photo, developing, a photo of the disk. Build the library first: `cargo build --manifest-path rust/Cargo.toml -p rust_lib_yfcm`.
- JPEG files are read by zune-jpeg and written by jpeg-encoder, PNG by png. The data of a photo (EXIF) is read and written by `rust/core/src/exif.rs`.
