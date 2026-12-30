#!/bin/bash
# Build a known prior source tree, separate from the current checkout. The
# 0.3.0 preview and this revision have identical Sources/ and Package.swift.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/hive-compat.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/previous" "$work/documents"
git archive d42738326d9ec82cc172133afd6e4f5d05f98e6c Package.swift Sources Tests | tar -xf - -C "$work/previous"
compile_hive_reader() {
    local root=$1 bin
    swift build --package-path "$root" --target Hive -Xswiftc -warnings-as-errors
    bin=$(swift build --package-path "$root" --show-bin-path)
    xcrun swiftc -parse-as-library -swift-version 6 -warnings-as-errors \
        -I "$bin/Modules" -I "$bin/HiveEngine.build" Scripts/CheckProjectRollback.swift \
        "$bin"/Hive.build/*.swift.o "$bin"/HiveEngine.build/*.cpp.o -lc++ -o "$2"
}
compile_hive_reader "$work/previous" "$work/old-reader"
compile_hive_reader "$PWD" "$work/new-reader"
files=()
while IFS= read -r -d '' path; do
    files+=("$path")
done < <(git ls-files -z -- 'Examples/*.hive' 'Examples/*.hivepack' 'web/*.hive' 'web/*.hivepack' 'Tests/HiveTests/Fixtures/Projects/*.hivepack')
"$work/new-reader" stage "$work/documents" "${files[@]}"
"$work/old-reader" edit "$work/documents" "${files[@]}"
"$work/new-reader" verify "$work/documents" "${files[@]}"
