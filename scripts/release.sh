#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILT="$ROOT/build/Claude Git Sync.app"
BIN="$BUILT/Contents/MacOS/ClaudeGitSync"
TARGET="/Applications/Claude Git Sync.app"
DMG="${DMG:-$HOME/Desktop/Claude Git Sync.dmg}"
INSTALL=0
PACKAGE=0
for word in "$@"; do
  case "$word" in
    install|kur) INSTALL=1 ;;
    dmg) PACKAGE=1 ;;
    *) echo "Usage: scripts/release.sh [install] [dmg]" >&2; exit 2 ;;
  esac
done
WORK="$(mktemp -d "${TMPDIR:-/tmp}/claude-git-sync-release.XXXXXX")"
trap 'hdiutil detach -quiet "$WORK/bak" 2>/dev/null || true; rm -rf "${WORK:?}"' EXIT
START=$(date +%s)

"$ROOT/build.sh" | tail -1

echo "Running the test suites at once (two Macs, edge cases, other hosts$([ $PACKAGE = 1 ] && echo ', DMG'))…"
CGS_BINARY="$BIN" python3 -I "$ROOT/scripts/trials/two_macs.py" "$WORK/iki" > "$WORK/iki.log" 2>&1 &
TWO=$!
CGS_BINARY="$BIN" python3 -I "$ROOT/scripts/trials/edge_cases.py" "$WORK/uc" > "$WORK/uc.log" 2>&1 &
EDGE=$!
CGS_BINARY="$BIN" python3 -I "$ROOT/scripts/trials/other_host.py" "$WORK/baska" > "$WORK/baska.log" 2>&1 &
OTHER=$!
PACK=""
if [ $PACKAGE = 1 ]; then
  "$ROOT/scripts/make_dmg.sh" "$WORK/Claude Git Sync.dmg" > /dev/null &
  PACK=$!
fi
FAILED=0
wait $TWO || FAILED=1
wait $EDGE || FAILED=1
wait $OTHER || FAILED=1
[ -n "$PACK" ] && { wait $PACK || FAILED=1; }
tail -1 "$WORK/iki.log"
tail -1 "$WORK/uc.log"
tail -1 "$WORK/baska.log"
if [ $FAILED = 1 ]; then
  echo "The tests or the DMG failed; nothing was installed." >&2
  grep -h -A 6 "TUTMADI\|Traceback" "$WORK"/*.log | head -60 >&2
  exit 1
fi

INSTALLER=""
if [ $INSTALL = 1 ]; then
  python3 -I - "$BUILT" "$TARGET" <<'PY' &
import fcntl, os, shutil, subprocess, sys, time
source, target = sys.argv[1], sys.argv[2]
binary = target + "/Contents/MacOS/ClaudeGitSync"
running = lambda: [int(p) for p in subprocess.run(["pgrep", "-f", binary + "$"], capture_output=True, text=True).stdout.split()]
handle = open(os.path.expanduser("~/.local/share/claude-git-sync/lock"), "a")
try:
    fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    sys.exit("A sync is running; not installed")
if running():
    subprocess.run(["osascript", "-e", 'quit app id "com.sefagurel.claude-git-sync"'], check=False)
    for _ in range(100):
        if not running():
            break
        time.sleep(0.1)
    if running():
        sys.exit(f"The old app didn't quit; not installed: {running()}")
shutil.rmtree(target, ignore_errors=True)
subprocess.run(["ditto", source, target], check=True)
fcntl.flock(handle, fcntl.LOCK_UN)
handle.close()
subprocess.run(["open", target], check=True)
for _ in range(50):
    if running():
        break
    time.sleep(0.1)
same = subprocess.run(["cmp", "-s", source + "/Contents/MacOS/ClaudeGitSync", binary]).returncode == 0
alive = running()
print(f"Installed, {f'opened (process {alive[0]})' if alive else 'but the app DID NOT STAY OPEN'}; the file {'matches' if same else 'DOES NOT MATCH'} the build")
sys.exit(0 if same and alive else 1)
PY
  INSTALLER=$!
fi

if [ $PACKAGE = 1 ]; then
  mv -f "$WORK/Claude Git Sync.dmg" "$DMG"
  hdiutil verify -quiet "$DMG"
  mkdir -p "$WORK/bak"
  hdiutil attach -quiet -readonly -nobrowse -mountpoint "$WORK/bak" "$DMG"
  if cmp -s "$WORK/bak/Claude Git Sync.app/Contents/MacOS/ClaudeGitSync" "$BIN"; then
    echo "DMG ready and verified: $DMG ($(du -h "$DMG" | cut -f1))"
  else
    echo "The app in the DMG doesn't match the build" >&2
    FAILED=1
  fi
  hdiutil detach -quiet "$WORK/bak"
fi
[ -n "$INSTALLER" ] && { wait $INSTALLER || FAILED=1; }
echo "Done: $(( $(date +%s) - START )) s"
exit $FAILED
