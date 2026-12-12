// 萤火虫输入法控制器：把 IMK 事件转成 `ime-ffi` 调用，再驱动预编辑与候选窗。
//
// 事件路线：handle(_:client:) → ImeSession.feed → （更新预编辑 / 上屏 / 显示候选）。
// 引擎逻辑全在 Rust；本文件只做「事件 <> 引擎 <> 文本客户端」的桥接。

import Carbon
import Cocoa
import InputMethodKit
import ime

@objc(LampyrisInputController)
final class LampyrisInputController: IMKInputController {
    private var session: ImeSession?
    private var candidateWindow: CandidateWindow?
    private var candidateSelection = CandidateSelectionState()
    private var autoPhrase = AutoPhraseRule()
    private var candidateCount = 7
    private weak var activeClient: (any IMKTextInput)?
    private var workspaceObserver: NSObjectProtocol?
    private var dataLoadError: String?
    /// 扩展词库（U2-3）：记录配置期望的档位，避免文件缺失时反复重试；实际切换延迟到空闲按键。
    private var requestedExtendedDictionary = false
    private var dictionaryReloadPending = false
    /// 反引号前缀的宿主侧符号候选（U3-5）；不经过核心引擎。
    private var symbolComposition = SymbolCompositionState()
    /// 各应用上次的中英状态（ADR-333）。所有控制器共享，只在内存里。
    private static var languageMemory = AppLanguageMemory()

    // MARK: - 生命周期

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        activeClient = (sender as? IMKTextInput) ?? client()
        if workspaceObserver == nil {
            workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didDeactivateApplicationNotification,
                object: nil, queue: .main
            ) { [weak self] notification in
                guard let self, let activeClient = self.activeClient,
                      let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      application.bundleIdentifier == activeClient.bundleIdentifier() else { return }
                self.finishComposition(activeClient)
            }
        }
        if session == nil {
            session = makeSession()
        } else {
            reloadDictionaryIfNeeded()
        }
        if candidateWindow == nil { candidateWindow = configuredCandidateWindow() }
        restoreLanguage()
        ConfigWatcher.shared.observe(owner: self) { [weak self] key in
            self?.configChanged(key)
        }
        // The observer is removed while inactive. Reapply mode as well as options
        // when a previously created client session becomes active again.
        configChanged("mode")
    }

    override func deactivateServer(_ sender: Any!) {
        rememberLanguage()
        autoPhrase.reset()
        endSymbolComposition()
        finishComposition(activeClient ?? (sender as? IMKTextInput) ?? client())
        // 报告 327 / P1-W1：失活是"最该收窗"的时刻，不依赖 finishComposition 的分支是否走到。
        candidateWindow?.hide()
        ConfigWatcher.shared.clear(owner: self)
        activeClient = nil
        super.deactivateServer(sender)
    }

    deinit {
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
    }

    /// 记下当前应用的中英状态（ADR-333）。
    private func rememberLanguage() {
        guard let session, ImeConfig.bool("input.remember_english_per_app") else { return }
        Self.languageMemory.remember(session.isEnglish, for: activeClient?.bundleIdentifier())
    }

    /// 回到一个应用时恢复它上次的中英状态；没记过就不动。静默恢复，不弹提示。
    private func restoreLanguage() {
        guard let session, ImeConfig.bool("input.remember_english_per_app"),
              let english = Self.languageMemory.english(for: activeClient?.bundleIdentifier()),
              session.isEnglish != english else { return }
        session.toggleEnglish()
    }

    override func commitComposition(_ sender: Any!) {
        finishComposition((sender as? IMKTextInput) ?? activeClient ?? client())
    }

    override func hidePalettes() {
        candidateWindow?.hide()
        super.hidePalettes()
    }

    /// 建一个带「自愈」约束的候选窗：由控制器回答"现在还需要我吗"。
    ///
    /// 报告 327 §6：真机上复现到的漏法是**组合态里切走输入源**——没有任何键盘事件，`deactivateServer` 也不一定被调用，
    /// 于是没有人叫候选窗收起来。这里把判断权交给控制器，0.2 s 的定时器每次 tick 问一次。
    private func configuredCandidateWindow() -> CandidateWindow {
        let window = CandidateWindow()
        window.shouldStayVisible = { [weak self] in
            guard let self else { return false }
            guard self.session?.isComposing == true || self.symbolComposition.phase != nil else { return false }
            return Self.isOwnInputSourceCurrent()
        }
        window.onStranded = { [weak self] in
            guard let self else { return }
            self.finishComposition(self.activeClient)
        }
        return window
    }

    /// 当前系统输入源是不是本输入法（含 `.default` 等子源）。取不到时按"是"处理：
    /// 宁可让面板多留一会儿，也不要因为 TIS 读不到就把面板闪掉。
    static func isOwnInputSourceCurrent() -> Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return true }
        let identifier = Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
        return identifier.hasPrefix("cn.jokerhub.inputmethod.Lampyris")
    }

    /// 报告 327 / P1-W1 的第三层兜底：候选窗只服务「组合态」与「符号面板」两种状态。
    /// 任何按键进来时若两者都不成立，可见的候选窗就是幽灵窗口，当场收掉。
    /// 这里用 `session?.isComposing != true` 而不是 `== false`：拿不到会话时同样收窗（宁可少显示，不留浮窗）。
    private func hideCandidateWindowIfIdle() {
        guard let window = candidateWindow, window.isVisible,
              symbolComposition.phase == nil,
              session?.isComposing != true else { return }
        window.hide()
    }

    private func finishComposition(_ textClient: (any IMKTextInput)?) {
        candidateWindow?.hide()
        candidateSelection.reset()
        autoPhrase.reset()
        session?.focusOut()
        clearMarked(textClient)
    }

    /// 装配会话：优先真实数据文件，失败回退内置样本；再套用配置（ADR-063）。
    /// 扩展词库（U2-3）只在开关打开且两份扩展文件都存在时整体替换核心档，避免半套数据。
    private func makeSession() -> ImeSession? {
        var session: ImeSession?
        var failure: String?
        var tierError: String?
        let extended = ImeConfig.bool("dict.extended")
        requestedExtendedDictionary = extended
        if let resources = Bundle.main.resourceURL {
            let fm = FileManager.default
            var wubi = resources.appendingPathComponent("wubi86-core.tsv")
            var words = resources.appendingPathComponent("pinyin-core.tsv")
            if extended {
                let extWubi = resources.appendingPathComponent("wubi86-extended.tsv")
                let extWords = resources.appendingPathComponent("pinyin-extended.tsv")
                if fm.fileExists(atPath: extWubi.path), fm.fileExists(atPath: extWords.path) {
                    wubi = extWubi
                    words = extWords
                } else {
                    tierError = "扩展词库文件缺失，已回退核心词库：\(extWubi.path) / \(extWords.path)"
                }
            }
            let chars = resources.appendingPathComponent("pinyin-chars.tsv")
            if fm.fileExists(atPath: wubi.path) {
                let charsPath = fm.fileExists(atPath: chars.path) ? chars.path : nil
                let wordsPath =
                    (charsPath != nil && fm.fileExists(atPath: words.path)) ? words.path : nil
                session = ImeSession(
                    wubiPath: wubi.path, pinyinCharsPath: charsPath, pinyinWordsPath: wordsPath)
                if session == nil {
                    failure = "码表或拼音数据损坏、为空或无法读取，请重新安装完整包：\(resources.path)"
                } else if charsPath == nil {
                    failure = "缺少拼音字表，混输的拼音兜底不可用：\(chars.path)"
                } else if wordsPath == nil {
                    failure = "缺少拼音词表，拼音词组及简拼不可用：\(words.path)"
                }
            } else {
                failure = "缺少码表：\(wubi.path)"
            }
            let variant = resources.appendingPathComponent("variant-s2t.tsv").path
            if let s = session {
                _ = s.setVariantData(variant)
            }
        } else {
            failure = "找不到应用资源目录，无法加载数据文件"
        }
        dataLoadError = failure ?? tierError
        if session == nil {
            NSLog("萤火虫：\(failure ?? "数据加载失败")，回退内置样本引擎")
            session = ImeSession.sample()
        }
        if let mode = ImeConfig.string("mode") {
            session?.setMode(mode)
        }
        if let count = ImeConfig.int("candidate.count"), (3...9).contains(count) {
            candidateCount = count
        }
        return session
    }

    // MARK: - 输入菜单（模式切换；正式交互属 P1-M4）

    /// 切换扩展词库（U2-3）：不在组合中立即换会话，否则等当前组合结束后的下一个空闲按键。
    private func reloadDictionaryIfNeeded() {
        let wanted = ImeConfig.bool("dict.extended")
        guard wanted != requestedExtendedDictionary else {
            dictionaryReloadPending = false
            return
        }
        guard session?.isComposing != true else {
            dictionaryReloadPending = true
            return
        }
        dictionaryReloadPending = false
        session = makeSession()
        SettingsPanel.shared.rebindSession(session)
        candidateSelection.reset()
        autoPhrase.reset()
        candidateWindow?.hide()
        refreshStateMenu()
        presentDataError()
    }

    /// 配置在无按键时变更（外部编辑或菜单写入）后，即时应用到会话与候选窗（ADR-058）。
    func configChanged(_ key: String) {
        presentConfigError()
        if key == "dict.extended" { reloadDictionaryIfNeeded() }
        guard let session else { return }
        session.prepare()
        presentDataError()
        if let count = ImeConfig.int("candidate.count"), (3...9).contains(count) {
            if candidateCount != count { candidateSelection.reset() }
            candidateCount = count
            session.setPageSize(count)
        }
        if let mode = ImeConfig.string("mode"), session.mode != mode {
            candidateSelection.reset()
            autoPhrase.reset()
            session.setMode(mode)
            if let client = activeClient { clearMarked(client) }
            candidateWindow?.hide()
        }
        refreshStateMenu()
        candidateWindow?.refreshAppearance()
        if session.isComposing, let client = activeClient {
            updateMarked(client, session.buffer)
            showCandidates(client, session: session)
        }
    }

    /// 配置错误在宿主中可见；同一错误只提示一次，修复后自动复位（ADR-059）。
    private func presentConfigError() {
        ProcessErrorPresenter.shared.update(
            channel: "configuration", title: "设置未生效，已沿用上一份有效设置",
            current: { ImeConfig.errorMessage() })
    }

    private func presentDataError() {
        ProcessErrorPresenter.shared.update(channel: "resources", title: "数据文件异常") { [weak self] in
            guard let self, let message = self.dataLoadError ?? self.session?.variantErrorMessage else { return nil }
            return message + "\n\n请重新安装完整包；排查步骤见文档「故障恢复」。"
        }
    }

    override func menu() -> NSMenu! {
        let menu = InputStateMenu.make(state: inputMenuState(), target: self)
        stateMenu = menu
        refreshStateMenu()
        // ADR-360：动作区顺序由 InputMenuAction.sections 固定；新增入口只追加到所属组末尾。
        for section in InputMenuAction.sections {
            menu.addItem(NSMenuItem.separator())
            for action in section {
                let item = NSMenuItem(title: action.title, action: selector(for: action),
                                      keyEquivalent: "")
                item.tag = action.rawValue
                item.target = self
                menu.addItem(item)
            }
        }
        // 异常状态（仅在出错时出现）
        var alerts: [String] = []
        if let session, session.dictionaryError != IME_OK {
            alerts.append("用户词库读写失败，请检查权限或文件格式")
        }
        if let message = ImeConfig.errorMessage() {
            alerts.append("配置错误：\(message)")
        }
        if let message = dataLoadError ?? session?.variantErrorMessage {
            alerts.append("数据文件错误：\(message)")
        }
        if !alerts.isEmpty {
            menu.addItem(NSMenuItem.separator())
            for title in alerts {
                let status = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                status.isEnabled = false
                menu.addItem(status)
            }
        }
        refreshStateMenu()
        return menu
    }

    private func selector(for action: InputMenuAction) -> Selector {
        switch action {
        case .toggleLearning: return #selector(toggleLearning)
        case .practice: return #selector(showPractice)
        case .symbols: return #selector(showSymbols)
        case .guide: return #selector(showGuide)
        case .update: return #selector(checkForUpdates)
        case .settings: return #selector(showSettings)
        case .about: return #selector(showAbout)
        }
    }

    @objc private func checkForUpdates() {
        UpdateEntry.open()
    }

    /// 菜单里的学习区开关与 ⌥L 同源：只改显示偏好，不提交当前组合。
    @objc private func toggleLearning() {
        let next = !ImeConfig.bool("candidate.show_wubi_learning")
        if ImeConfig.setToml("candidate.show_wubi_learning", next ? "true" : "false") {
            showStateFeedback(StateFeedback.learning(next))
        } else {
            presentConfigError()
        }
        refreshStateMenu()
    }

    @objc private func showPractice() {
        cancelClientComposition()
        PracticeWindow.shared.show()
    }

    /// 菜单入口与 ⌥C（原 ⌥S）同源：先提交当前组合，再把选中的符号插入原插入点。
    @objc private func showSymbols() {
        if SymbolPickerWindow.shared.isVisible {
            SymbolPickerWindow.shared.close()
            return
        }
        guard let client = activeClient else {
            NSSound.beep()
            return
        }
        if let session { commitForSymbolPanel(client, session: session) }
        SymbolPickerWindow.shared.show { [client] text in
            client.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    private var stateMenu: NSMenu?

    private func inputMenuState() -> InputMenuState {
        InputMenuState(mode: session?.mode ?? ImeConfig.string("mode") ?? "mixed",
            language: languageState(), width: widthState(), variant: variantState(),
            punctuation: punctuationState(), enabled: session != nil)
    }

    private func refreshStateMenu() {
        guard let menu = stateMenu else { return }
        for (item, key) in zip(menu.items.prefix(5), InputStateMenu.shortcuts) {
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
            let binding = ImeConfig.hotkey(key)
            if !item.applyConfiguredHotkey(binding), let symbol = NSMenuItem.singleModifierSymbol(binding) {
                item.keyEquivalent = symbol
                item.keyEquivalentModifierMask = []
            }
        }
        for item in menu.items where item.tag >= InputMenuAction.toggleLearning.rawValue {
            guard let action = InputMenuAction(rawValue: item.tag) else { continue }
            item.keyEquivalent = ""
            item.keyEquivalentModifierMask = []
            if let key = action.hotkeyKey {
                _ = item.applyConfiguredHotkey(ImeConfig.hotkey(key))
            }
            if action == .toggleLearning {
                item.state = ImeConfig.bool("candidate.show_wubi_learning") ? .on : .off
            }
        }
        InputStateMenu.refresh(menu, state: inputMenuState())
    }

    private func languageState() -> String { (session?.isEnglish ?? false) ? "英文" : "中文" }
    private func widthState() -> String { (session?.isFullWidth ?? false) ? "全角" : "半角" }
    private func punctuationState() -> String {
        (ImeConfig.string("input.punctuation") ?? "chinese") == "chinese" ? "中文标点" : "英文标点"
    }
    private func variantState() -> String {
        if let session, session.variantError != IME_OK { return "简体（繁体数据异常）" }
        return session?.isTraditional == true ? "繁体" : "简体"
    }

    @objc private func toggleEnglish(_ sender: Any?) {
        // ADR-302：切到英文时，把已经输入的编码**原样上屏**，不要丢字。
        // 用户按 Shift 的动机通常是「这段想打英文」，保留字母比清空更符合预期。
        if let session, session.isComposing, !session.isEnglish,
           let client = activeClient ?? (sender as? IMKTextInput)
        {
            let raw = session.buffer
            if !raw.isEmpty {
                clearMarked(client)
                client.insertText(raw, replacementRange: NSRange(location: NSNotFound, length: 0))
                if Self.hudDiagEnabled { Self.hudDiag("toggle-english committed raw=\(raw)") }
            }
            session.reset()
        }
        session?.toggleEnglish()
        autoPhrase.reset()
        rememberLanguage()
        showStateFeedback(StateFeedback.language(session?.isEnglish ?? false))
        refreshAfterStateChange()
    }
    @objc private func toggleWidth(_ sender: Any?) {
        session?.toggleWidth()
        showStateFeedback(StateFeedback.width(session?.isFullWidth ?? false))
        refreshAfterStateChange()
    }
    @objc private func togglePunctuation(_ sender: Any?) {
        session?.togglePunctuation()
        showStateFeedback(StateFeedback.punctuation(
            (ImeConfig.string("input.punctuation") ?? "chinese") == "chinese"))
        refreshAfterStateChange()
    }
    @objc private func toggleVariant(_ sender: Any?) {
        session?.toggleVariant()
        showStateFeedback(StateFeedback.variant(session?.isTraditional ?? false))
        refreshAfterStateChange()
    }

    /// 候选窗可见时状态直接画在头部芯片里，不再弹 HUD（ADR-211）。
    private func showStateFeedback(_ message: String) {
        // 只有会话仍在组合、候选窗会保留时才内联；宽度/模式/中英会 cancel 组合，
        // 这类切换必须走 HUD，否则候选窗随即关闭、用户什么都看不到。
        if let window = candidateWindow, window.isVisible, session?.isComposing == true {
            if Self.hudDiagEnabled {
                Self.hudDiag("feedback msg=\(message) branch=chip visible=true composing=true")
            }
            window.updateStatus(candidateStatus())
            window.refreshLayout()
            return
        }
        let caret = hudCaretRect()
        if Self.hudDiagEnabled {
            Self.hudDiag("feedback msg=\(message) branch=hud visible="
                + "\(candidateWindow?.isVisible ?? false) composing=\(session?.isComposing ?? false) "
                + "caret=\(caret.map(NSStringFromRect) ?? "nil")")
        }
        StateHUDController.shared.show(message, caret: caret)
    }

    /// HUD 用光标矩形：无客户端/取不到时返回 nil（不显示，不退鼠标）。
    /// `attributes` 优先（文本视图线高矩形，位置准），`firstRect` 兜底（终端类客户端只实现它）。
    /// 空文档保留提示（插入点在文档开头）；Finder 桌面/图标视图没有文本时不算有效光标（ADR-214）。
    private func hudCaretRect() -> NSRect? {
        // 只接受“属于前台应用”的客户端：切换应用后 IMK 可能仍持有上一个应用的 client，
        // 用它会把提示放到上一个应用的插入点（报告 095 实测 Finder 桌面因此误显示）。
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        func belongsToFrontmost(_ candidate: (any IMKTextInput)?) -> (any IMKTextInput)? {
            guard let candidate else { return nil }
            let bundle = candidate.bundleIdentifier() ?? ""
            guard !bundle.isEmpty, let frontmost, !frontmost.isEmpty else { return candidate }
            return bundle == frontmost ? candidate : nil
        }
        guard let client = belongsToFrontmost(client()) ?? belongsToFrontmost(activeClient) else {
            return nil
        }
        let length = max(0, client.length())
        let selection = client.selectedRange()
        let bundle = client.bundleIdentifier() ?? ""
        if Self.hudDiagEnabled {
            Self.hudDiag("hud client=\(bundle) frontmost="
                + "\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil") "
                + "len=\(length) sel=\(selection.location)")
        }
        let windowLevel = client.windowLevel()
        let diag = Self.hudDiagEnabled
        let startIndex = Self.caretLookupIndex(
            selectionLocation: selection.location, length: length)
        guard let rect = StateHUDCaretResolver.resolve(
            startIndex: startIndex,
            hasText: length > 0,
            allowsEmptyCaret: true,
            lineRect: { index in
                var rect = NSRect.zero
                _ = client.attributes(forCharacterIndex: index, lineHeightRectangle: &rect)
                if diag { Self.hudDiag("line\(index)=\(NSStringFromRect(rect))") }
                return rect
            },
            firstRect: { index in
                var actual = NSRange()
                let rect = client.firstRect(
                    forCharacterRange: NSRange(location: index, length: 0),
                    actualRange: &actual)
                if diag { Self.hudDiag("first\(index)=\(NSStringFromRect(rect))") }
                return rect
            })
        else {
            if diag {
                Self.hudDiag("drop: 两趟都拿不到有效光标 bundle=\(bundle) len=\(length) "
                    + "sel=\(selection.location)")
            }
            return nil
        }
        if diag {
            Self.hudDiag("pick bundle=\(bundle) len=\(length) sel=\(selection.location) "
                + "level=\(windowLevel) rect=\(NSStringFromRect(rect))")
        }
        guard StateHUDLayout.isOnScreen(caret: rect, screens: NSScreen.screens.map(\.frame)) else {
            if diag { Self.hudDiag("drop: 光标不在任何屏幕内 rect=\(NSStringFromRect(rect))") }
            return nil
        }
        // 桌面/图标视图会给出一个“伪光标”，它只落在桌面层窗口里（层号极大且为负），
        // 真输入框（含 Finder 搜索框、空文档）都在应用的普通窗口里（层号 >= 0）。报告 096。
        guard Self.caretInsideAppWindow(rect, bundle: bundle) else {
            if diag { Self.hudDiag("drop: caret not inside app window") }
            return nil
        }
        return rect
    }

    /// 光标中心是否落在前台应用的普通窗口（层号 >= 0）里；取不到信息时放行，避免误杀。
    private static func caretInsideAppWindow(_ caret: NSRect, bundle: String) -> Bool {
        guard !bundle.isEmpty,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first,
              let primaryTop = Self.primaryScreenTop else { return true }
        let point = StateHUDLayout.cgPoint(NSPoint(x: caret.midX, y: caret.midY), primaryTop: primaryTop)
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return true }
        var sawWindow = false
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier,
                  let layer = window[kCGWindowLayer as String] as? Int, layer >= 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else { continue }
            sawWindow = true
            if rect.contains(point) { return true }
        }
        // 看不到该应用的常规窗口时放行（避免误杀），只有“看得到窗口但光标不在其中”才判定为桌面伪光标。
        return !sawWindow
    }

    /// Cocoa→CG 的主屏高度：取原点在 (0,0) 的那块屏（菜单栏所在屏），退化为 `NSScreen.main`。
    private static var primaryScreenTop: CGFloat? {
        let primary = NSScreen.screens.first { $0.frame.origin == .zero } ?? NSScreen.main
        return primary?.frame.maxY
    }

    /// 诊断开关（默认关闭）：`launchctl setenv LAMPYRIS_HUD_DIAG 1` 后重启宿主，
    /// 光标矩形解析过程写入 `$TMPDIR/lampyris-hud-diag.log`，用于真机定位 HUD 偏移。
    static var hudDiagEnabled: Bool { ImeDiag.enabled }

    static func hudDiag(_ message: String) { ImeDiag.log(message) }

    private func candidateStatus() -> CandidateStatus {
        CandidateStatus(
            mode: session?.mode ?? ImeConfig.string("mode") ?? "mixed",
            fullWidth: session?.isFullWidth ?? false,
            traditional: session?.isTraditional ?? false,
            chinesePunctuation: (ImeConfig.string("input.punctuation") ?? "chinese") == "chinese")
    }

    /// 状态切换后刷新预编辑/候选（与快捷键路径一致）。
    private func refreshAfterStateChange() {
        refreshStateMenu()
        guard let session else { return }
        guard let textClient = activeClient ?? client() else {
            candidateWindow?.hide()
            return
        }
        if session.isComposing {
            updateMarked(textClient, session.buffer)
            showCandidates(textClient, session: session)
        } else {
            clearMarked(textClient)
            candidateWindow?.hide()
        }
    }

    private func cancelClientComposition() {
        clearMarked(client())
        session?.focusOut()
        candidateWindow?.hide()
    }

    /// 打开非模态设置面板（ADR-070/075）：面板承载设置/词库/帮助/反馈/关于。
    @objc private func showSettings() {
        let marks = PerfTrace.shared.begin()
        cancelClientComposition()
        SettingsPanel.shared.show(session: session)
        PerfTrace.shared.finishPanel(marks, panel: "settings")
    }

    @objc private func showGuide() {
        cancelClientComposition()
        OnboardingWindow.shared.show()
    }

    @objc private func showAbout() {
        let marks = PerfTrace.shared.begin()
        AboutUI.show()
        PerfTrace.shared.finishPanel(marks, panel: "about")
    }

    @objc private func performInputMenuCommand(_ sender: Any?) {
        guard let command = InputStateMenu.command(from: sender) else { return }
        switch command {
        case .cycleMode:
            applyInputMode(InputStateMenu.nextMode(session?.mode ?? ImeConfig.string("mode") ?? "mixed"))
        case .toggleEnglish: toggleEnglish(sender)
        case .toggleWidth: toggleWidth(sender)
        case .toggleVariant: toggleVariant(sender)
        case .togglePunctuation: togglePunctuation(sender)
        }
    }

    private func applyInputMode(_ next: String) {
        defer { refreshStateMenu() }
        if ImeConfig.string("mode") != next, !ImeConfig.setString("mode", next) { presentConfigError(); return }
        guard session?.mode != next else { return }
        // ADR-302：组合中切模式保留编码，由核心按新模式重算候选（报告 222：这里原先会先取消组合）。
        session?.setMode(next)
        autoPhrase.reset()
        showStateFeedback(StateFeedback.mode(next))
        refreshAfterStateChange()
    }

    // MARK: - 按键处理

    /// 让 IMK 额外转发修饰键变化（单独 Shift 必需）与鼠标按下（顶替默认的点击外部提交）。
    override func recognizedEvents(_ sender: Any!) -> Int {
        Int(
            NSEvent.EventTypeMask.keyDown.rawValue
                | NSEvent.EventTypeMask.flagsChanged.rawValue
                | NSEvent.EventTypeMask.leftMouseDown.rawValue)
    }

    /// 组合键（设置/更新/关于/学习区/中英/全半角/标点/简繁/模式）。
    ///
    /// 两处入口共用：`handle`（组合态）与 `inputText`（没有组合态时系统把 ⌥L 当文本送进来）。
    @discardableResult
    private func handleHotkey(_ event: NSEvent, sender: Any!) -> Bool {
        guard let session else { return false }
        if session.matches("hotkey.open_settings", event) {
            showSettings()
            return true
        }
        if session.matches("hotkey.open_update", event) {
            UpdateEntry.open()
            return true
        }
        if session.matches("hotkey.open_about", event) {
            showAbout()
            return true
        }
        if session.matches("hotkey.open_practice", event) {
            if Self.hudDiagEnabled { Self.hudDiag("practice open") }
            PracticeWindow.shared.show()
            return true
        }
        if session.matches("hotkey.open_symbols", event) {
            if SymbolPickerWindow.shared.isVisible {
                SymbolPickerWindow.shared.close()
                return true
            }
            guard let client = activeClient ?? (sender as? IMKTextInput) else { return true }
            commitForSymbolPanel(client, session: session)
            SymbolPickerWindow.shared.show { [client] text in
                client.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
            }
            return true
        }
        let modeBeforeShortcut = session.mode
        let learningBeforeShortcut = ImeConfig.bool("candidate.show_wubi_learning")
        let shortcut = session.shortcut(event, persistMode: true)
        guard shortcut.consumed else { return false }
        rememberLanguage()
        if session.mode != modeBeforeShortcut {
            showStateFeedback(StateFeedback.mode(session.mode))
        } else if ImeConfig.bool("candidate.show_wubi_learning") != learningBeforeShortcut {
            showStateFeedback(StateFeedback.learning(ImeConfig.bool("candidate.show_wubi_learning")))
        }
        if shortcut == .failed { presentConfigError() }
        if let client = activeClient ?? (sender as? IMKTextInput) {
            if session.isComposing {
                updateMarked(client, session.buffer)
                showCandidates(client, session: session)
            } else {
                clearMarked(client)
            }
        }
        if !session.isComposing { candidateWindow?.hide() }
        return true
    }

    /// 没有组合态时，IMK 会把带 Option 的按键当"文本"直接交给默认实现（于是文档里出现 ¬）。
    /// 这里先拦热键，其它文本原样交给系统。
    override func inputText(_ string: String!, client sender: Any!) -> Bool {
        // 某些客户端在未组合态把按键走 inputText 而不是 handle；首次指南两条路径都触发。
        DispatchQueue.main.async { Onboarding.presentIfNeeded() }
        if Self.hudDiagEnabled {
            let event = NSApp.currentEvent
            Self.hudDiag("inputText text=\(string ?? "-") event=\(event.map { "\($0.type.rawValue):\($0.characters ?? "-")" } ?? "nil")")
        }
        if let event = NSApp.currentEvent, event.type == .keyDown, handleHotkey(event, sender: sender) {
            return true
        }
        return super.inputText(string, client: sender)
    }

    // MARK: - 符号 / emoji（U3-5）

    /// 打开符号面板前提交当前组合，避免插入点时还挂着 marked text。
    private func commitForSymbolPanel(_ client: IMKTextInput, session: ImeSession) {
        guard session.isComposing else { return }
        let text = session.select(candidateSelection.index)
        clearMarked(client)
        if let text, !text.isEmpty {
            client.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        } else {
            session.reset()
        }
        candidateSelection.reset()
        candidateWindow?.hide()
    }

    /// 反引号前缀：进入宿主侧符号候选。
    private func startSymbolComposition(_ client: IMKTextInput) -> Bool {
        guard SymbolCatalog.shared.isAvailable else { return false }
        symbolComposition.phase = .categories
        symbolComposition.page = 0
        symbolComposition.selected = 0
        showSymbolCandidates(client)
        return true
    }

    private func endSymbolComposition() {
        symbolComposition.reset()
        candidateWindow?.hide()
    }

    private func symbolCandidates() -> ([ImeCandidate], Int) {
        let pageSize = max(1, candidateCount)
        switch symbolComposition.phase {
        case .categories:
            let categories = SymbolCatalog.shared.prefixCategories
            let start = symbolComposition.page * pageSize
            let slice = Array(categories.dropFirst(start).prefix(pageSize))
            let items = slice.map {
                ImeCandidate(text: $0.title, code: "", source: .symbol, isPrefix: false)
            }
            let pages = max(1, (categories.count + pageSize - 1) / pageSize)
            return (items, pages)
        case .items(let category):
            let entries = SymbolCatalog.shared.items(in: category)
            let start = symbolComposition.page * pageSize
            let slice = Array(entries.dropFirst(start).prefix(pageSize))
            let items = slice.map {
                ImeCandidate(text: $0.text, code: $0.name, source: .symbol, isPrefix: false)
            }
            let pages = max(1, (entries.count + pageSize - 1) / pageSize)
            return (items, pages)
        case nil:
            return ([], 1)
        }
    }

    private func symbolInputLabel() -> String? {
        switch symbolComposition.phase {
        case .categories: return "符号"
        case .items(let category): return category.title
        case nil: return nil
        }
    }

    private func showSymbolCandidates(_ client: IMKTextInput) {
        guard symbolComposition.isActive else { endSymbolComposition(); return }
        let (candidates, pages) = symbolCandidates()
        guard !candidates.isEmpty else { endSymbolComposition(); return }
        symbolComposition.page = min(symbolComposition.page, pages - 1)
        let window = candidateWindow ?? configuredCandidateWindow()
        candidateWindow = window
        window.onSelect = { [weak self] index in
            guard let self, let client = self.activeClient else { return }
            self.selectSymbolCandidate(index, client: client)
        }
        window.onPage = { [weak self] delta in
            guard let self, let client = self.activeClient else { return }
            self.pageSymbol(delta, client: client)
        }
        window.updateStatus(candidateStatus(), relayout: false)
        window.update(
            candidates: candidates, pageIndex: symbolComposition.page, pageCount: pages,
            selectedIndex: symbolComposition.selected,
            input: symbolInputLabel() ?? "", showsNavigationHint: true, warning: nil)
        window.show(at: caretRect(client))
    }

    private func selectSymbolCandidate(_ index: Int, client: IMKTextInput) {
        let pageSize = max(1, candidateCount)
        switch symbolComposition.phase {
        case .categories:
            let categories = SymbolCatalog.shared.prefixCategories
            let absolute = symbolComposition.page * pageSize + index
            guard categories.indices.contains(absolute) else { return }
            let category = categories[absolute]
            if category.isEmoji {
                endSymbolComposition()
                SymbolPickerWindow.shared.showEmoji { [weak client] text in
                    client?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
                }
            } else {
                symbolComposition.phase = .items(category)
                symbolComposition.page = 0
                symbolComposition.selected = 0
                showSymbolCandidates(client)
            }
        case .items(let category):
            let entries = SymbolCatalog.shared.items(in: category)
            let absolute = symbolComposition.page * pageSize + index
            guard entries.indices.contains(absolute) else { return }
            let text = entries[absolute].text
            candidateWindow?.announceCommitted(text)
            endSymbolComposition()
            client.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        case nil:
            break
        }
    }

    private func pageSymbol(_ delta: Int, client: IMKTextInput) {
        let (_, pages) = symbolCandidates()
        let next = symbolComposition.page + delta
        symbolComposition.page = min(max(0, next), pages - 1)
        symbolComposition.selected = 0
        showSymbolCandidates(client)
    }

    private func moveSymbolSelection(_ delta: Int, client: IMKTextInput) {
        let (candidates, _) = symbolCandidates()
        guard !candidates.isEmpty else { return }
        symbolComposition.selected = min(max(0, symbolComposition.selected + delta), candidates.count - 1)
        showSymbolCandidates(client)
    }

    private func handleSymbolEvent(_ event: NSEvent, client: IMKTextInput) -> Bool {
        guard event.type == .keyDown else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) {
            return false
        }
        if event.keyCode == 53 { // Esc
            endSymbolComposition()
            return true
        }
        if event.keyCode == 36 || event.keyCode == 76 || event.keyCode == 49 { // Return/Enter/Space
            selectSymbolCandidate(symbolComposition.selected, client: client)
            return true
        }
        if event.keyCode == 123 || event.keyCode == 126 { // left/up
            moveSymbolSelection(-1, client: client)
            return true
        }
        if event.keyCode == 124 || event.keyCode == 125 { // right/down
            moveSymbolSelection(1, client: client)
            return true
        }
        if let characters = event.charactersIgnoringModifiers {
            if let digit = Int(characters), (1...9).contains(digit) {
                selectSymbolCandidate(digit - 1, client: client)
                return true
            }
            if ["-", "[", ","].contains(characters) {
                pageSymbol(-1, client: client)
                return true
            }
            if ["=", "]", "."].contains(characters) {
                pageSymbol(1, client: client)
                return true
            }
            if characters == "`" {
                endSymbolComposition()
                return true
            }
        }
        // 其它键：退出符号模式，并把该键交回正常输入路径。
        endSymbolComposition()
        return false
    }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        hideCandidateWindowIfIdle()
        if dictionaryReloadPending, session?.isComposing != true {
            reloadDictionaryIfNeeded()
        }
        if symbolComposition.isActive, let event, event.type == .keyDown,
           let client = (sender as? IMKTextInput) ?? activeClient,
           handleSymbolEvent(event, client: client) {
            return true
        }
        if symbolComposition.isActive, event?.type != .keyDown {
            endSymbolComposition()
        }
        guard let event else { return false }
        // 首次输入的按键之后再弹指南：激活回调时窗口系统尚未就绪，直接 show 可能不出现。
        if event.type == .keyDown {
            DispatchQueue.main.async { Onboarding.presentIfNeeded() }
        }
        // 符号面板保持客户端焦点，键盘事件由这里转发给面板（搜索/选择/插入）。
        if SymbolPickerWindow.shared.isVisible, SymbolPickerWindow.shared.handleKey(event) {
            return true
        }
        if SymbolPickerWindow.shared.isVisible, event.type == .leftMouseDown {
            SymbolPickerWindow.shared.close()
        }
        // 单独 Shift 切换中英（flagsChanged，对齐搜狗/微信）。
        if event.type == .flagsChanged {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            session?.noteModifierChange(event)
            let other =
                flags.contains(.control) || flags.contains(.option) || flags.contains(.command)
            if let session {
                // ADR-302：切到英文前把编码原样上屏。必须在 `shiftTransition` 之前取，
                // 它内部会 `cancel()` 掉缓冲区（报告 222）。
                let pendingRaw = session.isComposing && !session.isEnglish ? session.buffer : nil
                let toggled = session.shiftTransition(
                    isDown: flags.contains(.shift), otherModifier: other)
                if toggled {
                    let client = activeClient ?? (sender as? IMKTextInput)
                    if let client { clearMarked(client) }
                    if let raw = pendingRaw, !raw.isEmpty, let client {
                        client.insertText(raw,
                            replacementRange: NSRange(location: NSNotFound, length: 0))
                        if Self.hudDiagEnabled { Self.hudDiag("shift committed raw=\(raw)") }
                    }
                    candidateWindow?.hide()
                    rememberLanguage()
                    // 键盘单独 Shift 与菜单/快捷键走同一提示：候选窗已隐藏，这里应弹 HUD。
                    showStateFeedback(StateFeedback.language(session.isEnglish))
                }
            }
            return false
        }
        // 鼠标按下：保留“点击组合外则结束当前组合”（IMK 默认行为）；事件继续透传客户端。
        if event.type == .leftMouseDown {
            if let session, session.isComposing {
                finishComposition(activeClient ?? (sender as? IMKTextInput))
            }
            return false
        }
        if Self.hudDiagEnabled, event.type == .keyDown, event.modifierFlags.contains(.option) {
            Self.hudDiag("keydown chars=\(event.characters ?? "-") ignore=\(event.charactersIgnoringModifiers ?? "-")"
                + " flags=\(event.modifierFlags.rawValue) learning="
                + "\(session?.matches("hotkey.toggle_wubi_learning", event) ?? false)")
        }
        if event.type == .keyDown, handleHotkey(event, sender: sender) { return true }
        guard event.type == .keyDown, let session, let client = sender as? IMKTextInput else {
            return false
        }
        activeClient = client
        session.markKeyWhileShift()
        if let mode = ImeConfig.string("mode"), session.mode != mode {
            session.setMode(mode)
            candidateSelection.reset()
            autoPhrase.reset()
            clearMarked(client)
            candidateWindow?.hide()
        }
        // 放行带命令/控制/选项修饰键的按键（保住 Cmd+Z 等系统快捷键）
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // ADR-398：组合态 ⌥1–9 = 只把焦点移到第 N 项（学习区随之显示拆字），不上屏，也不打断组合。
        if session.isComposing, let preview = CandidateWindow.previewIndex(for: event) {
            let count = session.candidates(limit: candidateCount).count
            if preview < count {
                candidateSelection.select(preview, count: count)
                updateMarked(client, session.buffer)
                showCandidates(client, session: session)
            }
            return true
        }
        // ADR-398：词内逐字拆字（Tab / ⇧Tab）；只有多字词才消费，其余交回既有路径。
        if session.isComposing, event.keyCode == 48,
            flags.intersection([.command, .control, .option]).isEmpty,
            candidateWindow?.focusNextLearningCharacter(forward: !flags.contains(.shift)) == true {
            return true
        }
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) {
            return false
        }
        // U3-5：反引号在非组合、中文状态下打开符号候选；不占用五笔/拼音键位。
        let symbolModifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if !session.isComposing, !session.isEnglish, symbolModifiers.isEmpty,
           Self.typedScalar(event) == "`", startSymbolComposition(client) {
            return true
        }
        if session.isComposing, let delta = candidateWindow?.navigationDelta(for: event) {
            let count = session.candidates(limit: candidateCount).count
            _ = candidateSelection.move(delta, count: count)
            updateMarked(client, session.buffer)
            showCandidates(client, session: session)
            return true
        }
        // 另一根方向轴翻页（ADR-395）：竖排 ←/→、横排 ↑/↓，与浏览轴互补。
        if session.isComposing, let delta = candidateWindow?.pageDelta(for: event) {
            session.page(delta)
            candidateSelection.reset()
            showCandidates(client, session: session)
            return true
        }
        // Do not let the client edit marked text behind the engine's buffer.
        if session.consumesCompositionNavigation(event) {
            updateMarked(client, session.buffer)
            showCandidates(client, session: session)
            return true
        }
        guard let scalar = Self.typedScalar(event) else { return false }

        if let count = ImeConfig.int("candidate.count") {
            candidateCount = count
            session.setPageSize(count)
        }

        // 组合态下 , / . 翻页（对齐搜狗/微信，可配）。
        if session.isComposing, ImeConfig.bool("candidate.page_with_comma"),
            scalar == "," || scalar == "."
        {
            session.page(scalar == "," ? -1 : 1)
            candidateSelection.reset()
            showCandidates(client, session: session)
            return true
        }

        if session.isComposing, event.keyCode == 49, candidateSelection.index > 0 {
            let offered = session.candidates(limit: candidateCount)
            if let text = session.select(candidateSelection.index) {
                commit(text, to: client)
                candidateSelection.reset()
                refreshAfterSelection(client, session: session)
                recordWeakChar(for: text, offered: offered)
                return true
            }
        }

        let codepoint = feedCodepoint(scalar, shift: flags.contains(.shift), session: session)
        guard let codepoint else { return false }

        candidateSelection.reset()
        // 上屏前先记下「此刻给出的候选」：上屏后据此判断选中的是不是拼音候选（ADR-335）。
        // 字母键只会继续组合、不会选词，不取；其余键才可能上屏，此时多取一次本页候选（至多 9 条）。
        let isLetter = scalar.isASCII && scalar.properties.isAlphabetic
        let offered = session.isComposing && !isLetter ? session.candidates(limit: candidateCount) : []
        let trace = PerfTrace.shared.begin()
        // 方向键移动过高亮时，`[` / `]` 要按高亮项取字（ADR-327）。
        session.setHighlight(candidateSelection.index)
        // 日期/时间候选需要当下的本地时间；双拼与五笔模式不生成（ADR-342）。
        if session.mode != "wubi" {
            session.setNow(Int64(Date().timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT())))
        }
        let outcome = session.feed(codepoint)
        let engineStamp = PerfTrace.shared.stamp()
        switch outcome {
        case .consumed:
            PerfTrace.shared.measure(trace, phase: .preedit) {
                updateMarked(client, session.buffer)
            }
            let shown = showCandidates(client, session: session, trace: trace)
            PerfTrace.shared.finish(trace, engine: engineStamp, candidates: shown, committed: false)
            return true
        case .committed(let text):
            PerfTrace.shared.measure(trace, phase: .commit) {
                commit(text, to: client)
            }
            PerfTrace.shared.measure(trace, phase: .hide) {
                candidateWindow?.hide()
            }
            PerfTrace.shared.finish(trace, engine: engineStamp, candidates: 1, committed: true)
            recordWeakChar(for: text, offered: offered)
            return true
        case .passThrough:
            return false
        case .failure:
            return false
        }
    }

    /// 计算喂给引擎的码点：字母统一小写（五笔码）；Shift+字母在非组合态直通英文。
    private func feedCodepoint(_ scalar: Unicode.Scalar, shift: Bool, session: ImeSession)
        -> UInt32?
    {
        if session.isEnglish { return scalar.value }
        if scalar.isASCII, scalar.properties.isAlphabetic {
            if shift, !session.isComposing {
                return nil
            }
            let lower = String(scalar).lowercased()
            return lower.unicodeScalars.first?.value
        }
        return scalar.value
    }

    // MARK: - 预编辑 / 上屏 / 候选窗

    private func updateMarked(_ client: IMKTextInput, _ buffer: String) {
        let attributed = NSAttributedString(
            string: buffer,
            attributes: [.underlineStyle: NSUnderlineStyle.single.rawValue])
        client.setMarkedText(
            attributed,
            selectionRange: NSRange(location: buffer.utf16.count, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func clearMarked(_ client: IMKTextInput?) {
        guard let client else { return }
        updateMarked(client, "")
    }

    private func commit(_ text: String, to client: IMKTextInput) {
        clearMarked(client)
        guard !text.isEmpty else { return }
        client.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        // ADR-291：屏幕阅读器需要知道上屏结果（报告203 里按空格不播报）。
        candidateWindow?.announceCommitted(text)
        noteAutoPhrase(text)
    }

    /// 五笔连续单字自动造词（ADR-341，默认关闭）：只观察纯五笔模式下的单字上屏。
    private func noteAutoPhrase(_ text: String) {
        guard ImeConfig.bool("wubi.auto_phrase"), session?.mode == "wubi" else {
            autoPhrase.reset()
            return
        }
        guard let word = autoPhrase.record(text, at: Date()) else { return }
        guard let code = AutoPhraseRule.phraseCode(word), let session else { return }
        let result = session.addWord(scheme: "wubi", code: code, text: word)
        if result != IME_OK, Self.hudDiagEnabled {
            Self.hudDiag("auto-phrase skip=\(result) word=\(word) code=\(code)")
        }
    }

    /// 薄弱字清单（ADR-335，默认关）：有五笔码却靠拼音打出来的单字，留给练习多出几次。
    ///
    /// `offered` 是**上屏前**取到的本页候选：只在「刚上屏的文本正是其中一个拼音候选」时记录——
    /// 五笔打出来的不记，分段拼出的整句也不记。浮层提示（ADR-331）已在 ADR-367 删除。
    private func recordWeakChar(for text: String, offered: [ImeCandidate]) {
        guard ImeConfig.bool("practice.collect_weak_chars") else { return }
        guard !text.isEmpty, text.count == 1 else { return }
        guard session?.mode == "mixed" else { return }
        guard offered.contains(where: { $0.text == text && $0.source == .pinyin }) else { return }
        guard let code = WubiLearning.lookup(text)?.code, !code.isEmpty else { return }
        WeakChars.shared.record(text)
    }

    /// 本次按键打出的字符。
    ///
    /// 带 Shift 的标点必须取「按了 Shift 之后」的字符（`:`、`?`、`<`…），否则核心收到的是 `;`、`/`、`,`，
    /// 中文标点会出错（`12:30` 变成 `12；30`，ADR-337）。这里按键码与当前键盘布局重新计算，
    /// 不依赖 `charactersIgnoringModifiers` 在不同事件来源下对 Shift 的处理；字母大小写由调用方统一。
    static func typedScalar(_ event: NSEvent) -> Unicode.Scalar? {
        let shift = event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.shift)
        let computed = event.characters(byApplyingModifiers: shift ? [.shift] : [])
        let chars = (computed?.isEmpty == false ? computed : nil) ?? event.charactersIgnoringModifiers
        return chars?.unicodeScalars.first
    }

    /// 选词之后：分段候选（ADR-330）只选走了前半段，组合还在，刷新预编辑与候选；否则收起候选窗。
    private func refreshAfterSelection(_ client: IMKTextInput, session: ImeSession) {
        if session.isComposing {
            updateMarked(client, session.buffer)
            showCandidates(client, session: session)
        } else {
            candidateWindow?.hide()
        }
    }

    @discardableResult
    private func showCandidates(
        _ client: IMKTextInput, session: ImeSession, trace: PerfTrace.Marks? = nil
    ) -> Int {
        let candidates = PerfTrace.shared.measure(trace, phase: .candidateData) {
            session.candidates(limit: candidateCount)
        }
        guard !candidates.isEmpty else {
            candidateWindow?.hide()
            return 0
        }
        let window = candidateWindow ?? configuredCandidateWindow()
        candidateWindow = window
        window.onSelect = { [weak self] index in
            guard let self, let client = self.activeClient, let session = self.session else { return }
            let offered = session.candidates(limit: self.candidateCount)
            let text = session.select(index)
            if let text {
                self.commit(text, to: client)
            }
            self.candidateSelection.reset()
            self.refreshAfterSelection(client, session: session)
            if let text { self.recordWeakChar(for: text, offered: offered) }
        }
        window.onPage = { [weak self] delta in
            guard let self, let client = self.activeClient, let session = self.session else { return }
            session.page(delta)
            self.candidateSelection.reset()
            self.showCandidates(client, session: session)
        }
        PerfTrace.shared.measure(trace, phase: .status) {
            window.updateStatus(candidateStatus(), relayout: false)
        }
        PerfTrace.shared.measure(trace, phase: .content) {
            // schema3：把内容阶段拆成状态/测量/设置/布局，默认关闭时零开销（ADR-258）。
            window.phaseTiming = { phase, body in
                let mapped: PerfTrace.Phase
                switch phase {
                case .state: mapped = .contentState
                case .measure: mapped = .contentMeasure
                case .set: mapped = .contentSet
                case .layout: mapped = .contentLayout
                }
                PerfTrace.shared.measure(trace, phase: mapped, body)
            }
            window.update(
                candidates: candidates, pageIndex: session.pageIndex, pageCount: session.pageCount,
                selectedIndex: candidateSelection.index,
                input: session.buffer, showsNavigationHint: true,
                warning: session.variantErrorMessage)
            window.phaseTiming = nil
        }
        let caret = PerfTrace.shared.measure(trace, phase: .caret) { caretRect(client) }
        PerfTrace.shared.measure(trace, phase: .window) { window.show(at: caret) }
        return candidates.count
    }

    /// 光标常在文本末尾（location == length），查询 length 会得到空矩形；
    /// 退一格取最后一个字符的位置，HUD/候选窗才会贴着真实光标。
    static func caretLookupIndex(selectionLocation: Int, length: Int) -> Int {
        guard length > 0 else { return 0 }
        let location = selectionLocation == NSNotFound ? 0 : selectionLocation
        return min(max(0, location), length - 1)
    }

    /// 上一次成功解析到的插入点矩形：解析失败时优先复用它，而不是跳到鼠标（报告219）。
    private var lastCaretRect: NSRect?

    /// 光标矩形（候选窗/HUD 定位）。
    ///
    /// 走与 HUD 同一套两趟解析（报告094/095）：`attributes` 在文末与长文本里常返回零矩形，
    /// 只调一次就会静默退回鼠标位置——候选窗于是停在鼠标旁边而不是插入点（报告216 §11.1）。
    /// 只有两趟都拿不到**且**不在屏内时才退回鼠标，并把过程写进 `LAMPYRIS_HUD_DIAG` 日志。
    private func caretRect(_ client: IMKTextInput) -> NSRect {
        let selection = client.selectedRange()
        let length = client.length()
        let start = Self.caretLookupIndex(selectionLocation: selection.location, length: length)
        let lineRect: (Int) -> NSRect = { index in
            var rect = NSRect.zero
            _ = client.attributes(forCharacterIndex: index, lineHeightRectangle: &rect)
            return rect
        }
        let firstRect: (Int) -> NSRect = { index in
            client.firstRect(forCharacterRange: NSRange(location: index, length: 0),
                             actualRange: nil)
        }
        let screens = NSScreen.screens.map(\.frame)
        // `allowsEmptyCaret: true`：空输入框（或 length 不含预编辑文本的客户端）里
        // 插入点仍然有效，退成 false 会让解析器直接返回 nil、候选窗跟着鼠标跑（报告219）。
        let resolved = StateHUDCaretResolver.resolve(
            startIndex: start, hasText: length > 0, allowsEmptyCaret: true,
            lineRect: lineRect, firstRect: firstRect)
        let valid = resolved.flatMap { StateHUDLayout.isOnScreen(caret: $0, screens: screens) ? $0 : nil }
        let choice = CaretPlacement.fallback(current: valid, previous: lastCaretRect,
                                             mouse: NSEvent.mouseLocation)
        if choice.source == .resolved { lastCaretRect = choice.rect }
        if Self.hudDiagEnabled, choice.source != .resolved {
            Self.hudDiag("caret fallback=\(choice.source.rawValue) selection=\(selection.location)/"
                + "\(length) resolved=\(String(describing: resolved))")
        }
        return choice.rect
    }
}
