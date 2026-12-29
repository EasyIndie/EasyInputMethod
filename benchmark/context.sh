#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
[[ $1 == --foreground && ( $# == 1 || ( $# == 2 && $2 == --control ) ) ]] || exit 64
probe=tools/macos-probe
if pgrep -x keytopid >/dev/null || pgrep -f 'lampyris-imetype.app/Contents/MacOS/imetype' >/dev/null; then exit 78; fi
mkdir -p benchmark/out
out=$(mktemp -d "$PWD/benchmark/out/context.XXXXXX")
echo "$out"
trap '"$probe/cleanup-windows.sh" --out "$out" --processes-only' EXIT
trap 'exit 78' INT TERM
make -C "$probe" bin/tissrc bin/keytopid bin/footprint
"$probe/bin/keytopid" --check-access
app="$out/Context.app"
mkdir -p "$app/Contents/MacOS"
swiftc -O -warnings-as-errors benchmark/context.swift -o "$app/Contents/MacOS/Context"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Context</string>
<key>CFBundleIdentifier</key><string>cn.jokerhub.probe.context</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
caffeinate -di python3 benchmark/context_run.py "$out" "${@:2}"
