// 前台应用焦点闸门（报告 344）：System Events 对 LSBackgroundOnly 的 IME 宿主会把前台误报成
// 上一个客户端（例如 TextEdit），即使宿主窗口已经 active 并接收键盘。这里直接读
// NSWorkspace.frontmostApplication，按本地化名（萤火虫/文本编辑）、进程名（Lampyris/TextEdit）、
// bundle id 或 pid 任一匹配目标；不匹配返回 3。
import AppKit

let wanted = Array(CommandLine.arguments.dropFirst())
guard !wanted.isEmpty else {
    print("用法：frontcheck <期望应用名/进程名/bundle id/pid> [...]")
    exit(2)
}
guard let app = NSWorkspace.shared.frontmostApplication else {
    print("NO_FRONTMOST")
    exit(3)
}
let names = [
    app.localizedName,
    app.executableURL?.lastPathComponent,
    app.bundleIdentifier,
    String(app.processIdentifier),
].compactMap { $0 }
if names.contains(where: { wanted.contains($0) }) {
    print("focus=\(app.localizedName ?? "?") ok")
    exit(0)
}
let detail = "\(app.localizedName ?? "?")/\(app.executableURL?.lastPathComponent ?? "?")/\(app.bundleIdentifier ?? "?")"
print("BLOCKED 前台是「\(detail)」，期望：\(wanted.joined(separator: " "))")
exit(3)
