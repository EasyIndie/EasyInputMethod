#!/bin/sh
# 用 HID 经过真实 IMK，分段测冷首键与后续事件。稳态 p95、冷启动窗口内的 footprint 和网络分别判定。
# 无法确认输入源、缺少采样或回读不完整均阻断验收。
set -u
PROBE="$(cd "$(dirname "$0")" && pwd)"
BIN="$PROBE/bin"
SOURCE="${SOURCE:-cn.jokerhub.inputmethod.Lampyris.default}"
ROUNDS="${ROUNDS:-10}"
KEYS="${KEYS:-wq nihao xuexi .}"
# 段名|按键串，用 `;` 分隔；每段跑 ROUNDS 轮，最终按段汇总 p95 并给总 p95。
SEGMENTS="${SEGMENTS:-}"
THRESHOLD_MS="${THRESHOLD_MS:-16}"
RSS_LIMIT_MB="${RSS_LIMIT_MB:-30}"
FOOTPRINT_HARD_MB="${FOOTPRINT_HARD_MB:-44}"  # ADR-379：字表 3,755→5,021（+34%）实测 34.1→35.9 MiB；按同样相对余量放宽，heap_live 门禁（24 MiB）不变
# ADR-385：footprint 单次采样会有 20 MiB 级抖动（报告 325：同一二进制 35.9–57.3 MiB），
# 因此改成「静置后连续采 N 次、取中位数」并记下离散度；门禁判中位数，抖动本身单独标注。
FOOTPRINT_SAMPLES="${FOOTPRINT_SAMPLES:-3}"
FOOTPRINT_INTERVAL="${FOOTPRINT_INTERVAL:-5}"   # 相邻采样间隔（秒）
FOOTPRINT_SPREAD_WARN_MB="${FOOTPRINT_SPREAD_WARN_MB:-8}"  # 超过就标 unstable，提示这次采样不可当单一证据
# ADR-385：绝对 footprint 只在「冷启动窗口」内可比。宿主用得越久、练习/学习区物化得越多，
# footprint 越高且不回落（报告 326：冷 35.9 → 用 1 小时 45.3 MiB）。超窗就只作参考，不当 FAIL。
FOOTPRINT_COLD_UPTIME_S="${FOOTPRINT_COLD_UPTIME_S:-900}"
OUT="${OUT:-/tmp/lampyris-perf-$(date -u +%Y%m%dT%H%M%SZ)}"
mkdir -p "$OUT" || exit 78
if ls "$OUT"/round-*.json >/dev/null 2>&1; then
    echo '{"result":"BLOCKED","reason":"请使用全新的测速目录"}'
    exit 78
fi
# 报告229：OUT 可能是相对路径，而测速 app 由 `open -n` 拉起、工作目录是 /，
# 相对路径会让它把 round-*.json 写到根目录之外的地方，最终统计成 keys=0 的假 FAIL。
case "$OUT" in /*) ;; *) OUT="$(cd "$OUT" && pwd)" ;; esac

host_pid() { pgrep -x Lampyris | head -1; }
HOST=$(host_pid)
[ -n "$HOST" ] || { echo '{"result":"BLOCKED","reason":"宿主未运行"}'; exit 1; }
"$BIN/tissrc" select "$SOURCE" >/dev/null || { echo '{"result":"BLOCKED","reason":"无法选中输入源"}'; exit 78; }
# 报告095/229：第三方源的程序化选择未必生效。选完必须回读，不生效就是 BLOCKED（不是产品 FAIL）。
CUR=$("$BIN/tissrc" list 2>/dev/null | grep '^current' | head -1)
case "$CUR" in
    "current $SOURCE") ;;
    *) echo "{\"result\":\"BLOCKED\",\"reason\":\"输入源选择未生效\",\"current\":\"${CUR#current }\"}"; exit 78 ;;
esac

NET="$OUT/net.csv"
BASE_RSS=$(ps -o rss= -p "$HOST" | tr -d ' ')
# 宿主已运行秒数：macOS 的 ps 没有 etimes，用 etime（[D-]HH:MM:SS / MM:SS）自己换算。
HOST_UPTIME_S=$(ps -o etime= -p "$HOST" 2>/dev/null | awk '{
    t = $1; days = 0
    if (index(t, "-") > 0) { split(t, d, "-"); days = d[1]; t = d[2] }
    n = split(t, p, ":")
    if (n == 3) secs = p[1] * 3600 + p[2] * 60 + p[3]
    else if (n == 2) secs = p[1] * 60 + p[2]
    else secs = p[1]
    print days * 86400 + secs
}')
HOST_UPTIME_S="${HOST_UPTIME_S:-0}"
echo "$HOST_UPTIME_S" > "$OUT/host-uptime-s"
: > "$NET" || exit 78
( while :; do
    p=$(host_pid); [ -z "$p" ] && break
    if descriptors=$(lsof -nP -p "$p" -FpP 2>/dev/null); then
        printf '%s,%s\n' "$(date -u +%s)" "$(printf '%s\n' "$descriptors" | grep -cE '^P(TCP|UDP)$')" >> "$NET"
    else
        echo "0,-1" >> "$NET"
    fi
    sleep 1
  done ) &
SAMPLER=$!
trap 'kill "$SAMPLER" 2>/dev/null || true' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# 报告229：延迟必须量到输入法，所以用 HID 投递（type-session.sh 负责起窗口、校验前台、投递、回读），
# 不再用 `--self-post`——进程内合成事件进不了 IMK，量到的是 ASCII 直通。
round=0
sample_segment() {
    name=$1
    keys=$2
    case "$name" in ""|*[!A-Za-z0-9_-]*) exit 78 ;; esac
    r=0
    while [ "$r" -lt "$ROUNDS" ]; do
        out="$OUT/round-$name-$r.json"
        [ ! -e "$out" ] || exit 78
        "$PROBE/type-session.sh" "$keys" --settle "${ROUND_SETTLE:-4}" --source "$SOURCE" > "$out" 2>/dev/null || : > "$out"
        if [ -x "$BIN/tissrc" ]; then "$BIN/tissrc" select "$SOURCE" >/dev/null 2>&1; fi
        r=$((r + 1))
        round=$((round + 1))
    done
}

if [ -z "$SEGMENTS" ]; then
    sample_segment basic "$KEYS"
    sample_segment long-code 'trnt wqiy khk'
    sample_segment paging 'cg=1cg=1'
    sample_segment wildcard 'z1zz1zzz1zzzz1'
    sample_segment zh 'zhongguo zhongguo '
    sample_segment retry 'zh;esc;zhongguo '
else
    printf '%s\n' "$SEGMENTS" | tr ';' '\n' > "$OUT/segments"
    while IFS='|' read -r segment sequence; do
        sample_segment "$segment" "$sequence"
    done < "$OUT/segments"
fi
kill "$SAMPLER" 2>/dev/null
wait "$SAMPLER" 2>/dev/null
trap - EXIT INT TERM

# 报告229：测速 app 一个 round 都没产出 JSON，说明它的输入上下文没接上 IME（实测 keys_seen=0、
# 文本仍是 ASCII）。这种情况测出来的不是 IME 延迟，按 BLOCKED 处理，不给假 PASS/假 FAIL。
if ! ls "$OUT"/round-*.json >/dev/null 2>&1; then
    echo "{\"result\":\"BLOCKED\",\"reason\":\"测速 app 未产出 round 结果（输入上下文未接上 IME）\",\"rounds\":$ROUNDS}"
    "$BIN/tissrc" select com.apple.keylayout.ABC >/dev/null 2>&1
    exit 78
fi

# 键入结束后静置，量"稳定态"内存
sleep "${SETTLE:-20}"
STEADY_RSS=$(ps -o rss= -p "$(host_pid)" | tr -d ' ')
echo "${STEADY_RSS:-0}" > "$OUT/steady-rss-kb"
# 报告251：`ps rss` 在 macOS 27 计入共享页，绝对门禁改用 vmmap physical footprint。
# ADR-385：连采 FOOTPRINT_SAMPLES 次（首采之前已静置 SETTLE 秒），门禁取中位数。
: > "$OUT/footprint-samples-mb"
sample_footprint() {
    vmmap -summary "$(host_pid)" 2>/dev/null \
        | awk -F: '/Physical footprint:/{sub(/^ +/,"",$2); print $2}' \
        | head -1 | sed 's/[[:space:]]*$//'
}
i=0
while [ "$i" -lt "$FOOTPRINT_SAMPLES" ]; do
    if [ "$i" -gt 0 ]; then sleep "$FOOTPRINT_INTERVAL"; fi
    fp=$(sample_footprint)
    echo "${fp:-0M}" >> "$OUT/footprint-samples-mb"
    i=$((i + 1))
done
# 兼容旧读数：steady-footprint 现在写中位数（由下面的汇总脚本决定，这里先留原始序列）。
STEADY_FP=$(head -1 "$OUT/footprint-samples-mb" 2>/dev/null)
echo "${STEADY_FP:-0M}" > "$OUT/steady-footprint"
"$BIN/tissrc" select com.apple.keylayout.ABC >/dev/null

python3 "$PROBE/perf-summary.py" "$OUT" "$THRESHOLD_MS" "$RSS_LIMIT_MB" "$FOOTPRINT_HARD_MB" "$BASE_RSS" "$FOOTPRINT_SPREAD_WARN_MB" "$FOOTPRINT_COLD_UPTIME_S" "$SOURCE" "$round"
