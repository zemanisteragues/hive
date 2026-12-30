#!/bin/bash
# Keep instrumentation separate from ordinary builds and release timings.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=.build/coverage
results=.build/results
mkdir -p "$results/coverage-ui"
if ! HIVE_SNAPSHOTS="$PWD/$results/coverage-ui" swift test --scratch-path "$scratch" \
    --enable-code-coverage -Xcxx -fprofile-instr-generate -Xcxx -fcoverage-mapping \
    -Xswiftc -warnings-as-errors >"$results/coverage.log" 2>&1; then
    grep -E 'error:|recorded an issue|failed after' "$results/coverage.log" | head -100 >&2 || true
    tail -40 "$results/coverage.log" >&2
    exit 1
fi
bin=$(swift build --scratch-path "$scratch" --show-bin-path)
xcrun llvm-cov report "$bin/HivePackageTests.xctest/Contents/MacOS/HivePackageTests" \
    -instr-profile="$bin/codecov/default.profdata" -ignore-filename-regex='(/Tests/|/\.build/)' \
    >"$results/coverage.txt"
tail -1 "$results/coverage.log"
tail -1 "$results/coverage.txt"
echo "Per-file report in $results/coverage.txt"
