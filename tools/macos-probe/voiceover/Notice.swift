import AppKit

func locked() -> Bool {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return true }
    return session["CGSSessionScreenIsLocked"] as? Bool ?? false
}

if CommandLine.arguments.contains("--unlocked") {
    exit(locked() ? 1 : 0)
}
let app = NSApplication.shared
if CommandLine.arguments.contains("--state") {
    print(NSWorkspace.shared.isVoiceOverEnabled ? "on" : "off")
    exit(0)
}
app.setActivationPolicy(.accessory)
let window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 320, height: 100),
                      styleMask: [.titled], backing: .buffered, defer: false)
window.title = "旁白稳定性测试"
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
DispatchQueue.global().async {
    while let text = readLine() {
        DispatchQueue.main.sync {
            FileHandle.standardError.write(Data("post active=\(app.isActive) key=\(window.isKeyWindow)\n".utf8))
            NSAccessibility.post(element: window, notification: .announcementRequested,
                                 userInfo: [.announcement: text,
                                            .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }
    exit(0)
}
Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
    if locked() { exit(3) }
}
app.run()
