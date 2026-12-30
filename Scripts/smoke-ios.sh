#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
# Keep the host SDK used by package manifests out of the simulator link step.
swift_tool=$(xcrun --find swift)
unset SDKROOT
args=(--package-path Examples/iOS --scratch-path "${HIVE_IOS_SCRATCH:-.build/pip-ios}" --product PipDemo
    --triple "$(uname -m)-apple-ios17.0-simulator" --sdk "$sdk" -Xswiftc -warnings-as-errors)
if [[ "${HIVE_IOS_DISPLAY:-0}" == 1 ]]; then args+=(-c release); fi
"$swift_tool" build "${args[@]}"
bin=$("$swift_tool" build "${args[@]}" --show-bin-path)
output=${HIVE_IOS_SCREENSHOT:-"$PWD/.build/snapshots/Pip-iOS.png"}
work=$(mktemp -d "${TMPDIR:-/tmp}/hive-ios.XXXXXXXX")
device=""
cleanup_hive_simulator() {
    if [[ -n "$device" ]]; then
        xcrun simctl shutdown "$device" >/dev/null 2>&1 || true
        xcrun simctl delete "$device"
    fi
    rm -rf "$work"
}
trap cleanup_hive_simulator EXIT
trap 'exit 130' INT TERM

app="$work/PipDemo.app"
mkdir "$app"
cp "$bin/PipDemo" Examples/iOS/Info.plist Examples/Pip/Pip.hivepack "$app/"
if [[ "${HIVE_IOS_DASH:-0}" == 1 ]]; then cp Examples/Dash/Dash.html "$app/"; fi
if [[ "${HIVE_IOS_DISPLAY:-0}" == 1 ]]; then cp Examples/Chase/Chase.hivepack "$app/"; fi
for resource in "$bin"/*.bundle; do
    if [[ -d "$resource" ]]; then cp -R "$resource" "$app/"; fi
done
codesign --force --sign - --timestamp=none "$app"
device=$(xcrun simctl create "Hive smoke $$" "${HIVE_IOS_DEVICE:-com.apple.CoreSimulator.SimDeviceType.iPhone-15}")
xcrun simctl bootstatus "$device" -b
bundle=app.hive.PipDemo
xcrun simctl install "$device" "$app"
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
xcrun simctl launch "$device" "$bundle" --smoke
report="$container/Documents/smoke.txt"
for ((attempt=0; attempt<120; attempt++)); do
    if [[ -s "$report" ]]; then break; fi
    sleep 0.25
done
if [[ ! -s "$report" ]]; then
    echo "Timed out waiting for the iOS player." >&2
    exit 1
fi
if [[ $(cat "$report") != "PASS" ]]; then
    cat "$report" >&2
    exit 1
fi
sleep 1
mkdir -p "$(dirname "$output")"
xcrun simctl io "$device" screenshot "$output"
echo "Pip passed on iOS. Hello → Listen → Hop → Listen → Hello. Rendered frames differ."
echo "Screenshot saved to $output"

if [[ "${HIVE_IOS_DISPLAY:-0}" == 1 ]]; then
    runs=${HIVE_IOS_DISPLAY_RUNS:-1}
    warmup=${HIVE_IOS_WARMUP_SECONDS:-0}
    if [[ ! "$runs" =~ ^[1-9][0-9]*$ || ! "$warmup" =~ ^[0-9]+$ ]]; then
        echo "Specify positive integer runs and nonnegative integer warm-up seconds." >&2
        exit 2
    fi
    # Leave the live player running while first-boot work settles.
    sleep "$warmup"
    status=0
    for ((trial=1; trial<=runs; trial++)); do
        xcrun simctl launch --terminate-running-process "$device" "$bundle" --measure-display
        report="$container/Documents/display.txt"
        for ((attempt=0; attempt<160; attempt++)); do
            if [[ -s "$report" ]]; then break; fi
            sleep 0.25
        done
        if [[ ! -s "$report" ]]; then
            echo "Timed out measuring the iOS simulator display clock." >&2
            exit 1
        fi
        # Move each atomic report before relaunch to avoid reading a stale pass.
        mv "$report" "$work/display-$trial.txt"
        result=$(cat "$work/display-$trial.txt")
        echo "Simulated iOS display performance ($trial/$runs). $result"
        suffix=""
        if [[ "$runs" -gt 1 ]]; then suffix="-$trial"; fi
        if [[ "${result#* }" == "["* ]]; then
            printf '%s\n' "${result#* }" > "${output%.png}-display$suffix.json"
        fi
        [[ "$result" == "PASS "* ]] || status=1
    done
    [[ $status == 0 ]] || exit 1
fi

if [[ "${HIVE_IOS_DASH:-0}" == 1 ]]; then
    xcrun simctl launch --terminate-running-process "$device" "$bundle" --dash-smoke
    report="$container/Documents/dash.txt"
    for ((attempt=0; attempt<120; attempt++)); do
        if [[ -s "$report" ]]; then break; fi
        sleep 0.25
    done
    if [[ ! -s "$report" ]]; then
        echo "Timed out waiting for iOS WebKit." >&2
        exit 1
    fi
    result=$(cat "$report")
    echo "Dash in iOS WebKit. $result"
    [[ "$result" == "PASS "* ]] || exit 1
    output=${HIVE_DASH_IOS_SCREENSHOT:-"$PWD/.build/snapshots/Dash-iOS.png"}
    mkdir -p "$(dirname "$output")"
    printf '%s\n' "${result#PASS }" > "${output%.png}.json"
    cp "$container/Documents/dash.png" "$output"
    echo "Screenshot saved to $output"
fi
