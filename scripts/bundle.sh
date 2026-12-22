#!/bin/bash
# Builds build/Jogwheel.app. Pass --universal to support Intel Macs too.
# Set VERSION to put that version number in the app; release.sh does.
# Set SIGN_ID to a "Developer ID Application" identity to sign for real; the default is ad-hoc.
set -euo pipefail
cd "$(dirname "$0")/.."
args=(-c release --product Jogwheel)
if [[ "${1:-}" == "--universal" ]]; then args+=(--arch arm64 --arch x86_64); fi
swift build "${args[@]}"
app=build/Jogwheel.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build "${args[@]}" --show-bin-path)/Jogwheel" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
if [[ -n "${VERSION:-}" ]]; then
  for key in CFBundleShortVersionString CFBundleVersion; do plutil -replace $key -string "$VERSION" "$app/Contents/Info.plist"; done
fi
cp Resources/nowplaying.js Resources/ChicagoFLF.ttf "$app/Contents/Resources/"
if [[ -f Resources/AppIcon.icns ]]; then cp Resources/AppIcon.icns "$app/Contents/Resources/"; fi
codesign --force --options runtime --entitlements Resources/Jogwheel.entitlements --sign "${SIGN_ID:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
