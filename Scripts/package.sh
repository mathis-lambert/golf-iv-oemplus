#!/bin/bash
# Builds the app bundle. Usage: Scripts/package.sh [bundle name]. Name another bundle while the usual one is open.
# The release workflow sets VERSION, BUILD, ARCHS ("arm64 x86_64") and SIGN_IDENTITY (Developer ID).
# Without them: a development build for this Mac, with a local signature.
set -euo pipefail
cd "$(dirname "$0")/.."
bundle=${1:-Golf IV.app}
app="$bundle/Contents"
if pgrep -qf "$PWD/$bundle/Contents/MacOS/"; then echo "$bundle est ouverte, quitte-la d’abord." >&2; exit 1; fi

flags=(-c release -debug-info-format none)
for arch in ${ARCHS:-}; do flags+=(--arch "$arch"); done
swift build "${flags[@]}"
products=$(swift build "${flags[@]}" --show-bin-path)

# A fresh bundle, so that removed resources do not linger.
rm -rf "$bundle"
mkdir -p "$app/Frameworks" "$app/Helpers" "$app/MacOS" "$app/Resources"
cp "$products/GolfApp" "$app/MacOS/"
# The command line speaks to the app that carries it.
cp "$products/golfiv" "$app/Helpers/"
ditto "$products/Sparkle.framework" "$app/Frameworks/Sparkle.framework"
# These services only serve sandboxed apps.
rm -rf "$app/Frameworks/Sparkle.framework/"{,Versions/B/}XPCServices
for name in GolfApp GolfCore; do ditto "$products/GolfIV_$name.bundle" "$app/Resources/GolfIV_$name.bundle"; done
cp App/Golf.icns "$app/Resources/"
cp App/Info.plist "$app/"
if [[ -n "${VERSION:-}" ]]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Info.plist"
  plutil -replace CFBundleVersion -string "${BUILD:?}" "$app/Info.plist"
fi

sign=(codesign --force --sign "${SIGN_IDENTITY:--}")
if [[ -n "${SIGN_IDENTITY:-}" ]]; then sign+=(--options runtime --timestamp); fi
for part in Versions/B/Autoupdate Versions/B/Updater.app ""; do "${sign[@]}" "$app/Frameworks/Sparkle.framework/$part"; done
"${sign[@]}" "$app/Helpers/golfiv"
"${sign[@]}" "$bundle"
codesign --verify --deep --strict "$bundle"
