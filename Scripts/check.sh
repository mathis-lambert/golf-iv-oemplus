#!/bin/bash
# Visual checks on the real application sources. Usage: Scripts/check.sh look|viewport|journey|pace [options]
set -euo pipefail
cd "$(dirname "$0")/.."
name=${1:?look, viewport, journey ou pace}
shift
test -f "Scripts/checks/$name.swift"
binary=.build/checks/$name
# GOLFIV_SKIP_BUILD=1 reuses the last build, to run several selections side by side.
if [ -z "${GOLFIV_SKIP_BUILD:-}" ]; then
swift build
products=$(swift build --show-bin-path)
mkdir -p .build/checks
ln -sfn "$products/GolfIV_GolfCore.bundle" .build/checks/GolfIV_GolfCore.bundle
sources=()
while IFS= read -r file; do sources+=("$file"); done < <(find Sources/GolfApp -name '*.swift' ! -name Entry.swift ! -name Updater.swift)
# shellcheck disable=SC2086 # several flags
swiftc -j 8 ${GOLFIV_FLAGS:-} -parse-as-library -swift-version 6 \
    -I "$products" "$products"/{GolfCore,Connectors,Tuning,Agent}.o \
    "${sources[@]}" Scripts/checks/Support.swift "Scripts/checks/$name.swift" -o "$binary"
fi
# The application data of the owner is never opened.
GOLFIV_DATA=$(mktemp -d "${TMPDIR:-/tmp}/Golf-Test-XXXXXX")
export GOLFIV_DATA
trap 'rm -rf "$GOLFIV_DATA"' EXIT
"$binary" "$@"
