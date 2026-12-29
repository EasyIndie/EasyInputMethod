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
