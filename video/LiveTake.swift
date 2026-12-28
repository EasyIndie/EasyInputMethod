// Local macOS capture only. Never ship this helper in an input method bundle.
import AppKit
import ScreenCaptureKit

func stop(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("实录停止：" + message + "\n").utf8))
    exit(1)
}

func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success else { return nil }
    return value
}

func position<T>(_ window: AXUIElement, _ name: String, _ type: AXValueType, _ input: T) {
    var value = input
    guard let wrapped = withUnsafePointer(to: &value, { AXValueCreate(type, $0) }),
          AXUIElementSetAttributeValue(window, name as CFString, wrapped) == .success
    else { stop("无法设置文稿窗口") }
}

@available(macOS 15, *)
final class Recorder: NSObject, SCRecordingOutputDelegate {
    var finished = false
    func recordingOutputDidFinishRecording(_ output: SCRecordingOutput) {
        DispatchQueue.main.async { self.finished = true }
    }
    func recordingOutput(_ output: SCRecordingOutput, didFailWithError error: Error) {
        stop(error.localizedDescription)
    }
}

@main
struct LiveTake {
    static func pause(_ milliseconds: Int) async throws {
        try await Task.sleep(nanoseconds: UInt64(milliseconds) * 1_000_000)
    }

    @MainActor static func main() async throws {
        guard #available(macOS 15, *), CGPreflightScreenCaptureAccess(), AXIsProcessTrusted(),
              CGPreflightPostEventAccess() else { stop("需要 macOS 15、辅助功能和屏幕录制权限") }
        let args = CommandLine.arguments
        let folder = URL(fileURLWithPath: args[1])
        let example = try Example.read()
        let file = folder.appendingPathComponent("致谢.rtf")
        let guide = args.last == "guide"
        let preset = guide ? "输入练习　" : example.prefix
        let style = NSMutableParagraphStyle()
        style.firstLineHeadIndent = 44
        style.paragraphSpacingBefore = 28
        let note = NSAttributedString(string: preset, attributes: [
            .font: NSFont.systemFont(ofSize: 26), .paragraphStyle: style
        ])
        try note.data(from: NSRange(location: 0, length: note.length),
                      documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]).write(to: file)
        let editor = "com.apple.TextEdit"
        guard NSRunningApplication.runningApplications(withBundleIdentifier: editor).isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: editor)
        else { stop("文本编辑已在运行或不可用，保留现有会话") }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        let app = try await NSWorkspace.shared.open([file], withApplicationAt: url, configuration: configuration)
        let pid = app.processIdentifier
        try String(pid).write(to: folder.appendingPathComponent("pid"), atomically: true, encoding: .utf8)
        let ax = AXUIElementCreateApplication(pid)
        for _ in 0..<50 {
            if let windows = attribute(ax, kAXWindowsAttribute) as? [AXUIElement],
               windows.contains(where: { (attribute($0, kAXDocumentAttribute) as? String)?.contains(folder.lastPathComponent) == true }) { break }
            try await pause(150)
        }
        try await pause(400)
        _ = app.activate(options: [])
        try await pause(800)
        guard let windows = attribute(ax, kAXWindowsAttribute) as? [AXUIElement], windows.count == 1,
              let window = windows.first else { stop("需要单独的测试文稿") }
        func check() {
            guard let focused = attribute(ax, kAXFocusedWindowAttribute),
                  CFEqual(window, focused), let doc = attribute(window, kAXDocumentAttribute) as? String,
                  URL(string: doc)?.resolvingSymlinksInPath() == file.resolvingSymlinksInPath()
            else { stop("测试文稿失焦或路径不匹配") }
        }
        func tool(_ name: String, _ arguments: [String]) throws -> String {
            let task = Process(), pipe = Pipe()
            task.executableURL = URL(fileURLWithPath: "tools/macos-probe/" + name)
            task.arguments = arguments
            task.standardOutput = pipe
            try task.run()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { stop("检查失败 " + name) }
            return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .newlines)
        }
        func key(_ token: String, panel: Bool = false) throws {
            print("焦点检查", token)
            check()
            _ = try tool("guard-focus.sh", [String(pid)])
            guard try tool("bin/tissrc", ["list"]).contains("current cn.jokerhub.inputmethod.Lampyris.default")
            else { stop("当前输入源不是萤火虫") }
            check()
            _ = try tool("bin/keytopid", [String(pid), token, "45", "20"] + (panel ? ["--hid"] : []))
        }
        check()
        let size = guide ? CGSize(width: 1280, height: 720) : CGSize(width: 960, height: 540)
        var origin = CGPoint(x: 120, y: 95)
        if guide, let screen = NSScreen.screens.first {
            guard screen.frame.contains(NSEvent.mouseLocation) else { stop("请将鼠标放在主屏") }
            origin = CGPoint(x: round(screen.visibleFrame.midX - size.width / 2),
                             y: round(screen.frame.height - screen.visibleFrame.midY - size.height / 2))
        }
        position(window, kAXPositionAttribute, .cgPoint, origin)
        position(window, kAXSizeAttribute, .cgSize, size)
        try await pause(450)
        guard try tool("bin/axtext", ["read", String(pid)]) == preset else { stop("文稿初始内容不符") }
        try key("cmd+down")
        try await pause(400)
        let available = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        guard let display = available.displays.first(where: { $0.displayID == CGMainDisplayID() }),
              let target = available.windows.first(where: { $0.owningApplication?.processID == pid && $0.windowLayer == 0 && $0.isOnScreen }),
              target.frame.size == size, display.frame.contains(target.frame),
              let client = target.owningApplication,
              let ime = available.applications.first(where: { $0.processID == Int32(args[2]) && $0.bundleIdentifier == "cn.jokerhub.inputmethod.Lampyris" })
        else { stop("无法锁定显示器、指定尺寸文稿或输入法进程") }
        let others = available.windows.filter {
            ($0.owningApplication?.processID == pid && $0.windowID != target.windowID) ||
            ($0.isOnScreen && $0.owningApplication?.processID == ime.processID)
        }
        if guide && others.contains(where: { $0.title?.contains("练习") == true || $0.title?.contains("符号与表情") == true }) {
            stop("请先关闭已有练习或符号窗口")
        }
        let filter = SCContentFilter(display: display, including: [client, ime], exceptingWindows: others)
        let settings = SCStreamConfiguration()
        settings.width = 1920
        settings.height = 1080
        settings.sourceRect = target.frame
        settings.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        settings.showsCursor = false
        settings.capturesAudio = false
        settings.captureMicrophone = false
        let stream = SCStream(filter: filter, configuration: settings, delegate: nil)
        let recorder = Recorder()
        let recording = SCRecordingOutputConfiguration()
        recording.outputURL = folder.appendingPathComponent("take.mp4")
        let output = SCRecordingOutput(configuration: recording, delegate: recorder)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        if guide {
            let start = ProcessInfo.processInfo.systemUptime
            let data = try Data(contentsOf: URL(fileURLWithPath: "video/src/guide.json"))
            let rows = try JSONSerialization.jsonObject(with: data) as? [[Any]]
            guard let rows, rows.count == 8 else { stop("指南脚本无效") }
            var times = [Double]()
            for row in rows {
                times.append(ProcessInfo.processInfo.systemUptime - start)
                try await pause(650)
                guard let steps = row.last as? [[Any]] else { stop("步骤无效") }
                for step in steps {
                    guard let token = step.first as? String, let delay = step.last as? Int else { stop("按键无效") }
                    try key(token, panel: times.count == 7 && token != "opt+c")
                    try await pause(delay)
                }
            }
            try JSONEncoder().encode(times).write(to: folder.appendingPathComponent("times.json"))
            let host = AXUIElementCreateApplication(ime.processID)
            guard let windows = attribute(host, kAXWindowsAttribute) as? [AXUIElement],
               let practice = windows.first(where: { attribute($0, kAXTitleAttribute) as? String == "萤火虫 · 练习" }),
               let button = attribute(practice, kAXCloseButtonAttribute) else { stop("未检测到练习窗口") }
            guard AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success
            else { stop("练习窗口未关闭") }
        } else {
            try await pause(1700)
            try key("n")
            try await pause(670)
            try key("i")
            try await pause(2750)
            try key("6")
            try await pause(730)
            try key(".")
            try await pause(2800)
            check()
        }
        try await stream.stopCapture()
        for _ in 0..<100 where !recorder.finished { try await pause(50) }
        guard recorder.finished else { stop("写入超时") }
        let text = try tool("bin/axtext", ["read", String(pid)])
        if guide {
            guard text.contains("abc你"), text.contains("１２12"), text.contains("學習学习.。"), !text.hasSuffix("學習学习.。"), !text.contains("˚") else {
                stop("指南输入结果不符，请检查当前状态和候选顺序")
            }
        } else if text != example.sentence { stop("实际选词结果不符，请核对本机候选顺序") }
        print("实机上屏核对通过：", text)
    }
}
