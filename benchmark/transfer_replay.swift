// Isolated replay for transfer baseline: real confirmation and recovery steps.
// Input rows: whole-word/full code (may be empty), comma-separated per-character
// codes, target text. Output: direct_ok direct_keys spell_ok spell_keys
// recovery_ok recovery_keys. No personal dictionary; temporary root per process.
import Foundation
import ime

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
let args = CommandLine.arguments
guard args.count == 3 else { fail("用法：transfer-replay CORE_TSV DATA_DIR") }
let root = FileManager.default.temporaryDirectory
    .appendingPathComponent("ime-transfer-replay-" + UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: root) }
guard ime_config_init(root.appendingPathComponent("config.toml").path) == IME_OK,
      let session = ime_session_new_with_data(
          args[1], args[2] + "/pinyin-chars.tsv", args[2] + "/pinyin-core.tsv"),
      ime_session_configure(session) == IME_OK,
      ime_session_set_mode(session, "mixed") == IME_OK,
      ime_session_set_page_size(session, 7) == IME_OK
else { fail("引擎初始化失败") }
defer { ime_session_free(session) }
ime_session_focus_out(session)

var output = ""
var cost = 0

func marked() -> Bool {
    ime_session_buffer(session).pointee != 0
}

func reset() {
    ime_session_reset(session)
    output = ""
    cost = 0
}

func appendCommit(_ result: Int32, byte: UInt8) {
    switch result {
    case IME_KEY_COMMITTED:
        let value = ime_session_commit(session)
        defer { ime_string_free(value) }
        if let text = value.data { output += String(cString: text) }
    case IME_KEY_PASS_THROUGH:
        if byte == 8 { if !output.isEmpty { output.removeLast() } }
        else if byte == 32 { output += " " }
        else { fail("意外透传按键") }
    case IME_KEY_CONSUMED:
        break
    default:
        fail("按键返回错误")
    }
}

func send(_ text: String) {
    for byte in text.utf8 {
        cost += 1
        let result = ime_session_key(session, UInt32(byte))
        appendCommit(result, byte: byte)
    }
}

// Parse pages read-only to locate a target candidate, then leave on page 0.
func targetRank(_ target: String) -> Int? {
    let count = Int(ime_session_page_count(session))
    while ime_session_page_index(session) > 0 { _ = ime_session_page(session, -1) }
    var found: Int? = nil
    for page in 0..<max(1, count) {
        if page > 0 { _ = ime_session_page(session, 1) }
        let list = ime_session_candidates(session)
        if let items = list.items {
            for index in 0..<Int(list.len) {
                if String(cString: items[index].text) == target {
                    found = page * 7 + index + 1
                    break
                }
            }
        }
        if found != nil { break }
    }
    while ime_session_page_index(session) > 0 { _ = ime_session_page(session, -1) }
    return found
}

// Type one segment and confirm the exact target with real keys (space/digit/paging).
func typeSegment(_ code: String, _ target: String) -> Bool {
    let before = output.count
    send(code)
    if !marked() {
        return output.count > before && output.hasSuffix(target)
    }
    guard let rank = targetRank(target) else {
        if marked() { send("\u{1b}") }
        return false
    }
    let page = (rank - 1) / 7
    let index = (rank - 1) % 7
    for _ in 0..<page { send("=") }
    if index == 0 { send(" ") } else { send(String(index + 1)) }
    return !marked() && output.count > before && output.hasSuffix(target)
}

func attemptSpell(_ codes: [String], _ target: String) -> (Bool, Int) {
    let chars = Array(target)
    guard chars.count == codes.count else { fail("逐字编码数与目标字数不符") }
    reset()
    for (index, code) in codes.enumerated() {
        if !typeSegment(code, String(chars[index])) { return (false, cost) }
    }
    return (output == target && !marked(), cost)
}

while let line = readLine() {
    let fields = line.components(separatedBy: "\t")
    guard fields.count == 3 else { fail("样本格式错误") }
    let code = fields[0]
    let codes = fields[1].components(separatedBy: ",")
    let target = fields[2]
    let (spellOK, spellKeys) = attemptSpell(codes, target)
    var directOK = false
    var directKeys = 0
    var recoveryOK = false
    var recoveryKeys = 0
    if code.isEmpty {
        recoveryOK = spellOK
        recoveryKeys = spellKeys
    } else {
        reset()
        directOK = typeSegment(code, target)
        directKeys = cost
        if directOK {
            recoveryOK = true
            recoveryKeys = directKeys
        } else {
            // Real recovery: cancel composition or clear committed prefix, then spell.
            var cleanup = 0
            if marked() { cleanup += 1 }
            cleanup += output.count
            recoveryOK = spellOK
            recoveryKeys = spellOK ? directKeys + cleanup + spellKeys : -1
        }
    }
    print([directOK ? 1 : 0, directKeys, spellOK ? 1 : 0, spellKeys,
           recoveryOK ? 1 : 0, recoveryKeys].map(String.init).joined(separator: " "))
}
