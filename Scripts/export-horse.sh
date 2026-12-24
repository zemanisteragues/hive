#!/bin/bash
# Export the two editable projects into the standalone Horse V2 app.
set -euo pipefail
if [[ $# != 1 || ! -f "$1/src/Race.tsx" || ! -f "$1/package.json" ]]; then
  echo "Usage: Scripts/export-horse.sh /path/to/horse-v2" >&2
  exit 2
fi
export HIVE_HORSE_V2_DIR="$(cd "$1" && pwd -P)"
if [[ "$(node -p 'require(process.env.HIVE_HORSE_V2_DIR + "/package.json").name')" != horse-v2 ]]; then
  echo "The destination must be the separate horse-v2 package." >&2
  exit 2
fi
mkdir -p "$HIVE_HORSE_V2_DIR/art" "$HIVE_HORSE_V2_DIR/src/hive"
cd "$(dirname "$0")/.."
swift test --filter 'HorseHUDTests|horseStartingGridTiming'
wc -c "$HIVE_HORSE_V2_DIR"/art/{Launch,Telemetry}.hivepack "$HIVE_HORSE_V2_DIR"/src/hive/{Launch,Telemetry}.js
