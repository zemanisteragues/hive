#!/bin/bash
# A normal build stays local. Only --distribution contacts Apple's notary service.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:---local}
if [[ $# -gt 1 || ("$mode" != --local && "$mode" != --candidate && "$mode" != --distribution) ]]; then
    echo "Usage: Scripts/package-app.sh [--local | --candidate | --distribution]" >&2
    exit 2
fi
check_candidate_revision() {
    local current changes
    current=$(git rev-parse --verify HEAD)
    changes=$(git status --porcelain --untracked-files=normal)
    if [[ "$current" != "$revision" || -n "$changes" ]]; then
        echo "Package a candidate from a clean checkout at a single revision. Check git status." >&2
        exit 1
    fi
}
if [[ "$mode" == --candidate ]]; then
    revision=$(git rev-parse --verify HEAD)
    check_candidate_revision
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
build_args=(-c release)
if [[ "$mode" == --candidate ]]; then
    build_args+=(--scratch-path "$work/build")
fi
swift build "${build_args[@]}" --product Hive -Xswiftc -warnings-as-errors
bin=$(swift build "${build_args[@]}" --show-bin-path)
bundle="$work/Hive.app"
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$work/Hive.iconset"
cp "$bin/Hive" "$contents/MacOS/Hive"
ditto "$bin/Hive_Hive.bundle" "$contents/Resources/Hive_Hive.bundle"
cp Resources/Info.plist "$contents/Info.plist"
plutil -lint "$contents/Info.plist"
xcrun swift Scripts/AppIcon.swift "$work/Hive.iconset"
iconutil -c icns -o "$contents/Resources/Hive.icns" "$work/Hive.iconset"
if [[ "$mode" == --local || "$mode" == --candidate ]]; then
    codesign --force --sign - --timestamp=none "$bundle"
    codesign --verify --strict --verbose "$bundle"
fi
if [[ "$mode" == --local ]]; then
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
if [[ "$mode" == --candidate ]]; then
    # Never give an ad hoc archive the name or destination of a public release.
    name="Hive-$version-build$build-local-macOS-$arch.zip"
    target="$PWD/dist/candidate-$version-$build-${revision:0:12}"
    if [[ "$arch" != arm64 || -e "$target" ]]; then
        echo "Use an arm64 checkout without an existing candidate at $target." >&2
        exit 1
    fi
    staged="$work/candidate"
    mkdir "$staged"
    ditto -c -k --keepParent "$bundle" "$staged/$name"
    (cd "$staged" && shasum -a 256 "$name" > "$name.sha256" && shasum -a 256 -c "$name.sha256")
    ditto -x -k "$staged/$name" "$work/extracted"
    extracted="$work/extracted/Hive.app"
    cmp "$contents/Info.plist" "$extracted/Contents/Info.plist"
    cmp "$contents/MacOS/Hive" "$extracted/Contents/MacOS/Hive"
    signature=$(codesign -dvvv "$extracted" 2>&1)
    if [[ "$signature" != *"Signature=adhoc"* ]]; then
        echo "Expected an ad hoc signature on the local candidate." >&2
        exit 1
    fi
    Scripts/check-installation.sh "$extracted"
    ditto "$bin/Hive.dSYM" "$staged/Hive.dSYM"
    printf '%s\n' "$revision" > "$staged/revision.txt"
    printf '%s\n' "Local testing only. This build is ad hoc signed and unnotarized. Keep symbols private." > "$staged/LOCAL-ONLY.txt"
    check_candidate_revision
    mv "$staged" "$target"
    echo "Verified local candidate $target/$name. No files were published."
    exit 0
fi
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
