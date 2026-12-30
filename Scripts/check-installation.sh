#!/bin/bash
# Relocate the finished application without activating it or registering it
# with Launch Services. Use a separate temporary home for the two launches.
set -euo pipefail
cd "$(dirname "$0")/.."
source_app=${1:-dist/Hive.app}
if [[ $# -gt 1 || ! -x "$source_app/Contents/MacOS/Hive" ]]; then
    echo "Usage: Scripts/check-installation.sh [path/to/Hive.app]" >&2
    exit 2
fi
codesign --verify --deep --strict "$source_app"
if [[ $(plutil -extract HiveInstallationCheckVersion raw "$source_app/Contents/Info.plist" 2>/dev/null) != 1 ]]; then
    echo "This bundle predates --check-installation. Build the current package first." >&2
    exit 2
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/hive-install.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
app="$work/Clean install/Applications/Hive.app"
mkdir -p "$(dirname "$app")" "$work/Home" "$work/tmp"
ditto "$source_app" "$app"
cd "$work"
export HOME="$work/Home" CFFIXED_USER_HOME="$work/Home" TMPDIR="$work/tmp/"
for launch in first second; do
    echo "Testing $launch launch in temporary home"
    "$app/Contents/MacOS/Hive" --check-installation
done
codesign --verify --deep --strict "$app"
