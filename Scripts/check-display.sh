#!/bin/bash
# Run on an awake Mac with a physical display. Does not activate any windows.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=.build/device-test/build
swift build --scratch-path "$scratch" -c release --target Hive -Xswiftc -warnings-as-errors >&2
bin=$(swift build --scratch-path "$scratch" -c release --show-bin-path)
xcrun swiftc -O -swift-version 6 -warnings-as-errors -parse-as-library \
    -I "$bin/Modules" -I "$bin/HiveEngine.build" Scripts/DisplayBenchmarkMain.swift \
    Examples/iOS/Sources/PipDemo/DisplayBenchmark.swift "$bin"/Hive.build/*.swift.o \
    "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$scratch/DisplayBenchmark"
"$scratch/DisplayBenchmark" | tee .build/device-test/display.json
