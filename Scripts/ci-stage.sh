#!/bin/bash
# Surface a concise failure in the GitHub check itself. Keep the full log on
# the runner and never print signing credentials or environment variables.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 1 || ! "$1" =~ ^[a-z]+$ ]]; then echo "Supply one verification stage." >&2; exit 2; fi
mkdir -p .build/results
log=".build/results/ci-$1.log"
if ! Scripts/check-all.sh "$1" 2>&1 | tee "$log"; then
    reason=$(grep -E 'error:|recorded an issue|failed after|^✖ |^Error:|[Tt]imed out' "$log" | head -1 || true)
    # Node prints the test name first and the actionable error in a final block.
    # Include the error and call site in the annotation, even on a public run
    # whose archived logs require an authenticated GitHub account.
    if [[ $1 == demo || $1 == browsers ]]; then
        details=$(awk '
            /^✖ failing tests:/ { failures=1; next }
            failures && NF { print substr($0, 1, 230); if (++n == 10) exit }
        ' "$log")
        if [[ -n "$details" ]]; then reason=$details; fi
    fi
    reason=${reason:-$(tail -1 "$log")}
    reason=${reason//'%'/'%25'}
    reason=${reason//$'\r'/'%0D'}
    reason=${reason//$'\n'/'%0A'}
    echo "::error title=Hive $1 failed::${reason:0:1400}"
    exit 1
fi
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    {
        echo "### $1"
        grep -E 'parameterized cases passed|Test run with|^PASS |^mean |^ℹ pass |^Verified |Local storage checks passed|Pip passed on iOS' "$log" || true
    } >> "$GITHUB_STEP_SUMMARY"
fi
