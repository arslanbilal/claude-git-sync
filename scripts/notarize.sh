#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IDENTITY="${SIGN_IDENTITY:-}"
PROFILE="${NOTARY_PROFILE:-}"
if [ -z "$IDENTITY" ] || [ -z "$PROFILE" ]; then
  echo "Usage: SIGN_IDENTITY='Developer ID Application: Name (TEAMID)' NOTARY_PROFILE=<notarytool keychain profile> scripts/notarize.sh [output.dmg]" >&2
  exit 2
fi
APP="$ROOT/build/Claude Git Sync.app"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$ROOT/Resources/Info.plist")"
OUT="${1:-$ROOT/build/Claude-Git-Sync-$VERSION.dmg}"
[ -d "$APP" ] || "$ROOT/build.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/claude-git-sync-notarize.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
SIGNED="$WORK/app/Claude Git Sync.app"
mkdir -p "$WORK/app"
ditto "$APP" "$SIGNED"

notarize() {
  local result
  result="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1)"
  echo "$result" | tail -4
  echo "$result" | grep -q "status: Accepted" || { echo "Notarization failed for $1" >&2; exit 1; }
}

echo "Signing…"
if [ -f "$SIGNED/Contents/MacOS/cc-same" ]; then
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$SIGNED/Contents/MacOS/cc-same"
fi
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$SIGNED"
codesign --verify --strict --deep --verbose=1 "$SIGNED"

echo "Notarizing the app…"
ditto -c -k --keepParent "$SIGNED" "$WORK/app.zip"
notarize "$WORK/app.zip"
xcrun stapler staple -q "$SIGNED"

echo "Building the DMG…"
mkdir -p "$WORK/dmg"
ditto "$SIGNED" "$WORK/dmg/Claude Git Sync.app"
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -quiet -volname "Claude Git Sync" -srcfolder "$WORK/dmg" -format UDZO -ov "$OUT"
codesign --force --timestamp --sign "$IDENTITY" "$OUT"

echo "Notarizing the DMG…"
notarize "$OUT"
xcrun stapler staple -q "$OUT"
spctl --assess --type open --context context:primary-signature --verbose=1 "$OUT"
spctl --assess --type execute --verbose=1 "$SIGNED"
echo "Ready: $OUT"
