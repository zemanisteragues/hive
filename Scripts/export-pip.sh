#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/Examples/Pip"
frames="$PWD/.build/pip-preview"
HIVE_PIP_DIR="$out" HIVE_PIP_FRAMES="$frames" swift test --filter PipTests
cp "$out/Pip.hivepack" Examples/Starter/Sources/HiveStarter/Pip.hivepack
# The previews encode one recorded interaction sequence from the compact project.
ffmpeg -loglevel error -y -framerate 25 -i "$frames/Pip-%03d.png" -frames:v 150 \
    -filter_complex 'fps=20,scale=336:336:flags=lanczos,split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle' \
    -loop 0 "$out/Pip.gif"
ffmpeg -loglevel error -y -framerate 25 -i "$frames/Pip-%03d.png" -frames:v 150 \
    -c:v libx264 -pix_fmt yuv420p -crf 19 -movflags +faststart -an "$out/Pip.mp4"
wc -c "$out"/Pip.*
