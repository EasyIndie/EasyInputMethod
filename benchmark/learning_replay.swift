// Isolated learning replay for T-LOOP-04. Reads JSON lines on stdin and writes
// JSON lines on stdout. Requires a fresh disposable directory under the system
// temporary directory whose name starts with "ime-learning-" (the same guard
// family as benchmark/main.swift's training mode). Never reads real user config.
import Foundation
import ime

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
let args = CommandLine.arguments
guard args.count == 2 else { fail("用法：learning-replay CONFIG_TOML") }
let configURL = URL(fileURLWithPath: args[1]).resolvingSymlinksInPath()
let folder = configURL.deletingLastPathComponent()
let tempRoot = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
guard folder.deletingLastPathComponent().path == tempRoot.path,
      folder.lastPathComponent.hasPrefix("ime-learning-")
else { fail("训练仅允许使用新建的隔离目录") }
guard ime_config_init(configURL.path) == IME_OK,
      let session = ime_session_new_with_data(
          args[1].isEmpty ? "" : FileManager.default.currentDirectoryPath + "/data/generated/wubi86-core.tsv",
          FileManager.default.currentDirectoryPath + "/data/generated/pinyin-chars.tsv",
          FileManager.default.currentDirectoryPath + "/data/generated/pinyin-core.tsv"),
      ime_session_configure(session) == IME_OK,
      ime_session_set_page_size(session, 7) == IME_OK
else { fail("引擎初始化失败") }
defer { ime_session_free(session) }
guard ime_session_set_mode(session, "mixed") == IME_OK else { fail("模式失败") }

let dictionaryURL = folder.appendingPathComponent("user-dictionary.tsv")

func readDictionary() -> [[Any]] {
    guard let text = try? String(contentsOf: dictionaryURL, encoding: .utf8) else { return [] }
    var rows: [[Any]] = []
    for line in text.split(separator: "\n") {
        if line.isEmpty || line.hasPrefix("#") { continue }
        let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard fields.count == 4, let weight = Int(fields[3]) else { continue }
        rows.append([fields[0], fields[1], fields[2], weight])
    }
    return rows.sorted { lhs, rhs in
        let a = (lhs[0] as! String, lhs[1] as! String, lhs[2] as! String)
        let b = (rhs[0] as! String, rhs[1] as! String, rhs[2] as! String)
        if a.0 != b.0 { return a.0 < b.0 }
        if a.1 != b.1 { return a.1 < b.1 }
        return a.2 < b.2
    }
}

func sourceName(_ value: Int32) -> String {
    switch value {
    case IME_SOURCE_CODE_TABLE: return "code_table"
    case IME_SOURCE_PINYIN: return "pinyin"
    case IME_SOURCE_PHRASE: return "phrase"
    case IME_SOURCE_DYNAMIC: return "dynamic"
    default: return "unknown"
    }
}

func candidateJSON(_ c: ImeCandidate, rank: Int, page: Int, index: Int) -> [String: Any] {
    let text = c.text.map { String(cString: $0) } ?? ""
    let code = c.code.map { String(cString: $0) } ?? ""
    return [
        "rank": rank, "page": page, "index": index, "text": text,
        "code": code, "weight": Int(c.weight),
        "source": sourceName(c.source), "is_prefix": c.is_prefix != 0,
    ]
}

func reset() {
    ime_session_reset(session)
}

func send(_ text: String) {
    for byte in text.utf8 {
        let result = ime_session_key(session, UInt32(byte))
        if result == IME_KEY_COMMITTED {
            let value = ime_session_commit(session)
            ime_string_free(value)
        } else if result < 0 {
            fail("按键返回错误 \(result)")
        }
    }
}

func currentPageCandidates() -> [[String: Any]] {
    let page = Int(ime_session_page_index(session))
    let list = ime_session_candidates(session)
    var rows: [[String: Any]] = []
    if let items = list.items {
        for index in 0..<Int(list.len) {
            rows.append(candidateJSON(items[index], rank: page * 7 + index + 1,
                                      page: page, index: index))
        }
    }
    return rows
}

func snapshotCandidates(cap: Int = 200) -> ([[String: Any]], Int, Int) {
    let count = max(1, Int(ime_session_page_count(session)))
    while ime_session_page_index(session) > 0 { _ = ime_session_page(session, -1) }
    var rows: [[String: Any]] = []
    for page in 0..<count {
        if page > 0 { _ = ime_session_page(session, 1) }
        let list = ime_session_candidates(session)
        if let items = list.items {
            for index in 0..<Int(list.len) {
                if rows.count >= cap { break }
                rows.append(candidateJSON(items[index], rank: page * 7 + index + 1,
                                          page: page, index: index))
            }
        }
        if rows.count >= cap { break }
    }
    while ime_session_page_index(session) > 0 { _ = ime_session_page(session, -1) }
    return (rows, Int(ime_session_page_index(session)), Int(ime_session_page_count(session)))
}

func response(_ object: [String: Any]) {
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data("\n".utf8))
}

// Process all request lines in one session; each op ends the process so callers
// can restart cleanly between before/after observations.
func handle(_ op: [String: Any]) {
    let name = op["op"] as? String ?? ""
    var result: [String: Any] = ["op": name]
    if ["add", "remove", "export", "import", "focus_out"].contains(name) {
        reset()
    }
    switch name {
    case "query":
        reset()
        let code = op["code"] as? String ?? ""
        send(code)
        let (rows, page, pages) = snapshotCandidates()
        result["candidates"] = rows
        result["page_index"] = page
        result["page_count"] = pages
        result["buffer"] = String(cString: ime_session_buffer(session))
        result["dictionary_error"] = Int(ime_session_dictionary_error(session))
    case "keys":
        reset()
        let keys = op["keys"] as? String ?? ""
        var text = ""
        var selected: [String: Any]? = nil
        var events: [[String: Any]] = []
        for byte in keys.utf8 {
            var before: [[String: Any]] = []
            let pageBefore = Int(ime_session_page_index(session))
            let bufferBefore = String(cString: ime_session_buffer(session))
            if byte == 32 || (byte >= 49 && byte <= 57) || byte == 59 || byte == 39 {
                before = currentPageCandidates()
            }
            let r = ime_session_key(session, UInt32(byte))
            if r == IME_KEY_COMMITTED {
                let value = ime_session_commit(session)
                defer { ime_string_free(value) }
                if let data = value.data { text += String(cString: data) }
                if !before.isEmpty {
                    let index: Int?
                    if byte == 32 { index = 0 }
                    else if byte >= 49 && byte <= 57 { index = Int(byte - 49) }
                    else { index = nil }
                    if let index, index < before.count {
                        let candidate = before[index]
                        let preferred: Bool
                        if byte == 59 || byte == 39 {
                            preferred = true
                        } else if byte >= 49 && byte <= 57 {
                            preferred = byte != 49 || pageBefore > 0
                        } else {
                            preferred = pageBefore > 0
                        }
                        selected = candidate
                        events.append([
                            "key": String(UnicodeScalar(byte)),
                            "page": pageBefore,
                            "index": index,
                            "preferred": preferred,
                            "buffer": bufferBefore,
                            "candidate": candidate,
                        ])
                    }
                }
            } else if r == IME_KEY_PASS_THROUGH {
                if byte == 32 { text += " " }
                else if byte == 8 { if !text.isEmpty { text.removeLast() } }
            } else if r < 0 {
                fail("按键错误")
            }
        }
        result["text"] = text
        result["buffer"] = String(cString: ime_session_buffer(session))
        result["events"] = events
        if let selected { result["selected"] = selected }
        result["dictionary_error"] = Int(ime_session_dictionary_error(session))
    case "train":
        reset()
        let code = op["code"] as? String ?? ""
        let target = op["target"] as? String ?? ""
        send(code)
        if ime_session_buffer(session).pointee != 0 {
            let count = max(1, Int(ime_session_page_count(session)))
            while ime_session_page_index(session) > 0 { _ = ime_session_page(session, -1) }
            var found: [String: Any]? = nil
            var foundRank = 0
            for page in 0..<count {
                if page > 0 { _ = ime_session_page(session, 1) }
                let list = ime_session_candidates(session)
                if let items = list.items {
                    for index in 0..<Int(list.len) {
                        if String(cString: items[index].text) == target {
                            found = candidateJSON(items[index], rank: page * 7 + index + 1,
                                                  page: page, index: index)
                            foundRank = page * 7 + index + 1
                            break
                        }
                    }
                }
                if found != nil { break }
            }
            guard let selected = found else { fail("目标词未能选中") }
            let index = selected["index"] as! Int
            let status = ime_session_select(session, Int32(index))
            guard status == IME_OK || status == IME_SELECT_PARTIAL else { fail("选择失败 \(status)") }
            let value = ime_session_commit(session)
            defer { ime_string_free(value) }
            let committed = value.data.map { String(cString: $0) } ?? ""
            guard committed == target, ime_session_dictionary_error(session) == 0
            else { fail("选词回读或词库异常") }
            result["selected"] = selected
            result["rank"] = foundRank
            result["committed"] = committed
        } else {
            fail("目标词已自动上屏，无法训练")
        }
        result["dictionary_error"] = Int(ime_session_dictionary_error(session))
    case "add", "remove":
        let scheme = op["scheme"] as? String ?? "wubi"
        let code = op["code"] as? String ?? ""
        let text = op["text"] as? String ?? ""
        let status = scheme.withCString { s in
            code.withCString { c in
                text.withCString { t in
                    name == "add"
                        ? ime_session_dictionary_add(session, s, c, t)
                        : ime_session_dictionary_remove(session, s, c, t)
                }
            }
        }
        result["status"] = Int(status)
    case "export", "import":
        let path = op["path"] as? String ?? ""
        let status = path.withCString { p in
            name == "export"
                ? ime_session_dictionary_export(session, p)
                : ime_session_dictionary_import(session, p)
        }
        result["status"] = Int(status)
    case "focus_out":
        ime_session_focus_out(session)
        result["focus"] = true
    default:
        fail("未知操作 \(name)")
    }
    let message = ime_session_dictionary_error_message(session)
    defer { ime_string_free(message) }
    if let data = message.data { result["dictionary_error_message"] = String(cString: data) }
    result["dictionary"] = readDictionary()
    response(result)
}

while let line = readLine() {
    guard let data = line.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { fail("输入不是 JSON 对象") }
    handle(object)
}
