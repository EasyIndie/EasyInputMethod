import AppKit
import Carbon

final class Field: NSTextView {
    var presses = 0
    var marks = 0
    var inserts = 0
    override func keyDown(with event: NSEvent) {
        presses += 1
        super.keyDown(with: event)
    }
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        marks += 1
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }
    override func insertText(_ string: Any, replacementRange: NSRange) {
        inserts += 1
        super.insertText(string, replacementRange: replacementRange)
    }
}

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let rect = NSRect(x: 160,y: 300,width: 500,height: 160)
let win = NSWindow(contentRect: rect, styleMask: [.titled], backing: .buffered, defer: false)
let view = Field(frame: rect)
win.title = "输入源切换对照 · 临时文稿"
win.contentView = view
win.makeKeyAndOrderFront(nil)
win.makeFirstResponder(view)
app.activate(ignoringOtherApps: true)
let request = root.appendingPathComponent("request")
var last = ""
let start = Date()
Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
    if Date().timeIntervalSince(start)>90 { exit(2) }
    guard let value = try? String(contentsOf: request, encoding: .utf8), value != last else { return }
    last = value
    guard let ctx = view.inputContext else { exit(3) }
    let action = value.split(separator: " ").last
    if action == "reset" {
        ctx.discardMarkedText()
        view.string = ""
        view.presses = 0
        view.marks = 0
        view.inserts = 0
    } else if action == "tis" {
        let query = [kTISPropertyInputSourceID as String:"cn.jokerhub.inputmethod.Lampyris.default"]
        guard let sources = TISCreateInputSourceList(query as CFDictionary, false).takeRetainedValue() as? [TISInputSource],
              let source = sources.first, TISSelectInputSource(source) == noErr else { exit(5) }
    } else if action == "local" {
        ctx.selectedKeyboardInputSource = "cn.jokerhub.inputmethod.Lampyris.default"
    } else if action == "abc" {
        ctx.selectedKeyboardInputSource = "com.apple.keylayout.ABC"
    }
    let tis = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
    guard let raw = TISGetInputSourceProperty(tis,kTISPropertyInputSourceID) else { exit(4) }
    let id = Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    let result: [String:Any] = ["request":value,"tis":id,"context":ctx.selectedKeyboardInputSource ?? "",
        "active":win.isKeyWindow && win.firstResponder === view && app.isActive,
        "keys":view.presses,"marks":view.marks,"inserts":view.inserts,"marked":view.hasMarkedText(),
        "output":view.string == "一地在" ? "chinese" : view.string == "g f d " ? "latin" : view.string.isEmpty ? "empty" : "other"]
    try? JSONSerialization.data(withJSONObject: result).write(to:root.appendingPathComponent("response"),options:.atomic)
}
app.run()
