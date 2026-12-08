#!/usr/bin/env bash
# Builds AppIcon.iconset and AppIcon.icns from gitwork-icon-1024.png (macOS: sips, iconutil).
# Render gitwork-icon.svg to gitwork-icon-1024.png first, with any SVG renderer.
set -euo pipefail
cd "$(dirname "$0")"
src=gitwork-icon-1024.png
set=AppIcon.iconset
rm -rf "$set" && mkdir "$set"
for spec in 16:icon_16x16 32:icon_16x16@2x 32:icon_32x32 64:icon_32x32@2x 128:icon_128x128 \
  256:icon_128x128@2x 256:icon_256x256 512:icon_256x256@2x 512:icon_512x512; do
  sips -z "${spec%%:*}" "${spec%%:*}" "$src" --out "$set/${spec#*:}.png" >/dev/null
done
cp "$src" "$set/icon_512x512@2x.png"
iconutil -c icns "$set" -o AppIcon.icns
echo "Built AppIcon.icns"
