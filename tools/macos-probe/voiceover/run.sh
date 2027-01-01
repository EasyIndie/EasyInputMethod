#!/bin/bash
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd)
mode=p1
driver=check.py
case "${1:-}" in
    --practice|--compare) mode=p2; driver=practice.py ;;
    "") ;;
    *) echo "用法：run.sh [--practice|--compare]" >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || exit 2
out="$here/../../../platforms/macos/build/vo-$mode"
mkdir -p "$out"
cd "$out"
python3 -c 'import numpy'
if [[ $mode == p2 ]]; then python3 -B "$here/build-practice.py"; fi
clang -Wall -Werror -fobjc-arc -framework AppKit -framework CoreAudio "$here/Tap.m" -o tap
swiftc -warnings-as-errors "$here/Notice.swift" -o notice
swiftc -warnings-as-errors "$here/Guard.swift" -o guard-ui
./notice --unlocked || { echo "请解锁 Mac 后重试" >&2; exit 2; }
[[ $(./notice --state) == off ]] && ! pgrep -x VoiceOver >/dev/null || exit 2
pid=
guard_dir=$(mktemp -d "$out/guard.XXXXXXXX")
guard_pid=
check_environment() {
    if [[ -e "$guard_dir/blocked" ]] || ! kill -0 "$guard_pid" 2>/dev/null; then
        echo "BLOCKED 旁白测试环境失去隔离" >&2
        exit 4
    fi
}
stop_guard() {
    touch "$guard_dir/stop"
    if [[ -n "$guard_pid" ]]; then wait "$guard_pid" || true; fi
}
cleanup_run() {
    local result=$?
    trap - EXIT INT TERM
    set +e
    if [[ -e "$guard_dir/blocked" ]] || ! kill -0 "$guard_pid" 2>/dev/null; then
        echo "BLOCKED 环境干扰，忽略本轮匹配结果" >&2
        result=4
    fi
    if [[ -n "$pid" && $(pgrep -x VoiceOver || true) == "$pid" && $(./notice --state) == on ]]; then
        "$here/../cleanup-windows.sh" --voiceover-pid "$pid"
    fi
    for i in {1..35}; do
        if [[ $i == 15 && $(pgrep -x VoiceOver || true) == "$pid" && $(./notice --state) == on ]]; then
            "$here/../cleanup-windows.sh" --voiceover-pid "$pid"
        fi
        if [[ $(./notice --state) == off ]] && ! pgrep -x VoiceOver >/dev/null; then
            echo "旁白已关闭"
            stop_guard
            exit "$result"
        fi
        sleep 1
    done
    echo "旁白未恢复" >&2
    stop_guard
    exit 3
}
trap cleanup_run EXIT INT TERM
./guard-ui "$guard_dir" &
guard_pid=$!
for i in {1..100}; do
    check_environment
    [[ -e "$guard_dir/ready" ]] && break
    sleep 0.1
done
[[ -e "$guard_dir/ready" ]] || { echo "BLOCKED 无法取得前台焦点"; exit 4; }
echo "中性测试窗已取得焦点"
check_environment
[[ $(./notice --state) == off ]] && ! pgrep -x VoiceOver >/dev/null || exit 2
check_environment
open /System/Library/CoreServices/VoiceOver.app
for i in {1..45}; do
    pid=$(pgrep -x VoiceOver || true)
    if [[ -n "$pid" && $(./notice --state) == on ]]; then check_environment; break; fi
    sleep 1
done
[[ -n "$pid" && $(./notice --state) == on ]]
for i in {1..15}; do check_environment; sleep 1; done
./notice --unlocked
check_environment
python3 -Bu "$here/$driver" "$pid" "$guard_dir" "$guard_pid" "$@" 2>&1 | tee "result-$(date +%Y%m%d-%H%M%S).log"
