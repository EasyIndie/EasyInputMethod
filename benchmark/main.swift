// Headless release-mode adapter. Never load the user's configuration.
import Foundation
import ime

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
let args = CommandLine.arguments
let training = args.count == 4 && args[3] == "--train"
if training {
    let config = URL(fileURLWithPath: args[1]).resolvingSymlinksInPath()
    let folder = config.deletingLastPathComponent()
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
    guard folder.deletingLastPathComponent().path == root.path,
          folder.lastPathComponent.hasPrefix("ime-learning-"),
          !FileManager.default.fileExists(atPath: folder.appendingPathComponent("user-dictionary.tsv").path)
    else { fail("训练仅允许使用新建的隔离目录") }
}
guard (args.count == 3 || training), ime_config_init(args[1]) == IME_OK else { fail("隔离配置失败") }
let dir = args[2]
let start = DispatchTime.now()
guard let session = ime_session_new_with_data(dir + "/wubi86-core.tsv",
    dir + "/pinyin-chars.tsv", dir + "/pinyin-core.tsv"),
    ime_session_configure(session) == IME_OK, ime_session_set_page_size(session, 7) == IME_OK
else { fail("引擎初始化失败") }
defer { ime_session_free(session) }
print(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds)
var mode = ""
while let line = readLine() {
    let fields = line.components(separatedBy: "\t")
    guard fields.count == 3 else { fail("样本格式错误") }
    ime_session_reset(session)
    if fields[0] != mode {
        mode = fields[0]
        guard ime_session_set_mode(session, mode) == IME_OK else { fail("模式错误") }
    }
    let keys = Array(fields[1].utf8)
    var times = [String]()
    var rank = 0
    var committed = false
    for (index, byte) in keys.enumerated() {
        let before = DispatchTime.now()
        let result = ime_session_key(session, UInt32(byte))
        times.append(String(DispatchTime.now().uptimeNanoseconds - before.uptimeNanoseconds))
        if result == IME_KEY_COMMITTED {
            let value = ime_session_commit(session)
            defer { ime_string_free(value) }
            committed = true
            if index == keys.count - 1, let text = value.data, String(cString: text) == fields[2] { rank = 1 }
            break
        }
        guard result == IME_KEY_CONSUMED else { fail("按键异常") }
    }
    if !committed {
        for page in 0..<max(1, Int(ime_session_page_count(session))) {
            if page > 0 && ime_session_page(session, 1) != IME_OK { fail("翻页失败") }
            let list = ime_session_candidates(session)
            if let items = list.items {
                for i in 0..<Int(list.len) where String(cString: items[i].text) == fields[2] {
                    rank = page * 7 + i + 1
                    break
                }
            }
            if rank > 0 { break }
        }
    }
    if training {
        guard !committed, rank > 0, ime_session_select(session, Int32((rank - 1) % 7)) == IME_OK
        else { fail("目标词未能选中") }
        let value = ime_session_commit(session)
        defer { ime_string_free(value) }
        guard let text = value.data, String(cString: text) == fields[2],
              ime_session_dictionary_error(session) == 0 else { fail("选词回读或词库异常") }
    }
    print("\(rank)\t\(committed ? 1 : 0)\t" + times.joined(separator: ","))
}
