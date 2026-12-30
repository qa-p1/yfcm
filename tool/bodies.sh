#!/usr/bin/env bash
# Draws the bodies as pictures to look at: tool/bodies.sh OUT_FOLDER [ID,ID...] [WIDTH] [COLUMNS]
# Without cameras: all 88 from the front and from the back on one sheet each, and once more on white. With cameras: these, WIDTH large.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p "$1"
YFCM_SHEETS=$(cd "$1" && pwd)
export YFCM_SHEETS YFCM_ONLY=${2:-}
if [[ -n "${2:-}" ]]; then
  export YFCM_BIG=${3:-600} YFCM_COLS=${4:-2}
fi
flutter test test/body/sheets_test.dart > /dev/null
ls "$YFCM_SHEETS"/*.png
