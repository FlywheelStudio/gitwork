#!/bin/zsh
# Builds Gitwork.app from the SwiftPM package (no Xcode project, as flo-state does).
#
#   scripts/bundle.sh                 release build, ad-hoc signed
#   DEVELOPER_ID="Developer ID Application: …" scripts/bundle.sh   signed for distribution
#   SIGN_IDENTITY="Apple Development: …" scripts/bundle.sh          local builds the Keychain keeps trusting
#   SPARKLE_PUBLIC_KEY=<base64 EdDSA key>                           turns the updater on (decision 041)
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
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/Gitwork" 2>/dev/null

# Sparkle (decision 041). ditto keeps the Versions/ symlinks. The app is not sandboxed, so Sparkle's
# XPC services are unused; headers are build-time only.
FW="$APP/Contents/Frameworks/Sparkle.framework"
mkdir -p "$APP/Contents/Frameworks"
ditto "${BIN:h}/Sparkle.framework" "$FW"
rm -rf "$FW"/Versions/B/{XPCServices,Headers,PrivateHeaders,Modules} "$FW"/{XPCServices,Headers,PrivateHeaders,Modules}
LICENSE_SRC="$SCRATCH/artifacts/sparkle/Sparkle/LICENSE"
cp "$LICENSE_SRC" "$APP/Contents/Resources/Sparkle-LICENSE.txt"   # MIT: ship the notice

KEY="${SPARKLE_PUBLIC_KEY:-}"
[[ "$KEY" =~ '^[A-Za-z0-9+/=]*$' ]] || { echo "SPARKLE_PUBLIC_KEY is not base64" >&2; exit 1; }
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" -e "s|__SPARKLE_PUBLIC_KEY__|$KEY|" Resources/Info.plist > "$APP/Contents/Info.plist"
[[ -n "$KEY" ]] || echo "note: no SPARKLE_PUBLIC_KEY; this build has no updater" >&2
[[ -f Resources/AppIcon.icns ]] && cp Resources/AppIcon.icns "$APP/Contents/Resources/" && \
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [[ -n "${DEVELOPER_ID:-}" ]]; then
  sign=(--force --options runtime --timestamp --sign "$DEVELOPER_ID")
elif [[ -n "${SIGN_IDENTITY:-}" ]]; then
  # Local builds: a stable identity (e.g. "Apple Development: …") keeps the Keychain from asking
  # again after every rebuild, which an ad-hoc signature does.
  sign=(--force --options runtime --sign "$SIGN_IDENTITY")
else
  sign=(--force --sign -)
fi
# Inside out, no --deep: Sparkle's helpers, the framework, then the app.
codesign "${sign[@]}" "$FW/Versions/B/Autoupdate"
codesign "${sign[@]}" "$FW/Versions/B/Updater.app"
codesign "${sign[@]}" "$FW"
codesign "${sign[@]}" --entitlements Resources/Gitwork.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "$APP ($(du -sh "$APP" | cut -f1))"
