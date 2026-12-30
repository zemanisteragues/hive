#!/bin/bash
# Use real keyboard events in offscreen native inspector sheets. No global events.
set -euo pipefail
[[ $# == 0 ]] || exit 2
cd "$(dirname "$0")/.."
swift build --target Hive -Xswiftc -warnings-as-errors
bin=$(swift build --show-bin-path)
work=$(mktemp -d "${TMPDIR:-/tmp}/hive-inspector.XXXXXXXX")
clean_inspector_probe() {
    if [[ -f "$work/inspect" ]]; then unlink "$work/inspect"; fi
    rmdir "$work"
}
trap clean_inspector_probe EXIT
xcrun swiftc -parse-as-library -swift-version 6 -warnings-as-errors \
    -I "$bin/Modules" -I "$bin/HiveEngine.build" Scripts/InspectorChecks.swift \
    "$bin"/Hive.build/*.swift.o "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$work/inspect"
"$work/inspect"
