#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
# Keep the host SDK used by package manifests out of the simulator link step.
swift_tool=$(xcrun --find swift)
unset SDKROOT
"$swift_tool" build --target Hive --triple "$(uname -m)-apple-ios17.0-simulator" --sdk "$sdk" -Xswiftc -warnings-as-errors
