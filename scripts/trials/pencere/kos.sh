#!/bin/zsh
WORK="${1:?Kullanım: kos.sh <çalışma klasörü> <ad> <adımlar.json> [DEĞİŞKEN=değer …]}"
name=$2; steps=$3; shift 3
out="$WORK/goruntu/$name"; rm -rf "$out"; mkdir -p "$out"
home=$(print -r -- "$WORK/ev/Air" | sed 's|^/private/tmp/|/tmp/|')
env CGS_OUT="$out" CGS_STEPS="$steps" CFFIXED_USER_HOME="$home" "$@" "$WORK/Surucu.app/Contents/MacOS/ClaudeGitSync" >/dev/null 2>"$out/hata.txt"
ls "$out" | grep -v hata.txt | tr '\n' ' '; echo
[ -f "$out/log.txt" ] && cut -c1-900 "$out/log.txt" | head -40
grep -v "^$" "$out/hata.txt" | tail -3 | cut -c1-300
