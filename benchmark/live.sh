#!/bin/bash
# Explicit, foreground-only replay. Run in a disposable macOS test account.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
probe=tools/macos-probe
[[ $# == 6 && "$1" == "--foreground" ]] || {
    echo "用法：bash benchmark/live.sh --foreground 产品ID 版本 输入源ID wubi或mixed 轮数" >&2
    exit 64
}
if pgrep -f 'lampyris-imetype.app/Contents/MacOS/imetype' >/dev/null || pgrep -x keytopid >/dev/null; then
    echo "已有输入探针运行，停止" >&2
    exit 78
fi
make -C "$probe" bin/imetype bin/tissrc bin/keytopid
"$probe/bin/keytopid" --check-access
current() { "$probe/bin/tissrc" list | awk '$1 == "current" {print $2}'; }
[[ -n "$4" && "$(current)" == "$4" ]] || { echo "请先手动确认输入源和模式" >&2; exit 78; }
mkdir -p benchmark/out
out=$(mktemp -d "$PWD/benchmark/out/live.XXXXXX")
echo "$out"
cleanup() {
    "$probe/cleanup-windows.sh" --out "$out" --processes-only >&2
    [[ "$(current)" == "$4" ]] || { echo "输入源发生变化，请核对" >&2; exit 78; }
}
trap 'cleanup "$@"' EXIT
trap 'exit 78' INT TERM
app=/tmp/lampyris-imetype.app
if [[ -e "$app" || -L "$app" ]]; then
    [[ -O "$app" && ! -L "$app" ]] && cmp -s "$probe/bin/imetype" "$app/Contents/MacOS/imetype" || {
        echo "临时探针与本次构建不一致，停止" >&2
        exit 78
    }
else
    APP="$app" "$probe/build-imetype-app.sh"
fi
python3 benchmark/live.py "$out" "$2" "$3" "$4" "$5" "$6"
