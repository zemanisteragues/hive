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
# Swift Testing's xUnit report counts functions. Its console summaries also
# expose the number of invocations for each successfully parameterized test.
awk '/ test cases passed after / {
    for (i=2; i<=NF; i++) if ($i == "test" && $(i+1) == "cases") cases += $(i-1)
}
 /skipped\.$/ || /Test run with/ {print}
 END {if (cases) printf "%d parameterized cases passed (excluding single-case tests)\n",cases}' "$log"
if [[ "${HIVE_UI:-0}" == 1 ]]; then
    mkdir -p .build/snapshots
    HIVE_SNAPSHOTS="$PWD/.build/snapshots" swift test --skip-build --filter workspaceSnapshot
fi
