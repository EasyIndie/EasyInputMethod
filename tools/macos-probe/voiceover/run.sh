#!/bin/bash
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd)
mode=p1
driver=check.py
if [[ ${1:-} == --practice ]]; then mode=p2; driver=practice.py; fi
out="$here/../../../platforms/macos/build/vo-$mode"
mkdir -p "$out"
cd "$out"
python3 -c 'import numpy'
if [[ $mode == p2 ]]; then python3 -B "$here/build-practice.py"; fi
clang -Wall -Werror -fobjc-arc -framework AppKit -framework CoreAudio "$here/Tap.m" -o tap
swiftc -warnings-as-errors "$here/Notice.swift" -o notice
./notice --unlocked || { echo "请解锁 Mac 后重试" >&2; exit 2; }
[[ $(./notice --state) == off ]] && ! pgrep -x VoiceOver >/dev/null || exit 2
pid=
cleanup_run() {
    trap - EXIT INT TERM
    if [[ -n "$pid" && $(pgrep -x VoiceOver || true) == "$pid" && $(./notice --state) == on ]]; then
        "$here/../cleanup-windows.sh" --voiceover-pid "$pid"
    fi
    for i in {1..35}; do
        if [[ $i == 15 && $(pgrep -x VoiceOver || true) == "$pid" && $(./notice --state) == on ]]; then
            "$here/../cleanup-windows.sh" --voiceover-pid "$pid"
        fi
        if [[ $(./notice --state) == off ]] && ! pgrep -x VoiceOver >/dev/null; then
            echo "旁白已关闭"
            return
        fi
        sleep 1
    done
    echo "旁白未恢复" >&2
    exit 3
}
trap cleanup_run EXIT INT TERM
open /System/Library/CoreServices/VoiceOver.app
for i in {1..45}; do
    pid=$(pgrep -x VoiceOver || true)
    if [[ -n "$pid" && $(./notice --state) == on ]]; then break; fi
    sleep 1
done
[[ -n "$pid" && $(./notice --state) == on ]]
sleep 15
./notice --unlocked
python3 -Bu "$here/$driver" "$pid" 2>&1 | tee "result-$(date +%Y%m%d-%H%M%S).log"
