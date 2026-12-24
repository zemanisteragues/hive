#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export HIVE_PIPLO_DIR="$PWD/Examples/Piplo"
mkdir -p "$HIVE_PIPLO_DIR"/{art,src/hive}
swift test --filter Piplo

cd "$HIVE_PIPLO_DIR"
node --input-type=module <<'NODE'
import { existsSync, readdirSync, statSync, writeFileSync } from 'node:fs'
const sizes = Object.create(null)
const ids = new Set(['Pip', 'Cafe'])
for (const file of readdirSync('art').sort()) {
  if (!file.endsWith('.hivepack')) continue
  const id = file.slice(0, -'.hivepack'.length)
  if (id !== 'runtime' && existsSync('src/hive/' + id + '.js')) ids.add(id)
}
for (const id of ids) {
  sizes[id] = {
    pack: statSync('art/' + id + '.hivepack').size,
    js: statSync('src/hive/' + id + '.js').size,
  }
}
sizes.runtime = statSync('src/hive/runtime.js').size
writeFileSync('src/hive/assets.json', JSON.stringify(sizes, null, 2) + '\n')
console.table(sizes)
NODE
