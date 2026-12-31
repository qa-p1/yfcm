#!/usr/bin/env bash
# Everything that must be green before a push. The same as the job `test` of GitHub, and quicker.
set -euo pipefail
cd "$(dirname "$0")/.."
cargo fmt --manifest-path rust/Cargo.toml --all --check
dart format --set-exit-if-changed lib test tool > /dev/null || { echo 'dart format lib test tool'; exit 1; }
for f in native/ios/Classes/yfcm.h native/macos/Classes/yfcm.h; do cmp native/yfcm.h "$f"; done
# The same files for both systems of Apple.
for f in Pictures RollDoors PrivateDoor Sight PlaceDoor Friends Senses FilmWriter; do
  cmp "native/ios/Classes/$f.swift" "native/macos/Classes/$f.swift"
done
# The extensions of the iPhone app stand in its project.
python3 tool/ios_targets.py --check > /dev/null || { echo "python3 tool/ios_targets.py"; exit 1; }
for f in native/ios/Classes/yfcm_film.h native/macos/Classes/yfcm_film.h; do cmp native/yfcm_film.h "$f"; done
dart run tool/check_imports.dart
flutter analyze
cargo clippy --manifest-path rust/Cargo.toml --workspace --all-targets -- -D warnings
[[ "${1:-}" == quick ]] && exit 0
cargo test --manifest-path rust/Cargo.toml --workspace
cargo build --manifest-path rust/Cargo.toml -p rust_lib_yfcm
flutter test
