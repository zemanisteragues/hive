#!/bin/bash
# Run in a logged-in macOS session with Xcode, an iOS simulator runtime,
# Chrome and Node 24. Does not sign for distribution or deploy.
set -euo pipefail
cd "$(dirname "$0")/.."
HIVE_UI=1 Scripts/check.sh
Scripts/check-storage.sh
Scripts/check-project-rollback.sh
if ! swift test -c release -Xswiftc -warnings-as-errors --attachments-path .build/results/attachments \
    --xunit-output .build/results/release.xml >.build/results/release.log 2>&1; then
    grep -E 'error:|recorded an issue|failed after' .build/results/release.log | head -100 >&2 || true
    tail -40 .build/results/release.log >&2
    exit 1
fi
tail -1 .build/results/release.log
HIVE_PERF=1 swift test -c release --skip-build --filter heavyPreview
Scripts/package-app.sh
Scripts/check-installation.sh
python3 Scripts/check-rollback.py
Scripts/refresh-web.sh --check
xcrun swift Scripts/check-web.swift Examples/Pip/Pip.html
xcrun swift Scripts/check-modules.swift
npm ci --prefix Examples/Piplo --no-fund
npm test --prefix Examples/Piplo
npm run test:browser --prefix Examples/Piplo
node --test Scripts/check-web-runtime.mjs Scripts/check-site.mjs
if [[ "${HIVE_EXTRA_BROWSERS:-0}" == 1 ]]; then
    node Examples/Piplo/node_modules/playwright-core/cli.js install firefox webkit
    HIVE_BROWSER=firefox node --test Scripts/check-site.mjs
    HIVE_BROWSER=webkit node --test Scripts/check-site.mjs
fi
# The standalone benchmark checks normally use .build/web-bench. On a fresh
# checkout, resolve Playwright from the demo's locked dependencies.
for check in web-scheduler transform-sampling web-bindings game; do
    NODE_PATH="$PWD/Examples/Piplo/node_modules" node "Scripts/check-$check.mjs"
done
Scripts/check-ios.sh
HIVE_IOS_DASH=1 Scripts/smoke-ios.sh
git diff --check
