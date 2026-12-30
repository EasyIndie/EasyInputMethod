// Offline replay, no personal dictionary. Input rows are code, per-character codes and target.
import Foundation
import ime

let args = CommandLine.arguments
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: root) }
guard args.count == 3, ime_config_init(root.appendingPathComponent("config.toml").path) == IME_OK, let session = ime_session_new_with_data(
    args[1], args[2] + "/pinyin-chars.tsv", args[2] + "/pinyin-core.tsv"),
    ime_session_configure(session) == IME_OK,
    ime_session_set_mode(session, "mixed") == IME_OK,
    ime_session_set_page_size(session, 7) == IME_OK else { exit(2) }
defer { ime_session_free(session) }
ime_session_focus_out(session) // Release the empty user store while retaining engine options.

var output = ""
var cost = 0
func marked() -> Bool { ime_session_buffer(session).pointee != 0 }
func reset() {
    ime_session_reset(session)
    output = ""
    cost = 0
}
func send(_ keys: String) {
    for byte in keys.utf8 {
        cost += 1
        switch ime_session_key(session, UInt32(byte)) {
        case IME_KEY_COMMITTED:
            let value = ime_session_commit(session)
            defer { ime_string_free(value) }
            output += String(cString: value.data)
        case IME_KEY_PASS_THROUGH:
            if byte == 8 { output.removeLast() }
            else if byte == 32 { output += " " }
            else { exit(3) }
        case IME_KEY_CONSUMED: break
        default: exit(4)
        }
    }
}
while let line = readLine() {
    let fields = line.components(separatedBy: "\t")
    guard fields.count == 3 else { exit(5) }
    let target = fields[2]
    func correct() -> Bool { output == target && !marked() }
    func spell() {
        for code in fields[1].components(separatedBy: ",") {
            send(code)
            if marked() { send(" ") }
        }
    }
    reset()
    send(fields[0] + " ")
    let strict = correct()
    reset()
    send(fields[0])
    if marked() { send(" ") }
    let direct = correct()
    if !direct {
        if marked() { send("\u{1b}") }
        let length = output.count
        send(String(repeating: "\u{8}", count: length))
        if output.isEmpty && !marked() { spell() }
    }
    let recovery = correct() ? cost : -1
    reset()
    spell()
    print(strict ? 1 : 0, direct ? 1 : 0, recovery, correct() ? cost : -1)
}
