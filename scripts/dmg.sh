#!/bin/bash
# Builds build/Jogwheel.dmg, the download people install from. Works on Apple silicon and Intel Macs.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/bundle.sh --universal
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
chmod 755 "$folder"
cp -R build/Jogwheel.app "$folder/"
ln -s /Applications "$folder/Applications"
hdiutil create -quiet -ov -format UDZO -volname Jogwheel -srcfolder "$folder" build/Jogwheel.dmg
hdiutil verify -quiet build/Jogwheel.dmg
echo "Built build/Jogwheel.dmg"
