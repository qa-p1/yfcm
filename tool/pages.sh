#!/usr/bin/env bash
# Draws all layouts, templates, strips and contact sheets to look at: tool/pages.sh PHOTOS_FOLDER OUT_FOLDER
# PHOTOS_FOLDER holds some JPEG files. Build the library first: cargo build --manifest-path rust/Cargo.toml -p rust_lib_yfcm
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p "$2"
YFCM_PHOTOS=$(cd "$1" && pwd)
YFCM_SHEETS=$(cd "$2" && pwd)
export YFCM_PHOTOS YFCM_SHEETS
flutter test test/booth/sheets_test.dart > /dev/null
ls "$YFCM_SHEETS"
