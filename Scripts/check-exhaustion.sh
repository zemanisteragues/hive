#!/bin/bash
# Exercise real ENOSPC inside a unique fixed-size disk image. Takes no paths.
set -euo pipefail
[[ $# == 0 ]] || exit 2
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/hive-enospc.XXXXXXXX")
disk="$work/Volume"
image="$work/Test.dmg"
name="Hive-$(uuidgen | cut -c1-12)"
mkdir "$disk"
attached=0
cleanup_image() {
    if [[ $attached == 1 ]]; then
        hdiutil detach "$disk" || return 1
    fi
    rmdir "$disk" 2>/dev/null || [[ ! -e "$disk" ]] || return 1
    rm -f "$work/probe" "$image"
    rmdir "$work"
}
trap cleanup_image EXIT
swift build --target Hive -Xswiftc -warnings-as-errors
bin=$(swift build --show-bin-path)
xcrun swiftc -parse-as-library -swift-version 6 -warnings-as-errors \
    -I "$bin/Modules" -I "$bin/HiveEngine.build" Scripts/StorageExhaustion.swift \
    "$bin"/Hive.build/*.swift.o "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$work/probe"
hdiutil create -size 128m -layout NONE -fs APFS -volname "$name" "$image"
hdiutil attach -nobrowse -noautoopen -mountpoint "$disk" "$image"
attached=1
"$work/probe" "$disk" "$name"
