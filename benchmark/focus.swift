import AppKit
import ApplicationServices

func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &result) == .success ? result : nil
}
func element(_ app: AXUIElement, _ name: String) -> AXUIElement? {
    guard let value = attr(app, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}
let args = CommandLine.arguments
guard args.count == 4, let pid = Int32(args[1]), let host = NSRunningApplication(processIdentifier: pid)
else { exit(1) }
let app = AXUIElementCreateApplication(pid)
if args[3] == "activate" { host.activate(options: []); exit(0) }
guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let win = element(app, "AXFocusedWindow"),
      let title = attr(win,"AXTitle") as? String, title.contains(args[2]) else { exit(2) }
guard let field = element(app,"AXFocusedUIElement"),
      let role = attr(field,"AXRole") as? String, ["AXTextArea","AXTextField"].contains(role),
      let text = attr(field,"AXValue") as? String else { exit(3) }
print(String(decoding: try JSONEncoder().encode(text), as: UTF8.self))
if args[3] == "next" {
    guard text.isEmpty, let source = CGEventSource(stateID: .hidSystemState) else { exit(4) }
    let both: CGEventFlags = [.maskControl, .maskAlternate]
    let sequence: [(CGKeyCode, Bool, CGEventFlags)] = [
        (59,true,.maskControl),(58,true,both),(49,true,both),(49,false,both),
        (58,false,.maskControl),(59,false,[])
    ]
    for (code,down,flags) in sequence {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { exit(5) }
        if code != 49 { event.type = .flagsChanged }
        event.flags = flags
        event.post(tap: .cghidEventTap)
        usleep(30000)
    }
}
