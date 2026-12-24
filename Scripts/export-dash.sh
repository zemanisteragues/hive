#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export HIVE_DASH_DIR="$PWD/Examples/Dash"
swift test -Xswiftc -warnings-as-errors --filter GameTests
