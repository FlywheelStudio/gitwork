#!/bin/zsh
# Builds a Gitwork for Mac release: Developer ID signature, notarization, Sparkle appcast, Homebrew
# cask (decision 041). A dry run by default: it builds everything and prints the publish commands.
#
#   VERSION=0.2.0 scripts/release.sh             build, notarize, write appcast and cask; publish nothing
#   VERSION=0.2.0 scripts/release.sh --publish   also create the GitHub release and replace the appcast
#
# Needs:
#   DEVELOPER_ID         "Developer ID Application: …" (Keychain)
#   NOTARY_PROFILE       a profile from `xcrun notarytool store-credentials`
#   SPARKLE_PUBLIC_KEY   defaults to the release key below (public; the private half is in the
#                        owner's login Keychain, from `generate_keys`)
#   the EdDSA private key: in the login Keychain (generate_keys), or SPARKLE_KEY_FILE
# Rehearsal without an Apple account: SKIP_NOTARIZE=1 with SIGN_IDENTITY (never publishable).
set -euo pipefail
cd "${0:A:h}/.."

PUBLISH=0
[[ "${1:-}" == "--publish" ]] && PUBLISH=1
: "${VERSION:?set VERSION, e.g. VERSION=0.2.0}"
[[ "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || { echo "VERSION must be X.Y.Z" >&2; exit 1; }
export SPARKLE_PUBLIC_KEY="${SPARKLE_PUBLIC_KEY:-MSO7nA041TxCs1CJHPuGvwN+X2bvCzQIadWqvWwcdio=}"
if [[ -n "${SKIP_NOTARIZE:-}" ]]; then
  (( PUBLISH )) && { echo "SKIP_NOTARIZE builds are never published" >&2; exit 1; }
else
  : "${DEVELOPER_ID:?set DEVELOPER_ID}"
  : "${NOTARY_PROFILE:?set NOTARY_PROFILE}"
fi

REPO=FlywheelStudio/gitwork
TAG="mac-v$VERSION"
FEED_TAG=mac-appcast
SCRATCH="${SWIFT_SCRATCH:-$HOME/Library/Caches/gitwork-mac}"
OUT="$SCRATCH/release/$VERSION"
rm -rf "$OUT"
mkdir -p "$OUT/feed"

OUT="$OUT" VERSION="$VERSION" scripts/bundle.sh
APP="$OUT/Gitwork.app"
ZIP="$OUT/feed/Gitwork-$VERSION.zip"
ditto -c -k --keepParent "$APP" "$ZIP"

if [[ -z "${SKIP_NOTARIZE:-}" ]]; then
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP"
  rm "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  spctl --assess --type execute --verbose "$APP"
fi

# The appcast keeps earlier versions: start from the published one, if there is one.
curl -fsSL "https://github.com/$REPO/releases/download/$FEED_TAG/appcast.xml" -o "$OUT/feed/appcast.xml" 2>/dev/null \
  || rm -f "$OUT/feed/appcast.xml"
keyargs=()
[[ -n "${SPARKLE_KEY_FILE:-}" ]] && keyargs=(--ed-key-file "$SPARKLE_KEY_FILE")
"$SCRATCH/artifacts/sparkle/Sparkle/bin/generate_appcast" "${keyargs[@]}" \
  --download-url-prefix "https://github.com/$REPO/releases/download/$TAG/" "$OUT/feed"

SHA=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)
sed -e "s/__VERSION__/$VERSION/" -e "s/__SHA256__/$SHA/" packaging/gitwork.rb > "$OUT/gitwork.rb"

publish=(
  "gh release create $TAG $ZIP -R $REPO --title 'Gitwork for Mac $VERSION' --notes 'Gitwork for Mac $VERSION' --latest=false"
  "gh release view $FEED_TAG -R $REPO >/dev/null 2>&1 || gh release create $FEED_TAG -R $REPO --title 'Gitwork for Mac update feed' --notes 'Sparkle appcast for Gitwork for Mac. Do not delete.' --latest=false"
  "gh release upload $FEED_TAG $OUT/feed/appcast.xml -R $REPO --clobber"
)
echo
echo "Built $APP"
echo "Zip:     $ZIP (sha256 $SHA)"
echo "Appcast: $OUT/feed/appcast.xml"
echo "Cask:    $OUT/gitwork.rb (copy to the Homebrew tap: Casks/gitwork.rb)"
if (( PUBLISH )); then
  for c in "${publish[@]}"; do echo "+ $c"; eval "$c"; done
else
  echo "Dry run. To publish, rerun with --publish, which runs:"
  for c in "${publish[@]}"; do echo "  $c"; done
fi
