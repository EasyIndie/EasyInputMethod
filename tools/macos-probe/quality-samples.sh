#!/bin/bash
# 固定输入质量样本集（报告196）：把"典型输入 + 质量样本"固化成可复跑的表，逐条断言上屏结果。
# 在真实客户端（文本编辑）里键入并按文件路径和窗口 ID 回读全文：测试窗口对长拼音组合不可靠（报告196 §4）。
# 用法：./tools/macos-probe/quality-samples.sh [--settle N]
# 前置：已装输入法、输入源启用、图形会话可用（否则以 78 退出，交由 CI/local 判 SKIP）。
set -u
PROBE="$(cd "$(dirname "$0")" && pwd)"
BIN="$PROBE/bin"
source "$PROBE/expect-text.sh" || exit 78
ROOT="$(cd "$PROBE/../.." && pwd)"
source "$ROOT/platforms/macos/tests/owned-resources.sh" || exit 78
SETTLE=1.5
[ "${1:-}" = "--settle" ] && SETTLE="${2:-1.5}"

OUT="${OUT:-/tmp/lampyris-quality-$(date -u +%Y%m%dT%H%M%SZ)}"
mkdir -p "$OUT" || exit 78
OUT="$(cd "$OUT" && pwd -P)" || exit 78
WORK="$OUT"
# 报告267：键入样本默认在私有数据根里跑（ADR-215），不再往用户的 config/词库/薄弱字清单留痕。
# 进出私有根各要重启一次宿主；ISOLATE=0 可退回旧行为（直接写真实数据目录）。
IME_CLI="$ROOT/target/release/ime-cli"
ISOLATE="${ISOLATE:-1}"
case "$ISOLATE" in 0|1) ;; *) echo "BLOCKED ISOLATE 仅支持 0 或 1" >&2; exit 78 ;; esac
SUPPORT_DIR="$HOME/Library/Application Support/Lampyris"
PRIVATE_SUPPORT="$OUT/support"
HOST_APP="$HOME/Library/Input Methods/Lampyris.app"
host_pid() { pgrep -x Lampyris | head -1; }
restart_host() {
    # IMK 可能按客户端拉起多个宿主实例；只停第一个会留下没带私有根的旧进程（报告 270）。
    pkill -x Lampyris 2>/dev/null
    for _ in $(seq 1 15); do [ -z "$(host_pid)" ] && break; sleep 1; done
    [ -z "$(host_pid)" ] || return 1
    open "$HOST_APP" 2>/dev/null || return 1
    for _ in $(seq 1 20); do [ -n "$(host_pid)" ] && return 0; sleep 1; done
    return 1
}
check_host() {
    [ "${ISOLATION_ON:-0}" = 1 ] || return 0
    local p hosts
    hosts=$(pgrep -x Lampyris) || return 1
    for p in $hosts; do
        case " $(ps eww -o command= -p "$p" 2>/dev/null) " in
            *" LAMPYRIS_SUPPORT_DIR=$PRIVATE_SUPPORT "*) ;;
            *) return 1 ;;
        esac
    done
}
start_isolation() {
    [ "$ISOLATE" = 1 ] || return 0
    [ -d "$HOST_APP" ] || { echo "BLOCKED 未安装宿主，无法进入私有数据根" >&2; return 1; }
    case "$PRIVATE_SUPPORT" in
        /*) ;;
        *) echo "BLOCKED 私有数据根不是绝对路径：$PRIVATE_SUPPORT" >&2; return 1 ;;
    esac
    mkdir "$PRIVATE_SUPPORT" || { echo "BLOCKED 私有根必须是新目录，请更换 OUT" >&2; return 1; }
    # A fresh root has no persisted defaults. Seed through ime-config before starting IMK.
    [ -x "$IME_CLI" ] || { echo "BLOCKED 请先构建 release 版 ime-cli" >&2; return 1; }
    printf ':set mode "mixed"\n:quit\n' | "$IME_CLI" --config "$PRIVATE_SUPPORT/config.toml" >/dev/null &&
        [ -s "$PRIVATE_SUPPORT/config.toml" ] || { echo "BLOCKED 无法初始化私有配置" >&2; return 1; }
    ORIGINAL_SUPPORT_ENV=$(launchctl getenv LAMPYRIS_SUPPORT_DIR 2>/dev/null || true)
    launchctl setenv LAMPYRIS_SUPPORT_DIR "$PRIVATE_SUPPORT" || return 1
    # 从这一刻起环境变量已改：无论后面哪一步失败，trap 都必须把它还原。
    ISOLATION_ON=1
    restart_host || return 1
    check_host || return 1
    SUPPORT_DIR="$PRIVATE_SUPPORT"
}
stop_isolation() {
    [ "${ISOLATION_ON:-0}" = 1 ] || return 0
    if [ -n "${ORIGINAL_SUPPORT_ENV:-}" ]; then
        launchctl setenv LAMPYRIS_SUPPORT_DIR "$ORIGINAL_SUPPORT_ENV" || return 1
    else
        launchctl unsetenv LAMPYRIS_SUPPORT_DIR || return 1
    fi
    ISOLATION_ON=0
    restart_host
}
STATE_BEFORE="$OUT/state-before.txt"
state_tool() { SUPPORT="$SUPPORT_DIR" "$PROBE/ime-state.sh" "$@"; }
current_source() {
    local sources
    sources=$("$BIN/tissrc" list) || return 1
    printf '%s\n' "$sources" | awk '$1 == "current" {print $2}'
}
restore_source() {
    [ "$(current_source)" = "$ORIGINAL_SOURCE" ] && return 0
    "$BIN/tissrc" select "$ORIGINAL_SOURCE" >/dev/null || return 1
    sleep 0.6
    [ "$(current_source)" = "$ORIGINAL_SOURCE" ]
}
finish() {
    local rc=$?
    trap - EXIT INT TERM
    owned_cleanup || rc=78
    if [ "${SNAPSHOT_OK:-0}" = 1 ]; then state_tool --restore "$STATE_BEFORE" >&2 || rc=78; fi
    "$PROBE/cleanup-windows.sh" --out "$OUT" --processes-only >&2 || rc=78
    stop_isolation || { echo "BLOCKED 私有根退出失败，请检查宿主与启动环境" >&2; rc=78; }
    restore_source || { echo "BLOCKED 未恢复原输入源 $ORIGINAL_SOURCE" >&2; rc=78; }
    [ "$rc" != 78 ] || echo "BLOCKED 质量验收未完成，见 $OUT 和上述诊断" >&2
    [ "$rc" = 0 ] || exit "$rc"
    report_result
    exit $?
}
report_result() {
python3 -c 'import json,sys
total,failed,blocked = int(sys.argv[1]),int(sys.argv[2]),int(sys.argv[3])
result = "FAIL" if failed else ("BLOCKED" if blocked else "PASS")
print(json.dumps({"total": total, "failed": failed, "blocked": blocked, "evidence": sys.argv[4], "result": result}, ensure_ascii=False))
raise SystemExit(1 if failed else (78 if blocked else 0))' "$TOTAL" "$FAILED" "$BLOCKED_CASES" "$OUT"
}
require_desktop() {
    local state
    state=$("$BIN/session") && python3 -c 'import json,sys
session = json.load(sys.stdin)
sys.exit(0 if session.get("locked") is False and session.get("on_console") is True else 78)' <<< "$state" || {
        echo "BLOCKED 无法确认本机图形会话已解锁" >&2
        exit 78
    }
}
require_desktop
ORIGINAL_SOURCE=$(current_source) || exit 78
[[ "$ORIGINAL_SOURCE" =~ ^[^[:space:]]+$ ]] || { echo "BLOCKED 无法确认原输入源" >&2; exit 78; }
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
start_isolation || { echo "BLOCKED 无法进入私有数据根（见上）"; exit 78; }
"$PROBE/acceptance-preflight.sh" > "$OUT/preflight.json" 2>&1 || {
    code=$?
    cat "$OUT/preflight.json"
    [ "$code" -eq 78 ] && { echo "SKIP 环境不具备（见 preflight.json）"; exit 78; }
    exit 1
}
state_tool --snapshot "$STATE_BEFORE" || exit 78
SNAPSHOT_OK=1
state_tool --ensure >&2 || { echo "BLOCKED 输入法状态无法归位"; exit 78; }

# 多实例 TextEdit 可能使建文档和投递按键落到不同进程（报告207）。
instances=$(pgrep -x TextEdit | wc -l | tr -d ' ')
if [ "${instances}" -gt 1 ]; then
    echo "BLOCKED TextEdit 有 ${instances} 个实例：先退出多余实例再跑（否则建文档/读窗口可能不是同一个）" >&2
    exit 78
fi

# 任一环节无法取证时立即停止。正文与预期不符才是功能失败。
stop_probe() { echo "BLOCKED $*" >&2; exit 78; }
new_doc() {
    owned_textedit_create || stop_probe "无法建立独立的 TextEdit 文档"
    sleep 1.2
}
send_keys() {
    local pid status
    require_desktop
    check_host || stop_probe "私有数据根失效"
    "$PROBE/guard-focus.sh" TextEdit 文本编辑 >/dev/null || stop_probe "TextEdit 已失焦"
    [ "$(current_source)" = "$LAMPYRIS" ] || stop_probe "输入源已变化"
    pid=$(owned_do focus) || stop_probe "测试文档未聚焦"
    [[ "$pid" =~ ^[1-9][0-9]*$ ]] || stop_probe "TextEdit 进程无效"
    status=$("$BIN/keytopid" "$pid" "$1" "${2:-250}" "${3:-800}" --hid) || stop_probe "未能投递按键"
    [ "$status" = "posted to $pid" ] || stop_probe "按键串未完整投递"
}
read_body() {
    # 保留正文中的换行（包括末尾），只剥去 osascript 自己追加的一个换行。
    local raw
    raw=$(owned_do read && printf '.') || stop_probe "无法读取本轮文档"
    [[ "$raw" == *$'\n.' ]] || stop_probe "正文回读不完整"
    got=${raw%$'\n.'}
}
type_read() {
    (owned_do clear) >/dev/null || stop_probe "无法清空本轮文档"
    sleep 0.2
    read_body
    [ -z "$got" ] || stop_probe "测试文档不为空"
    send_keys ctrl 150 400
    sleep 0.6
    send_keys "$1"
    sleep "$SETTLE"
    read_body
}

FAILED=0
TOTAL=0
BLOCKED_CASES=0
blocked() { BLOCKED_CASES=$((BLOCKED_CASES + 1)); printf '%-26s BLOCKED  %s\n' "$1" "$2"; }
failed() { FAILED=$((FAILED + 1)); printf '%-26s FAIL  %s\n' "$1" "$2"; }
run() { # 名称 按键 完整正文
    TOTAL=$((TOTAL + 1))
    local expected="$3"
    if [[ "$3" == clock:* ]]; then
        expected=$(clock_text "${3#clock:}") || stop_probe "无法读取本地时间"
    fi
    type_read "$2"
    if [[ "$3" == clock:* && "$got" != "$expected" ]]; then
        expected=$(clock_text "${3#clock:}") || stop_probe "无法读取本地时间"
    fi
    if [ "$got" = "$expected" ]; then printf '%-26s PASS  %s\n' "$1" "$got"
    else failed "$1" "期望「${expected}」，实得「${got}」"; fi
}

clock_text() {
    python3 -c 'from datetime import datetime
import sys
t = datetime.now()
print({"date":f"{t.year}年{t.month}月{t.day}日","time":t.strftime("%H:%M"),"weekday":"星期"+"一二三四五六日"[t.weekday()]}[sys.argv[1]])' "$1"
}

ensure_cn() {
    type_read 'wq '
    if [ "$got" = 'wq ' ]; then
        send_keys shiftc 200 600
        type_read 'wq '
    fi
    [ "$got" = '你' ] || stop_probe "无法确认中文态"
}
new_doc
ensure_cn

# —— 核心输入 ——
run "五笔四码自动上屏"        'wqiy'                                  '你'
run "五笔一级简码"            'r '                                    '的'
run "混输拼音兜底（两字）"     'nihao '                                '你好'
run "全拼双字词"              'zhongguo '                             '中国'
run "拼音长词"                'zhonghuarenmingongheguo '              '中华人民共和国'

# —— 标点与形态 ——
run "中文标点句号"            'nihao .'                               '你好。'
run "中文标点逗号"            'nihao ,'                               '你好，'
run "成对引号（交替）"        "';'"                                    '‘’'
# 报告230：全角/简繁往返已由 acceptance-auto.sh 的 ⌥F/⌥T 状态往返覆盖，这里不再重复
# （同一行为只留一处断言，避免两边判定漂移）。

# —— 中英与健壮性 ——
# 报告230：单 Shift 切英文由 acceptance-auto.sh 的「Shift 切英文/切回中文」覆盖。
ensure_cn
case_paging() {
    TOTAL=$((TOTAL + 1))
    type_read 'cg1'
    local first="$got"
    type_read 'cg=1'
    if [ "$first" = 骊 ] && [ "$got" = 马到成功 ]; then
        printf '%-26s PASS  %s → %s\n' "组合态翻页选词" "$first" "$got"
    else failed "组合态翻页选词" "期望 骊 → 马到成功，实得 $first → $got"; fi
}
case_paging
case_undo() {
    TOTAL=$((TOTAL + 1))
    type_read 'wqiy'
    [ "$got" = 你 ] || { failed "撤销回到空态" "撤销前应为你"; return; }
    send_keys 'cmd+z'
    sleep "$SETTLE"
    read_body
    if [ -z "$got" ]; then printf '%-26s PASS\n' "撤销回到空态"
    else failed "撤销回到空态" "仍有正文"; fi
}
case_undo
run "长文本不丢字"            'nihao nihao nihao nihao wqiy'          '你好你好你好你好你'

# —— 1.2.1 之后的输入体验（ADR-325…336） ——
# 字面的 `;` 用命名键 semicolon，冒号是 shift+semicolon（按键串本身以分号分段）。
ensure_cn
run "数字后句点保持半角"       '3.14'                                  '3.14'
run "数字后逗号保持半角"       '3,14'                                  '3,14'
run "拼音没打完给补全"         'nih '                                  '你好'
run "以词定字取首字"           'nihao['                                '你'
run "以词定字取末字"           'nihao]'                                '好'
# ADR-339：北京与背景的首末字都不同，防止预览后仍按首项提交。
run "高亮词取首字"              'beijing;opt+2;['                       '背'
run "高亮词取末字"              'beijing;opt+2;]'                       '景'
run "高亮词空格确认"            'beijing;opt+2;space'                   '背景'
# 选走前半段（第二候选「你好」只覆盖 nihao）后回车：已选文字 + 余码原文一起上屏。
run "分段选词后回车"           'nihaoshijie2;return'                   '你好shijie'
# 带 Shift 的标点（ADR-337）：宿主按键码 + Shift 重新计算字符，合成事件与真实按键走同一条路。
run "数字后冒号保持半角"       '12;shift+semicolon;30'                 '12:30'
run "Shift 标点（问号）"        'shift+/'                               '？'
run "Shift 标点（冒号）"        'shift+semicolon'                       '：'
# 第二候选「你」只消费 ni，回车提交余下的 hao。
run "分号选第二候选"           'nihao;semicolon;return'                 '你hao'

# —— 1.3.0 批次 B：日期候选与三级简码（ADR-342/345） ——
ensure_cn
run "日期候选"                 'riqi '                                 'clock:date'
run "时间候选"                 'shijian '                              'clock:time'
run "星期候选"                 'xingqi '                               'clock:weekday'
run "三级简码"                 'jgh '                                  '是'

# 改配置只走 ime-config 的写路径（ime-cli :set），用完还原；缺 ime-cli 就记 BLOCKED，不手改 config.toml。
CONFIG_FILE="$SUPPORT_DIR/config.toml"
cfg_set() {
    local output
    output=$(printf ':set %s %s\n:quit\n' "$1" "$2" | "$IME_CLI" --config "$CONFIG_FILE" 2>&1) &&
        [[ "$output" == *"已设置 $1 = $2"* ]] || stop_probe "验收配置写入失败：$1"
    sleep 1.2
}

case_double_pinyin() {
    TOTAL=$((TOTAL + 1))
    [ -x "$IME_CLI" ] || { blocked "双拼（小鹤）" "缺 target/release/ime-cli（先 cargo build --release -p ime-cli）"; return; }
    cfg_set mode '"pinyin"'; cfg_set pinyin.scheme '"xiaohe"'
    # 两次配置写入后宿主需要一拍才重建双拼引擎；太紧会测到全拼（报告 270）。
    sleep 2.5
    { echo "== double-pinyin diagnostics"; echo "config=$CONFIG_FILE"; grep -E '^(mode|scheme)' "$CONFIG_FILE" 2>/dev/null; pgrep -x Lampyris | while read -r p; do ps eww -o command= -p "$p" | grep -o 'LAMPYRIS_SUPPORT_DIR=[^ ]*'; done; } > "$OUT/dp-diag.txt" 2>&1 || true
    type_read 'nihc '
    cfg_set pinyin.scheme '"full"'; cfg_set mode '"mixed"'
    if [ "$got" = 你好 ]; then printf '%-26s PASS  %s\n' "双拼（小鹤）" "$got"
    else printf '%-26s FAIL  期望 你好，实得 %s\n' "双拼（小鹤）" "$got"; FAILED=$((FAILED + 1)); fi
}

weak_count() { awk -F '\t' '$1 == "装" { n=$2 } END { print n+0 }' "$weak"; }
case_weak_chars() {
    TOTAL=$((TOTAL + 1))
    [ -x "$IME_CLI" ] || { blocked "薄弱字清单" "缺 target/release/ime-cli"; return; }
    weak="$SUPPORT_DIR/weak-chars.tsv"
    local existed=0 previous=0 recorded=0
    if [ -f "$weak" ]; then
        existed=1
        cp "$weak" "$OUT/weak-chars.before.tsv" || stop_probe "无法备份薄弱字清单"
        previous=$(weak_count)
    fi
    cfg_set practice.collect_weak_chars true
    # 配置写入到宿主重建引擎有一拍延迟（报告 270）。
    sleep 1.5
    { echo "== weak-chars diagnostics"; grep -E '^(mode|collect_weak_chars)' "$CONFIG_FILE" 2>/dev/null; ls -la "$SUPPORT_DIR" 2>/dev/null; } > "$OUT/weak-diag-before.txt" 2>&1 || true
    # zhuang 超过 4 码，五笔不参与；首选是拼音单字。
    type_read 'zhuang '
    sleep 0.5
    [ "$got" = 装 ] && [ -f "$weak" ] && [ "$(weak_count)" -gt "$previous" ] && recorded=1
    cfg_set practice.collect_weak_chars false
    # 还原：本用例造出来的文件删掉；原来就有的恢复原样。
    if [ "$existed" -eq 1 ]; then cp "$OUT/weak-chars.before.tsv" "$weak"; else rm -f "$weak"; fi || stop_probe "无法恢复薄弱字清单"
    if [ "$recorded" -eq 1 ]; then printf '%-26s PASS  %s 已记入\n' "薄弱字清单" "$got"
    else printf '%-26s FAIL  上屏 %s，未见于 weak-chars.tsv\n' "薄弱字清单" "$got"; FAILED=$((FAILED + 1)); fi
}

case_remember_english() {
    TOTAL=$((TOTAL + 1))
    ensure_cn
    send_keys shiftc 200 600
    # 同一应用里新建文档（新的输入上下文）：应仍是英文，字母原样上屏。
    new_doc
    type_read 'nihao '
    local english="$got"
    ensure_cn
    if [ "$english" = "nihao " ]; then printf '%-26s PASS  %s\n' "按应用记住英文状态" "$english"
    else printf '%-26s FAIL  期望「nihao 」，实得「%s」\n' "按应用记住英文状态" "$english"; FAILED=$((FAILED + 1)); fi
}

# 五笔码浮层（ADR-331）没有样本：浮层不在 AX 树里，窗口列表也看不到它是否可见（报告265），需目视。

case_double_pinyin
case_weak_chars
case_remember_english
ensure_cn

# —— 切换与焦点（MVP「日常可用」条目） ——
# 注意：用 TIS 切回输入源后，已开文档的输入上下文不会立即跟随；新建文档才会取到当前源。

# 每段使用独立窗口；明确传入输入源，避免测试窗口自行切回默认源。
ts_text() {
    require_desktop
    check_host || stop_probe "私有数据根失效"
    expect_text "$2" "$3" "${TS_SETTLE:-4}" "$1"
}

case_switch_source() {
    TOTAL=$((TOTAL + 1))
    local ok=1
    ts_text "$LAMPYRIS" 'wqiy' '你' || ok=0
    ts_text com.apple.keylayout.ABC 'abc' 'abc' || ok=0
    ts_text "$LAMPYRIS" 'nihao ' '你好' || ok=0
    if [ "$ok" = 1 ]; then printf '%-26s PASS  你 | abc | 你好\n' "切输入源不丢字"
    else failed "切输入源不丢字" "三段正文不符"; fi
}

case_refocus() {
    TOTAL=$((TOTAL + 1))
    new_doc
    type_read 'nihao '
    [ "$got" = 你好 ] || { failed "失焦再回来不丢字" "切换前正文不符"; return; }
    open -a Finder || stop_probe "无法切换至 Finder"
    sleep 2
    "$PROBE/guard-focus.sh" Finder 访达 >/dev/null || stop_probe "未实际切至 Finder"
    open -a TextEdit || stop_probe "无法切回 TextEdit"
    sleep 2
    read_body
    if [ "$got" = 你好 ]; then printf '%-26s PASS  %s\n' "失焦再回来不丢字" "$got"
    else failed "失焦再回来不丢字" "切回后正文不符"; fi
}

case_switch_source
case_refocus
