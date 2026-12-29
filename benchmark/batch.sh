#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
[[ $# -ge 1 && $1 == --foreground && ( $# == 1 || ( $# == 2 && ( $2 == --words || $2 == --recovery || $2 == --choices || $2 == --resources || $2 == --speed || $2 == --endurance ) ) ) ]] || exit 64
probe=tools/macos-probe
if pgrep -f 'lampyris-imetype.app/Contents/MacOS/imetype' >/dev/null || pgrep -x keytopid >/dev/null; then exit 78; fi
make -C "$probe" bin/footprint bin/imetype bin/tissrc bin/keytopid
"$probe/bin/keytopid" --check-access
mkdir -p benchmark/out
if [[ ${2:-} == --endurance ]]; then
    swiftc -O -warnings-as-errors benchmark/rusage.swift -o benchmark/out/rusage
fi
out=$(mktemp -d "$PWD/benchmark/out/panel.XXXXXX")
echo "$out"
app=/tmp/lampyris-imetype.app
if [[ -e "$app" || -L "$app" ]]; then echo "临时应用已存在，请检查归属"; exit 78; fi
trap '"$probe/cleanup-windows.sh" --out "$out" --processes-only; if [[ -O "$app" && ! -L "$app" ]]; then mv "$app" "$out/client.app"; fi' EXIT
trap 'exit 78' INT TERM
APP="$app" "$probe/build-imetype-app.sh"
caffeinate -di python3 benchmark/batch.py --foreground "$out" "${2:---simple}"
