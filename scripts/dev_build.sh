#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/dev/Claude Git Sync.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
xcrun swiftc -swift-version 5 -parse-as-library -Onone -target "$(uname -m)-apple-macos26.0" \
  -module-name ClaudeGitSync -framework AppKit -framework SwiftUI \
  "$ROOT"/Sources/*.swift -o "$APP/Contents/MacOS/ClaudeGitSync"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1
echo "$APP"
