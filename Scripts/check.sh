#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcrun swift-format lint --strict --recursive Sources Tests Examples/iOS/Sources Examples/iOS/Package.swift Examples/Starter/Sources Examples/Starter/Package.swift Scripts/AppIcon.swift Scripts/check-web.swift Scripts/check-modules.swift Scripts/RefreshWeb.swift Scripts/CheckStorage.swift Scripts/InspectorChecks.swift Scripts/StorageExhaustion.swift Scripts/CheckProjectRollback.swift Scripts/DisplayBenchmarkMain.swift Package.swift
mkdir -p .build/results/attachments
# Keep individual seeds available for diagnosis without flooding CI output.
log=.build/results/native.log
if ! swift test -Xswiftc -warnings-as-errors --attachments-path .build/results/attachments \
        --xunit-output .build/results/native.xml > "$log" 2>&1; then
    grep -E 'error:|recorded an issue|failed after' "$log" | head -100 >&2 || true
    tail -40 "$log" >&2
    exit 1
fi
awk -f Scripts/summarize-swift.awk "$log"
if [[ "${HIVE_UI:-0}" == 1 ]]; then
    mkdir -p .build/snapshots
    HIVE_SNAPSHOTS="$PWD/.build/snapshots" swift test --skip-build --filter workspaceSnapshot
fi
