#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product Hive
bin=$(swift build -c release --show-bin-path)
bundle="$PWD/dist/Hive.app"
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" .build/Hive.iconset
# Replace the executable by name so an open editor can keep its existing mapping.
cp "$bin/Hive" "$contents/MacOS/Hive.new"
mv "$contents/MacOS/Hive.new" "$contents/MacOS/Hive"
ditto "$bin/Hive_Hive.bundle" "$contents/Resources/Hive_Hive.bundle"
cp Resources/Info.plist "$contents/Info.plist"
plutil -lint "$contents/Info.plist"
xcrun swift Scripts/AppIcon.swift .build/Hive.iconset
iconutil -c icns -o "$contents/Resources/Hive.icns" .build/Hive.iconset
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict --verbose "$bundle"
printf 'Built %s\n' "$bundle"
