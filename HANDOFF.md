# Handoff

For whoever goes on with yfcm, also from nothing: what is ready, what is open, and how to get a machine that can build it.

## Where it stands

All parts are written and joined. `docs/features.md` has a tick for what was seen working. What has none needs a real device, and `docs/device-tests.md` has the steps. `docs/progress/` says what each part left behind, `docs/findings.md` where the outside world was different from the plan.

Languages: every text passes `YfText`, `YfWords.of` or `.t`. `dart run tool/words.dart keys` writes the keys, `check hi` says what a language lacks. A file in `assets/words` is enough to offer a language.

`test/whole_test.dart` opens every page at six sizes. `tool/try.sh` uses the app with a camera made of scenes.

## A machine that can build it

1. Flutter 3.50.4 and Rust 1.100 or newer.
2. On Linux: `clang cmake ninja-build pkg-config libgtk-3-dev mesa-vulkan-drivers xvfb xdotool imagemagick`, and Python with numpy, scipy and pillow for the reference (`YFCM_PYTHON` names it).
3. `cargo build --manifest-path rust/Cargo.toml -p rust_lib_yfcm`, then `flutter pub get`, then `tool/check.sh`.
4. After a change in `rust/bridge/src/api`: `flutter_rust_bridge_codegen generate --no-dart-fix` (version 2.13.0), then `dart format lib` and `cargo fmt --all`.
5. `flutter build linux --debug` and `YFCM_SCENES=$PWD/test/scenes tool/try.sh OUT.png` show the app with the fake camera.

## Builds for phones

GitHub Actions, `build`, with `only` set to `phones`: the IPA and the APK are files of that run. Swift and Kotlin are only compiled there. With `only` all and `release` on, the run makes or renews the draft of the version in `pubspec.yaml`, with the text of `docs/notes`.
