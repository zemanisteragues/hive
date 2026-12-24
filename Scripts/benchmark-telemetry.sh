#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/comparison"
mkdir -p "$out"
swift build --target Hive
bin="$(swift build --show-bin-path)"
xcrun swiftc -swift-version 6 -I "$bin/Modules" -I "$bin/HiveEngine.build" Scripts/Telemetry.swift \
    "$bin"/Hive.build/*.swift.o "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$out/telemetry"
"$out/telemetry" "$out"
node Scripts/benchmark-telemetry.mjs
