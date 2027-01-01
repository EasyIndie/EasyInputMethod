import AppKit

let app = NSApplication.shared
let workspace = NSWorkspace.shared
let previous = workspace.frontmostApplication
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let allowed = ["notice", "practice"].map { root.appendingPathComponent($0).standardizedFileURL }
let parent = getppid()
let window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 320, height: 100),
                      styleMask: [.titled], backing: .buffered, defer: false)
window.title = "旁白测试准备"
app.setActivationPolicy(.accessory)
window.center()
window.makeKeyAndOrderFront(nil)
app.activate(ignoringOtherApps: true)
var stable = 0
var armed = false
var blocked = false

func flag(_ name: String) {
    if !FileManager.default.createFile(atPath: directory.appendingPathComponent(name).path,
                                       contents: nil) { exit(2) }
}

func inspect(_ front: NSRunningApplication?) {
    guard armed, !blocked, let front, front.processIdentifier != getpid() else { return }
    if let url = front.executableURL, allowed.contains(url.standardizedFileURL) { return }
    blocked = true
    flag("blocked")
}

let observer = workspace.notificationCenter.addObserver(
    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
) { note in
    inspect(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
}
Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
    if getppid() != parent { exit(1) }
    if FileManager.default.fileExists(atPath: directory.appendingPathComponent("stop").path) {
        if !blocked && app.isActive { previous?.activate(options: []) }
        exit(0)
    }
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    if session == nil || session?["CGSSessionScreenIsLocked"] as? Bool == true {
        if !blocked { blocked = true; flag("blocked") }
    }
    let front = workspace.frontmostApplication
    if !armed && !blocked {
        let ready = front?.processIdentifier == getpid() && window.isKeyWindow
            && !(window.firstResponder is NSText)
        stable = ready ? stable + 1 : 0
        if stable >= 20 { armed = true; flag("ready") }
    }
    inspect(front)
    let request = directory.appendingPathComponent("return")
    if FileManager.default.fileExists(atPath: request.path) {
        if blocked || (front?.processIdentifier == getpid() && window.isKeyWindow) {
            try? FileManager.default.removeItem(at: request)
        } else if front != nil {
            window.makeKeyAndOrderFront(nil)
            app.activate(ignoringOtherApps: true)
        }
    }
}
app.run()
