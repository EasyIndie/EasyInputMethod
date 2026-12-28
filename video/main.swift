import Cocoa
import ime

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
func fail(_ reason: String) -> Never {
    FileHandle.standardError.write(Data(("采集失败：" + reason + "\n").utf8))
    exit(1)
}
func save(_ rep: NSBitmapImageRep?, _ name: String) throws {
    guard let rep, let png = rep.representation(using: .png, properties: [:]) else { fail(name) }
    try png.write(to: output.appendingPathComponent(name + ".png"))
    print(name, rep.pixelsWide, rep.pixelsHigh)
}
guard ime_config_init(root.appendingPathComponent("config.toml").path) == IME_OK,
      ImeConfig.setString("appearance.theme", "dark"),
      !ImeConfig.bool("candidate.show_wubi_learning"),
      let appearance = NSAppearance(named: .darkAqua) else { fail("隔离配置") }
app.appearance = appearance
let loaded = ImeSession.load(resources: root.appendingPathComponent("Resources"), extended: false)
guard let session = loaded.session, loaded.warning == nil else { fail("核心词库") }
guard ImeConfig.string("mode") == "mixed", ImeConfig.int("candidate.count") == 7 else { fail("默认输入设置") }
session.setMode("mixed")
session.setPageSize(7)
let panel = CandidateWindow()
panel.setAppearanceForTesting(appearance)
panel.updateStatus(CandidateStatus(mode: "mixed", fullWidth: false, traditional: false, chinesePunctuation: true))
let example = try Example.read()
let editor = NSTextView(frame: NSRect(x: 0, y: 0, width: 340, height: 56))
let host = NSWindow(contentRect: editor.frame, styleMask: .borderless, backing: .buffered, defer: false)
host.appearance = appearance
host.contentView = editor
editor.textContainerInset = NSSize(width: 10, height: 10)
editor.backgroundColor = NSColor(srgbRed: 0.12, green: 0.12, blue: 0.12, alpha: 1)
editor.textColor = .white
editor.font = .systemFont(ofSize: 24)
editor.string = example.prefix
editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
let insertion = NSRange(location: NSNotFound, length: 0)
func snapshotText(_ name: String) throws {
    editor.layoutSubtreeIfNeeded()
    guard let rep = editor.bitmapImageRepForCachingDisplay(in: editor.bounds) else { fail(name) }
    editor.cacheDisplay(in: editor.bounds, to: rep)
    try save(rep, "text-" + name)
}
try snapshotText("start")
var code = ""
for key in "ni".unicodeScalars {
    guard case .consumed = session.feed(key.value) else { fail("组合输入") }
    code.unicodeScalars.append(key)
    editor.setMarkedText(NSAttributedString(string: session.buffer, attributes: [.underlineStyle: NSUnderlineStyle.single.rawValue]),
                         selectedRange: NSRange(location: session.buffer.utf16.count, length: 0), replacementRange: insertion)
    try snapshotText(code)
    let items = session.candidates(limit: 7)
    print(code, items.map { $0.text })
    if code == "ni" {
        guard items.count >= 6, items[0].text == "悄", items[5].text == "你", items[5].source == .pinyin else { fail("请复核候选顺序") }
    }
    panel.update(candidates: items, pageIndex: session.pageIndex, pageCount: session.pageCount, input: session.buffer, showsNavigationHint: true)
    panel.layout(at: NSRect(x: 20, y: 640, width: 2, height: 22), within: NSRect(x: 0, y: 0, width: 1440, height: 900))
    try save(panel.renderSnapshotForTesting(), "input-" + code)
}
guard !panel.learningVisibleForTesting,
      ImeConfig.setToml("candidate.show_wubi_learning", "true"),
      WubiLearning.lookup("悄")?.code?.uppercased() == "NIEG" else { fail("学习区设置或完整码") }
panel.update(candidates: session.candidates(limit: 7), pageIndex: session.pageIndex, pageCount: session.pageCount,
             input: session.buffer, showsNavigationHint: true)
panel.layout(at: NSRect(x: 20, y: 640, width: 2, height: 22), within: NSRect(x: 0, y: 0, width: 1440, height: 900))
guard panel.learningVisibleForTesting else { fail("学习区未显示") }
try save(panel.renderSnapshotForTesting(), "learning")
guard case .committed(let result) = session.feed(54), result == "你" else { fail("数字选词") }
editor.insertText(result, replacementRange: insertion)
guard editor.string == example.prefix + "你" else { fail("文本上屏") }
try snapshotText("done")
guard case .committed(let punctuation) = session.feed(46), punctuation == "。" else { fail("中文句号") }
editor.insertText(punctuation, replacementRange: insertion)
guard editor.string == example.sentence else { fail("致谢文案不一致") }
try snapshotText("sentence")
panel.hide()
let practice = PracticeWindow.shared
practice.prepareForTesting(progressURL: root.appendingPathComponent("practice.tsv"))
defer { practice.closeForTesting() }
guard let window = practice.windowForTesting, let view = window.contentView else { fail("练习窗口") }
window.appearance = appearance
func record(_ name: String) throws {
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { fail(name) }
    view.cacheDisplay(in: view.bounds, to: rep)
    var opaque: NSBitmapImageRep?
    appearance.performAsCurrentDrawingAppearance {
        opaque = ImeAppearance.opaqueSnapshot(rep, background: .windowBackgroundColor)
    }
    try save(opaque, name)
}
for _ in 0..<4000 {
    if practice.questionForTesting == "禾" { break }
    practice.nextForTesting()
}

let question = practice.questionForTesting
let answer = practice.expectedAnswerForTesting
guard question == "禾", answer == "t" else { fail("请复核字根题") }
try record("question")
practice.typeForTesting(answer)
guard practice.statsForTesting(.roots).correct == 1 else { fail("练习判分") }
try record("feedback")
