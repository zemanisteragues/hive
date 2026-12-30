#!/bin/bash
# Run in a logged-in macOS session with Xcode, an iOS simulator runtime,
# Chrome and Node 24. Does not sign for distribution or deploy.
set -euo pipefail
cd "$(dirname "$0")/.."

# A local invocation runs every stage in order. CI invokes the same stages in
# three independent jobs. Stages in each job reuse the same checkout.
check_hive_native() {
    HIVE_UI=1 Scripts/check.sh
    python3 Scripts/check-developer.py
}

check_hive_storage() {
    Scripts/check-storage.sh
    Scripts/check-project-rollback.sh
}

check_hive_release() {
    if ! swift test -c release -Xswiftc -warnings-as-errors --attachments-path .build/results/attachments \
        --xunit-output .build/results/release.xml >.build/results/release.log 2>&1; then
        grep -E 'error:|recorded an issue|failed after' .build/results/release.log | head -100 >&2 || true
        tail -40 .build/results/release.log >&2
        exit 1
    fi
    awk -f Scripts/summarize-swift.awk .build/results/release.log
    HIVE_PERF=1 swift test -c release --skip-build --filter heavyPreview
}

check_hive_packaging() {
    Scripts/package-app.sh
    Scripts/check-installation.sh
    python3 Scripts/check-rollback.py
}

check_hive_webkit() {
    Scripts/refresh-web.sh --check
    xcrun swift Scripts/check-web.swift Examples/Pip/Pip.html
    xcrun swift Scripts/check-modules.swift
}

check_hive_demo() {
    npm ci --prefix Examples/Piplo --no-fund
    npm test --prefix Examples/Piplo
    npm run test:browser --prefix Examples/Piplo
}

check_hive_browsers() {
    node Scripts/build-home.mjs --check
    node Scripts/build-site.mjs --check
    node --test Scripts/check-seo.mjs Scripts/check-web-starter.mjs Scripts/check-handbook.mjs \
        Scripts/check-studio-model.mjs Scripts/check-studio-session.mjs Scripts/check-studio-machine.mjs Scripts/check-studio-compat.mjs \
        Scripts/check-studio-rig-properties.mjs Scripts/check-studio-workflows.mjs
    node --test Scripts/check-web-runtime.mjs Scripts/check-site.mjs
    node --test Scripts/check-studio-render.mjs Scripts/check-studio-media.mjs Scripts/check-studio.mjs
    if [[ "${HIVE_EXTRA_BROWSERS:-0}" == 1 ]]; then
        node Examples/Piplo/node_modules/playwright-core/cli.js install firefox webkit
        HIVE_BROWSER=firefox node --test Scripts/check-web-runtime.mjs Scripts/check-site.mjs
        HIVE_BROWSER=firefox node --test Scripts/check-studio-render.mjs Scripts/check-studio-media.mjs Scripts/check-studio.mjs
        HIVE_BROWSER=webkit node --test Scripts/check-web-runtime.mjs Scripts/check-site.mjs
        HIVE_BROWSER=webkit node --test Scripts/check-studio-render.mjs Scripts/check-studio-media.mjs Scripts/check-studio.mjs
    fi
    # The standalone benchmark checks normally use .build/web-bench. On a fresh
    # checkout, resolve Playwright from the demo's locked dependencies.
    for check in web-scheduler transform-sampling web-bindings game patrol; do
        NODE_PATH="$PWD/Examples/Piplo/node_modules" node "Scripts/check-$check.mjs"
    done
}

check_hive_ios() {
    Scripts/check-ios.sh
    python3 Scripts/check-developer.py --ios
    HIVE_IOS_DASH=1 Scripts/smoke-ios.sh
    git diff --check
}

stages=(native storage release packaging webkit demo browsers ios)
if [[ $# == 0 ]]; then
    for stage in "${stages[@]}"; do
        echo "Checking $stage"
        "check_hive_$stage"
    done
else
    for stage in "${stages[@]}"; do
        if [[ $# == 1 && "$1" == "$stage" ]]; then
            "check_hive_$stage"
            exit 0
        fi
    done
    echo "Usage: Scripts/check-all.sh [${stages[*]}]" >&2
    exit 2
fi
