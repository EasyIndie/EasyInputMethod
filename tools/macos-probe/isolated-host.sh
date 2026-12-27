# Shared by the quality and soak suites. The caller owns the EXIT trap.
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

require_desktop() {
    local state
    state=$("$BIN/session") && python3 -c 'import json,sys
session = json.load(sys.stdin)
sys.exit(0 if session.get("locked") is False and session.get("on_console") is True else 78)' <<< "$state" || {
        echo "BLOCKED 无法确认本机图形会话已解锁" >&2
        exit 78
    }
}
