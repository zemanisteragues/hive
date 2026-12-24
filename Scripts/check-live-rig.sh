#!/bin/bash
# Usage: Scripts/check-live-rig.sh [.build/web-bench] [previous/Wind.js]
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/live-rig"
mkdir -p "$out"
swift build --target Hive -Xswiftc -warnings-as-errors
bin=$(swift build --show-bin-path)
xcrun swiftc -swift-version 6 -I "$bin/Modules" -I "$bin/HiveEngine.build" Scripts/RigBenchmark.swift \
  "$bin"/Hive.build/*.swift.o "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$out/rig-reference"
trap 'unlink "$out/rig-reference"' EXIT
"$out/rig-reference" "$out" --live-only
node Scripts/check-live-rig.mjs "${1:-.build/web-bench}" "$out" "${2:-}"
