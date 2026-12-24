#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export HIVE_PIPLO_DIR="$PWD/Examples/Piplo"
mkdir -p "$HIVE_PIPLO_DIR"/{art,src/hive}
swift test --filter Piplo

cd "$HIVE_PIPLO_DIR"
node --input-type=module <<'NODE'
import { statSync, writeFileSync } from 'node:fs'
const sizes = {}
for (const id of ['Pip', 'Cafe']) {
  sizes[id] = {
    pack: statSync('art/' + id + '.hivepack').size,
    js: statSync('src/hive/' + id + '.js').size,
  }
}
writeFileSync('src/hive/assets.json', JSON.stringify(sizes, null, 2) + '\n')
console.table(sizes)
NODE
