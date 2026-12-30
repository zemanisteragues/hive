#!/bin/bash
# A normal build stays local. Only --distribution contacts Apple's notary service.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:---local}
if [[ $# -gt 1 || ("$mode" != --local && "$mode" != --distribution) ]]; then
    echo "Usage: Scripts/package-app.sh [--local | --distribution]" >&2
    exit 2
fi
if [[ "$mode" == --distribution ]]; then
    : "${HIVE_SIGN_IDENTITY:?Set HIVE_SIGN_IDENTITY to the Developer ID Application identity}"
    : "${HIVE_NOTARY_PROFILE:?Set HIVE_NOTARY_PROFILE to the notarytool keychain profile}"
    if [[ "$HIVE_SIGN_IDENTITY" != "Developer ID Application: "* ]]; then
        echo "A Developer ID Application signing identity is required." >&2
        exit 2
    fi
fi

mkdir -p dist
work=$(mktemp -d "$PWD/dist/.hive-package.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
swift build -c release --product Hive -Xswiftc -warnings-as-errors
bin=$(swift build -c release --show-bin-path)
bundle="$work/Hive.app"
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$work/Hive.iconset"
cp "$bin/Hive" "$contents/MacOS/Hive"
ditto "$bin/Hive_Hive.bundle" "$contents/Resources/Hive_Hive.bundle"
cp Resources/Info.plist "$contents/Info.plist"
plutil -lint "$contents/Info.plist"
xcrun swift Scripts/AppIcon.swift "$work/Hive.iconset"
iconutil -c icns -o "$contents/Resources/Hive.icns" "$work/Hive.iconset"
if [[ "$mode" == --local ]]; then
    codesign --force --sign - --timestamp=none "$bundle"
    codesign --verify --strict --verbose "$bundle"
    # Keep the previous app intact until a new one is ready.
    if [[ -e dist/Hive.app ]]; then mv dist/Hive.app "$work/previous.app"; fi
    if ! mv "$bundle" dist/Hive.app; then
        if [[ -e "$work/previous.app" ]]; then mv "$work/previous.app" dist/Hive.app; fi
        exit 1
    fi
    echo "Built dist/Hive.app for local testing."
    exit 0
fi

arch=$(lipo -archs "$contents/MacOS/Hive")
version=$(plutil -extract CFBundleShortVersionString raw "$contents/Info.plist")
build=$(plutil -extract CFBundleVersion raw "$contents/Info.plist")
name="Hive-$version-macOS-$arch.zip"
target="$PWD/dist/release-$version-$build"
if [[ "$arch" != arm64 || -e "$target" || -e "web/downloads/$name" ]]; then
    echo "Use an arm64 build and a new release version. Existing releases are preserved." >&2
    exit 1
fi
mkdir "$work/release"
codesign --force --sign "$HIVE_SIGN_IDENTITY" --options runtime --timestamp "$bundle"
codesign --verify --deep --strict --verbose "$bundle"
ditto -c -k --keepParent "$bundle" "$work/submit.zip"
xcrun notarytool submit "$work/submit.zip" --keychain-profile "$HIVE_NOTARY_PROFILE" --wait
xcrun stapler staple "$bundle"
ditto -c -k --keepParent "$bundle" "$work/release/$name"
(cd "$work/release" && shasum -a 256 "$name" > "$name.sha256")
Scripts/verify-release.sh "$work/release/$name"
ditto "$bin/Hive.dSYM" "$work/release/Hive.dSYM"
git rev-parse HEAD > "$work/release/revision.txt"
git status --porcelain > "$work/release/working-tree.txt"
mv "$work/release" "$target"
echo "Verified $target/$name. No files were published."
