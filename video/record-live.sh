#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
app="$HOME/Library/Input Methods/Lampyris.app"
probe=tools/macos-probe
tag=$(python3 -c 'import json;print(json.load(open("video/release.json"))["tag"])')
sha=$(git rev-parse "$tag^{commit}")
[[ "$(cat "$app/Contents/Resources/SOURCE-COMMIT")" == "$sha" ]] || { echo "安装包版本不一致"; exit 1; }
codesign --verify --deep --strict "$app"
ime=$(pgrep -x Lampyris)
[[ "$(ps -p "$ime" -o comm=)" == "$app/Contents/MacOS/Lampyris" ]] || { echo "宿主身份不一致"; exit 1; }
if pgrep -f 'lampyris-imetype.app/Contents/MacOS/imetype' >/dev/null || pgrep -x keytopid >/dev/null; then
    echo "已有输入探针在运行，停止录制"; exit 1
fi
make -C "$probe" bin/keytopid bin/axtext bin/frontcheck bin/tissrc
"$probe/bin/keytopid" --check-access
mkdir -p video/out video/.cache
work=$(mktemp -d "$PWD/video/.cache/take.XXXXXX")
if [[ "${1:-}" == guide ]]; then
    config="$HOME/Library/Application Support/Lampyris/config.toml"
    "$probe/ime-state.sh" --snapshot "$work/state"
    grep -qx 'mode=mixed punctuation=chinese full_width=half chinese_variant=simplified' "$work/state" || {
        echo "请先确认混输、中文标点、半角和简体"; exit 1
    }
    shasum -a 256 "$config" > "$work/config.sha"
fi
cleanup() {
    if [[ -f "$work/config.sha" ]] && ! shasum -a 256 -c "$work/config.sha" >/dev/null; then
        echo "录制后配置发生变化，请核对输入模式、全半角、繁简、标点与学习区。" >&2
    fi
    if [[ -s "$work/pid" ]] && [[ "$(pgrep -x TextEdit || true)" == "$(cat "$work/pid")" ]]; then
        osascript - "$work/致谢.rtf" <<'APPLESCRIPT' || true
on run argv
    set targetPath to item 1 of argv
    tell application "TextEdit"
        repeat with doc in documents
            if path of doc is targetPath then
                close doc saving no
                exit repeat
            end if
        end repeat
    end tell
end run
APPLESCRIPT
        "$probe/cleanup-windows.sh" --out "$work" --quit-app TextEdit
    else
        "$probe/cleanup-windows.sh" --out "$work" --dry-run
    fi
}
trap cleanup EXIT
trap 'exit 1' INT TERM
swiftc -parse-as-library -warnings-as-errors video/Example.swift video/LiveTake.swift -o "$work/live"
"$work/live" "$work" "$ime" "${1:-live}"
dest="video/out/lampyris-${tag}-TextEdit.mp4"
if [[ "${1:-}" == guide ]]; then
    shasum -a 256 -c "$work/config.sha" >/dev/null
    dest="video/out/lampyris-${tag}-GuideTake.mp4"
    cp "$work/times.json" "${dest%.mp4}.times.json"
fi
cp "$work/take.mp4" "$dest"
python3 video/live-receipt.py "$dest" "$sha" "$app/Contents/MacOS/Lampyris"
echo "录制完成，请核对学习区、候选、上屏和隐私：$dest"
