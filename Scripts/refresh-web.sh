#!/bin/bash
# Compare the published players with fresh exports. --write updates generated
# files only. The editable project masters are always opened read-only.
set -euo pipefail
cd "$(dirname "$0")/.."
action=${1:---check}
if [[ $# -gt 1 || ( "$action" != --check && "$action" != --write ) ]]; then
    echo "Usage: Scripts/refresh-web.sh [--check | --write]" >&2
    exit 2
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/hive-web.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
scratch=${HIVE_WEB_SCRATCH:-.build}
swift build --scratch-path "$scratch" --target Hive
bin=$(swift build --scratch-path "$scratch" --show-bin-path)
xcrun swiftc -swift-version 6 -I "$bin/Modules" -I "$bin/HiveEngine.build" Scripts/RefreshWeb.swift \
    "$bin"/Hive.build/*.swift.o "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$work/export"
"$work/export" "$action"
if [[ "$action" == --check ]]; then
    python3 Scripts/build-patrol.py --check
else
    python3 Scripts/build-patrol.py
fi
