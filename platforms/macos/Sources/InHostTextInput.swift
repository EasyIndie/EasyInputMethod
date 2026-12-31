import Cocoa

/// 宿主内文本输入字段的用途：普通字段读写日用词库；练习字段从构造起隔离词库。
enum InHostFieldPurpose: Hashable {
    case normal
    case practice
}

/// 宿主内文本输入（ADR-363）：IMK 不能给输入法自己的宿主进程当客户端，
/// 系统会把这些窗口退回基础键盘布局，所以宿主里的搜索框、词条文本、跟打输入框
/// 原来打不出中文，也没有候选。
///
/// 这里用**按用途分离的 `ImeSession`** 在进程内做最小组合：组合、候选、上屏与系统输入路径
/// 共享引擎和会话 API（`feed` / `candidates` / `select` / `page`），只是不经过 IMK。
/// 只对显式 `attach` 的字段生效——只收字母/数字的输入框（编码、快捷键、候选数）保持原样，
/// 不会被本地组合抢键。切换字段用途时先取消原合成，普通与练习的会话、选中状态、
/// 候选窗和缓冲互不共享。
final class InHostTextInput {
    static let shared = InHostTextInput()

    private struct AttachedField {
        weak var value: NSTextField?
        let purpose: InHostFieldPurpose
    }

    struct CompositionCommit {
        let text: String
        let source: CandidateSource?
    }

    private final class ComposerState {
        let purpose: InHostFieldPurpose
        var session: ImeSession?
        var candidates: CandidateWindow?
        var selection = CandidateSelectionState()
        weak var activeEditor: NSTextView?
        weak var activeField: NSTextField?
        weak var anchorField: NSTextField?
        var pendingCommits: [CompositionCommit] = []

        init(purpose: InHostFieldPurpose) {
            self.purpose = purpose
        }
    }

    private var fields: [AttachedField] = []
    private var states: [InHostFieldPurpose: ComposerState] = [:]
    private var activePurpose: InHostFieldPurpose?
    private var monitor: Any?
    private var observer: NSObjectProtocol?
    /// Test seam: resolve resources from this directory instead of Bundle.main.
    var resourceRootOverrideForTesting: URL?

    private init() {}

    /// 给一个期望输入中文的文本框接上本地组合；重复调用无副作用。
    func attach(_ field: NSTextField, purpose: InHostFieldPurpose = .normal) {
        fields.removeAll { $0.value == nil }
        if let existing = fields.first(where: { $0.value === field }) {
            if existing.purpose == purpose { return }
            cancel()
            fields.removeAll { $0.value === field }
        }
        fields.append(AttachedField(value: field, purpose: purpose))
        install()
    }

    /// 是否已经装上事件监视（测试与诊断用）。
    var isInstalled: Bool { monitor != nil }

    /// 练习用途需要的核心码表是否可用；缺失时宿主必须禁用试打并提示。
    var practiceAvailable: Bool { resourcePath("wubi86-core.tsv") != nil }

    private func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handle(event) ? nil : event
        }
        // 窗口失焦/关闭时把组合收干净，避免 marked text 留在字段里。
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.cancel() }
    }

    private func state(for purpose: InHostFieldPurpose) -> ComposerState {
        if let existing = states[purpose] { return existing }
        let created = ComposerState(purpose: purpose)
        states[purpose] = created
        return created
    }

    private func ensureSession(_ state: ComposerState) -> ImeSession? {
        if state.session == nil {
            state.session = makeSession(purpose: state.purpose)
            if let session = state.session { syncMode(session) }
        }
        return state.session
    }

    /// 激活某字段前先取消旧字段/旧用途的合成，保证缓冲与选中状态不串。
    private func activate(field: NSTextField, editor: NSTextView?, purpose: InHostFieldPurpose) {
        if let active = activePurpose, let current = states[active] {
            let purposeChanged = active != purpose
            let fieldChanged = current.activeField !== field
            let editorChanged = editor != nil && current.activeEditor !== editor
            if purposeChanged || fieldChanged || editorChanged { cancel() }
        }
        activePurpose = purpose
        let state = state(for: purpose)
        state.activeField = field
        if let editor { state.activeEditor = editor }
    }

    /// 处理一个按键：`true` = 已消费，`false` = 放行给字段。
    private func handle(_ event: NSEvent) -> Bool {
        guard let attached = attachedField(for: event) else {
            cancel()
            return false
        }
        let field = attached.field
        let purpose = attached.purpose
        guard let editor = field.currentEditor() as? NSTextView else {
            cancel()
            return false
        }
        activate(field: field, editor: editor, purpose: purpose)
        return handleKey(event, field: field, purpose: purpose, editor: editor)
    }

    private func handleKey(_ event: NSEvent, field: NSTextField,
                           purpose: InHostFieldPurpose, editor: NSTextView) -> Bool {
        let state = state(for: purpose)
        guard let session = ensureSession(state) else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // 系统快捷键（⌘/⌃/⌥）与 Shift 开头的按键原样放行；组合中先落盘再放行。
        // ADR-398：与正式宿主同一映射——⌥1–9 只看（移动焦点），Tab/⇧Tab 词内逐字。
        if session.isComposing, let preview = CandidateWindow.previewIndex(for: event) {
            let count = session.candidates(limit: candidateCount).count
            if preview < count {
                state.selection.select(preview, count: count)
                refresh(editor, session: session, state: state)
            }
            return true
        }
        if session.isComposing, event.keyCode == 48,
            flags.intersection([.command, .control, .option]).isEmpty,
            state.candidates?.focusNextLearningCharacter(forward: !flags.contains(.shift)) == true {
            return true
        }
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) {
            cancel()
            return false
        }
        if !session.isComposing, flags.contains(.shift) { return false }

        if session.isComposing, let delta = state.candidates?.navigationDelta(for: event) {
            let count = session.candidates(limit: candidateCount).count
            _ = state.selection.move(delta, count: count)
            refresh(editor, session: session, state: state)
            return true
        }
        if session.isComposing, let delta = state.candidates?.pageDelta(for: event) {
            session.page(delta)
            state.selection.reset()
            refresh(editor, session: session, state: state)
            return true
        }
        guard let scalar = typedScalar(event) else { return false }
        // 非组合态只从字母起手：数字、标点、空格按普通文本输入放行。
        if !session.isComposing, !(scalar.isASCII && scalar.properties.isAlphabetic) { return false }

        let preview = session.candidates(limit: 9)
        let outcome = state.selection.feed(feedCodepoint(scalar, session: session), to: session)
        switch outcome {
        case .consumed:
            refresh(editor, session: session, state: state)
            return true
        case .committed(let text):
            let source = committedSource(for: text, candidates: preview)
            commit(text, to: editor, state: state, source: source)
            return true
        case .passThrough:
            if session.isComposing {
                refresh(editor, session: session, state: state)
                return true
            }
            clearMarked(editor)
            state.candidates?.hide()
            return false
        case .failure:
            return false
        }
    }

    private var candidateCount: Int { max(1, ImeConfig.int("candidate.count") ?? 9) }

    /// 经 IMK 转发到面板的按键（面板保持客户端焦点、自己不是 key window 时走这条路）。
    /// 与本地监视共用对应用途的 `ImeSession` 和候选窗；返回 `.committed(text)` 时调用方把文本写进搜索框。
    enum ForwardedResult {
        case ignored
        case consumed
        case committed(String)
    }

    func handleForwardedKey(_ event: NSEvent, field: NSTextField) -> ForwardedResult {
        guard event.type == .keyDown else { return .ignored }
        let purpose = attachedPurpose(for: field) ?? .normal
        activate(field: field, editor: field.currentEditor() as? NSTextView, purpose: purpose)
        let state = state(for: purpose)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if state.session?.isComposing == true, let preview = CandidateWindow.previewIndex(for: event) {
            guard let session = state.session else { return .ignored }
            let count = session.candidates(limit: candidateCount).count
            if preview < count {
                state.selection.select(preview, count: count)
                refreshAnchored(state: state)
            }
            return .consumed
        }
        if state.session?.isComposing == true, event.keyCode == 48,
            flags.intersection([.command, .control, .option]).isEmpty,
            state.candidates?.focusNextLearningCharacter(forward: !flags.contains(.shift)) == true {
            return .consumed
        }
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) { return .ignored }
        guard let session = ensureSession(state) else { return .ignored }
        state.anchorField = field
        if session.isComposing, let delta = state.candidates?.navigationDelta(for: event) {
            let count = session.candidates(limit: candidateCount).count
            _ = state.selection.move(delta, count: count)
            refreshAnchored(state: state)
            return .consumed
        }
        if session.isComposing, let delta = state.candidates?.pageDelta(for: event) {
            session.page(delta)
            state.selection.reset()
            refreshAnchored(state: state)
            return .consumed
        }
        guard let scalar = typedScalar(event) else { return .ignored }
        if !session.isComposing, !(scalar.isASCII && scalar.properties.isAlphabetic) { return .ignored }
        if !session.isComposing, flags.contains(.shift) { return .ignored }
        let preview = session.candidates(limit: 9)
        switch state.selection.feed(feedCodepoint(scalar, session: session), to: session) {
        case .consumed:
            refreshAnchored(state: state)
            return .consumed
        case .committed(let text):
            _ = committedSource(for: text, candidates: preview)
            // 分段选词（ADR-330）可能只上屏前半段；余码继续组合，候选保持可见。
            if session.isComposing {
                refreshAnchored(state: state)
            } else {
                hideComposition(state: state)
            }
            return .committed(text)
        case .passThrough:
            if session.isComposing {
                refreshAnchored(state: state)
                return .consumed
            }
            hideComposition(state: state)
            return .ignored
        case .failure:
            return .ignored
        }
    }

    private func refreshAnchored(state: ComposerState) {
        guard let field = state.anchorField, let session = state.session else { return }
        let buffer = session.buffer
        let window = state.candidates ?? CandidateWindow()
        state.candidates = window
        installCandidateActions(window, purpose: state.purpose)
        let values = session.candidates(limit: candidateCount)
        guard !buffer.isEmpty, !values.isEmpty else {
            window.hide()
            return
        }
        window.update(candidates: values, pageIndex: session.pageIndex, pageCount: session.pageCount,
                      selectedIndex: state.selection.index, input: buffer, showsNavigationHint: true)
        window.show(at: caretRect(for: field))
    }

    private func installCandidateActions(_ window: CandidateWindow, purpose: InHostFieldPurpose) {
        window.onSelect = { [weak self] index in
            self?.selectCandidate(at: index, purpose: purpose)
        }
        window.onPage = { [weak self] delta in
            self?.pageCandidates(by: delta, purpose: purpose)
        }
    }

    private func committedSource(for text: String, candidates: [ImeCandidate]) -> CandidateSource? {
        candidates.first(where: { $0.text == text })?.source
    }

    private func selectCandidate(at index: Int, purpose: InHostFieldPurpose) {
        guard let state = states[purpose], let session = state.session else { return }
        let candidates = session.candidates(limit: candidateCount)
        guard candidates.indices.contains(index) else { return }
        let chosen = candidates[index]
        guard let text = session.select(index) else { return }
        if text.isEmpty {
            if session.isComposing {
                if let editor = state.activeEditor {
                    refresh(editor, session: session, state: state)
                } else if let field = state.anchorField,
                          let editor = field.currentEditor() as? NSTextView {
                    state.activeEditor = editor
                    refresh(editor, session: session, state: state)
                } else {
                    refreshAnchored(state: state)
                }
            } else {
                hideComposition(state: state)
            }
            return
        }
        if let editor = state.activeEditor {
            commit(text, to: editor, state: state, source: chosen.source)
            if session.isComposing {
                refresh(editor, session: session, state: state)
            } else {
                hideComposition(state: state)
            }
        } else if let field = state.anchorField,
                  let editor = field.currentEditor() as? NSTextView {
            state.activeEditor = editor
            commit(text, to: editor, state: state, source: chosen.source)
            if session.isComposing {
                refresh(editor, session: session, state: state)
            } else {
                hideComposition(state: state)
            }
        }
    }

    private func pageCandidates(by delta: Int, purpose: InHostFieldPurpose) {
        guard let state = states[purpose], let session = state.session else { return }
        session.page(delta)
        state.selection.reset()
        if let editor = state.activeEditor {
            refresh(editor, session: session, state: state)
        } else if let field = state.anchorField,
                  let editor = field.currentEditor() as? NSTextView {
            state.activeEditor = editor
            refresh(editor, session: session, state: state)
        } else {
            refreshAnchored(state: state)
        }
    }

    private func caretRect(for field: NSTextField) -> NSRect {
        guard let window = field.window else { return .zero }
        let inWindow = field.convert(field.bounds, to: nil)
        let screen = window.convertToScreen(NSRect(x: inWindow.minX, y: inWindow.minY,
                                                   width: max(1, inWindow.width), height: 1))
        return NSRect(x: screen.minX, y: screen.minY, width: 1, height: 1)
    }

    /// 插入点矩形（屏幕坐标）：候选窗按它落点。取不到时退化到字段左下角。
    private func caretRect(for editor: NSTextView) -> NSRect {
        let range = editor.selectedRange()
        let rect = editor.firstRect(forCharacterRange: NSRange(location: range.location, length: 0),
                                    actualRange: nil)
        if !rect.isNull, rect.width.isFinite, rect.height.isFinite, rect.height > 0 { return rect }
        guard let window = editor.window else { return .zero }
        let frame = window.convertToScreen(editor.convert(editor.bounds, to: nil))
        return NSRect(x: frame.minX, y: frame.minY, width: 1, height: frame.height)
    }

    private func hideComposition(state: ComposerState) {
        state.candidates?.hide()
        state.selection.reset()
        state.anchorField = nil
    }

    private func attachedField(for event: NSEvent) -> (field: NSTextField, purpose: InHostFieldPurpose)? {
        guard event.type == .keyDown, let window = NSApp.keyWindow else { return nil }
        guard let editor = window.firstResponder as? NSTextView, editor.isEditable else { return nil }
        for entry in fields {
            guard let field = entry.value, field.currentEditor() === editor else { continue }
            return (field, entry.purpose)
        }
        return nil
    }

    private func attachedPurpose(for field: NSTextField) -> InHostFieldPurpose? {
        fields.first { $0.value === field }?.purpose
    }

    /// 资源既可能在 `Resources/`（正式包），也可能在 `Resources/data/`（调试预览的软链）。
    private func resourcePath(_ name: String) -> String? {
        let manager = FileManager.default
        if let root = resourceRootOverrideForTesting {
            for url in [root.appendingPathComponent(name),
                        root.appendingPathComponent("data").appendingPathComponent(name)] {
                if manager.fileExists(atPath: url.path) { return url.path }
            }
            return nil
        }
        guard let resources = Bundle.main.resourceURL else { return nil }
        for url in [resources.appendingPathComponent(name),
                    resources.appendingPathComponent("data").appendingPathComponent(name)] {
            if manager.fileExists(atPath: url.path) { return url.path }
        }
        return nil
    }

    private func makeSession(purpose: InHostFieldPurpose) -> ImeSession? {
        guard let wubi = resourcePath("wubi86-core.tsv") else {
            // 普通字段保持旧兜底；练习字段禁止静默回退到样本或普通会话。
            return purpose == .practice ? nil : ImeSession.sample()
        }
        let created = ImeSession(wubiPath: wubi,
                                 pinyinCharsPath: resourcePath("pinyin-chars.tsv"),
                                 pinyinWordsPath: resourcePath("pinyin-core.tsv"),
                                 purpose: purpose == .practice ? .practice : .normal)
        return purpose == .practice ? created : (created ?? ImeSession.sample())
    }

    /// 与正式宿主一致：每次开始组合前对齐配置里的模式（切模式后不必重启面板）。
    private func syncMode(_ session: ImeSession) {
        if let mode = ImeConfig.string("mode"), session.mode != mode { session.setMode(mode) }
        if let count = ImeConfig.int("candidate.count") { session.setPageSize(count) }
    }

    private func typedScalar(_ event: NSEvent) -> Unicode.Scalar? {
        let shift = event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.shift)
        let computed = event.characters(byApplyingModifiers: shift ? [.shift] : [])
        let chars = (computed?.isEmpty == false ? computed : nil) ?? event.charactersIgnoringModifiers
        return chars?.unicodeScalars.first
    }

    /// 与 `InputController.feedCodepoint` 同源：字母统一小写；英文态原样喂。
    private func feedCodepoint(_ scalar: Unicode.Scalar, session: ImeSession) -> UInt32 {
        if session.isEnglish { return scalar.value }
        if scalar.isASCII, scalar.properties.isAlphabetic {
            let lower = String(scalar).lowercased()
            return lower.unicodeScalars.first?.value ?? scalar.value
        }
        return scalar.value
    }

    private func refresh(_ editor: NSTextView, session: ImeSession, state: ComposerState) {
        let buffer = session.buffer
        if buffer.isEmpty {
            clearMarked(editor)
            state.candidates?.hide()
            return
        }
        editor.setMarkedText(
            NSAttributedString(string: buffer,
                               attributes: [.underlineStyle: NSUnderlineStyle.single.rawValue]),
            selectedRange: NSRange(location: buffer.utf16.count, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        let window = state.candidates ?? CandidateWindow()
        state.candidates = window
        installCandidateActions(window, purpose: state.purpose)
        let values = session.candidates(limit: candidateCount)
        guard !values.isEmpty else {
            // 没有候选时只留预编辑串，不弹一个空面板。
            window.hide()
            return
        }
        window.update(candidates: values, pageIndex: session.pageIndex, pageCount: session.pageCount,
                      selectedIndex: state.selection.index, input: buffer, showsNavigationHint: true)
        window.show(at: caretRect(for: editor))
    }

    private func commit(_ text: String, to editor: NSTextView, state: ComposerState,
                        source: CandidateSource?) {
        clearMarked(editor)
        state.candidates?.hide()
        state.selection.reset()
        guard !text.isEmpty else { return }
        state.pendingCommits.append(CompositionCommit(text: text, source: source))
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func clearMarked(_ editor: NSTextView) {
        guard editor.hasMarkedText() else { return }
        editor.setMarkedText("", selectedRange: NSRange(location: 0, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// 取消当前所有字段的组合（失焦、Esc 之外的窗口切换）：清 marked text 与候选窗，不改字段内容。
    func cancel() {
        for state in states.values {
            if let editor = state.activeEditor { clearMarked(editor) }
            state.session?.reset()
            state.selection.reset()
            state.candidates?.hide()
            state.pendingCommits.removeAll()
            state.activeEditor = nil
            state.anchorField = nil
            state.activeField = nil
        }
        activePurpose = nil
    }

    /// 当前字段是否仍在组合（供试打回车前阻止提前判正文）。
    func isComposing(field: NSTextField) -> Bool {
        for state in states.values where state.activeField === field || state.anchorField === field {
            return state.session?.isComposing ?? false
        }
        return false
    }

    /// 消费由宿主内输入法提交引起的文本变化，携带每次上屏的可证实来源。
    func takeCompositionCommits(for field: NSTextField) -> [CompositionCommit] {
        for state in states.values where state.activeField === field || state.anchorField === field {
            let commits = state.pendingCommits
            state.pendingCommits.removeAll()
            return commits
        }
        return []
    }

    func candidateWindowForTesting(purpose: InHostFieldPurpose) -> CandidateWindow? {
        states[purpose]?.candidates
    }

    /// 离屏夹具：用真实附加字段与字段编辑器处理一次本地按键。
    @discardableResult
    func handleLocalForTesting(_ event: NSEvent, field: NSTextField) -> Bool {
        let purpose = attachedPurpose(for: field) ?? .normal
        guard let editor = field.currentEditor() as? NSTextView else { return false }
        activate(field: field, editor: editor, purpose: purpose)
        return handleKey(event, field: field, purpose: purpose, editor: editor)
    }

    // MARK: - Offscreen test hooks

    /// 开始指定用途的测试会话；切换用途/字段时取消旧合成。
    @discardableResult
    func beginForTesting(_ purpose: InHostFieldPurpose) -> ImeSession? {
        if let active = activePurpose, active != purpose { cancel() }
        activePurpose = purpose
        return ensureSession(state(for: purpose))
    }

    func sessionForTesting(_ purpose: InHostFieldPurpose) -> ImeSession? {
        states[purpose]?.session
    }

    func cancelForTesting() { cancel() }
}
