# Handoff

For whoever goes on with yfcm, also from nothing: what is ready, what is open, and how to get a machine that can build it.

## Where it stands

`docs/plan.md` has a tick for each task that is done, `docs/progress/` says what each one left behind, `docs/findings.md` says where the outside world was different from the plan. `docs/device-tests.md` lists what only a real device can prove. The next task is the first one without a tick.

## A machine that can build it

1. Flutter 3.50.4 and Rust 1.100 or newer.
2. On Linux: `clang cmake ninja-build pkg-config libgtk-3-dev mesa-vulkan-drivers xvfb xdotool imagemagick`, and Python with numpy, scipy and pillow for the reference (`YFCM_PYTHON` names it).
3. `cargo build --manifest-path rust/Cargo.toml -p rust_lib_yfcm`, then `flutter pub get`, then `tool/check.sh`.
4. After a change in `rust/bridge/src/api`: `flutter_rust_bridge_codegen generate --no-dart-fix` (version 2.13.0), then `dart format lib` and `cargo fmt --all`.
5. `flutter build linux --debug` and `YFCM_SCENES=$PWD/test/scenes tool/try.sh OUT.png` show the app with the fake camera.

## Builds for phones

GitHub Actions, `build`, with `only` set to `phones`: the IPA and the APK are files of that run. Swift and Kotlin are only compiled there.
