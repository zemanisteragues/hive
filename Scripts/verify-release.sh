#!/bin/bash
# Check the finished archive, including the ticket inside the ZIP.
set -euo pipefail
if [[ $# != 1 || ! -f "$1" || ! -f "$1.sha256" ]]; then
    echo "Supply a release ZIP with an adjacent .zip.sha256 file." >&2
    exit 2
fi
zip="$1"
expected=$(head -n1 "$zip.sha256" | cut -d' ' -f1)
actual=$(shasum -a 256 "$zip" | cut -d' ' -f1)
if [[ "$actual" != "$expected" ]]; then echo "ZIP checksum mismatch." >&2; exit 1; fi
work=$(mktemp -d "${TMPDIR:-/tmp}/hive-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
ditto -x -k "$zip" "$work"
app="$work/Hive.app"
codesign --verify --deep --strict --verbose "$app"
signature=$(codesign -dvvv "$app" 2>&1)
if [[ "$signature" != *"Authority=Developer ID Application: "* || "$signature" != *"(runtime)"* || "$signature" != *"Timestamp="* ]]; then
    echo "Expected a timestamped Developer ID Application signature with hardened runtime." >&2
    exit 1
fi
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
arch=$(lipo -archs "$app/Contents/MacOS/Hive")
[[ "$(basename "$zip")" == "Hive-$version-macOS-$arch.zip" ]]
xcrun stapler validate "$app"
spctl --assess --type execute --verbose=4 "$app"
