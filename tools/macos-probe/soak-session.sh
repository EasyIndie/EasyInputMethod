#!/bin/bash
# 真实 IMK 久用。只有核对同一私有宿主、学习结果和恢复状态后才汇总。
set -u
umask 077
PROBE="$(cd "$(dirname "$0")" && pwd)"
BIN="$PROBE/bin"
ROOT="$(cd "$PROBE/../.." && pwd)"
SOURCE="${SOURCE:-cn.jokerhub.inputmethod.Lampyris.default}"
MINUTES="${MINUTES:-3}"
GROWTH_LIMIT_MB="${GROWTH_LIMIT_MB:-5}"
FOOTPRINT_HARD_MB="${FOOTPRINT_HARD_MB:-44}"
OUT="${OUT:-/tmp/lampyris-soak-$(date -u +%Y%m%dT%H%M%SZ)}"
blocked() { echo "BLOCKED $*" >&2; exit 78; }
[[ "$MINUTES" =~ ^[1-9][0-9]{0,4}$ ]] || blocked "MINUTES 必须为正整数分钟"
mkdir -p "$OUT" || exit 78
OUT="$(cd "$OUT" && pwd -P)" || exit 78
ISOLATE=1
source "$PROBE/isolated-host.sh" || exit 78
require_desktop
ORIGINAL_SOURCE=$(current_source) || exit 78
[[ "$ORIGINAL_SOURCE" =~ ^[^[:space:]]+$ ]] || blocked "无法确认原输入源"
"$PROBE/acceptance-preflight.sh" > "$OUT/preflight.json" || blocked "请检查 preflight.json"
[ -x "$BIN/footprint" ] || blocked "请先构建 footprint 探针"
SAMPLER=""
finish() {
    local rc=$?
    trap - EXIT INT TERM
    if [ -n "$SAMPLER" ]; then
        kill "$SAMPLER" 2>/dev/null
        wait "$SAMPLER" 2>/dev/null
    fi
    if [ "${ISOLATION_ON:-0}" = 1 ]; then
        "$PROBE/cleanup-windows.sh" --out "$OUT" --processes-only >&2 || rc=78
        stop_isolation || { echo "BLOCKED 恢复数据目录失败" >&2; rc=78; }
        restore_source || { echo "BLOCKED 恢复输入源失败" >&2; rc=78; }
    fi
    if [ "$rc" -ne 0 ]; then
        echo '{"result":"BLOCKED","reason":"久用取证或恢复未完成"}'
        exit "$rc"
    fi
    python3 "$PROBE/soak-summary.py" "$OUT" "$SOURCE" "$ROUND" "$DURATION" "$GROWTH_LIMIT_MB" "$FOOTPRINT_HARD_MB"
    exit $?
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
start_isolation || blocked "无法进入私有根"
HOST=$(pgrep -x Lampyris)
[[ "$HOST" =~ ^[1-9][0-9]*$ ]] || blocked "需要唯一的宿主进程"
COLD=$SECONDS
sleep "${WARMUP:-10}" || exit 78
require_desktop
check_host || blocked "预热后私有根失效"
# The previous app may force ABC. Only select the input source in our own client.
SUPPORT="$PRIVATE_SUPPORT" "$PROBE/ime-state.sh" --snapshot "$OUT/state" || exit 78
grep -qx 'mode=mixed punctuation=chinese full_width=half chinese_variant=simplified' "$OUT/state" || blocked "私有配置不符"
DICT="$PRIVATE_SUPPORT/user-dictionary.tsv"
[ ! -e "$DICT" ] || blocked "私有词库应为空"
DURATION=$((MINUTES * 60))
START=$SECONDS

# ADR-389：proc_pid_rusage 不挂起宿主。按实际时间划分冷窗口。
sample() {
    local descriptors net rss fp tick=0
    while [ ! -e "$OUT/done" ]; do
        [ "$(pgrep -x Lampyris)" = "$HOST" ] || return 1
        descriptors=$(lsof -nP -p "$HOST" -FpP 2>/dev/null) || return 1
        grep -qx "p$HOST" <<< "$descriptors" || return 1
        net=$(grep -cE '^P(TCP|UDP)$' <<< "$descriptors")
        rss=$(ps -o rss= -p "$HOST" | tr -d ' ')
        fp=-
        if ((tick % 5 == 0)); then
            fp=$("$BIN/footprint" "$HOST") || return 1
        fi
        echo "$((SECONDS - START)) $((SECONDS - COLD)) $net $rss $fp" >> "$OUT/samples" || return 1
        tick=$((tick + 1))
        sleep 1
    done
}
sample &
SAMPLER=$!
ROUND=0
chunks=('wq nihao xuexi .' 'nihao shijie .' 'wq xuexi nihao .' 'zhongguo .' 'renmin .' 'shijian .')
while ((SECONDS - START < DURATION)); do
    require_desktop
    check_host && [ "$(pgrep -x Lampyris)" = "$HOST" ] || blocked "宿主或私有根已变化"
    kill -0 "$SAMPLER" 2>/dev/null || blocked "采样中断"
    chunk=${chunks[ROUND % ${#chunks[@]}]}
    before=$(date +%H:%M)
    KEY_HOLD="${KEY_HOLD:-120}" KEY_INTERVAL="${KEY_INTERVAL:-250}" \
        "$PROBE/type-session.sh" "$chunk" --settle "${ROUND_SETTLE:-3}" --source "$SOURCE" \
        > "$OUT/round-$ROUND.json" || blocked "第 $ROUND 轮投递失败"
    printf '%s\t%s\t%s\n' "$chunk" "$before" "$(date +%H:%M)" >> "$OUT/rounds" || exit 78
    ROUND=$((ROUND + 1))
done
touch "$OUT/done" || exit 78
wait "$SAMPLER" || blocked "采样失败"
SAMPLER=""
[ "$(pgrep -x Lampyris)" = "$HOST" ] && check_host || blocked "宿主中途重启"
cp "$DICT" "$OUT/learned.tsv" || blocked "缺少学习后的词库"
restart_host && check_host || blocked "宿主重启失败"
sleep 5
check_host && [ "$(pgrep -x Lampyris)" != "$HOST" ] || blocked "无法确认已重启"
