#!/bin/bash
# On macOS, pass a working directory with the two npm dependencies in Docs/Riv.md.
# Example: Scripts/check-chase-fidelity.sh /tmp/hive-riv
set -euo pipefail
cd "$(dirname "$0")/.."
modules="${1:?Expected the directory containing node_modules}"
out="$PWD/.build/chase-fidelity"
mkdir -p "$out"
swift build --target Hive
bin="$(swift build --show-bin-path)"
xcrun swiftc -I "$bin/Modules" -I "$bin/HiveEngine.build" Scripts/ChaseFrames.swift \
    "$bin"/Hive.build/*.swift.o "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$out/render"
"$out/render" "$out"
node Scripts/check-chase-fidelity.mjs "$modules" "$out"
