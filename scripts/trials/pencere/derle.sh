#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
WORK="${1:?Kullanım: derle.sh <çalışma klasörü>}"
APP="$WORK/Surucu.app"
mkdir -p "$APP/Contents/MacOS"
sed 's|com.sefagurel.claude-git-sync|com.sefagurel.claude-git-sync.deneme|' "$ROOT/Resources/Info.plist" > "$APP/Contents/Info.plist"
xcrun swiftc -swift-version 5 -parse-as-library -Onone -target "$(uname -m)-apple-macos26.0" -module-name ClaudeGitSync -framework AppKit -framework SwiftUI \
  $(ls "$ROOT"/Sources/*.swift | grep -v "/Entry.swift") "$ROOT/scripts/trials/pencere/surucu.swift" -o "$APP/Contents/MacOS/ClaudeGitSync"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1
echo "$APP"
