#!/bin/bash
# Usage: Scripts/benchmark-rig.sh [.build/web-bench]
# Pass the optional dependency directory for official Rive playback verification.
# Isolate an optimized, testable module from the app and its normal SwiftPM build.
set -euo pipefail
cd "$(dirname "$0")/.."
default_out="$PWD/.build/comparison"
if [[ "${HIVE_RIG_NATIVE_ONLY:-0}" == 1 ]]; then default_out="$PWD/.build/speed/native/current"; fi
out=${HIVE_RIG_OUTPUT:-"$default_out"}
mkdir -p "$out"
bin=$(swift build -c release --show-bin-path)
if [[ "${HIVE_RIG_NATIVE_ONLY:-0}" == 1 && -s "$bin/Hive.build/DerivedSources/resource_bundle_accessor.swift" ]]; then
  swift build -c release --target HiveEngine
else
  swift build -c release --target Hive
fi
module="$out"/RigModule
mkdir -p "$module"
sources=()
for file in Sources/Hive/*.swift; do
  case "${file##*/}" in
    Geometry.swift|Mesh.swift|Renderer.swift)
      if [[ -n "${HIVE_RIG_REFERENCE_SOURCE:-}" ]]; then
        file="$HIVE_RIG_REFERENCE_SOURCE/${file##*/}"
        [[ -f "$file" ]] || { echo "Missing reference $file" >&2; exit 1; }
        mkdir -p "$out/source"
        if [[ ! "$file" -ef "$out/source/${file##*/}" ]]; then
          cp "$file" "$out/source/"
        fi
      fi ;;
  esac
  sources+=("$file")
done
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -swift-version 6 -O -whole-module-optimization -enable-testing \
  -module-cache-path "$bin/ModuleCache" -module-name Hive -parse-as-library \
  -emit-module -emit-module-path "$module/Hive.swiftmodule" -emit-object -o "$module/Hive.o" \
  -I "$bin/HiveEngine.build" "${sources[@]}" "$bin/Hive.build/DerivedSources/resource_bundle_accessor.swift"
xcrun swiftc -swift-version 6 -O -I "$module" -I "$bin/HiveEngine.build" Scripts/RigBenchmark.swift \
  "$module/Hive.o" "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$out/rig-benchmark"
if [[ "${HIVE_RIG_NATIVE_ONLY:-0}" == 1 ]]; then
  "$out/rig-benchmark" "$out" --native-only
  exit 0
fi
"$out/rig-benchmark" "$out"
if [[ -n "${1:-}" ]]; then
  node Scripts/benchmark-rig-delivery.mjs "$1" "$out"
fi
