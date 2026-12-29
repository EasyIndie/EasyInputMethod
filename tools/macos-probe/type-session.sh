#!/bin/sh
# 一次可复现的键入会话：起测试窗口 → 等它成为前台 → 投递按键（带前台校验与重试）→ 回读上屏文本。
# 报告188/189：`--hid` 投递面向"当前前台应用"，因此必须确认目标窗口就是前台，否则按键会落到别处。
# 用法：type-session.sh '<按键串>' [--settle 秒] [--source <输入源 id>]   （节奏：KEY_HOLD/KEY_INTERVAL）
set -u
PROBE="$(cd "$(dirname "$0")" && pwd)"
BIN="$PROBE/bin"
SOURCE="cn.jokerhub.inputmethod.Lampyris.default"
SETTLE=10
KEYS=""
RECOVERY=""
# 报告229：按键节奏可配。默认 200ms 按住 / 700ms 间隔是"最稳"的值；
# 久用（soak）需要更大音量时可以调小，但一轮的 keys_seen 必须仍是全量，否则就是截尾。
HOLD="${KEY_HOLD:-200}"
INTERVAL="${KEY_INTERVAL:-700}"
WAIT_ROUNDS="${KEY_WAIT_ROUNDS:-60}"
MAX_WAIT="${KEY_MAX_WAIT:-30}"

while [ $# -gt 0 ]; do
    case "$1" in
        --recovery) RECOVERY="$2"; shift 2 ;;
        --settle) SETTLE="$2"; shift 2 ;;
        --source) SOURCE="$2"; shift 2 ;;
        *) KEYS="$1"; shift ;;
    esac
done
[ -n "$KEYS" ] || { echo "usage: type-session.sh '<keys>' [--settle N] [--source id]"; exit 2; }

pkill -f 'lampyris-imetype.app/Contents/MacOS/imetype' 2>/dev/null
# 报告199：上次被打断的调用可能留下还在投递的 keytopid，它们会不断重置读出口、把新的测试窗口“喂”到超时。
pkill -f "$BIN/keytopid" 2>/dev/null
KPID=""
# 报告231：本脚本每轮都会拉起测速窗口，退出/中断时连窗口进程一起收掉（只清进程，轻量）。
trap '[ -n "$KPID" ] && kill "$KPID" 2>/dev/null; "$PROBE/cleanup-windows.sh" --processes-only >/dev/null 2>&1' EXIT INT TERM
sleep 0.5
OUT="$(mktemp -t imetype-out)"; rm -f "$OUT"
set --
if [ -n "$RECOVERY" ]; then
    set -- --feedback "$RECOVERY/state.json"
fi
open -n /tmp/lampyris-imetype.app --args --source "$SOURCE" --keys "" --settle "$SETTLE" --max-wait "$MAX_WAIT" --delay 1.0 --out "$OUT" "$@"
PID=""
i=0
while [ $i -lt 20 ]; do
    PID=$(pgrep -f "out $OUT" | head -1)
    [ -n "$PID" ] && break
    i=$((i + 1)); sleep 0.5
done
[ -n "$PID" ] || { echo "BLOCKED 测试窗口未启动"; exit 1; }

# 首个按键会被窗口激活吞掉，先用一次纯修饰键"点一下"窗口
i=0
while [ $i -lt 15 ]; do
    "$BIN/keytopid" "$PID" 'ctrl' 150 400 --hid >/dev/null 2>&1 && break
    [ "$?" -eq 3 ] || { echo "BLOCKED 激活键投递失败"; exit 78; }
    if [ "$i" -eq 0 ]; then
        # Only the initial activation may bring our empty test client to the front.
        osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $PID and name is \"imetype\") to true" >/dev/null 2>&1 || :
    fi
    i=$((i + 1)); sleep 0.7
done
[ $i -lt 15 ] || { echo "BLOCKED 测试窗口未取得前台（激活键未投递）"; exit 1; }
sleep 0.6

if [ -n "$RECOVERY" ]; then
    python3 "$PROBE/../../benchmark/recover.py" "$PID" "$RECOVERY" "$SOURCE" "$OUT" &
    KPID=$!
    wait "$KPID" || exit 78
    KPID=""
else
i=0
ok=0
while [ $i -lt 15 ]; do
    "$BIN/keytopid" "$PID" "$KEYS" "$HOLD" "$INTERVAL" --hid >/dev/null 2>&1 &
    KPID=$!
    # 报告199：测试窗口一旦写出回读结果，就立即停掉还在投递的按键，
    # 否则窗口先退、余下的键会落到当时的前台应用（报告099/189 同类事故）。
    j=0
    while [ $j -lt "$WAIT_ROUNDS" ] && kill -0 "$KPID" 2>/dev/null; do
        [ -s "$OUT" ] && { kill "$KPID" 2>/dev/null; break; }
        j=$((j + 1)); sleep 0.5
    done
    wait "$KPID" 2>/dev/null; rc=$?
    KPID=""
    # 只在“根本没发出去”（前台不是测试窗口，keytopid 退 3）时重试；
    # 已发出就不再重发，否则会把同一串按键重复上屏（报告199）。
    [ "$rc" -eq 0 ] && { ok=1; break; }
    if [ "$rc" -ne 3 ] || [ -s "$OUT" ]; then
        echo "BLOCKED 按键未完整投递，停止重试"
        exit 78
    fi
    i=$((i + 1)); sleep 0.7
done
[ "$ok" = 1 ] || { echo "BLOCKED 测试窗口未取得前台（按键未投递）"; exit 1; }

fi
j=0
while [ $j -lt 60 ]; do
    [ -s "$OUT" ] && break
    j=$((j + 1)); sleep 0.5
done
python3 - "$OUT" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1]))
except Exception:
    print("BLOCKED 无回读结果"); raise SystemExit(1)
print(json.dumps({"text": data.get("text"), "keys_seen": data.get("keys_seen"),
                  "current_source": data.get("current_source"),
                  "has_non_ascii": data.get("has_non_ascii"),
                  # 报告229：HID 投递下的真实 IME 往返延迟（按键到达 → 首次文本变化）
                  "latencies_ms": data.get("latencies_ms"),
                  "events": data.get("events"),
                  "thermal_state": data.get("thermal_state"),
                  "callbacks": data.get("callbacks"),
                  "commit_ends": data.get("commit_ends"),
                  "marked_at_end": data.get("marked_at_end"),
                  "latency_ms": data.get("latency_ms")}, ensure_ascii=False))
PY
rc=$?
rm -f "$OUT"
exit "$rc"
