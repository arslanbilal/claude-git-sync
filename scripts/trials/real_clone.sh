#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BOX="${1:?boş bir klasör verin}"
BINARY="${2:-$ROOT/build/trial/ClaudeGitSync}"
HERE="$HOME"
USER_A="$(basename "$HERE")"
USER_B="baska"

if [ -e "$BOX" ] && [ -n "$(ls -A "$BOX" 2>/dev/null)" ]; then
  echo "klasör boş değil: $BOX" >&2
  exit 1
fi
mkdir -p "$BOX"
BOX="$(cd "$BOX" && pwd)"
REMOTE="file://$BOX/remote.git"

sync_mac() {
  local name=$1 home=$2
  shift 2
  /usr/bin/time -p "$BINARY" --cli sync --root "$BOX/$name" --home "$home" --remote "$REMOTE" --host "$name" --claude closed "$@" 2>&1 | grep -v '^…' || true
}

echo "== gerçek verinin kopyası alınıyor (APFS klonu, yer kaplamaz) =="
mkdir -p "$BOX/macA/.claude" "$BOX/macA/Library/Application Support/Claude"
cp -cR "$HERE/.claude/projects" "$BOX/macA/.claude/projects"
cp -cR "$HERE/.claude/file-history" "$BOX/macA/.claude/file-history"
cp -cR "$HERE/Library/Application Support/Claude/claude-code-sessions" "$BOX/macA/Library/Application Support/Claude/claude-code-sessions"
find "$BOX/macA" -name '.cgs-tmp-*' -delete
echo "dosya: $(find "$BOX/macA/.claude" -type f | wc -l | tr -d ' ')  boyut: $(du -sh "$BOX/macA/.claude" | cut -f1)"

git init -q --bare -b main "$BOX/remote.git"
git -C "$BOX/remote.git" config uploadpack.allowFilter true
git -C "$BOX/remote.git" config uploadpack.allowAnySHA1InWant true
git -C "$BOX/remote.git" config receive.autogc false
git -C "$BOX/remote.git" config gc.auto 0
git -C "$BOX/remote.git" config maintenance.auto false

echo
echo "== 1) ilk yükleme (her şey) =="
sync_mac macA "/Users/$USER_A"
echo "uzak depo: $(du -sh "$BOX/remote.git" | cut -f1), commit: $(git -C "$BOX/remote.git" rev-list --count main), parça: $(git -C "$BOX/remote.git" ls-tree -r main | wc -l | tr -d ' ')"
echo "bu Mac'teki çalışma deposu: $(du -sh "$BOX/macA/.local/share/claude-git-sync/repo.git" | cut -f1)"

echo
echo "== 2) değişiklik yokken yeniden =="
sync_mac macA "/Users/$USER_A"

echo
echo "== 3) üç konuşma uzadı (5 MB, 300 KB, 20 KB) =="
ALL_BIG=($(find "$BOX/macA/.claude/projects" -maxdepth 2 -name '*.jsonl' -size +100M | sort))
BIG=("${(@)ALL_BIG[1,3]}")
head -c 5000000 "${BIG[1]}" | tr '\n' ' ' > "$BOX/ek1"; echo >> "$BOX/ek1"
head -c 300000 "${BIG[2]}" | tr '\n' ' ' > "$BOX/ek2"; echo >> "$BOX/ek2"
head -c 20000 "${BIG[3]}" | tr '\n' ' ' > "$BOX/ek3"; echo >> "$BOX/ek3"
cat "$BOX/ek1" >> "${BIG[1]}"
cat "$BOX/ek2" >> "${BIG[2]}"
cat "$BOX/ek3" >> "${BIG[3]}"
BEFORE=$(du -sk "$BOX/remote.git" | cut -f1)
sync_mac macA "/Users/$USER_A"
echo "uzak depo büyümesi: $(( $(du -sk "$BOX/remote.git" | cut -f1) - BEFORE )) KB (eklenen ham veri 5320 KB)"

echo
echo "== 4) öteki Mac (kullanıcı adı başka): dosyaların çoğu zaten var, biri eksik, biri kısa, biri daha uzun =="
mkdir -p "$BOX/macB/.claude/projects"
for dir in "$BOX/macA/.claude/projects"/*(/); do
  key="$(basename "$dir")"
  case "$key" in
    "-Users-$USER_A") target="-Users-$USER_B" ;;
    "-Users-$USER_A-"*) target="-Users-$USER_B${key#-Users-$USER_A}" ;;
    *) target="$key" ;;
  esac
  cp -cR "$dir" "$BOX/macB/.claude/projects/$target"
done
cp -cR "$BOX/macA/.claude/file-history" "$BOX/macB/.claude/file-history"
B_BIG=("${(@)BIG//macA/macB}")
B_BIG=("${(@)B_BIG//-Users-$USER_A/-Users-$USER_B}")
SUM_MISSING=$(shasum -a 256 "${BIG[1]}" | cut -d' ' -f1)
SUM_SHORT=$(shasum -a 256 "${BIG[2]}" | cut -d' ' -f1)
rm -f "${B_BIG[1]:?}"
SHORT_SIZE=$(( $(stat -f %z "${B_BIG[2]}") - 40000000 ))
head -c "$SHORT_SIZE" "${B_BIG[2]}" > "$BOX/kisa" && mv "$BOX/kisa" "${B_BIG[2]}"
printf '{"type":"user","ek":"oteki mac"}\n' >> "${B_BIG[3]}"
sync_mac macB "/Users/$USER_B"
[ "$(shasum -a 256 "${B_BIG[1]}" | cut -d' ' -f1)" = "$SUM_MISSING" ] && echo "eksik dosya inince aynı: evet" || echo "eksik dosya inince aynı: HAYIR"
[ "$(shasum -a 256 "${B_BIG[2]}" | cut -d' ' -f1)" = "$SUM_SHORT" ] && echo "kısa dosya tamamlanınca aynı: evet" || echo "kısa dosya tamamlanınca aynı: HAYIR"
echo "öteki Mac'te eklenen kayıt: $(find "$BOX/macB/Library" -name 'local_*.json' 2>/dev/null | wc -l | tr -d ' ')"

echo
echo "== 5) ilk Mac öteki Mac'in eklediğini alır =="
sync_mac macA "/Users/$USER_A"
cmp "${BIG[3]}" "${B_BIG[3]}" && echo "iki Mac'te aynı: evet"

echo
echo "== son durum =="
echo "uzak depo: $(du -sh "$BOX/remote.git" | cut -f1), commit: $(git -C "$BOX/remote.git" rev-list --count main)"
echo "geçici dosya kaldı mı: $(find "$BOX/macA" "$BOX/macB" -name '.cgs-tmp-*' | wc -l | tr -d ' ')"
git -C "$BOX/remote.git" fsck --no-dangling 2>&1 | tail -1
