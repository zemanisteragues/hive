#!/bin/bash
# Run from the checkout containing the player to measure. A previous checkout
# can supply the reference files without modifying that checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD/.build/speed"
before="$root/baseline"
case "${1:-}" in
    capture)
        sourceRoot="${2:-$PWD}"
        if [[ -e "$before" ]]; then
            echo "Baseline already exists in $before. Move it aside to capture a different reference." >&2
            exit 1
        fi
        mkdir -p "$before"
        for name in Pip Chase Kite Dash; do
            cp "$sourceRoot/Examples/$name/$name.js" "$before/"
        done
        cp "$sourceRoot/Examples/Dash/Dash.html" "$before/"
        echo "Saved reference player exports in $before"
        exit 0
        ;;
    compare) ;;
    *)
        echo "Usage: Scripts/benchmark-speed.sh capture [reference-checkout] | compare" >&2
        exit 2
        ;;
esac

for f in Pip.js Chase.js Kite.js Dash.js Dash.html; do
    if [[ ! -s "$before/$f" ]]; then
        echo "Missing $before/$f. Capture the previous checkout or unpack the archived baseline." >&2
        exit 1
    fi
done
export HIVE_LAB_DIR="$root/new"
mkdir -p "$HIVE_LAB_DIR" "$root/old"
node Scripts/check-playback.mjs --baseline "$before"
node Scripts/check-dash-render.mjs "$before/Dash.js"
node Scripts/check-crowd.mjs
node Scripts/check-patrol.mjs
node Scripts/check-game.mjs
HIVE_DASH_PAGE="$before/Dash.html" HIVE_DASH_RESULTS="$root/old" node Scripts/benchmark-game.mjs
cp "$root/old/live.json" "$root/old/dash.json"
export HIVE_PIP_BASELINE="$before/Pip.js"
node Scripts/benchmark-patrol.mjs
node Scripts/benchmark-grid.mjs --paired --interleaved
node Scripts/benchmark-grid.mjs --paired --large
HIVE_DASH_RESULTS="$HIVE_LAB_DIR" node Scripts/benchmark-game.mjs
cp "$HIVE_LAB_DIR/live.json" "$HIVE_LAB_DIR/dash.json"
node Scripts/benchmark-dash-pairs.mjs "$before/Dash.js"
python3 Scripts/build-performance.py
