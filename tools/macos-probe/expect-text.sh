# Shared by the hotkey and quality suites. Only compare text from the requested source.
LAMPYRIS=cn.jokerhub.inputmethod.Lampyris.default
expect_text() { # keys expected settle [source] [alternative for a mode probe]
    local source="${4:-$LAMPYRIS}" report rc
    report=$("$PROBE/type-session.sh" "$1" --source "$source" --settle "$3") || {
        echo "BLOCKED 键入会话失败" >&2; exit 78
    }
    python3 -c 'import json,sys
try:
    row = json.load(sys.stdin)
except ValueError:
    sys.exit(78)
if not isinstance(row, dict) or row.get("current_source") != sys.argv[1] or not isinstance(row.get("text"), str):
    sys.exit(78)
text = row["text"]
if text == sys.argv[2]:
    sys.exit(0)
if sys.argv[3] and text == sys.argv[3]:
    sys.exit(3)
print(f"期望 {sys.argv[2]!r}，实得 {text!r}", file=sys.stderr)
sys.exit(2)' "$source" "$2" "${5:-}" <<EOF_JSON
$report
EOF_JSON
    rc=$?
    case "$rc" in
        0) return 0 ;;
        2) return 1 ;;
        3) return 3 ;;
        *) echo "BLOCKED 输入源或读数不可确认" >&2; exit 78 ;;
    esac
}
