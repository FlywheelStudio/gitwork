#!/bin/zsh
# Builds Gitwork.app from the SwiftPM package (no Xcode project, as flo-state does).
#
#   scripts/bundle.sh                 release build, ad-hoc signed
#   DEVELOPER_ID="Developer ID Application: …" scripts/bundle.sh   signed for distribution
#   SIGN_IDENTITY="Apple Development: …" scripts/bundle.sh          local builds the Keychain keeps trusting
#
# Output: $OUT/Gitwork.app (default ~/Library/Caches/gitwork-mac/dist, outside iCloud-synced folders).
set -euo pipefail
cd "${0:A:h}/.."

SCRATCH="${SWIFT_SCRATCH:-$HOME/Library/Caches/gitwork-mac}"
OUT="${OUT:-$SCRATCH/dist}"
VERSION="${VERSION:-0.1.0}"
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
ARCHS="${ARCHS:-arm64 x86_64}"

args=(-c release --disable-index-store --scratch-path "$SCRATCH" --product Gitwork)
for a in ${=ARCHS}; do args+=(--arch "$a"); done
swift build "${args[@]}"
BIN="$(swift build "${args[@]}" --show-bin-path)/Gitwork"

APP="$OUT/Gitwork.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Gitwork"
strip -x "$APP/Contents/MacOS/Gitwork" 2>/dev/null || true
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/" && \
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  codesign --force --options runtime --timestamp --entitlements Resources/Gitwork.entitlements --sign "$DEVELOPER_ID" "$APP"
elif [[ -n "${SIGN_IDENTITY:-}" ]]; then
  # Local builds: a stable identity (e.g. "Apple Development: …") keeps the Keychain from asking
  # again after every rebuild, which an ad-hoc signature does.
  codesign --force --options runtime --entitlements Resources/Gitwork.entitlements --sign "$SIGN_IDENTITY" "$APP"
else
  codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"
echo "$APP ($(du -sh "$APP" | cut -f1))"
