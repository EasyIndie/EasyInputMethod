// 会话 FFI 的 Swift 封装。
//
// 只做「指针 <> Swift 类型」的转换，不承载任何引擎逻辑（业务全在 Rust 侧）。
// 线程绑定：一个 ImeSession 只在主线程使用（IMK 控制器回调都在主线程）。

import Cocoa
import ime

/// Coalesce only the first paint in a burst of quick confirmations.
struct InitialCandidateDisplay {
    private enum Phase {
        case idle
        case waiting(until: TimeInterval)
        case confirmed(until: TimeInterval)
    }
    private var phase = Phase.idle

    mutating func begin(at now: TimeInterval) -> TimeInterval {
        defer { phase = .waiting(until: now + 0.2) }
        if case .confirmed(let deadline) = phase, now <= deadline { return 0.165 }
        return 0.045
    }

    mutating func confirm(at now: TimeInterval) {
        guard case .waiting(let deadline) = phase, now <= deadline else {
            reset()
            return
        }
        phase = .confirmed(until: now + 0.3)
    }

    mutating func reset() { phase = .idle }
}

/// Keyboard focus within the currently visible candidate page.
struct CandidateSelectionState {
    private(set) var index = 0

    @discardableResult
    mutating func move(_ delta: Int, count: Int) -> Int? {
        guard count > 0 else {
            reset()
            return nil
        }
        index = min(max(index + delta, 0), count - 1)
        return index
    }

    /// ADR-398：按序号直接定位（⌥1–9 只看不上屏），越界按边界夹紧。
    @discardableResult
    mutating func select(_ target: Int, count: Int) -> Int? {
        guard count > 0 else {
            reset()
            return nil
        }
        index = min(max(target, 0), count - 1)
        return index
    }

    /// Use the visible keyboard focus for this key only (ADR-339).
    mutating func feed(_ codepoint: UInt32, to session: ImeSession) -> ImeKeyResult {
        let highlight = index
        reset()
        if codepoint == 0x20, highlight > 0, session.isComposing,
           let text = session.select(highlight) {
            return session.isComposing ? .consumed : .committed(text)
        }
        return session.feed(codepoint, highlight: highlight)
    }

    mutating func reset() { index = 0 }
}

/// 候选来源（对应 C 头 `IME_SOURCE_*`）。
enum CandidateSource: Int32 {
    case codeTable = 0
    case pinyin = 1
    case phrase = 2
    case dynamic = 3
    /// 宿主侧符号 / emoji 候选（U3-5），不经过核心引擎。
    case symbol = 4

    /// 混输来源标签（中文）。
    var label: String {
        switch self {
        case .codeTable: return "五笔"
        case .pinyin: return "拼"
        case .phrase: return "词"
        case .dynamic: return "常"
        case .symbol: return "符"
        }
    }
}

/// 单个候选。
struct ImeCandidate {
    let text: String
    let code: String
    let source: CandidateSource
    let isPrefix: Bool
}

/// Read-only, bounded teaching data supplied by the Rust model.
struct WubiLearning {
    struct Root { let text: String; let key: String }
    struct Character {
        let text: String
        let code: String?
        let category: String?
        let rule: String?
        let roots: [Root]
        let recognition: Root?
    }
    let code: String?
    let rule: String
    let characters: [Character]

    static func lookup(_ text: String) -> WubiLearning? {
        let value = text.withCString { ime_wubi_learning($0) }
        defer { ime_string_free(value) }
        guard let pointer = value.data, value.len > 0, value.len <= 65536 else { return nil }
        let bytes = UnsafeRawBufferPointer(start: pointer, count: Int(value.len))
        guard let payload = String(bytes: bytes, encoding: .utf8) else { return nil }
        let lines = payload.components(separatedBy: "\n")
        let header = lines[0].components(separatedBy: "\t")
        guard header.count == 3, header[0] == "wubi-learning-v1", lines.count <= 257 else { return nil }
        func optional(_ value: String) -> String? { value.isEmpty ? nil : value }
        func pair(_ value: String) -> Root? {
            let fields = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard fields.count == 2, !fields[0].isEmpty, fields[1].count == 1,
                  let key = fields[1].utf8.first, (97...121).contains(key) else { return nil }
            return Root(text: String(fields[0]), key: String(fields[1]).uppercased())
        }
        var characters: [Character] = []
        for line in lines.dropFirst() {
            let fields = line.components(separatedBy: "\t")
            guard fields.count == 6, fields[0].count == 1 else { return nil }
            let encodedRoots = fields[4].split(separator: " ").map(String.init)
            let roots = encodedRoots.compactMap(pair)
            guard roots.count == encodedRoots.count else { return nil }
            let recognition = pair(fields[5])
            guard fields[5].isEmpty || recognition != nil else { return nil }
            characters.append(Character(text: fields[0], code: optional(fields[1]), category: optional(fields[2]),
                rule: optional(fields[3]), roots: roots, recognition: recognition))
        }
        guard characters.map(\.text).joined() == text else { return nil }
        return WubiLearning(code: optional(header[1]), rule: header[2], characters: characters)
    }
}

/// `ime_session_key` 的结果。
enum ImeKeyResult {
    case consumed
    case committed(String)
    case passThrough
    case failure(Int32)
}

/// A recognized shortcut is consumed even if persistence fails.
enum ShortcutResult {
    case unmatched, handled, failed
    var consumed: Bool { self != .unmatched }
}

/// 会话用途：普通会话读写日用词库；练习会话从构造起隔离词库且不可切换。
enum ImeSessionPurpose {
    case normal
    case practice
}

/// 不透明会话句柄的封装。
final class ImeSession {
    private var handle: OpaquePointer?
    let purpose: ImeSessionPurpose

    /// 从真实数据文件创建；加载失败返回 `nil`。
    init?(wubiPath: String, pinyinCharsPath: String?, pinyinWordsPath: String?,
          purpose: ImeSessionPurpose = .normal) {
        self.purpose = purpose
        func create(_ wubi: UnsafePointer<CChar>, _ chars: UnsafePointer<CChar>?,
                    _ words: UnsafePointer<CChar>?) -> OpaquePointer? {
            purpose == .practice
                ? ime_session_new_for_practice(wubi, chars, words)
                : ime_session_new_with_data(wubi, chars, words)
        }
        let created: OpaquePointer? = wubiPath.withCString { wubi in
            if let chars = pinyinCharsPath {
                return chars.withCString { charsPtr in
                    if let words = pinyinWordsPath {
                        return words.withCString { wordsPtr in
                            create(wubi, charsPtr, wordsPtr)
                        }
                    }
                    return create(wubi, charsPtr, nil)
                }
            }
            return create(wubi, nil, nil)
        }
        guard let created else { return nil }
        self.handle = created
        if purpose == .normal {
            _ = ime_session_batch_learning(created)
            termination = NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.flushLearning() }
        }
    }

    /// Try a complete tier at a time. Never discard a working session for sample data.
    static func load(resources: URL?, extended: Bool, keeping previous: ImeSession? = nil)
        -> (session: ImeSession?, warning: String?) {
        func fallback(_ reason: String) -> (ImeSession?, String) {
            if let previous { return (previous, reason + "，已保留当前词库") }
            return (sample(), reason + "，已回退内置样本")
        }
        guard let resources else { return fallback("找不到应用资源目录") }
        func file(_ name: String) -> String? {
            let path = resources.appendingPathComponent(name + ".tsv").path
            return FileManager.default.fileExists(atPath: path) ? path : nil
        }
        let chars = file("pinyin-chars")
        var warning: String?
        if extended {
            if let wubi = file("wubi86-extended"), let words = file("pinyin-extended"), let chars {
                if let loaded = ImeSession(wubiPath: wubi, pinyinCharsPath: chars, pinyinWordsPath: words) {
                    return (loaded, nil)
                }
                warning = "扩展词库损坏、为空或无法读取，已回退核心词库"
            } else {
                warning = "扩展词库文件缺失，已回退核心词库"
            }
        }
        guard let wubi = file("wubi86-core") else { return fallback("缺少核心五笔码表") }
        let words = chars == nil ? nil : file("pinyin-core")
        if chars == nil {
            warning = "缺少拼音字表，混输的拼音兜底不可用"
        } else if words == nil {
            warning = "缺少拼音词表，拼音词组及简拼不可用"
        }
        if previous != nil && (chars == nil || words == nil) { return fallback("核心拼音数据不完整") }
        guard let core = ImeSession(wubiPath: wubi, pinyinCharsPath: chars, pinyinWordsPath: words)
        else { return fallback("核心码表或拼音数据损坏、为空或无法读取") }
        return (core, warning)
    }

    /// 内置样本引擎（数据文件缺失时的兜底，保证宿主仍可启动）。
    static func sample() -> ImeSession? {
        guard let handle = ime_session_new() else { return nil }
        let session = ImeSession(handle: handle)
        return session
    }

    private init(handle: OpaquePointer) {
        self.handle = handle
        self.purpose = .normal
    }

    private var termination: NSObjectProtocol?
    private var learningTimer: Timer?

    private func flushLearning() {
        learningTimer?.invalidate()
        learningTimer = nil
        if let handle { _ = ime_session_flush_learning(handle) }
    }

    deinit {
        learningTimer?.invalidate()
        if let termination { NotificationCenter.default.removeObserver(termination) }
        if let handle {
            ime_session_free(handle)
        }
    }

    /// 组合缓冲区（预编辑串）；无组合时为空串。
    var buffer: String {
        guard let handle, let ptr = ime_session_buffer(handle) else { return "" }
        return String(cString: ptr)
    }

    var isComposing: Bool { !buffer.isEmpty }

    /// Keep client navigation from editing marked text while the engine owns it.
    func consumesCompositionNavigation(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, isComposing,
            ((123...126).contains(event.keyCode)
                || [115, 117, 119].contains(event.keyCode))
        else { return false }
        return event.modifierFlags.intersection([.command, .control, .option]).isEmpty
    }

    /// The core always starts Chinese composition with the literal lowercase ASCII key.
    func initialMarkedText(_ codepoint: UInt32) -> String? {
        guard (97...122).contains(codepoint), !isEnglish, !isComposing,
              let letter = Unicode.Scalar(codepoint) else { return nil }
        return String(letter)
    }

    /// 喂入一个 Unicode 码点。
    func feed(_ codepoint: UInt32, highlight: Int = 0) -> ImeKeyResult {
        guard let handle else { return .failure(IME_ERR_NULL) }
        _ = ime_session_configure(handle)
        _ = ime_session_set_highlight(handle, Int32(highlight))
        let code = ime_session_key(handle, codepoint)
        switch code {
        case IME_KEY_COMMITTED:
            return .committed(commit())
        case IME_KEY_CONSUMED:
            return .consumed
        case IME_KEY_PASS_THROUGH:
            return .passThrough
        default:
            return .failure(code)
        }
    }

    var variantError: Int32 { ime_session_variant_error(handle) }
    var isTraditional: Bool { ime_session_is_traditional(handle) == 1 }
    var variantErrorMessage: String? {
        guard variantError != IME_OK else { return nil }
        return "繁体转换数据不可用，当前输出简体（错误码：\(variantError)）。请重新安装完整包，或修复资源后先切简体再启用繁体。"
    }
    var dictionaryError: Int32 { ime_session_dictionary_error(handle) }
    var dictionaryOperationError: String? {
        let result = ime_session_dictionary_error_message(handle)
        defer { ime_string_free(result) }
        guard let text = result.data, result.len > 0 else { return nil }
        return String(cString: text)
    }
    func addWord(scheme: String, code: String, text: String) -> Int32 {
        scheme.withCString { a in code.withCString { b in text.withCString { c in
            ime_session_dictionary_add(handle, a, b, c)
        } } }
    }
    func importDictionary(_ path: String) -> Int32 {
        path.withCString { ime_session_dictionary_import(handle, $0) }
    }
    func removeWord(scheme: String, code: String, text: String) -> Int32 {
        scheme.withCString { a in code.withCString { b in text.withCString { c in
            ime_session_dictionary_remove(handle, a, b, c)
        } } }
    }
    func exportDictionary(_ path: String) -> Int32 {
        path.withCString { ime_session_dictionary_export(handle, $0) }
    }

    func prepare() { _ = ime_session_configure(handle) }

    var isEnglish: Bool { ime_session_is_english(handle) == 1 }
    /// 当前是否全角（含 Shift+Space 临时切换）。
    var isFullWidth: Bool { ime_session_is_full_width(handle) == 1 }
    func toggleEnglish() { _ = ime_session_toggle_english(handle) }
    /// 全/半角切换：翻转 `input.full_width` 并写回配置（默认 `alt+f`）。
    ///
    /// ADR-305：与标点/字形一致——写配置而不是只改会话覆盖，
    /// 这样设置面板的同一行会随配置变化即时刷新，重启后偏好也保留。
    @discardableResult
    func toggleWidth() -> Bool {
        let next = (ImeConfig.string("input.full_width") ?? "half") == "half" ? "full" : "half"
        guard ImeConfig.setString("input.full_width", next) else { return false }
        _ = ime_session_configure(handle)
        return true
    }

    /// 中英标点切换：翻转 `input.punctuation` 并写回配置（默认 `Ctrl+.`）。
    @discardableResult
    func togglePunctuation() -> Bool {
        let next =
            (ImeConfig.string("input.punctuation") ?? "chinese") == "chinese"
            ? "english" : "chinese"
        guard ImeConfig.setString("input.punctuation", next) else { return false }
        prepare()
        return true
    }

    /// 简/繁切换：翻转 `input.chinese_variant` 并写回配置（默认 `Ctrl+Shift+T`，避开编辑器 `Ctrl+Shift+F`）。
    @discardableResult
    func toggleVariant() -> Bool {
        let next =
            (ImeConfig.string("input.chinese_variant") ?? "simplified") == "simplified"
            ? "traditional" : "simplified"
        guard ImeConfig.setString("input.chinese_variant", next) else { return false }
        prepare()
        return true
    }

    /// 注入简→繁转换表（宿主从包内 Resources 载入）。
    @discardableResult
    func setVariantData(_ path: String) -> Int32 {
        guard let handle else { return IME_ERR_NULL }
        return path.withCString { ime_session_set_variant_data(handle, $0) }
    }

    // 单独 Shift 切换中英（对齐搜狗/微信）：需要 flagsChanged 的按下/抬起。
    private var shiftDown = false
    private var shiftUsedByKey = false
    private var lastModifierChangeAt: TimeInterval = 0
    private static let chordSettleWindow: TimeInterval = 0.02

    /// flagsChanged：记录 Shift 状态；仅当本次「按住并抬起 Shift」期间既没有其它键、
    /// 也没有 Ctrl/Option/Command 参与时，才触发中英切换（仅当 `hotkey.toggle_english == "shift"`）。
    ///
    /// `otherModifier` 用于排除 `Ctrl+Shift+M` 这类组合：合成/快速输入时 `keyDown` 可能
    /// 晚于 flagsChanged 到达，仅靠 `markKeyWhileShift()` 会漏判，导致抬起时误切英文。
    @discardableResult
    func shiftTransition(isDown: Bool, otherModifier: Bool = false) -> Bool {
        guard ImeConfig.hotkey("hotkey.toggle_english").kind == 1 else { return false }
        if isDown {
            if !shiftDown {
                shiftDown = true
                shiftUsedByKey = false
            }
            if otherModifier { shiftUsedByKey = true }
            return false
        }
        let solo = shiftDown && !shiftUsedByKey
        shiftDown = false
        shiftUsedByKey = false
        if solo {
            toggleEnglish()
            return true
        }
        return false
    }

    /// 任意非修饰键按下时调用：本次 Shift 不算“单独按”。
    func markKeyWhileShift() {
        if shiftDown { shiftUsedByKey = true }
    }

    /// 判断一个组合键设置是否匹配当前按键（`space` 用物理键码 49 判定）。
    ///
    /// 只接受“按键时间戳晚于最近一次修饰键变化”的事件：系统用 ⌃Space 切换输入法时，
    /// 仍按住的空间键会被重投递给新输入法，而修饰键已是“切完再按 Shift”的当前状态；
    /// 若直接把这种旧事件当组合键，就会出现「按一下 Shift 却切了全/半角」（报告 074）。
    /// 20ms 容差用于容忍 keyDown 与 flagsChanged 在同一物理瞬间的乱序。
    func matches(_ key: String, _ event: NSEvent) -> Bool {
        guard event.timestamp + Self.chordSettleWindow >= lastModifierChangeAt else { return false }
        return ImeConfig.hotkey(key).matches(event)
    }

    /// 记录修饰键状态变化（`flagsChanged`）的时间戳，供组合键新旧判定使用。
    func noteModifierChange(_ event: NSEvent) { lastModifierChangeAt = event.timestamp }

    /// 组合键（均可配）：中英 / 全半角 / 切换模式；`"shift"` 与 `"none"` 不作为组合键。
    func shortcut(_ event: NSEvent, persistMode: Bool) -> ShortcutResult {
        if matches("hotkey.toggle_wubi_learning", event) {
            return ImeConfig.setToml("candidate.show_wubi_learning",
                ImeConfig.bool("candidate.show_wubi_learning") ? "false" : "true") ? .handled : .failed
        }
        if matches("hotkey.toggle_english", event) { toggleEnglish(); return .handled }
        if matches("hotkey.toggle_width", event) { toggleWidth(); return .handled }
        if matches("hotkey.toggle_punctuation", event) {
            return togglePunctuation() ? .handled : .failed
        }
        if matches("hotkey.toggle_variant", event) {
            return toggleVariant() ? .handled : .failed
        }
        guard matches("hotkey.toggle_mode", event)
        else { return .unmatched }
        let order = ["mixed", "wubi", "pinyin"]
        let next = order[((order.firstIndex(of: mode) ?? 0) + 1) % 3]
        if persistMode, !ImeConfig.setString("mode", next) { return .failed }
        setMode(next)
        return .handled
    }

    var mode: String { ["mixed", "wubi", "pinyin"][max(0, min(2, Int(ime_session_mode(handle))))] }
    var pageIndex: Int { Int(ime_session_page_index(handle)) }
    var pageCount: Int { Int(ime_session_page_count(handle)) }
    func setPageSize(_ size: Int) { _ = ime_session_set_page_size(handle, Int32(size)) }
    func page(_ delta: Int) { _ = ime_session_page(handle, Int32(delta)) }

    /// Query the installed pinyin data without changing the session.
    func reverseLookup(_ text: String) -> String? {
        guard let handle else { return nil }
        let result = text.withCString { ime_session_reverse_lookup(handle, $0) }
        defer { ime_string_free(result) }
        guard let data = result.data, result.len > 0 else { return nil }
        return String(cString: data)
    }

    /// 取已上屏文本（无内容返回空串）。
    func commit() -> String {
        guard let handle else { return "" }
        learningTimer?.invalidate()
        learningTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) {
            [weak self] _ in self?.flushLearning()
        }
        let s = ime_session_commit(handle)
        defer { ime_string_free(s) }
        guard let data = s.data else { return "" }
        return String(cString: data)
    }

    /// 取当前候选（最多 `limit` 个）。
    func candidates(limit: Int) -> [ImeCandidate] {
        guard let handle else { return [] }
        let list = ime_session_candidates(handle)
        guard list.len > 0, let items = list.items else { return [] }
        var out: [ImeCandidate] = []
        let count = min(Int(list.len), limit)
        for i in 0..<count {
            let item = items[i]
            out.append(
                ImeCandidate(
                    text: item.text.map { String(cString: $0) } ?? "",
                    code: item.code.map { String(cString: $0) } ?? "",
                    source: CandidateSource(rawValue: item.source) ?? .codeTable,
                    isPrefix: item.is_prefix != 0
                )
            )
        }
        return out
    }

    /// 选择第 `index` 个候选并上屏；返回上屏文本。
    @discardableResult
    func select(_ index: Int) -> String? {
        guard let handle else { return nil }
        let code = ime_session_select(handle, Int32(index))
        // 分段候选（ADR-330）：没有上屏、组合继续；返回空串，调用方按 `isComposing` 刷新。
        if code == IME_SELECT_PARTIAL { return "" }
        guard code == IME_OK else { return nil }
        return commit()
    }

    /// 把本地时间交给核心，用于日期/时间候选（ADR-342）。传 nil 表示不可用。
    func setNow(_ localSeconds: Int64?) {
        guard let handle else { return }
        _ = ime_session_set_now(handle, localSeconds ?? -1)
    }

    /// 切换输入模式（"mixed" / "wubi" / "pinyin"）。
    func setMode(_ mode: String) {
        guard let handle else { return }
        _ = mode.withCString { ime_session_set_mode(handle, $0) }
        // 双拼开关依赖当前模式（ADR-336）：切到拼音后必须重建引擎选项，
        // 否则配置里的 pinyin.scheme 要等下一次配置变更才生效（报告 270）。
        prepare()
    }

    /// 取消当前组合。
    func reset() {
        guard let handle else { return }
        ime_session_reset(handle)
    }

    /// 失焦：取消当前组合。
    func focusOut() {
        guard let handle else { return }
        ime_session_focus_out(handle)
    }
}
