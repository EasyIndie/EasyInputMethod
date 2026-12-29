#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
[[ $# -ge 1 && $1 == --foreground && ( $# == 1 || ( $# == 2 && ( $2 == --fixed || $2 == --switch || $2 == --entry || $2 == --glimmer || $2 == --extended ) ) ) ]] || exit 64
probe=tools/macos-probe
if pgrep -x keytopid >/dev/null || pgrep -f 'lampyris-imetype.app/Contents/MacOS/imetype' >/dev/null; then exit 78; fi
mkdir -p benchmark/out
out=$(mktemp -d "$PWD/benchmark/out/cross.XXXXXX")
echo "$out"
trap '"$probe/cleanup-windows.sh" --out "$out" --processes-only' EXIT
trap 'exit 78' INT TERM
make -C "$probe" bin/tissrc bin/keytopid bin/footprint
"$probe/bin/keytopid" --check-access
swiftc -O -warnings-as-errors benchmark/focus.swift -o "$out/focus"
caffeinate -di python3 benchmark/cross.py "$out" "${@:2}"
