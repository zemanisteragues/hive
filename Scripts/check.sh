#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcrun swift-format lint --strict --recursive Sources Tests Examples/iOS/Sources Examples/iOS/Package.swift Scripts/AppIcon.swift Scripts/check-web.swift Scripts/check-modules.swift Package.swift
swift test -Xswiftc -warnings-as-errors
if [[ "${HIVE_UI:-0}" == 1 ]]; then
    mkdir -p .build/snapshots
    HIVE_SNAPSHOTS="$PWD/.build/snapshots" swift test --skip-build --filter workspaceSnapshot
fi
