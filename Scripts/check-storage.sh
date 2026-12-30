#!/bin/bash
# Verify saves and reviews in an isolated directory. A network share is opt-in.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 0 && ( $# != 2 || "$1" != --mount || "$2" != /* ) ]]; then
    echo "Usage: Scripts/check-storage.sh [--mount /absolute/path/to/test-directory]" >&2
    exit 2
fi
scratch=${HIVE_STORAGE_SCRATCH:-.build}
swift build --scratch-path "$scratch" --target Hive -Xswiftc -warnings-as-errors
bin=$(swift build --scratch-path "$scratch" --show-bin-path)
work=$(mktemp -d "${TMPDIR:-/tmp}/hive-storage.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
xcrun swiftc -parse-as-library -swift-version 6 -warnings-as-errors \
    -I "$bin/Modules" -I "$bin/HiveEngine.build" Scripts/CheckStorage.swift \
    "$bin"/Hive.build/*.swift.o "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$work/check-storage"
"$work/check-storage" "$@"
