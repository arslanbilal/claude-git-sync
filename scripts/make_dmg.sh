#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Claude Git Sync.app"
OUT="${1:-$ROOT/build/Claude Git Sync.dmg}"
[ -d "$APP" ] || { echo "Önce ./build.sh çalıştırın" >&2; exit 1; }
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/claude-git-sync-dmg.XXXXXX")"
trap 'rm -rf "${STAGE:?}"' EXIT
ditto "$APP" "$STAGE/Claude Git Sync.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Claude Git Sync" -srcfolder "$STAGE" -format UDZO -ov "$OUT"
echo "Hazır: $OUT"
