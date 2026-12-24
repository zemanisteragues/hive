#!/bin/bash
# Capture the older exports before regenerating examples, or unpack the
# baseline directory from Hive-WebSpeed.zip into .build/web-speed/.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD/.build/web-speed"
before="$root/baseline"
export HIVE_LAB_DIR="$root/reports"
case "${1:-}" in
  capture)
    src="${2:-$PWD}/Examples"
    for f in Pip Kite Chase; do test -s "$src/$f/$f.js"; done
    mkdir -p "$root"
    mkdir "$before" || { echo "Keep or move the existing baseline before capturing again." >&2; exit 1; }
    for f in Pip Kite Chase; do cp "$src/$f/$f.js" "$before/"; done
    exit 0 ;;
  compare) ;;
  *) echo "Usage: Scripts/benchmark-web-speed.sh capture [checkout] | compare" >&2; exit 2 ;;
esac
for f in Pip Kite Chase; do test -s "$before/$f.js" || { echo "Missing reference $before/$f.js" >&2; exit 1; }; done
mkdir -p "$HIVE_LAB_DIR"
node Scripts/check-transform-sampling.mjs
node Scripts/check-web-scheduler.mjs
node Scripts/check-small-canvases.mjs
node Scripts/check-crowd-lifetime.mjs
node Scripts/check-crowd.mjs
node Scripts/check-playback.mjs --baseline "$before" --out "$HIVE_LAB_DIR/visual"
node Scripts/check-playback.mjs --svg --canvas --out "$HIVE_LAB_DIR/canvas"
node Scripts/check-patrol.mjs
export HIVE_PIP_BASELINE="$before/Pip.js"
for grid in large interleaved unique; do node Scripts/benchmark-grid.mjs --paired --include-canvas "--$grid"; done
node Scripts/benchmark-patrol.mjs
node Scripts/benchmark-web-advance.mjs
python3 Scripts/build-web-speed.py
