#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/Examples/Chase"
HIVE_CHASE_DIR="$out" swift test -Xswiftc -warnings-as-errors --filter ChaseTests
ffmpeg -loglevel error -y -i "$out/Chase.mp4" \
    -filter_complex 'fps=15,scale=512:288:flags=lanczos,split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle' \
    -loop 0 "$out/Chase.gif"
python3 Scripts/build-web-demo.py
wc -c "$out"/Chase.*
