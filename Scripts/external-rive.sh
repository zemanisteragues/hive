#!/bin/bash
# Optional third-party compatibility check. See Docs/Benchmarks.md for npm dependencies.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/.build/comparison"
fixtures="$out/rive-external"
mkdir -p "$fixtures"
rev=8f62ac2b48e5742f29d8db31fd52f4f02baebd70
source_url="https://raw.githubusercontent.com/rive-app/rive-runtime/$rev"
names=(
    ball_test coin rocket solar-system light_switch lock_icon_demo two_bone_ik ik_anim_test
    state_machine_triggers smi_test click_event trim_path_linear cubic_value_test test_elastic time_based_interpolation
)
fetch_rive_fixture() {
    if [[ ! -s "$fixtures/$2" ]]; then
        curl -fsSL --retry 2 --max-time 30 "$source_url/$1" -o "$fixtures/$2.tmp"
        mv "$fixtures/$2.tmp" "$fixtures/$2"
    fi
}
fetch_rive_fixture LICENSE LICENSE
for name in "${names[@]}"; do
    fetch_rive_fixture "tests/unit_tests/assets/$name.riv" "$name.riv"
done
swift build --target Hive
bin="$(swift build --show-bin-path)"
xcrun swiftc -I "$bin/Modules" -I "$bin/HiveEngine.build" Scripts/ExternalFrames.swift \
    "$bin"/Hive.build/*.swift.o "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$fixtures/importer"
"$fixtures/importer" "$fixtures" "${names[@]}"
node Scripts/external-rive.mjs "$fixtures" "$source_url" "$out/external.json"
