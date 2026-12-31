import AppKit

/// 题干字形（ADR-369）：自绘并垂直居中。
///
/// 大字号字形用 `NSTextField` 放在翻转坐标的滚动内容里会被裁掉上半部分（宋体 44pt 实测），
/// 自绘按 `boundingRect` 居中，字根「口」等方形字也能完整呈现。
final class PracticeGlyphView: NSView {
    var text: String = "" { didSet { needsDisplay = true; updateAccessibility() } }
    var font: NSFont = .systemFont(ofSize: 40, weight: .medium) {
        didSet { needsDisplay = true; updateAccessibility() }
    }

    override var isFlipped: Bool { true }

    private func updateAccessibility() {
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(text)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !text.isEmpty else { return }
        if text.count == 1 {
            let grid = NSRect(x: bounds.midX - 39, y: bounds.midY - 39, width: 78, height: 78)
            NSColor.controlAccentColor.withAlphaComponent(0.07).setFill()
            let frame = NSBezierPath(roundedRect: grid, xRadius: 10, yRadius: 10)
            frame.fill()
            NSColor.separatorColor.setStroke()
            frame.stroke()
            let guides = NSBezierPath()
            guides.setLineDash([3, 3], count: 2, phase: 0)
            guides.move(to: NSPoint(x: grid.midX, y: grid.minY))
            guides.line(to: NSPoint(x: grid.midX, y: grid.maxY))
            guides.move(to: NSPoint(x: grid.minX, y: grid.midY))
            guides.line(to: NSPoint(x: grid.maxX, y: grid.midY))
            guides.stroke()
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph,
        ]
        let box = (text as NSString).boundingRect(
            with: NSSize(width: bounds.width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin], attributes: attributes)
        let rect = NSRect(x: 0, y: (bounds.height - box.height) / 2, width: bounds.width, height: box.height)
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }
}

/// 试打字段编辑器：显式粘贴才置粘贴标记，直接编辑/删除不走这里。
private final class TrialFieldEditor: NSTextView {
    var onPasteCommand: (() -> Void)?

    override func paste(_ sender: Any?) {
        onPasteCommand?()
        super.paste(sender)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        onPasteCommand?()
        super.pasteAsPlainText(sender)
    }
}

/// 拆根真实控件：字根瓦片、已选槽位、撤销与核对；支持方向键、空格、删除和回车。
final class SplitChoiceView: NSView {
    static let height: CGFloat = 104
    var onSelect: ((Int) -> Void)?
    var onUndo: (() -> Void)?
    var onCheck: (() -> Void)?

    private let slotLabel = NSTextField(labelWithString: "")
    private var tileButtons: [NSButton] = []
    private let undoButton = NSButton(title: "撤销", target: nil, action: nil)
    private let checkButton = NSButton(title: "核对", target: nil, action: nil)
    private var tiles: [String] = []
    private var baseLabels: [String] = []
    private var selected: [Int] = []
    private var rootCount = 0
    private var enabled = true
    private var revealedAnswer: String?
    private var focusedIndex = 0

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        slotLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        slotLabel.alignment = .center
        slotLabel.setAccessibilityLabel("已选字根")
        addSubview(slotLabel)
        undoButton.target = self
        undoButton.action = #selector(undoPressed)
        undoButton.bezelStyle = .rounded
        undoButton.setAccessibilityLabel("撤销")
        addSubview(undoButton)
        checkButton.target = self
        checkButton.action = #selector(checkPressed)
        checkButton.bezelStyle = .rounded
        checkButton.setAccessibilityLabel("核对")
        addSubview(checkButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(tiles: [String], labels: [String], rootCount: Int,
                   selected: [Int], enabled: Bool, revealedAnswer: String? = nil) {
        if self.tiles != tiles || tileButtons.count != tiles.count {
            for button in tileButtons { button.removeFromSuperview() }
            tileButtons = []
            self.tiles = tiles
            for (index, glyph) in tiles.enumerated() {
                let button = NSButton(title: glyph, target: self, action: #selector(tilePressed(_:)))
                button.tag = index
                button.bezelStyle = .rounded
                button.font = .systemFont(ofSize: 16, weight: .semibold)
                button.refusesFirstResponder = true
                addSubview(button)
                tileButtons.append(button)
            }
        }
        baseLabels = labels
        self.rootCount = max(1, rootCount)
        focusedIndex = min(focusedIndex, max(0, tiles.count - 1))
        update(selected: selected, enabled: enabled, revealedAnswer: revealedAnswer)
    }

    func update(selected: [Int], enabled: Bool, revealedAnswer: String? = nil) {
        self.selected = selected
        self.enabled = enabled
        self.revealedAnswer = revealedAnswer
        undoButton.isEnabled = enabled && !selected.isEmpty
        checkButton.isEnabled = enabled
        for (index, button) in tileButtons.enumerated() where index < tiles.count {
            let glyph = tiles[index]
            button.isEnabled = enabled
            button.title = selected.contains(index) ? "✓\(glyph)" : glyph
            if let base = baseLabels.indices.contains(index) ? baseLabels[index] : nil {
                let state = selected.contains(index) ? "已选" : "未选"
                let focus = enabled && index == focusedIndex ? "，当前浏览" : ""
                button.setAccessibilityLabel("\(base)，\(state)\(focus)")
            }
        }
        if let revealedAnswer {
            slotLabel.stringValue = "答案：\(revealedAnswer)"
            slotLabel.setAccessibilityLabel("答案：\(revealedAnswer)")
        } else {
            let glyphs = selected.compactMap { $0 < tiles.count ? tiles[$0] : nil }
            let filled = glyphs.joined(separator: " ")
            var slots: [String] = []
            for index in 0..<rootCount {
                slots.append(index < glyphs.count ? glyphs[index] : "＿")
            }
            slotLabel.stringValue = slots.joined(separator: "  ")
            slotLabel.setAccessibilityLabel("已选 \(glyphs.count)/\(rootCount)" + (filled.isEmpty ? "" : "：\(filled)"))
        }
        needsLayout = true
    }

    var focusedTileForTesting: Int { focusedIndex }
    var selectedIndicesForTesting: [Int] { selected }
    var tileLabelsForTesting: [String] { tileButtons.map { $0.accessibilityLabel() ?? "" } }
    var slotTextForTesting: String { slotLabel.stringValue }
    func pressTileForTesting(_ index: Int) {
        guard tileButtons.indices.contains(index) else { return }
        tileButtons[index].performClick(nil)
    }
    func pressUndoForTesting() { undoButton.performClick(nil) }
    func pressCheckForTesting() { checkButton.performClick(nil) }
    func keyDownForTesting(keyCode: UInt16) {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                           timestamp: 0, windowNumber: 0, context: nil,
                                           characters: "", charactersIgnoringModifiers: "",
                                           isARepeat: false, keyCode: keyCode) else { return }
        keyDown(with: event)
    }

    @objc private func tilePressed(_ sender: NSButton) {
        guard enabled, tileButtons.indices.contains(sender.tag) else { return }
        focusedIndex = sender.tag
        onSelect?(sender.tag)
        window?.makeFirstResponder(self)
    }

    @objc private func undoPressed() {
        guard enabled else { return }
        onUndo?()
    }

    @objc private func checkPressed() {
        guard enabled else { return }
        onCheck?()
    }

    override func keyDown(with event: NSEvent) {
        guard enabled, !tileButtons.isEmpty else {
            super.keyDown(with: event)
            return
        }
        switch event.keyCode {
        case 123:
            focusedIndex = (focusedIndex - 1 + tileButtons.count) % tileButtons.count
            update(selected: selected, enabled: enabled, revealedAnswer: revealedAnswer)
            window?.makeFirstResponder(self)
        case 124, 125:
            focusedIndex = (focusedIndex + 1) % tileButtons.count
            update(selected: selected, enabled: enabled, revealedAnswer: revealedAnswer)
            window?.makeFirstResponder(self)
        case 126:
            focusedIndex = (focusedIndex - 1 + tileButtons.count) % tileButtons.count
            update(selected: selected, enabled: enabled, revealedAnswer: revealedAnswer)
            window?.makeFirstResponder(self)
        case 49:
            onSelect?(focusedIndex)
        case 51, 117:
            onUndo?()
        case 36, 76:
            onCheck?()
        default:
            super.keyDown(with: event)
        }
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        slotLabel.frame = NSRect(x: 0, y: 0, width: width, height: 28)
        let count = max(1, tileButtons.count)
        let gap: CGFloat = 8
        let maxButtonWidth: CGFloat = 92
        let available = width - CGFloat(max(0, count - 1)) * gap - 160
        let buttonWidth = max(38, min(maxButtonWidth, available / CGFloat(count)))
        let rowWidth = CGFloat(tileButtons.count) * buttonWidth
            + CGFloat(max(0, tileButtons.count - 1)) * gap
        var x: CGFloat = max(0, (width - rowWidth - 148) / 2)
        for button in tileButtons {
            button.frame = NSRect(x: x, y: 34, width: buttonWidth, height: 32)
            x += buttonWidth + gap
        }
        undoButton.frame = NSRect(x: max(0, width - 140), y: 34, width: 64, height: 32)
        checkButton.frame = NSRect(x: max(0, width - 68), y: 34, width: 68, height: 32)
        undoButton.isHidden = tileButtons.isEmpty
        checkButton.isHidden = tileButtons.isEmpty
    }
}

/// 词组/同码候选控件：按文字选候选、翻页、取消、改逐字/拼音与确认；不按序号背答案。
final class PhraseChoiceView: NSView {
    static let height: CGFloat = 108
    var onSelect: ((String) -> Void)?
    var onPrevPage: (() -> Void)?
    var onNextPage: (() -> Void)?
    var onCancel: (() -> Void)?
    var onPerChar: (() -> Void)?
    var onPinyin: (() -> Void)?
    var onRetry: (() -> Void)?
    var onConfirm: (() -> Void)?

    private let candidateRow = NSView()
    private let pageLabel = NSTextField(labelWithString: "")
    private let prevButton = NSButton(title: "上一页", target: nil, action: nil)
    private let nextButton = NSButton(title: "下一页", target: nil, action: nil)
    private let cancelButton = NSButton(title: "取消", target: nil, action: nil)
    private let perCharButton = NSButton(title: "逐字", target: nil, action: nil)
    private let pinyinButton = NSButton(title: "拼音", target: nil, action: nil)
    private let retryButton = NSButton(title: "重试", target: nil, action: nil)
    private let confirmButton = NSButton(title: "确认", target: nil, action: nil)
    private var candidateButtons: [NSButton] = []
    private var visibleTexts: [String] = []
    private var selectedText: String?
    private var enabled = true
    private var page = 0
    private var pages = 1
    private var route = "whole"

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        candidateRow.setAccessibilityElement(false)
        addSubview(candidateRow)
        pageLabel.alignment = .center
        pageLabel.font = .systemFont(ofSize: 12)
        pageLabel.textColor = .secondaryLabelColor
        pageLabel.setAccessibilityLabel("候选页码")
        addSubview(pageLabel)
        for (button, action, label) in [
            (prevButton, #selector(prevPressed), "上一页"),
            (nextButton, #selector(nextPressed), "下一页"),
            (cancelButton, #selector(cancelPressed), "取消"),
            (perCharButton, #selector(perCharPressed), "改逐字"),
            (pinyinButton, #selector(pinyinPressed), "拼音兜底"),
            (retryButton, #selector(retryPressed), "重试"),
            (confirmButton, #selector(confirmPressed), "确认"),
        ] as [(NSButton, Selector, String)] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
            button.font = .systemFont(ofSize: 12)
            button.setAccessibilityLabel(label)
            addSubview(button)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(texts: [String], selected: String?, page: Int, pages: Int,
                   route: String, enabled: Bool) {
        visibleTexts = texts
        selectedText = selected
        self.page = page
        self.pages = pages
        self.route = route
        self.enabled = enabled
        if candidateButtons.count != texts.count {
            for button in candidateButtons { button.removeFromSuperview() }
            candidateButtons = []
            for _ in texts {
                let button = NSButton(title: "", target: self, action: #selector(candidatePressed(_:)))
                button.bezelStyle = .rounded
                button.font = .systemFont(ofSize: 15, weight: .semibold)
                candidateRow.addSubview(button)
                candidateButtons.append(button)
            }
        }
        for (index, text) in texts.enumerated() where index < candidateButtons.count {
            let button = candidateButtons[index]
            button.tag = index
            button.title = selected == text ? "✓\(text)" : text
            button.isEnabled = enabled
            let state = selected == text ? "已选" : "未选"
            button.setAccessibilityLabel("候选文字 \(text)，\(state)")
        }
        pageLabel.stringValue = "第 \(page + 1)/\(max(1, pages)) 页"
        pageLabel.setAccessibilityValue(pageLabel.stringValue)
        prevButton.isEnabled = enabled && pages > 1
        nextButton.isEnabled = enabled && pages > 1
        cancelButton.isEnabled = enabled && selected != nil
        perCharButton.isEnabled = enabled && selected != nil
        pinyinButton.isEnabled = enabled && selected != nil
        retryButton.isEnabled = enabled && selected != nil && route == "retry"
        confirmButton.isEnabled = enabled && selected != nil
        needsLayout = true
    }

    var visibleTextsForTesting: [String] { visibleTexts }
    var selectedTextForTesting: String? { selectedText }
    var candidateLabelsForTesting: [String] { candidateButtons.map { $0.accessibilityLabel() ?? "" } }
    func pressCandidate(_ text: String) {
        guard let index = visibleTexts.firstIndex(of: text),
              candidateButtons.indices.contains(index) else { return }
        candidateButtons[index].performClick(nil)
    }
    func pressNextForTesting() { nextButton.performClick(nil) }
    func pressPrevForTesting() { prevButton.performClick(nil) }
    func pressCancelForTesting() { cancelButton.performClick(nil) }
    func pressPerCharForTesting() { perCharButton.performClick(nil) }
    func pressPinyinForTesting() { pinyinButton.performClick(nil) }
    func pressRetryForTesting() { retryButton.performClick(nil) }
    func pressConfirmForTesting() { confirmButton.performClick(nil) }

    @objc private func candidatePressed(_ sender: NSButton) {
        guard enabled, visibleTexts.indices.contains(sender.tag) else { return }
        onSelect?(visibleTexts[sender.tag])
    }
    @objc private func prevPressed() { guard enabled else { return }; onPrevPage?() }
    @objc private func nextPressed() { guard enabled else { return }; onNextPage?() }
    @objc private func cancelPressed() { guard enabled else { return }; onCancel?() }
    @objc private func perCharPressed() { guard enabled else { return }; onPerChar?() }
    @objc private func pinyinPressed() { guard enabled else { return }; onPinyin?() }
    @objc private func retryPressed() { guard enabled else { return }; onRetry?() }
    @objc private func confirmPressed() { guard enabled else { return }; onConfirm?() }

    override func layout() {
        super.layout()
        let width = bounds.width
        candidateRow.frame = NSRect(x: 0, y: 0, width: width, height: 34)
        let count = max(1, candidateButtons.count)
        let gap: CGFloat = 10
        let buttonWidth = min(180, max(80, (width - CGFloat(count - 1) * gap) / CGFloat(count)))
        let rowWidth = CGFloat(candidateButtons.count) * buttonWidth
            + CGFloat(max(0, candidateButtons.count - 1)) * gap
        var x = max(0, (width - rowWidth) / 2)
        for button in candidateButtons {
            button.frame = NSRect(x: x, y: 0, width: buttonWidth, height: 32)
            x += buttonWidth + gap
        }
        pageLabel.frame = NSRect(x: 0, y: 40, width: 120, height: 26)
        var actionX: CGFloat = 128
        let actions: [NSButton] = [prevButton, nextButton, cancelButton, perCharButton,
                                   pinyinButton, retryButton, confirmButton]
        let actionWidth: CGFloat = 62
        for button in actions {
            button.frame = NSRect(x: actionX, y: 40, width: actionWidth, height: 28)
            actionX += actionWidth + 6
        }
    }
}

/// 可选的手位提示：只展示基准键、八指与空格、D→E 回位，不参与按键处理。
final class HandGuideView: NSView {
    static let height: CGFloat = 76

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(Self.narrative)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static let narrative = "手位提示：左手小指 A、无名指 S、中指 D、食指 F；右手食指 J、中指 K、无名指 L、小指分号；两拇指轻放空格。左中指从 D 移到 E，按完轻回 D 上方；可用自由指法。"
    var narrativeForTesting: String { Self.narrative }

    private let lines = [
        "左手　小指 A · 无名指 S · 中指 D · 食指 F",
        "右手　食指 J · 中指 K · 无名指 L · 小指 ;",
        "两拇指轻放空格　·　左中指 D → E，按完轻回 D 上方　·　自由指法可用",
    ]

    override func draw(_ dirtyRect: NSRect) {
        guard !lines.isEmpty else { return }
        let box = bounds.insetBy(dx: 10, dy: 8)
        let rect = NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8)
        NSColor.controlAccentColor.withAlphaComponent(0.06).setFill()
        rect.fill()
        NSColor.separatorColor.withAlphaComponent(0.7).setStroke()
        rect.lineWidth = 1
        rect.stroke()
        let lineHeight = (box.height - 12) / CGFloat(lines.count)
        for (index, line) in lines.enumerated() {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            NSAttributedString(string: line, attributes: [
                .font: NSFont.systemFont(ofSize: 11.5),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph,
            ]).draw(in: NSRect(x: box.minX + 4, y: box.minY + 6 + CGFloat(index) * lineHeight,
                               width: box.width - 8, height: lineHeight))
        }
    }
}

/// 练习窗口（ADR-313）：独立、非模态、可随时关闭；不碰候选窗，不常驻焦点。
///
/// 布局用**翻转坐标**从顶部往下排，避免手动从底部算高度导致文字出界（报告 260）：
/// 题型切换 → 题干 → 提示 → 作答区 → 反馈 → 按钮 → 进度。
final class PracticeWindow: NSObject, NSWindowDelegate, NSTextFieldDelegate, NSMenuDelegate {
    static let shared = PracticeWindow()
    static let contentWidth: CGFloat = 720
    static let margin: CGFloat = 24
    /// 行距常量：所有纵向间距集中在这里，高度由内容算出来（自适应）。
    private enum Gap {
        static let top: CGFloat = 16
        static let kindHeight: CGFloat = 26
        static let afterKind: CGFloat = 14
        static let questionHeight: CGFloat = 90
        static let afterQuestion: CGFloat = 6
        /// 字根题的「字根」标注行（ADR-369）：字形上方一行小字，避免把 口 当成占位方框。
        static let captionHeight: CGFloat = 16
        static let afterCaption: CGFloat = 6
        /// 解锁庆祝行（ADR-369）：只在刚解锁时出现，占一行高度。
        static let unlockHeight: CGFloat = 20
        static let afterUnlock: CGFloat = 6
        static let promptHeight: CGFloat = 22
        static let afterPrompt: CGFloat = 12
        static let cardPadding: CGFloat = 14
        static let afterExplanation: CGFloat = 6
        static let codeAnswerHeight: CGFloat = 52
        static let recognitionAnswerHeight: CGFloat = 60
        static let afterAnswer: CGFloat = 12
        static let feedbackHeight: CGFloat = 22
        static let afterFeedback: CGFloat = 2
        static let navHeight: CGFloat = 28
        static let afterNav: CGFloat = 12
        static let progressHeight: CGFloat = 16
        static let progressBarHeight: CGFloat = 6
        static let afterProgressLabel: CGFloat = 5
        static let afterProgress: CGFloat = 10
        static let entryHeight: CGFloat = 32
        static let afterEntry: CGFloat = 10
        static let handGuideHeight: CGFloat = HandGuideView.height
        static let afterHandGuide: CGFloat = 8
        static let afterScheme: CGFloat = 12
        static let bottom: CGFloat = 16
    }

    /// 当前状态下的内容高度（题型 + 详情区 + 口诀共同决定）。
    private func contentHeight() -> CGFloat {
        if lessonMode || reviewMode {
            var height = Gap.top + Gap.captionHeight + Gap.afterCaption
            height += questionHeight + Gap.afterQuestion
            height += Gap.cardPadding + Gap.promptHeight + Gap.afterPrompt
            height += responseAreaHeight() + Gap.afterAnswer
            height += PracticeExplanationView.height + Gap.afterExplanation + Gap.cardPadding
            height += Gap.feedbackHeight + Gap.afterFeedback + Gap.navHeight + Gap.afterNav
            height += Gap.progressHeight + Gap.afterProgress
            if showsHandGuide, handGuideBuilt {
                height += Gap.afterHandGuide + Gap.handGuideHeight
            }
            if showsKeymap, keymapPanelBuilt {
                height += Gap.afterScheme + keymapPanel.height(forWidth: Self.contentWidth - Self.margin * 2)
            }
            return height + Gap.bottom
        }
        var height = Gap.top + Gap.entryHeight + Gap.afterEntry + Gap.kindHeight + Gap.afterKind
        height += Gap.captionHeight + Gap.afterCaption + questionHeight + Gap.afterQuestion
        height += Gap.cardPadding + Gap.promptHeight + Gap.afterPrompt
        height += (kind.isTyping ? Gap.codeAnswerHeight : Gap.recognitionAnswerHeight) + Gap.afterAnswer
        height += PracticeExplanationView.height + Gap.afterExplanation
        height += Gap.cardPadding
        height += Gap.feedbackHeight + Gap.afterFeedback
        // 解锁庆祝行固定占位：出现/消失时不改变窗口高度，避免练习时窗口跳动（ADR-369）。
        height += Gap.unlockHeight + Gap.afterUnlock
        height += Gap.navHeight + Gap.afterNav
        height += Gap.progressHeight + Gap.afterProgressLabel + Gap.progressBarHeight + Gap.afterProgress
        if showsHandGuide, handGuideBuilt {
            height += Gap.afterHandGuide + Gap.handGuideHeight
        }
        if showsKeymap, keymapPanelBuilt {
            height += Gap.afterScheme + keymapPanel.height(forWidth: Self.contentWidth - Self.margin * 2)
        }
        return height + Gap.bottom
    }

    private var window: NSWindow?
    private var content: FlippedView?
    private let glyphCaption = NSTextField(labelWithString: "")
    private let questionLabel = PracticeGlyphView()
    private let unlockLabel = NSTextField(wrappingLabelWithString: "")
    private let promptLabel = NSTextField(labelWithString: "")
    private let feedbackLabel = NSTextField(wrappingLabelWithString: "")
    private let goalLabel = NSTextField(labelWithString: "")
    private let progressLabel = NSTextField(labelWithString: "")
    private let answerView = PracticeAnswerView()
    private let splitChoiceView = SplitChoiceView(frame: .zero)
    private var splitQuestion: SplitQuestion?
    private var splitSession: SplitPracticeSession?
    private var splitContextKey: String?
    private let phraseChoiceView = PhraseChoiceView(frame: .zero)
    private var phraseSession: PhrasePracticeSession?
    private var phraseContextKey: String?
    private var phraseUsedHelp = false
    private let explanation = PracticeExplanationView()
    /// 键位图面板本体：**默认不构造**（P1-M2 / 报告 330）。
    /// 构造 + 首次布局实测约 4 MiB（含 CJK 字形与 25 键布局），而它默认是隐藏的。
    private var keymapPanelStorage: KeymapPanelView?
    /// 面板是否已构造（读它不会把面板建出来）。
    private var keymapPanelBuilt: Bool { keymapPanelStorage != nil }
    private var keymapPanel: KeymapPanelView {
        if let keymapPanelStorage { return keymapPanelStorage }
        let panel = KeymapPanelView(layout: KeyRootLayout.load())
        panel.onHeightChange = { [weak self] in self?.relayout() }
        panel.showsMnemonics = keymapMnemonics
        panel.isHidden = !showsKeymap
        keymapPanelStorage = panel
        if let content { content.addSubview(panel) }
        if showsKeymap { relayout() }
        return panel
    }
    /// 口诀开关的记忆（面板延迟构造时也要保留用户的选择）。
    private var keymapMnemonics = false
    /// 键位图面板是否显示（由顶部工具栏的「键位图」按钮切换）。
    private var showsKeymap = false
    /// 用户原键位图偏好：课堂临时收图/求助不覆盖。
    private var keymapPreferred = false
    private var keymapTemporarilyHidden = false
    /// 可选手位提示：默认不构造，按需展开。
    private var handGuideStorage: HandGuideView?
    private var handGuideBuilt: Bool { handGuideStorage != nil }
    private var showsHandGuide = false
    private var handGuide: HandGuideView {
        if let handGuideStorage { return handGuideStorage }
        let guide = HandGuideView(frame: .zero)
        guide.isHidden = !showsHandGuide
        handGuideStorage = guide
        if let content { content.addSubview(guide) }
        return guide
    }
    /// 原练习窗顶部的两个主入口与按需出现的到期复习建议。
    private let startLessonButton = NSButton(title: "学打明", target: nil, action: nil)
    private let selfSelectButton = NSButton(title: "自己选练习", target: nil, action: nil)
    private let reviewSuggestionButton = NSButton(title: "再试试上次的字", target: nil, action: nil)
    private let progressBar = NSProgressIndicator()
    private let card = NSBox()
    private let scrollView = NSScrollView()
    /// 内容区导航（ADR-362）：键盘可直达，不再需要回工具栏点「下一题」。
    private let backButton = NSButton(title: "← 上一题", target: nil, action: nil)
    private let forwardButton = NSButton(title: "下一题 →", target: nil, action: nil)
    private let revealButton = NSButton(title: "看答案", target: nil, action: nil)
    private var answered = false
    /// 答错后的重试态（ADR-366）：重打满位数即再判，空格/回车都不进位；→/按钮=放弃并下一题。
    private var retrying = false
    private let kindControl = NSSegmentedControl(labels: PracticeKind.allCases.map(\.title),
                                                 trackingMode: .selectOne, target: nil, action: nil)
    private let strokeTitle = NSTextField(labelWithString: "末笔")
    private let structureTitle = NSTextField(labelWithString: "结构")
    private let strokeButtons = Practice.strokes.map { NSButton(title: $0, target: nil, action: nil) }
    private let structureButtons = Practice.structures.map { NSButton(title: $0, target: nil, action: nil) }
    private var practiceProgress: PracticeProgress?
    private lazy var session = PracticeSession(kind: .code, progress: progress, weak: WeakChars.shared)
    private var current: PracticeQuestion? { session.question }
    private var pendingStroke: String?
    private var pendingStructure: String?
    private var lastAnswer: String?

    private struct LessonReturnState {
        let answerText: String
        let capacity: Int
        let isAnswered: Bool
        let isActive: Bool
        let pendingStroke: String?
        let pendingStructure: String?
    }
    private enum ResponseKind {
        case text, split, recognition, phraseChoice, trial, hidden
    }
    private struct PendingReviewWrite {
        let slot: String
        let promptID: String
        let capability: String
        let outcome: String
        let row: PracticeReviewStore.Row
    }
    private var lessonMode = false
    private var lessonSession: FirstLessonSession?
    private var lessonShowingDemo = false
    private var lessonDemo: (id: String, target: String,
                             roots: [(glyph: String, key: String)],
                             shortCode: String?, fullCode: String?)?
    private var lessonDemoPrompt = ""
    private var lessonAwaitingContinue = false
    private var lessonHoldingStep: FirstLessonSession.Step?
    private var lessonFeedback = ""
    private var lessonRevealedStepID: String?
    private var lessonStepID: String?
    private var lessonTotalSteps = 0
    private var lessonReturnState: LessonReturnState?
    private let lessonTrialField = NSTextField()
    private var lessonTrialPaste = false
    private var lessonTrialUsedPinyin = false
    private var lessonTrialUsedUnknown = false
    private var lessonTrialObservedText = ""
    private var lessonTrialPasteCommandPending = false
    private var lessonTrialMessage = ""
    private var trialFieldEditor: TrialFieldEditor?
    private var lessonTrialForceComposingForTesting = false
    private var weakEnabledOverrideForTesting: Bool?
    private var practiceReview: PracticeReviewStore?
    private var practiceWeak: WeakChars?
    private var reviewMode = false
    private var reviewItems: [PracticeReviewPlanner.PlanItem] = []
    private var reviewIndex = 0
    private var reviewSettled = false
    private var reviewRevealed = false
    private var reviewHelpUsed = false
    private var reviewAwaitingRetry = false
    private var reviewRetrySolved = false
    private var reviewSpecifying = false
    private var reviewSpecifiedCapability = "code"
    private var specialtySettled = false
    private var specialtyHelpUsed = false
    private var specialtyPendingReview: PendingReviewWrite?
    private var reviewPending: PendingReviewWrite?
    private var lessonPendingReviews: [String: PendingReviewWrite] = [:]
    private var lessonReviewConsumed: Set<String> = []
    private var lessonGroupID = ""
    private var announcementReceiverForTesting: ((String) -> Void)?
    private var lessonAnnounceRevision = 0
    private var lastLessonAnnouncedRevision = -1
    private var lessonSaveFailureActive = false
    private var reviewAnnounceRevision = 0
    private var lastReviewAnnouncedRevision = -1
    private var reviewSaveFailureActive = false
    private var reviewNowOverrideForTesting: Int?
    private var lessonStepsByID: [String: FirstLessonSession.Step] = [:]
    private var lessonCourseUnit: String?
    private var lessonCourseGroupID: String?
    private var lessonCompletionTargetOverride = "明"
    private let reviewCharField = NSTextField()
    private let reviewSpecifyButton = NSButton(title: "指定一个字", target: nil, action: nil)
    private let reviewCapabilityControl = NSSegmentedControl(labels: ["完整码", "简码"],
                                                            trackingMode: .selectOne,
                                                            target: nil, action: nil)
    private var reviewMessage = ""
    private var reviewUnavailableDueCount = 0

    /// 题库规模缓存：只有一级简码题库可能小于 30，其余题库均 >30（ADR-350）。
    private var bankSizeCache: [PracticeKind: Int] = [:]
    /// 离屏测试在 `ime_config_init` 之前渲染时使用；宿主运行期为 nil。
    private var stagedUnlockOverride: Bool?

    private func bankSizeFor(_ kind: PracticeKind) -> Int {
        if let cached = bankSizeCache[kind] { return cached }
        let size: Int
        if kind == .code1 {
            size = Practice.bank(kind: .code1).count
        } else if kind == self.kind {
            size = session.bank.count
        } else {
            size = 30
        }
        let normalized = max(1, size)
        bankSizeCache[kind] = normalized
        return normalized
    }

    private func unlockedKinds() -> Set<PracticeKind> {
        var stats: [PracticeKind: Practice.KindStats] = [:]
        var sizes: [PracticeKind: Int] = [:]
        for kind in PracticeKind.allCases {
            let row = progress.stats(kind: kind)
            stats[kind] = Practice.KindStats(
                practiced: row.practiced, attempts: row.attempts, correct: row.correct)
            sizes[kind] = bankSizeFor(kind)
        }
        // 测试可显式覆盖；宿主里的显式 false 才关闭，未初始化时按默认开启。
        let staged = stagedUnlockOverride
            ?? ImeConfig.string("practice.staged_unlock").map { $0 == "true" } ?? true
        return Practice.unlockedKinds(stats: stats, bankSizes: sizes, staged: staged)
    }

    /// 禁用未解锁题型；若当前题型被锁（例如刚重置），回到第一个可用题型。
    private func applyStagedUnlock() {
        let unlocked = unlockedKinds()
        for (index, candidate) in PracticeKind.allCases.enumerated() {
            let enabled = unlocked.contains(candidate)
            kindControl.setEnabled(enabled, forSegment: index)
            kindControl.setToolTip(enabled ? nil : lockedHint(for: candidate), forSegment: index)
        }
        if !unlocked.contains(kind), let index = PracticeKind.allCases.firstIndex(where: unlocked.contains) {
            kindControl.selectedSegment = index
        }
    }

    private func lockedHint(for kind: PracticeKind) -> String {
        let kinds = PracticeKind.allCases
        guard let index = kinds.firstIndex(of: kind), index > 0 else { return "" }
        let previous = kinds[index - 1]
        let stats = progress.stats(kind: previous)
        let required = Practice.requiredPractice(bankSize: bankSizeFor(previous))
        let rate = stats.attempts > 0 ? stats.correct * 100 / stats.attempts : 0
        return "先完成「\(previous.title)」：\(required) 字、正确率 ≥90%（当前 \(stats.practiced) 字、\(rate)%）"
    }

    private var progress: PracticeProgress {
        if let practiceProgress { return practiceProgress }
        let created = PracticeProgress(url: PracticeProgress.defaultURL())
        practiceProgress = created
        return created
    }

    private var kind: PracticeKind {
        PracticeKind.allCases[max(0, min(PracticeKind.allCases.count - 1, kindControl.selectedSegment))]
    }

    private var weakEnabled: Bool {
        if let override = weakEnabledOverrideForTesting { return override }
        return ImeConfig.bool("practice.collect_weak_chars")
    }
    private var weakStore: WeakChars { practiceWeak ?? WeakChars.shared }
    private var reviewStore: PracticeReviewStore {
        if let practiceReview { return practiceReview }
        let created = PracticeReviewStore(url: PracticeReviewStore.defaultURL())
        practiceReview = created
        return created
    }
    private func reviewNow() -> Int {
        reviewNowOverrideForTesting ?? Int(Date().timeIntervalSince1970)
    }

    private func resetLessonTrialTracking(clearText: Bool = false) {
        if clearText { lessonTrialField.stringValue = "" }
        lessonTrialPaste = false
        lessonTrialUsedPinyin = false
        lessonTrialUsedUnknown = false
        lessonTrialPasteCommandPending = false
        lessonTrialMessage = ""
        lessonTrialObservedText = lessonTrialField.stringValue
    }
    private func syncWeakPreference() {
        session.setWeak(weakEnabled ? weakStore : nil)
    }
    private func currentReviewTarget(_ item: PracticeReviewPlanner.PlanItem) -> (answer: String, capacity: Int)? {
        if item.capability == "phrase" {
            guard (2...4).contains(item.promptID.count),
                  let verified = PhraseTraining.verify(word: item.promptID),
                  verified.code.count == 4 else { return nil }
            return (verified.code.lowercased(), 4)
        }
        guard item.promptID.count == 1, let hint = LearningHints.hint(for: item.promptID) else { return nil }
        switch item.capability {
        case "roots":
            guard let key = KeyRootLayout.load().entries.first(where: {
                $0.value.keyName == item.promptID || $0.value.roots.contains(item.promptID)
            })?.key else { return nil }
            return (String(key).lowercased(), 1)
        case "code1": guard let a = hint.short1 else { return nil }; return (a.lowercased(), 1)
        case "code2": guard let a = hint.short2 else { return nil }; return (a.lowercased(), 2)
        case "code3": guard let a = hint.short3 else { return nil }; return (a.lowercased(), 3)
        case "code":
            guard let a = hint.code, !a.isEmpty else { return nil }
            return (a.lowercased(), max(1, a.count))
        case "recognition":
            guard let rec = hint.recognition?.letter, !rec.isEmpty else { return nil }
            return (rec.lowercased(), 1)
        case "split":
            guard let question = SplitQuestion.make(for: item.promptID, layout: KeyRootLayout.load()) else { return nil }
            return (question.roots.map(\.glyph).joined().lowercased(), max(1, question.roots.count))
        default: return nil
        }
    }
    private func reviewAvailable(_ promptID: String, _ capability: String) -> Bool {
        currentReviewTarget(PracticeReviewPlanner.PlanItem(promptID: promptID, capability: capability, reasons: [])) != nil
    }
    private func updateUnavailableDueCount() {
        let now = reviewNow()
        reviewUnavailableDueCount = reviewStore.rows.values.filter { row in
            row.due <= now && !reviewAvailable(row.promptID, row.capability)
        }.count
    }

    // MARK: 展示

    func show() {
        if window != nil {
            HostFocus.activate()
            bringExistingWindowForward()
            return
        }
        build()
        syncWeakPreference()
        kindControl.selectedSegment = 0
        applyStagedUnlock()
        applyKindVisibility()
        reload()
        // 输入法宿主是 LSBackgroundOnly：普通窗口不一定能成为 key/前台，
        // 先记录打开前的应用，激活宿主后再补一次 orderFrontRegardless（报告 262/344）。
        HostFocus.activate()
        bringExistingWindowForward()
    }

    /// 重新激活已存在的练习窗：保留当前题型、题目与作答状态，不重新初始化。
    private func bringExistingWindowForward() {
        guard let window else { return }
        syncWeakPreference()
        WindowPlacement.place(window)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        restoreFocusForCurrentMode()
    }

    private func restoreFocusForCurrentMode() {
        if lessonMode {
            if !lessonShowingDemo, let step = lessonSession?.currentStep {
                if step.kind == .trial, InHostTextInput.shared.practiceAvailable {
                    window?.makeFirstResponder(lessonTrialField)
                } else {
                    window?.makeFirstResponder(answerView)
                }
            }
        } else if reviewMode {
            if reviewSpecifying || reviewItems.isEmpty {
                window?.makeFirstResponder(reviewCharField)
            } else {
                window?.makeFirstResponder(answerView)
            }
        } else if kind.isTyping {
            window?.makeFirstResponder(answerView)
        }
    }

    private func setEntryButtonsHidden(_ hidden: Bool) {
        startLessonButton.isHidden = hidden
        selfSelectButton.isHidden = hidden
        reviewSuggestionButton.isHidden = hidden
    }

    private func hasDueReviewSuggestion() -> Bool {
        reviewStore.rows.values.contains { row in
            row.due <= reviewNow() && reviewAvailable(row.promptID, row.capability)
        }
    }

    private func updateEntryBar() {
        let visible = !lessonMode && !reviewMode
        startLessonButton.isHidden = !visible
        selfSelectButton.isHidden = !visible
        reviewSuggestionButton.isHidden = !visible || !hasDueReviewSuggestion()
    }

    @objc private func entryStartLessonPressed() {
        if reviewMode { exitReview() }
        enterLesson()
    }

    @objc private func entryReviewSuggestionPressed() {
        if lessonMode { exitLesson() }
        enterReview()
    }

    @objc private func entrySelfSelectPressed() {
        showSelfSelectMenu()
    }

    private func selfSelectMenu() -> NSMenu {
        let menu = NSMenu(title: "自己选练习")
        for title in ["指定一个字", "专项练习", "文章跟打"] {
            let item = NSMenuItem(title: title, action: #selector(selfSelectMenuAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = title
            menu.addItem(item)
        }
        let course = NSMenuItem(title: "课程", action: nil, keyEquivalent: "")
        course.submenu = makeCourseMenu()
        menu.addItem(course)
        return menu
    }

    private func showSelfSelectMenu() {
        let menu = selfSelectMenu()
        menu.popUp(positioning: nil,
                   at: NSPoint(x: 0, y: selfSelectButton.bounds.height + 2),
                   in: selfSelectButton)
    }

    @objc private func selfSelectMenuAction(_ sender: NSMenuItem) {
        guard let title = sender.representedObject as? String else { return }
        _ = performSelfSelect(title)
    }

    @discardableResult
    private func performSelfSelect(_ title: String) -> Bool {
        switch title {
        case "指定一个字":
            if lessonMode { exitLesson() }
            if reviewMode { exitReview() }
            enterReview()
            if reviewMode, !reviewItems.isEmpty, !reviewSpecifying { reviewSpecifyPressed() }
            return reviewMode
        case "专项练习":
            if lessonMode { exitLesson() }
            if reviewMode { exitReview() }
            if kind.isTyping { window?.makeFirstResponder(answerView) }
            return !lessonMode && !reviewMode
        case "文章跟打":
            openPassage()
            return true
        default:
            return false
        }
    }

    @objc private func closeToWriting() {
        window?.performClose(nil)
    }

    /// 关窗即拆（P1-M2 / 报告 330）：练习窗口是单例，`isReleasedWhenClosed = false`，
    /// 关掉只是 orderOut——控件树、图层、字体布局与窗口后备存储会一直留在进程里。
    /// 1.3.3 真机实测：开窗 +16.9 MiB，关窗后一分不收（38.8 → 55.7 → 55.8）。
    /// 需要跨窗口留住的状态只有进度与题目位置，它们在 `PracticeProgress` / `PracticeSession` 里；
    /// 视图片面按需重建即可，与设置、符号面板的做法一致。
    func windowWillClose(_ notification: Notification) {
        InHostTextInput.shared.cancel()
        HostFocus.restorePreviousApplication(afterClosing: notification.object as? NSWindow)
        dismantle()
    }

    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        guard let field = client as? NSTextField, field === lessonTrialField else { return nil }
        if let trialFieldEditor { return trialFieldEditor }
        let editor = TrialFieldEditor(frame: .zero)
        editor.isFieldEditor = true
        editor.onPasteCommand = { [weak self] in self?.lessonTrialPasteCommandPending = true }
        trialFieldEditor = editor
        return editor
    }

    /// 拆掉窗口与视图层级，只保留进度、题库与题型位置。
    private func dismantle() {
        (window as? PracticePanel)?.onKey = nil
        window?.delegate = nil
        window?.toolbar = nil
        scrollView.documentView = nil
        window?.contentView = nil
        content?.subviews.forEach { $0.removeFromSuperview() }
        content = nil
        window = nil
        trialFieldEditor = nil
        answered = false
        retrying = false
        pendingStroke = nil
        pendingStructure = nil
        lastAnswer = nil
        lessonMode = false
        lessonSession = nil
        lessonShowingDemo = false
        lessonDemo = nil
        lessonAwaitingContinue = false
        lessonHoldingStep = nil
        lessonFeedback = ""
        lessonReturnState = nil
        lessonTrialField.stringValue = ""
        lessonTrialField.isHidden = true
        resetLessonTrialTracking()
        lessonPendingReviews = [:]
        lessonReviewConsumed = []
        lessonGroupID = ""
        lessonCourseUnit = nil
        lessonCourseGroupID = nil
        lessonCompletionTargetOverride = "明"
        specialtyPendingReview = nil
        reviewMode = false
        reviewItems = []
        reviewIndex = 0
        reviewSettled = false
        reviewRevealed = false
        reviewAwaitingRetry = false
        reviewRetrySolved = false
        reviewHelpUsed = false
        reviewSpecifying = false
        reviewPending = nil
        reviewSaveFailureActive = false
        reviewUnavailableDueCount = 0
        lastReviewAnnouncedRevision = -1
        lastLessonAnnouncedRevision = -1
        lessonSaveFailureActive = false
        reviewCharField.stringValue = ""
        reviewCharField.isHidden = true
        reviewSpecifyButton.isHidden = true
        reviewCapabilityControl.isHidden = true
        reviewMessage = ""
        restoreSpecialtyControls()
        // 键位图面板是最大的一块（实测约 7 MiB），关窗一并放掉；
        // 「是否显示」与口诀开关是显示偏好，按原样留到下次开窗（面板按需重建）。
        if let panel = keymapPanelStorage {
            keymapMnemonics = panel.showsMnemonics
            panel.removeFromSuperview()
        }
        keymapPanelStorage = nil
        if let guide = handGuideStorage { guide.removeFromSuperview() }
        handGuideStorage = nil
        showsHandGuide = false
        showsKeymap = keymapPreferred
        keymapTemporarilyHidden = false
    }
    private func build() {
        let size = NSSize(width: Self.contentWidth, height: contentHeight())
        let window = PracticePanel(contentRect: NSRect(origin: .zero, size: size),
                                   styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.onKey = { [weak self] event in self?.handleNavigation(event) ?? false }
        window.title = "萤火虫 · 练习"
        window.isReleasedWhenClosed = false
        window.delegate = self
        // 内容放进滚动视图：窗口不超过屏幕可用高度，键位图+口诀展开时改为滚动。
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.documentView = buildContent()
        window.contentView = scrollView
        let toolbar = NSToolbar(identifier: "Lampyris.Practice")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        if #available(macOS 11.0, *) { window.toolbarStyle = .unified }
        self.window = window
    }

    private func buildContent() -> NSView {
        let content = FlippedView(frame: NSRect(origin: .zero,
                                                size: NSSize(width: Self.contentWidth, height: contentHeight())))
        self.content = content

        for (button, action, label) in [
            (startLessonButton, #selector(entryStartLessonPressed), "学打明"),
            (selfSelectButton, #selector(entrySelfSelectPressed), "自己选练习"),
            (reviewSuggestionButton, #selector(entryReviewSuggestionPressed), "再试试上次的字"),
        ] as [(NSButton, Selector, String)] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
            button.font = .systemFont(ofSize: 13, weight: .semibold)
            button.setAccessibilityLabel(label)
            content.addSubview(button)
        }
        startLessonButton.toolTip = "从零开始，先学会打出「明」"
        selfSelectButton.toolTip = "直接指定一个字、选课程、专项或文章跟打"
        reviewSuggestionButton.toolTip = "有到期的复习内容，也可以继续学新字"

        kindControl.target = self
        kindControl.action = #selector(kindChanged)
        content.addSubview(kindControl)

        glyphCaption.alignment = .center
        glyphCaption.font = .systemFont(ofSize: 11, weight: .semibold)
        glyphCaption.textColor = .secondaryLabelColor
        glyphCaption.setAccessibilityLabel("字根字形")
        content.addSubview(glyphCaption)

        questionLabel.font = .systemFont(ofSize: 40, weight: .medium)
        content.addSubview(questionLabel)

        promptLabel.alignment = .center
        promptLabel.font = .systemFont(ofSize: 14, weight: .medium)
        promptLabel.textColor = .labelColor
        content.addSubview(promptLabel)

        // 拆解整体：字根格 + 识别码 + 完整码/简码
        explanation.frame = NSRect(x: 0, y: 0, width: 0, height: PracticeExplanationView.height)
        content.addSubview(explanation)

        card.boxType = .custom
        card.titlePosition = .noTitle
        card.cornerRadius = 16
        // 动态语义色：亮色用极浅黑、暗色用极浅白，两种外观都能看出"分组但不抢戏"。
        card.fillColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor.white.withAlphaComponent(0.06)
                : NSColor.black.withAlphaComponent(0.045)
        }
        card.borderColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor.white.withAlphaComponent(0.10)
                : NSColor.black.withAlphaComponent(0.08)
        }
        card.borderWidth = 1
        content.addSubview(card, positioned: .below, relativeTo: nil)

        answerView.onLetter = { [weak self] letter in self?.flashKeymap(letter) }
        answerView.onComplete = { [weak self] text in
            guard let self else { return }
            if self.reviewMode { self.submitReview(text) }
            else if self.lessonMode { self.submitLesson(text) } else { self.submitCode(text) }
        }
        answerView.onAdvance = { [weak self] in
            guard let self else { return }
            if self.reviewMode { self.advanceReview() }
            else if self.lessonMode { self.advanceLesson() } else { self.nextQuestion() }
        }
        answerView.onBack = { [weak self] in
            guard let self else { return }
            if self.reviewMode { self.exitReview() }
            else if self.lessonMode { self.exitLesson() } else { self.previousQuestion() }
        }
        answerView.onForward = { [weak self] in
            guard let self else { return }
            if self.reviewMode { self.advanceReview() }
            else if self.lessonMode { self.advanceLesson() } else { self.nextQuestion() }
        }
        answerView.onReveal = { [weak self] in
            guard let self else { return }
            if self.reviewMode { self.revealReview() }
            else if self.lessonMode { self.revealLesson() } else { self.revealAnswer() }
        }
        content.addSubview(answerView)

        splitChoiceView.isHidden = true
        splitChoiceView.onSelect = { [weak self] index in self?.selectSplitTile(index) }
        splitChoiceView.onUndo = { [weak self] in self?.undoSplitTile() }
        splitChoiceView.onCheck = { [weak self] in self?.checkSplitResponse() }
        content.addSubview(splitChoiceView)

        phraseChoiceView.isHidden = true
        phraseChoiceView.onSelect = { [weak self] text in self?.selectPhraseCandidate(text) }
        phraseChoiceView.onPrevPage = { [weak self] in self?.pagePhraseCandidate(-1) }
        phraseChoiceView.onNextPage = { [weak self] in self?.pagePhraseCandidate(1) }
        phraseChoiceView.onCancel = { [weak self] in self?.cancelPhraseCandidate() }
        phraseChoiceView.onPerChar = { [weak self] in self?.switchPhraseCandidate(.perChar) }
        phraseChoiceView.onPinyin = { [weak self] in self?.switchPhraseCandidate(.pinyin) }
        phraseChoiceView.onRetry = { [weak self] in self?.retryPhraseCandidate() }
        phraseChoiceView.onConfirm = { [weak self] in self?.confirmPhraseCandidate() }
        content.addSubview(phraseChoiceView)

        lessonTrialField.font = .systemFont(ofSize: 16)
        lessonTrialField.placeholderString = "输入文字，按回车核对"
        lessonTrialField.setAccessibilityLabel("试打输入")
        lessonTrialField.setAccessibilityHelp("先完成中文合成，再按回车核对文字；不读取原文稿")
        lessonTrialField.delegate = self
        lessonTrialField.target = self
        lessonTrialField.action = #selector(submitTrialField)
        lessonTrialField.isHidden = true
        InHostTextInput.shared.attach(lessonTrialField, purpose: .practice)
        content.addSubview(lessonTrialField)

        reviewCharField.font = .systemFont(ofSize: 16)
        reviewCharField.placeholderString = "输入一个想练的汉字"
        reviewCharField.setAccessibilityLabel("指定练习汉字")
        reviewCharField.setAccessibilityHelp("只接受一个随包可练的汉字；未作答不保存")
        reviewCharField.delegate = self
        reviewCharField.target = self
        reviewCharField.action = #selector(reviewCharSubmitted)
        reviewCharField.isHidden = true
        InHostTextInput.shared.attach(reviewCharField, purpose: .practice)
        content.addSubview(reviewCharField)
        reviewSpecifyButton.target = self
        reviewSpecifyButton.action = #selector(reviewSpecifyPressed)
        reviewSpecifyButton.bezelStyle = .rounded
        reviewSpecifyButton.setAccessibilityLabel("指定一个字")
        reviewSpecifyButton.isHidden = true
        content.addSubview(reviewSpecifyButton)
        reviewCapabilityControl.selectedSegment = 0
        reviewCapabilityControl.target = self
        reviewCapabilityControl.action = #selector(reviewCapabilityChanged)
        reviewCapabilityControl.setAccessibilityLabel("指定练习能力")
        reviewCapabilityControl.isHidden = true
        content.addSubview(reviewCapabilityControl)

        strokeTitle.font = .systemFont(ofSize: 11)
        strokeTitle.textColor = .secondaryLabelColor
        content.addSubview(strokeTitle)
        for (index, button) in strokeButtons.enumerated() {
            button.target = self
            button.action = #selector(pickStroke(_:))
            button.tag = index
            button.bezelStyle = .rounded
            button.setButtonType(.pushOnPushOff)
            content.addSubview(button)
        }
        structureTitle.font = .systemFont(ofSize: 11)
        structureTitle.textColor = .secondaryLabelColor
        content.addSubview(structureTitle)
        for (index, button) in structureButtons.enumerated() {
            button.target = self
            button.action = #selector(pickStructure(_:))
            button.tag = index
            button.bezelStyle = .rounded
            button.setButtonType(.pushOnPushOff)
            content.addSubview(button)
        }

        feedbackLabel.alignment = .center
        feedbackLabel.font = .systemFont(ofSize: 12.5, weight: .semibold)
        content.addSubview(feedbackLabel)

        unlockLabel.alignment = .center
        unlockLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        unlockLabel.textColor = .systemGreen
        unlockLabel.isHidden = true
        content.addSubview(unlockLabel)

        for (button, action, label) in [
            (backButton, #selector(previousQuestion), "上一题（←）"),
            (revealButton, #selector(revealAnswer), "看答案（⌘↩）"),
            (forwardButton, #selector(nextQuestion), "下一题（已作答后空格或 →）"),
        ] as [(NSButton, Selector, String)] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
            button.controlSize = .regular
            button.font = .systemFont(ofSize: 12)
            button.toolTip = label
            button.setAccessibilityLabel(label)
            content.addSubview(button)
        }
        revealButton.bezelColor = .controlBackgroundColor
        revealButton.keyEquivalent = "\r"
        revealButton.keyEquivalentModifierMask = [.command]

        progressLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        progressLabel.textColor = .labelColor
        content.addSubview(progressLabel)
        goalLabel.font = .systemFont(ofSize: 12)
        goalLabel.alignment = .right
        goalLabel.textColor = .secondaryLabelColor
        content.addSubview(goalLabel)

        progressBar.style = .bar
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 1
        progressBar.controlSize = .small
        progressBar.setAccessibilityLabel("练习进度")
        progressBar.setAccessibilityHelp("已练字数占题库的比例")
        content.addSubview(progressBar)

        // 键位图面板（含方案名与口诀开关）自包含，**第一次点「键位图」时才构造**（P1-M2）；
        // 上一轮关窗时用户正开着键位图，则按原样重建（开关是显示偏好，不因关窗被重置）。
        if showsHandGuide { _ = handGuide }
        if showsKeymap { _ = keymapPanel } else if keymapPanelBuilt { content.addSubview(keymapPanel) }
        relayout()
        return content
    }

    /// 纵向排布：从顶部按当前题型与口诀开关逐段落下，窗口高度随之自适应。
    private func relayout() {
        guard content != nil else { return }
        if lessonMode || reviewMode {
            relayoutLesson()
            return
        }
        let width = Self.contentWidth
        let margin = Self.margin
        let inner = width - margin * 2
        var y = Gap.top
        updateEntryBar()
        startLessonButton.frame = NSRect(x: margin, y: y, width: 112, height: Gap.entryHeight)
        selfSelectButton.frame = NSRect(x: margin + 120, y: y, width: 132, height: Gap.entryHeight)
        reviewSuggestionButton.frame = NSRect(x: margin + 260, y: y, width: 164, height: Gap.entryHeight)
        y += Gap.entryHeight + Gap.afterEntry

        kindControl.frame = NSRect(x: margin, y: y, width: inner, height: Gap.kindHeight)
        y += Gap.kindHeight + Gap.afterKind

        let cardStart = y
        y += Gap.cardPadding
        glyphCaption.frame = NSRect(x: margin, y: y, width: inner, height: Gap.captionHeight)
        y += Gap.captionHeight + Gap.afterCaption

        questionLabel.frame = NSRect(x: margin, y: y, width: inner, height: questionHeight)
        y += questionHeight + Gap.afterQuestion

        // 卡片：提示语 → 作答 → 讲解 → 开关，全都在同一张分组卡片里（识别码题型同构）。
        promptLabel.frame = NSRect(x: margin + Gap.cardPadding, y: y,
                                   width: inner - Gap.cardPadding * 2, height: Gap.promptHeight)
        y += Gap.promptHeight + Gap.afterPrompt
        // 识别码题：字根是判断依据，必须排在"末笔 / 结构"选择之前；打码题则先作答再看讲解。
        if kind == .recognition {
            explanation.frame = NSRect(x: margin, y: y, width: inner, height: PracticeExplanationView.height)
            y += PracticeExplanationView.height + Gap.afterExplanation
        }

        answerView.frame = NSRect(x: margin, y: y, width: inner, height: Gap.codeAnswerHeight)
        // 末笔 / 结构两行在卡片内**水平居中**：标题 + 按钮作为一个整体算宽度再定起点。
        let titleWidth: CGFloat = 46
        let titleGap: CGFloat = 10
        let strokeButtonWidth: CGFloat = 66
        let strokeButtonGap: CGFloat = 8
        let strokeRowWidth = titleWidth + titleGap
            + CGFloat(strokeButtons.count) * strokeButtonWidth
            + CGFloat(max(0, strokeButtons.count - 1)) * strokeButtonGap
        var strokeX = margin + max(0, (inner - strokeRowWidth) / 2)
        strokeTitle.frame = NSRect(x: strokeX, y: y + 5, width: titleWidth, height: 18)
        strokeX += titleWidth + titleGap
        for button in strokeButtons {
            button.frame = NSRect(x: strokeX, y: y, width: strokeButtonWidth, height: 28)
            strokeX += strokeButtonWidth + strokeButtonGap
        }

        let structureY = y + 32
        let structureButtonWidth: CGFloat = 108
        let structureButtonGap: CGFloat = 8
        let structureRowWidth = titleWidth + titleGap
            + CGFloat(structureButtons.count) * structureButtonWidth
            + CGFloat(max(0, structureButtons.count - 1)) * structureButtonGap
        var structureX = margin + max(0, (inner - structureRowWidth) / 2)
        structureTitle.frame = NSRect(x: structureX, y: structureY + 5, width: titleWidth, height: 18)
        structureX += titleWidth + titleGap
        for button in structureButtons {
            button.frame = NSRect(x: structureX, y: structureY, width: structureButtonWidth, height: 28)
            structureX += structureButtonWidth + structureButtonGap
        }
        y += (kind.isTyping ? Gap.codeAnswerHeight : Gap.recognitionAnswerHeight) + Gap.afterAnswer

        if kind != .recognition {
            explanation.frame = NSRect(x: margin, y: y, width: inner, height: PracticeExplanationView.height)
            y += PracticeExplanationView.height + Gap.afterExplanation
        }

        let cardHeight = y + Gap.cardPadding - cardStart
        card.frame = NSRect(x: margin - 2, y: cardStart, width: inner + 4, height: cardHeight)
        y = cardStart + cardHeight + Gap.afterExplanation

        feedbackLabel.frame = NSRect(x: margin, y: y, width: inner, height: Gap.feedbackHeight)
        y += Gap.feedbackHeight + Gap.afterFeedback

        unlockLabel.isHidden = unlockLabel.stringValue.isEmpty
        unlockLabel.frame = NSRect(x: margin, y: y, width: inner, height: Gap.unlockHeight)
        y += Gap.unlockHeight + Gap.afterUnlock

        // 导航行：← 上一题（左）｜ 看答案 · 下一题 →（右）。
        let navWidth: CGFloat = 96
        let revealWidth: CGFloat = 84
        backButton.frame = NSRect(x: margin, y: y, width: navWidth, height: Gap.navHeight)
        forwardButton.frame = NSRect(x: margin + inner - navWidth, y: y, width: navWidth, height: Gap.navHeight)
        revealButton.frame = NSRect(x: margin + inner - navWidth - 8 - revealWidth, y: y,
                                    width: revealWidth, height: Gap.navHeight)
        if reviewMode {
            let showSpecify = reviewItems.isEmpty || reviewSpecifying
            if showSpecify {
                reviewCapabilityControl.frame = NSRect(x: margin + navWidth + 12, y: y + 2,
                                                       width: max(120, inner - navWidth * 2 - 160),
                                                       height: Gap.navHeight - 4)
                reviewSpecifyButton.frame = NSRect(x: margin + inner - 132, y: y,
                                                   width: 132, height: Gap.navHeight)
            } else {
                reviewCapabilityControl.frame = .zero
                reviewSpecifyButton.frame = NSRect(x: margin + navWidth + 12, y: y,
                                                   width: 120, height: Gap.navHeight)
            }
            reviewSpecifyButton.isHidden = false
        }
        y += Gap.navHeight + Gap.afterNav

        goalLabel.frame = NSRect(x: margin + inner / 2, y: y, width: inner / 2, height: Gap.progressHeight)
        progressLabel.frame = NSRect(x: margin, y: y, width: inner / 2, height: Gap.progressHeight)
        progressBar.frame = NSRect(x: margin, y: y + Gap.progressHeight + Gap.afterProgressLabel,
                                   width: inner, height: Gap.progressBarHeight)
        y += Gap.progressHeight + Gap.afterProgressLabel + Gap.progressBarHeight + Gap.afterProgress

        if handGuideBuilt { handGuide.isHidden = !showsHandGuide }
        if showsHandGuide, handGuideBuilt {
            handGuide.frame = NSRect(x: margin, y: y, width: inner, height: Gap.handGuideHeight)
            y += Gap.handGuideHeight + Gap.afterHandGuide
        }
        if keymapPanelBuilt { keymapPanel.isHidden = !showsKeymap }
        if showsKeymap, keymapPanelBuilt {
            let panelHeight = keymapPanel.height(forWidth: inner)
            keymapPanel.frame = NSRect(x: margin, y: y, width: inner, height: panelHeight)
        }
        resizeWindowToFit()
    }

    private func resizeWindowToFit() {
        let height = contentHeight()
        content?.frame = NSRect(origin: .zero, size: NSSize(width: Self.contentWidth, height: height))
        guard let window else { return }
        // 窗口高度不超过屏幕可用区域；超出部分交给滚动，避免"顶满屏幕"。
        let available = (window.screen ?? NSScreen.main)?.visibleFrame.height ?? 900
        let limit = max(360, available - 80)
        let windowHeight = min(height, limit)
        if abs(window.contentLayoutRect.height - windowHeight) > 0.5 {
            var frame = window.frame
            let titleBar = frame.height - window.contentLayoutRect.height
            frame.origin.y += frame.height - (windowHeight + titleBar)
            frame.size.height = windowHeight + titleBar
            window.setFrame(frame, display: true, animate: false)
        }
        scrollView.frame = NSRect(origin: .zero, size: NSSize(width: Self.contentWidth, height: windowHeight))
    }

    private func showExplanation(_ question: PracticeQuestion, revealsAnswer: Bool) {
        // 本题目要求的那一项排在最前，完整码与两个简码随后——一块讲完，不再另起一行重复。
        let target: String? = {
            switch kind {
            case .roots: return "键位 \(question.code.uppercased())"
            case .phrase: return "词组码 \(question.code.uppercased())"
            case .code1: return question.short1.map { "一级 \($0.uppercased())" }
            case .code2: return question.short2.map { "二级 \($0.uppercased())" }
            case .code3: return question.short3.map { "三级 \($0.uppercased())" }
            default: return "完整码 \(question.code.uppercased())"
            }
        }()
        // 字根题的「码」只是所在键、词组题的码是词组码，都不是单字的完整码，不能当「完整码」展示（否则教错）。
        explanation.show(char: question.char, roots: question.roots,
                         recognition: question.recognition, code: kind == .roots || kind == .phrase ? "" : question.code,
                         short1: question.short1, short2: question.short2, short3: question.short3,
                         target: target, revealsAnswer: revealsAnswer)
    }

    private func applyKindVisibility() {
        guard !lessonMode, !reviewMode else { return }
        splitChoiceView.isHidden = true
        phraseChoiceView.isHidden = true
        let isTyping = kind.isTyping
        answerView.isHidden = !isTyping
        explanation.isHidden = !(kind == .recognition || answered)
        strokeTitle.isHidden = isTyping
        structureTitle.isHidden = isTyping
        for button in strokeButtons + structureButtons { button.isHidden = isTyping }
    }

    // MARK: 交互

    @objc private func kindChanged() {
        applyStagedUnlock()
        applyKindVisibility()
        relayout()
        reload()
    }

    private func reload() {
        syncWeakPreference()
        session.switchKind(kind)
        showCurrent()
    }



    @objc private func toggleKeymap(_ sender: Any?) {
        setKeymapVisible(!showsKeymap, marksHelp: true, updatesPreference: !lessonMode && !reviewMode)
    }

    private func setKeymapVisible(_ visible: Bool, marksHelp: Bool, updatesPreference: Bool) {
        showsKeymap = visible
        keymapTemporarilyHidden = false
        if updatesPreference { keymapPreferred = visible }
        if showsKeymap {
            _ = keymapPanel
            if marksHelp { markQuizHelpIfNeeded() }
        }
        if let question = current { promptLabel.stringValue = promptText(for: question) }
        relayout()
    }

    @objc private func toggleHandGuide(_ sender: Any?) {
        setHandGuideVisible(!showsHandGuide, marksHelp: true)
    }

    private func setHandGuideVisible(_ visible: Bool, marksHelp: Bool) {
        showsHandGuide = visible
        if visible {
            _ = handGuide
            if marksHelp { markQuizHelpIfNeeded() }
        }
        relayout()
    }

    private func restoreKeymapPreference() {
        showsKeymap = keymapPreferred
        keymapTemporarilyHidden = false
        if keymapPanelBuilt { keymapPanel.isHidden = !showsKeymap }
    }

    private func markQuizHelpIfNeeded() {
        if lessonMode {
            guard let session = lessonSession, let step = session.currentStep,
                  !lessonShowingDemo, step.role == .quiz else { return }
            _ = session.requestHint()
        } else if reviewMode {
            guard reviewIndex < reviewItems.count, !reviewSettled,
                  !(reviewAwaitingRetry && !reviewRetrySolved) else { return }
            reviewHelpUsed = true
        } else if kind.isTyping, session.currentEntry == nil, !answered {
            specialtyHelpUsed = true
        }
    }

    /// 打字时闪一下对应键位：面板没建/没显示就什么都不做（别为了闪烁把 4 MiB 建出来）。
    private func flashKeymap(_ letter: Character) {
        guard showsKeymap, keymapPanelBuilt else { return }
        keymapPanel.map.flash(letter)
    }

    /// 换题时清掉键位图上的闪烁与答案高亮。
    private func resetKeymapHighlight() {
        guard keymapPanelBuilt else { return }
        keymapPanel.map.clearFlash()
        keymapPanel.map.markAnswer("")
    }

    @objc private func nextQuestion() {
        if reviewMode { advanceReview(); return }
        if !specialtySettled, current != nil {
            recordSpecialtyReview(outcome: "skip")
        }
        session.next()
        showCurrent()
    }

    /// 回上一题：回看历史，不重复计分（ADR-362）。
    @objc private func previousQuestion() {
        guard session.back() else { return }
        showCurrent()
    }

    /// 窗口级键盘导航兑底：识别码题型答完后焦点不在作答框，← / → / 空格 落到这里（ADR-371）。
    private func handleNavigation(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 123:
            guard session.canGoBack else { return false }
            previousQuestion()
            return true
        case 124:
            // → 始终是下一题/跳过（答错后不想重试也用它）。
            nextQuestion()
            return true
        case 49:
            // ADR-371：空格=确认进位（输入法用空格上屏）；回车在练习里不再进位。
            guard session.currentEntry != nil, !retrying else { return false }
            nextQuestion()
            return true
        default:
            return false
        }
    }

    /// 统计：题库字数、已练字数、次数、正确率、练习进度（沿用当前题型）。
    private func updateStats() {
        let bankSize = max(1, session.bank.count)
        let stats = progress.stats(kind: kind)
        let rate = stats.attempts > 0 ? stats.correct * 100 / stats.attempts : 0
        let percent = Int((Double(stats.practiced) / Double(bankSize) * 100).rounded())
        let accuracy = stats.attempts == 0 ? "—" : "\(rate)%"
        let required = Practice.requiredPractice(bankSize: bankSizeFor(kind))
        let remaining = max(0, required - stats.practiced)
        let target = remaining > 0 ? "还需练 \(remaining) 题    ·    正确率需 ≥90%"
            : (isMasteredNow(kind) ? "本级已达标" : "正确率需 ≥90%")
        progressLabel.stringValue = "已练 \(stats.practiced) / \(bankSize)    ·    正确率 \(accuracy)"
        goalLabel.stringValue = target
        progressLabel.toolTip = "作答 \(stats.attempts) 次 · 题库进度 \(percent)% · 达标需练 \(required) 道不同的题"
        progressLabel.setAccessibilityHelp(progressLabel.toolTip)
        progressBar.doubleValue = Double(stats.practiced) / Double(bankSize)
        progressBar.setAccessibilityValue("\(percent)%")
        // ADR-373：本级达标（进度满 + 正确率 ≥90%）时常驻一行庆祝，不再只在"刚解锁"那一瞬间闪现。
        unlockLabel.stringValue = masteryBanner()
        relayout()
    }

    /// 当前题型是否达标（ADR-344/350 口径：练过的不同字数达到要求且正确率 ≥90%）。
    private func isMasteredNow(_ kind: PracticeKind) -> Bool {
        let stats = progress.stats(kind: kind)
        return Practice.isMastered(.init(practiced: stats.practiced, attempts: stats.attempts,
                                         correct: stats.correct),
                                   bankSize: bankSizeFor(kind))
    }

    /// 达标横幅文案；未达标返回空串。达标后如果下一阶段这次才解锁，一并写出来。
    private func masteryBanner() -> String {
        guard isMasteredNow(kind) else { return "" }
        let stats = progress.stats(kind: kind)
        let rate = stats.attempts > 0 ? stats.correct * 100 / stats.attempts : 0
        var text = "🎉 已达「\(kind.title)」目标：已练 \(stats.practiced) 字 · 正确率 \(rate)%"
        let kinds = PracticeKind.allCases
        if let index = kinds.firstIndex(of: kind), index + 1 < kinds.count {
            let next = kinds[index + 1]
            if unlockedKinds().contains(next) { text += " · 已解锁「\(next.title)」" }
        }
        return text
    }

    private func showCurrent() {
        answered = false
        retrying = false
        specialtySettled = false
        specialtyHelpUsed = false
        answerView.isAnswered = false
        answerView.clear()
        resetKeymapHighlight()
        pendingStroke = nil
        pendingStructure = nil
        lastAnswer = nil
        feedbackLabel.stringValue = ""
        unlockLabel.stringValue = ""
        strokeTitle.stringValue = "末笔"
        structureTitle.stringValue = "结构"
        for button in strokeButtons + structureButtons { button.state = .off }
        guard let question = current else {
            questionLabel.text = "题库为空"
            promptLabel.stringValue = kind == .roots
                ? "缺少键位字根表，无法出字根题"
                : "当前没有可出题的完整条目（需要 quality=full）"
            goalLabel.stringValue = ""
            progressLabel.stringValue = session.summary
            glyphCaption.stringValue = ""
            glyphCaption.isHidden = true
            updateNavigation()
            relayout()
            return
        }
        answerView.setActive(true)
        answerView.capacity = capacity(for: question)
        questionLabel.text = question.char
        applyQuestionChrome()
        promptLabel.stringValue = promptText(for: question)
        if kind == .recognition {
            showExplanation(question, revealsAnswer: false)
            explanation.isHidden = false
        } else {
            explanation.showPlaceholder("打满自动判分     ·     答对按空格继续     ·     ⌘↩ 看答案")
            explanation.isHidden = false
        }
        updateStats()
        // 回看已有记录：直接呈现当时的答案与对错，并把格子填回去。
        if let entry = session.currentEntry { present(entry) }
        updateNavigation()
        relayout()
        if kind.isTyping, session.currentEntry == nil { window?.makeFirstResponder(answerView) }
    }

    /// 题干行高：宋体 44pt 的行距约 62pt，按系统字体 40pt 的 48pt 放会截掉字形（ADR-369）。
    private var questionHeight: CGFloat { Gap.questionHeight }

    /// 题干外观（ADR-369）：字根题的题干就是一个字形（例如「口」），40pt 渲染时和系统占位方框长得一样。
    /// 加一行「字根」标注并换用宋体，笔画粗细与衬线让它是「字」而不是「框」。
    private func applyQuestionChrome() {
        let isRoots = kind == .roots
        glyphCaption.stringValue = isRoots ? RootNotes.caption(for: current?.char ?? "") : ""
        glyphCaption.isHidden = !isRoots
        questionLabel.font = isRoots
            ? (NSFont(name: "Songti SC", size: 44) ?? .systemFont(ofSize: 40, weight: .medium))
            : .systemFont(ofSize: 40, weight: .medium)
    }

    private func capacity(for question: PracticeQuestion) -> Int {
        switch kind {
        case .roots, .code1: return 1
        case .code2: return 2
        case .code3: return 3
        case .code: return min(4, max(3, question.code.count))
        case .phrase, .recognition: return 4
        }
    }

    /// 已作答（刚答完或回看）：展示答案与对错，不写进度。
    /// `retry == true` 时（答错，ADR-366）不揭晓答案，只抖动输入框并清空，让用户重答。
    private func present(_ entry: PracticeSession.Entry, retry: Bool = false) {
        answered = !retry
        retrying = retry
        answerView.isAnswered = !retry
        answerView.setActive(retry)
        if keymapPanelBuilt { keymapPanel.map.clearFlash() }
        if kind.isTyping {
            if retry {
                answerView.clear()
            } else {
                answerView.showAnswer(entry.answer)
            }
        } else {
            if retry {
                pendingStroke = nil
                pendingStructure = nil
            } else {
                let parts = entry.answer.split(separator: "+").map(String.init)
                if parts.count == 2 {
                    pendingStroke = parts[0]
                    pendingStructure = parts[1]
                }
            }
            updateSelectionTitle()
        }
        if retry {
            explanation.showPlaceholder(kind == .recognition
                ? "重新选一次末笔和结构"
                : "再按一次试试，答对后查看拆解")
            explanation.isHidden = false
            if keymapPanelBuilt { keymapPanel.map.markAnswer("") }
        } else {
            showExplanation(entry.question, revealsAnswer: true)
            explanation.isHidden = false
            // 高亮的是本题要求的答案：一级/二级简码就高亮简码的键位，完整码才高亮全码。
            if let expected = kind.answer(for: entry.question), keymapPanelBuilt {
                keymapPanel.map.markAnswer(expected)
            }
        }
        let headline = entry.result.correct ? "✓ 正确" : (retry ? "✗ 再试一次" : "✗ 再想想")
        let typed = kind.isTyping && !entry.answer.isEmpty ? " · 你答 \(entry.answer.uppercased())" : ""
        feedbackLabel.stringValue = headline + typed
            + (entry.result.explanation.isEmpty ? "" : " · " + entry.result.explanation)
        feedbackLabel.textColor = .labelColor
        updateStats()
        // ADR-366：达标后下一题型 tab 立即亮起（不必切题型/重开窗口）。
        applyStagedUnlock()
        updateNavigation()
        if retry {
            Shake.animate(kind.isTyping ? answerView : card)
            if kind.isTyping { window?.makeFirstResponder(answerView) }
        } else if kind == .recognition {
            // 识别码没有作答框可持焦点：交给窗口，← / → / 空格 才能继续导航。
            window?.makeFirstResponder(nil)
        }
    }

    private func updateNavigation() {
        backButton.isEnabled = session.canGoBack
        forwardButton.isEnabled = current != nil
        revealButton.isEnabled = kind.isTyping && current != nil && session.currentEntry == nil && !retrying
        forwardButton.toolTip = session.isReviewing ? "下一题（→，回到更新的题）" : "下一题（已作答后空格或 →）"
    }

    @objc private func submitCode(_ text: String) {
        guard session.currentEntry == nil else { return }
        let masteredBefore = isMasteredNow(kind)
        guard let result = session.submitCode(text) else { return }
        recordSpecialtyReview(outcome: result.correct ? (specialtyHelpUsed ? "help" : "solo") : "wrong")
        finish(masteredBefore: masteredBefore)
    }

    private func recordSpecialtyReview(outcome: String) {
        guard !specialtySettled, let question = current else { return }
        let capability = kind.rawValue
        guard ReviewCapability.all.contains(capability) else { return }
        let slot = "\(question.char)\t\(capability)"
        let pending: PendingReviewWrite
        if let existingPending = specialtyPendingReview, existingPending.slot == slot {
            pending = existingPending
        } else {
            let existing = reviewStore.row(promptID: question.char, capability: capability)
            let row = PracticeReviewPlanner.settle(
                existing: existing, promptID: question.char, capability: capability,
                outcome: outcome, now: reviewNow())
            pending = PendingReviewWrite(slot: slot, promptID: question.char,
                                         capability: capability, outcome: outcome, row: row)
            specialtyPendingReview = pending
        }
        do {
            try reviewStore.record(pending.row)
            specialtySettled = true
            specialtyPendingReview = nil
        } catch {
            specialtySettled = false
            feedbackLabel.stringValue = "这次进度未保存；请检查练习数据目录后重试。"
            feedbackLabel.textColor = .systemOrange
        }
    }

    @objc private func pickStroke(_ sender: NSButton) {
        pendingStroke = Practice.strokes[sender.tag]
        updateSelectionTitle()
        if lessonMode || reviewMode { evaluateRecognitionResponse() } else { evaluateRecognition() }
    }

    @objc private func pickStructure(_ sender: NSButton) {
        pendingStructure = Practice.structures[sender.tag]
        updateSelectionTitle()
        if lessonMode || reviewMode { evaluateRecognitionResponse() } else { evaluateRecognition() }
    }

    /// 选中态用按钮自身的高亮表示；左侧标题保持"末笔"/"结构"，避免被值挤到显示不全。
    private func updateSelectionTitle() {
        for (index, button) in strokeButtons.enumerated() {
            button.state = Practice.strokes[index] == pendingStroke ? .on : .off
        }
        for (index, button) in structureButtons.enumerated() {
            button.state = Practice.structures[index] == pendingStructure ? .on : .off
        }
    }

    private func evaluateRecognition() {
        guard let stroke = pendingStroke, let structure = pendingStructure else {
            feedbackLabel.stringValue = "选一个末笔和一个结构"
            feedbackLabel.textColor = .secondaryLabelColor
            return
        }
        guard session.currentEntry == nil else { return }
        let masteredBefore = isMasteredNow(kind)
        guard session.submitRecognition(stroke: stroke, structure: structure) != nil else { return }
        finish(masteredBefore: masteredBefore)
    }

    private func finish(masteredBefore: Bool? = nil) {
        guard let entry = session.currentEntry else { return }
        if entry.result.correct {
            present(entry)
            // 只有"本轮刚达标"才把庆祝一并播报，避免每题重复念同一句（ADR-373）。
            let justMastered = (masteredBefore == false) && !unlockLabel.stringValue.isEmpty
            announce(justMastered
                ? feedbackLabel.stringValue + "。 " + unlockLabel.stringValue
                : feedbackLabel.stringValue)
            return
        }
        // 答错：清掉"已作答"指针进入重试态（历史与进度保留），抖动输入框并播报。
        if session.retry() {
            present(entry, retry: true)
            announce("答错了，请再试一次")
            return
        }
        present(entry)
        announce(feedbackLabel.stringValue)
    }

    private func announce(_ text: String) {
        guard !text.isEmpty else { return }
        if let receiver = announcementReceiverForTesting {
            receiver(text)
            return
        }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text,
                                         .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    private func bumpLessonAnnouncement() { lessonAnnounceRevision += 1 }
    private func bumpReviewAnnouncement() { reviewAnnounceRevision += 1 }

    private func commitLessonRenderAnnouncement(_ text: String) {
        guard lessonMode, lessonAnnounceRevision != lastLessonAnnouncedRevision else { return }
        lastLessonAnnouncedRevision = lessonAnnounceRevision
        announce(text)
        focusLessonCurrentControl()
    }

    private func commitReviewRenderAnnouncement(_ text: String) {
        guard reviewMode, reviewAnnounceRevision != lastReviewAnnouncedRevision else { return }
        lastReviewAnnouncedRevision = reviewAnnounceRevision
        announce(text)
        focusReviewCurrentControl()
    }

    private func focusLessonCurrentControl() {
        guard lessonMode else { return }
        if lessonShowingDemo || lessonAwaitingContinue || lessonSaveFailureActive {
            window?.makeFirstResponder(forwardButton)
            return
        }
        if let session = lessonSession, session.currentStep == nil {
            window?.makeFirstResponder(forwardButton)
            return
        }
        if let step = lessonSession?.currentStep {
            switch lessonResponseKind(step) {
            case .trial:
                if InHostTextInput.shared.practiceAvailable {
                    window?.makeFirstResponder(lessonTrialField)
                }
            case .split:
                window?.makeFirstResponder(splitChoiceView)
            case .recognition:
                if let first = strokeButtons.first { window?.makeFirstResponder(first) }
            case .phraseChoice:
                window?.makeFirstResponder(phraseChoiceView)
            case .text:
                window?.makeFirstResponder(answerView)
            case .hidden:
                break
            }
        }
    }

    private func focusReviewCurrentControl() {
        guard reviewMode else { return }
        if reviewItems.isEmpty || reviewSpecifying {
            window?.makeFirstResponder(reviewCharField)
            return
        }
        if reviewIndex >= reviewItems.count || reviewSaveFailureActive || reviewPending != nil
            || (reviewSettled && !(reviewAwaitingRetry && !reviewRetrySolved)) {
            window?.makeFirstResponder(forwardButton)
            return
        }
        if reviewItems[reviewIndex].capability == "split" {
            window?.makeFirstResponder(splitChoiceView)
            return
        }
        if reviewItems[reviewIndex].capability == "recognition",
           let first = strokeButtons.first {
            window?.makeFirstResponder(first)
            return
        }
        window?.makeFirstResponder(answerView)
    }

    private func lessonResponseKind(_ step: FirstLessonSession.Step) -> ResponseKind {
        if step.kind == .trial || step.role == .trial { return .trial }
        switch step.capability {
        case "split": return .split
        case "recognition": return .recognition
        case "phrase" where step.id.contains("l6-same-code"):
            return .phraseChoice
        default: return .text
        }
    }

    private func currentResponseKind() -> ResponseKind {
        if lessonMode {
            if lessonShowingDemo { return .hidden }
            if lessonAwaitingContinue, let step = lessonHoldingStep {
                return lessonResponseKind(step)
            }
            if let step = lessonSession?.currentStep {
                return lessonResponseKind(step)
            }
            return .hidden
        }
        if reviewMode {
            if reviewSpecifying || reviewItems.isEmpty || reviewIndex >= reviewItems.count {
                return .text
            }
            switch reviewItems[reviewIndex].capability {
            case "split": return .split
            case "recognition": return .recognition
            default: return .text
            }
        }
        return .text
    }

    private func responseAreaHeight() -> CGFloat {
        switch currentResponseKind() {
        case .split: return SplitChoiceView.height
        case .recognition: return Gap.recognitionAnswerHeight
        case .phraseChoice: return PhraseChoiceView.height
        default: return Gap.codeAnswerHeight
        }
    }

    private func setResponseVisibility(_ kind: ResponseKind) {
        answerView.isHidden = kind != .text
        splitChoiceView.isHidden = kind != .split
        phraseChoiceView.isHidden = kind != .phraseChoice
        let recognition = kind == .recognition
        strokeTitle.isHidden = !recognition
        structureTitle.isHidden = !recognition
        for button in strokeButtons + structureButtons { button.isHidden = !recognition }
    }

    private func ensureLessonSplitResponse(for step: FirstLessonSession.Step) -> Bool {
        let key = "lesson:" + step.id
        if splitContextKey == key, splitQuestion != nil, splitSession != nil { return true }
        guard let question = SplitQuestion.make(for: step.target, layout: KeyRootLayout.load()) else {
            splitQuestion = nil
            splitSession = nil
            splitContextKey = nil
            splitChoiceView.configure(tiles: [], labels: [], rootCount: 0,
                                      selected: [], enabled: false)
            return false
        }
        splitQuestion = question
        splitSession = SplitPracticeSession(question: question, deferEvaluation: true)
        splitContextKey = key
        return true
    }

    private func splitLabels(_ question: SplitQuestion) -> [String] {
        question.tiles.enumerated().map { index, glyph in
            let note = RootNotes.note(for: glyph).map { "（\($0)）" } ?? ""
            return "字根 \(glyph)\(note)，第 \(index + 1) 项"
        }
    }

    private func updateLessonSplitView(for step: FirstLessonSession.Step, enabled: Bool,
                                       revealedAnswer: String? = nil) {
        guard let question = splitQuestion, let session = splitSession else { return }
        splitChoiceView.configure(tiles: question.tiles, labels: splitLabels(question),
                                  rootCount: question.roots.count,
                                  selected: session.selectedIndices,
                                  enabled: enabled, revealedAnswer: revealedAnswer)
    }

    private func ensureReviewSplitResponse(for item: PracticeReviewPlanner.PlanItem) -> Bool {
        let key = "review:\(item.promptID)\t\(item.capability)"
        if splitContextKey == key, splitQuestion != nil, splitSession != nil { return true }
        guard let question = SplitQuestion.make(for: item.promptID, layout: KeyRootLayout.load()) else {
            splitQuestion = nil
            splitSession = nil
            splitContextKey = nil
            splitChoiceView.configure(tiles: [], labels: [], rootCount: 0,
                                      selected: [], enabled: false)
            return false
        }
        splitQuestion = question
        splitSession = SplitPracticeSession(question: question, deferEvaluation: true)
        splitContextKey = key
        return true
    }

    private func updateReviewSplitView(enabled: Bool, revealedAnswer: String? = nil) {
        guard let question = splitQuestion, let session = splitSession else { return }
        splitChoiceView.configure(tiles: question.tiles, labels: splitLabels(question),
                                  rootCount: question.roots.count,
                                  selected: session.selectedIndices,
                                  enabled: enabled, revealedAnswer: revealedAnswer)
    }

    private func reviewCanRespond() -> Bool {
        guard reviewMode, !reviewSpecifying, reviewIndex < reviewItems.count else { return false }
        return !reviewSettled || (reviewAwaitingRetry && !reviewRetrySolved)
    }

    private func phraseCandidates(for step: FirstLessonSession.Step) -> [PhraseTarget] {
        var out: [PhraseTarget] = []
        if let groupID = lessonCourseGroupID, let group = LessonCourse.load()?.group(id: groupID) {
            for row in group.rows {
                guard let code = PhraseTraining.coreWordCode(row.ref) else { continue }
                out.append(PhraseTarget(text: row.ref, code: code))
            }
        }
        if !out.contains(where: { $0.text == step.target }),
           let code = PhraseTraining.coreWordCode(step.target) {
            out.append(PhraseTarget(text: step.target, code: code))
        }
        return out
    }

    private func ensurePhraseChoice(for step: FirstLessonSession.Step) {
        let key = "lesson:" + step.id
        if phraseContextKey == key, phraseSession != nil { return }
        phraseSession = PhrasePracticeSession(candidates: phraseCandidates(for: step), pageSize: 1)
        phraseContextKey = key
        phraseUsedHelp = false
    }

    private func updatePhraseChoiceView(enabled: Bool) {
        guard let session = phraseSession else { return }
        phraseChoiceView.configure(texts: session.visibleTexts,
                                   selected: session.selected?.text,
                                   page: session.pageIndex, pages: session.pageCount,
                                   route: session.route.rawValue, enabled: enabled)
    }

    private func selectPhraseCandidate(_ text: String) {
        guard let session = phraseSession else { return }
        _ = session.select(byVisibleText: text)
        lessonFeedback = session.feedback
        updatePhraseChoiceView(enabled: true)
        bumpLessonAnnouncement()
        renderLesson()
    }

    private func pagePhraseCandidate(_ delta: Int) {
        guard let session = phraseSession else { return }
        if delta < 0 { session.previousPage() } else { session.nextPage() }
        updatePhraseChoiceView(enabled: true)
        lessonFeedback = "当前页：" + session.visibleTexts.joined(separator: "、")
        renderLesson()
    }

    private func cancelPhraseCandidate() {
        guard let session = phraseSession else { return }
        session.cancel()
        lessonFeedback = session.feedback
        updatePhraseChoiceView(enabled: true)
        bumpLessonAnnouncement()
        renderLesson()
    }

    private func switchPhraseCandidate(_ route: PhrasePracticeSession.Route) {
        guard let session = phraseSession else { return }
        if route == .perChar { session.switchToPerChar() } else { session.switchToPinyin() }
        lessonFeedback = session.feedback
        updatePhraseChoiceView(enabled: true)
        bumpLessonAnnouncement()
        renderLesson()
    }

    private func retryPhraseCandidate() {
        guard let session = phraseSession else { return }
        session.retry()
        lessonFeedback = session.feedback
        updatePhraseChoiceView(enabled: true)
        bumpLessonAnnouncement()
        renderLesson()
    }

    private func confirmPhraseCandidate() {
        guard lessonMode, !lessonShowingDemo, !lessonAwaitingContinue,
              let session = phraseSession,
              let lesson = lessonSession, let step = lesson.currentStep,
              step.capability == "phrase", step.id.contains("l6-same-code") else { return }
        guard let selected = session.selected else {
            lessonFeedback = "先看候选文字选一个词。"
            renderLesson()
            return
        }
        let route = session.route
        let usedFallback = route == .perChar || route == .pinyin || route == .cancelled
        if selected.text == step.target {
            if usedFallback {
                _ = session.submitFallback(text: selected.text)
                phraseUsedHelp = true
            } else {
                _ = session.submit(step.answer)
            }
            lessonHoldingStep = step
            lessonStepID = step.id
            if phraseUsedHelp { _ = lesson.requestHint() }
            _ = lesson.submit(step.answer)
            lessonFeedback = ""
            updatePhraseChoiceView(enabled: false)
            renderLesson()
        } else {
            _ = session.submit("----")
            lessonHoldingStep = step
            lessonStepID = step.id
            _ = lesson.submit("__wrong__")
            lessonFeedback = "选中的是「\(selected.text)」，目标是「\(step.target)」。按文字再确认。"
            updatePhraseChoiceView(enabled: true)
            bumpLessonAnnouncement()
            renderLesson()
        }
    }

    private func selectSplitTile(_ index: Int) {
        guard let session = splitSession else { return }
        _ = session.select(tileIndex: index)
        if lessonMode, !lessonShowingDemo, !lessonAwaitingContinue,
           let step = lessonSession?.currentStep, step.capability == "split" {
            updateLessonSplitView(for: step, enabled: true)
        } else if reviewCanRespond(), reviewItems[reviewIndex].capability == "split" {
            updateReviewSplitView(enabled: true)
        }
    }

    private func undoSplitTile() {
        guard let session = splitSession else { return }
        session.undo()
        if lessonMode, !lessonShowingDemo, !lessonAwaitingContinue,
           let step = lessonSession?.currentStep, step.capability == "split" {
            updateLessonSplitView(for: step, enabled: true)
        } else if reviewCanRespond(), reviewItems[reviewIndex].capability == "split" {
            updateReviewSplitView(enabled: true)
        }
    }

    private func checkSplitResponse() {
        guard let session = splitSession else { return }
        if lessonMode, !lessonShowingDemo, !lessonAwaitingContinue,
           let lesson = lessonSession, let step = lesson.currentStep, step.capability == "split" {
            guard let feedback = session.check() else {
                lessonFeedback = "按书写顺序选好全部字根，再按核对。"
                renderLesson()
                return
            }
            lessonHoldingStep = step
            lessonStepID = step.id
            _ = lesson.submit(session.selectedGlyphs.joined())
            if feedback.correct {
                lessonFeedback = ""
                updateLessonSplitView(for: step, enabled: false, revealedAnswer: step.answer)
            } else {
                lessonFeedback = feedback.clue
                session.retry()
                updateLessonSplitView(for: step, enabled: true)
            }
            renderLesson()
        } else if reviewCanRespond(), reviewItems[reviewIndex].capability == "split" {
            guard let feedback = session.check() else {
                feedbackLabel.stringValue = "按书写顺序选好全部字根，再按核对。"
                renderReview()
                return
            }
            let selected = session.selectedGlyphs.joined()
            if !feedback.correct { session.retry() }
            submitReview(selected, clueOverride: feedback.correct ? nil : feedback.clue)
        }
    }

    private func evaluateRecognitionResponse() {
        if lessonMode {
            guard !lessonShowingDemo, !lessonAwaitingContinue,
                  let session = lessonSession, let step = session.currentStep,
                  step.capability == "recognition",
                  let stroke = pendingStroke, let structure = pendingStructure else { return }
            guard let rec = LearningHints.hint(for: step.target)?.recognition else {
                lessonFeedback = "缺少识别码资料，可跳过这一题。"
                renderLesson()
                return
            }
            let feedback = PracticeDiagnosis.recognitionFeedback(stroke: stroke, structure: structure,
                                                                 expected: rec)
            let letter = Practice.recognitionLetter(stroke: stroke, structure: structure)?.lowercased() ?? ""
            lessonHoldingStep = step
            lessonStepID = step.id
            _ = session.submit(letter)
            if feedback.correct {
                lessonFeedback = ""
            } else {
                lessonFeedback = feedback.clue
                pendingStroke = nil
                pendingStructure = nil
                updateSelectionTitle()
            }
            renderLesson()
        } else if reviewCanRespond(), reviewItems[reviewIndex].capability == "recognition",
                  let stroke = pendingStroke, let structure = pendingStructure {
            let item = reviewItems[reviewIndex]
            guard let rec = LearningHints.hint(for: item.promptID)?.recognition else {
                pendingStroke = nil
                pendingStructure = nil
                updateSelectionTitle()
                feedbackLabel.stringValue = "缺少识别码资料，可跳过这一项。"
                renderReview()
                return
            }
            let feedback = PracticeDiagnosis.recognitionFeedback(stroke: stroke, structure: structure,
                                                                 expected: rec)
            let letter = Practice.recognitionLetter(stroke: stroke, structure: structure)?.lowercased() ?? ""
            if !feedback.correct {
                pendingStroke = nil
                pendingStructure = nil
                updateSelectionTitle()
            }
            submitReview(letter, clueOverride: feedback.correct ? nil : feedback.clue)
        }
    }

    @objc private func revealAnswer() {
        guard let question = current, session.currentEntry == nil else { return }
        specialtyHelpUsed = true
        // 字根已经在上面的字根行里（字形上、键位下），这里只给完整码，避免又变成行内交替写法。
        showExplanation(question, revealsAnswer: true)
        explanation.isHidden = false
        feedbackLabel.stringValue = ""
        feedbackLabel.textColor = .secondaryLabelColor
        updateNavigation()
    }

    @objc private func resetProgress() {
        let alert = NSAlert()
        alert.messageText = "重置练习进度？"
        alert.informativeText = "会删除本机的 practice.tsv、weak-chars.tsv 和 practice-review.tsv（不改用户词库与开关）。此操作不可撤销。"
        alert.addButton(withTitle: "重置")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let failed = clearPracticeData()
        if !failed.isEmpty {
            let warning = NSAlert()
            warning.messageText = "部分练习文件未删除"
            warning.informativeText = "请关闭占用或检查权限后重试：\(failed.joined(separator: "、"))"
            warning.runModal()
        }
    }

    @discardableResult
    private func clearPracticeData() -> [String] {
        var failed: [String] = []
        let manager = FileManager.default
        for url in [progress.url, weakStore.url, reviewStore.url] where manager.fileExists(atPath: url.path) {
            do { try manager.removeItem(at: url) } catch { failed.append(url.lastPathComponent) }
        }
        // 清内存、当前小组与旧对象，不把旧复习/跟打内容回写。
        progress.reset()
        weakStore.reset()
        practiceReview = PracticeReviewStore(url: reviewStore.url)
        reviewMode = false
        reviewItems = []
        reviewIndex = 0
        reviewSettled = false
        reviewRevealed = false
        reviewAwaitingRetry = false
        reviewRetrySolved = false
        reviewHelpUsed = false
        reviewSpecifying = false
        reviewPending = nil
        reviewSaveFailureActive = false
        reviewUnavailableDueCount = 0
        lastReviewAnnouncedRevision = -1
        lastLessonAnnouncedRevision = -1
        lessonSaveFailureActive = false
        specialtySettled = false
        specialtyHelpUsed = false
        specialtyPendingReview = nil
        lessonSession = nil
        lessonMode = false
        lessonShowingDemo = false
        lessonDemo = nil
        lessonAwaitingContinue = false
        lessonHoldingStep = nil
        lessonTrialField.stringValue = ""
        lessonTrialField.isHidden = true
        resetLessonTrialTracking()
        lessonPendingReviews = [:]
        lessonReviewConsumed = []
        lessonGroupID = ""
        lessonCourseUnit = nil
        lessonCourseGroupID = nil
        lessonCompletionTargetOverride = "明"
        practiceSessionHistoryClear()
        restoreSpecialtyControls()
        kindControl.isHidden = false
        kindControl.selectedSegment = 0
        applyStagedUnlock()
        applyKindVisibility()
        showCurrent()
        syncWeakPreference()
        return failed
    }

    private func practiceSessionHistoryClear() {
        let fresh = PracticeSession(kind: kind, progress: progress,
                                    weak: weakEnabled ? weakStore : nil)
        session = fresh
    }

    @discardableResult
    func resetPracticeDataForTesting(confirm: Bool) -> [String] {
        guard confirm else { return [] }
        return clearPracticeData()
    }

    @objc private func openPassage() {
        PassageWindow.shared.show()
    }

    @objc private func openProgress() {
        progress.save()
        NSWorkspace.shared.activateFileViewerSelecting([progress.url])
    }

    // MARK: 复习（ADR-483 / T-LOOP-13）

    @objc private func openReviewFromToolbar() { enterReview() }

    private func configureReviewControls() {
        backButton.title = "回专项"
        backButton.target = self
        backButton.action = #selector(lessonExitPressed)
        backButton.setAccessibilityLabel("回专项")
        revealButton.title = "看答案"
        revealButton.target = self
        revealButton.action = #selector(lessonRevealPressed)
        revealButton.setAccessibilityLabel("看答案")
        forwardButton.title = "下一项"
        forwardButton.target = self
        forwardButton.action = #selector(lessonAdvancePressed)
        forwardButton.setAccessibilityLabel("下一项")
        backButton.isHidden = false
        revealButton.isHidden = false
        forwardButton.isHidden = false
    }

    private func enterReview() {
        guard !reviewMode else { return }
        resetKeymapHighlight()
        if window == nil { build() }
        if lessonMode { exitLesson() }
        lessonReturnState = LessonReturnState(
            answerText: answerView.text, capacity: answerView.capacity,
            isAnswered: answerView.isAnswered, isActive: answerView.isActive,
            pendingStroke: pendingStroke, pendingStructure: pendingStructure)
        reviewMode = true
        syncWeakPreference()
        configureReviewControls()
        kindControl.isHidden = true
        strokeTitle.isHidden = true
        structureTitle.isHidden = true
        for button in strokeButtons + structureButtons { button.isHidden = true }
        unlockLabel.isHidden = true
        progressBar.isHidden = true
        lessonTrialField.isHidden = true
        reviewMessage = ""
        reviewPending = nil
        reviewAwaitingRetry = false
        reviewRetrySolved = false
        reviewHelpUsed = false
        reviewSpecifying = false
        reviewSpecifiedCapability = "code"
        pendingStroke = nil
        pendingStructure = nil
        updateSelectionTitle()
        splitQuestion = nil
        splitSession = nil
        splitContextKey = nil
        reviewCharField.stringValue = ""
        reviewCharField.isHidden = true
        reviewSpecifyButton.isHidden = true
        reviewCapabilityControl.isHidden = true
        answerView.clear()
        answerView.isAnswered = false
        splitChoiceView.isHidden = true
        phraseChoiceView.isHidden = true
        setResponseVisibility(.text)
        answerView.isHidden = false
        let enabledWeak = weakEnabled
        reviewItems = PracticeReviewPlanner.plan(
            now: reviewNow(),
            weakEnabled: enabledWeak,
            weakRows: enabledWeak ? weakStore.rows : [:],
            progressRows: progress.rows,
            reviewRows: Array(reviewStore.rows.values),
            available: { [weak self] prompt, capability in
                self?.reviewAvailable(prompt, capability) ?? false
            })
        reviewIndex = 0
        reviewSettled = false
        reviewRevealed = false
        reviewSaveFailureActive = false
        updateUnavailableDueCount()
        reviewAnnounceRevision += 1
        lastReviewAnnouncedRevision = -1
        feedbackLabel.stringValue = ""
        refreshSpecifiedCapabilities(for: reviewCharField.stringValue)
        renderReview()
        focusReviewCurrentControl()
    }

    private func exitReview() {
        guard reviewMode else { return }
        let snapshot = lessonReturnState
        reviewMode = false
        reviewItems = []
        reviewIndex = 0
        reviewSettled = false
        reviewRevealed = false
        reviewAwaitingRetry = false
        reviewRetrySolved = false
        reviewHelpUsed = false
        reviewSpecifying = false
        reviewPending = nil
        reviewSaveFailureActive = false
        lastReviewAnnouncedRevision = -1
        restoreKeymapPreference()
        resetKeymapHighlight()
        splitChoiceView.isHidden = true
        phraseChoiceView.isHidden = true
        lessonReturnState = nil
        lessonTrialField.isHidden = true
        reviewCharField.stringValue = ""
        reviewCharField.isHidden = true
        reviewSpecifyButton.isHidden = true
        reviewCapabilityControl.isHidden = true
        reviewMessage = ""
        restoreSpecialtyControls()
        kindControl.isHidden = false
        progressBar.isHidden = false
        if let snapshot {
            pendingStroke = snapshot.pendingStroke
            pendingStructure = snapshot.pendingStructure
            if let entry = session.currentEntry {
                present(entry, retry: retrying)
                answerView.restore(text: retrying ? "" : entry.answer, capacity: snapshot.capacity,
                                   isAnswered: !retrying, isActive: retrying)
            } else {
                showCurrent()
                answerView.restore(text: snapshot.answerText, capacity: snapshot.capacity,
                                   isAnswered: snapshot.isAnswered, isActive: snapshot.isActive)
                updateSelectionTitle()
            }
        }
        applyKindVisibility()
        relayout()
        if kind.isTyping { window?.makeFirstResponder(answerView) }
    }

    private func reviewReason(_ item: PracticeReviewPlanner.PlanItem) -> String {
        if item.reasons.contains("specified") { return "你指定要练的字" }
        if item.reasons.contains("weak") { return "曾用拼音打出 · 可略过" }
        if item.reasons.contains("due") { return "上次需要提示或已到复习时间" }
        if item.reasons.contains("recent_wrong") || item.reasons.contains("old_wrong") {
            return "刚才或之前错过一次"
        }
        return "按计划复习"
    }

    @objc private func reviewCharSubmitted() { _ = acceptSpecifiedCharacter() }
    @objc private func reviewSpecifyPressed() {
        guard reviewMode else { return }
        if reviewSpecifying {
            cancelReviewSpecify()
            return
        }
        if reviewItems.isEmpty {
            _ = acceptSpecifiedCharacter()
            return
        }
        reviewSpecifying = true
        reviewMessage = ""
        feedbackLabel.stringValue = ""
        reviewCharField.stringValue = ""
        refreshSpecifiedCapabilities(for: "")
        bumpReviewAnnouncement()
        renderReview()
    }

    @objc private func reviewCapabilityChanged() {
        let options = specifiedCapabilityOptions(for: reviewCharField.stringValue)
        let index = reviewCapabilityControl.selectedSegment
        if options.indices.contains(index) {
            reviewSpecifiedCapability = options[index].capability
        }
    }

    /// Actual verified slots only: full code plus any registered level 1/2/3 short slots.
    private func specifiedCapabilityOptions(for raw: String) -> [(capability: String, title: String)] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [("code", "完整码")] }
        guard trimmed.count == 1, let scalar = trimmed.unicodeScalars.first, scalar.value >= 0x3400,
              let hint = LearningHints.hint(for: trimmed), !hint.isUnknown else { return [] }
        var options: [(capability: String, title: String)] = []
        if let code = hint.code, !code.isEmpty { options.append(("code", "完整码")) }
        if let short = hint.short1, !short.isEmpty { options.append(("code1", "一级")) }
        if let short = hint.short2, !short.isEmpty { options.append(("code2", "二级")) }
        if let short = hint.short3, !short.isEmpty { options.append(("code3", "三级")) }
        return options
    }

    private func refreshSpecifiedCapabilities(for raw: String) {
        let options = specifiedCapabilityOptions(for: raw)
        let capabilities = options.map(\.capability)
        if capabilities.contains(reviewSpecifiedCapability) {
            // keep selection
        } else if capabilities.contains("code") {
            reviewSpecifiedCapability = "code"
        } else if let first = capabilities.first {
            reviewSpecifiedCapability = first
        } else {
            reviewSpecifiedCapability = ""
        }
        if options.isEmpty {
            reviewCapabilityControl.segmentCount = 1
            reviewCapabilityControl.setLabel("无可用槽", forSegment: 0)
            reviewCapabilityControl.selectedSegment = 0
            reviewCapabilityControl.isEnabled = false
        } else {
            reviewCapabilityControl.segmentCount = options.count
            for (index, option) in options.enumerated() {
                reviewCapabilityControl.setLabel(option.title, forSegment: index)
            }
            reviewCapabilityControl.selectedSegment =
                options.firstIndex(where: { $0.capability == reviewSpecifiedCapability }) ?? 0
            reviewCapabilityControl.isEnabled = true
        }
    }

    private func failSpecifiedCharacter(_ message: String) -> Bool {
        reviewMessage = message
        bumpReviewAnnouncement()
        renderReview()
        feedbackLabel.stringValue = message
        feedbackLabel.textColor = .systemOrange
        return false
    }

    private func cancelReviewSpecify() {
        guard reviewMode else { return }
        reviewSpecifying = false
        reviewMessage = ""
        feedbackLabel.stringValue = ""
        reviewCharField.stringValue = ""
        InHostTextInput.shared.cancel()
        refreshSpecifiedCapabilities(for: "")
        bumpReviewAnnouncement()
        renderReview()
    }

    private func acceptSpecifiedCharacter(_ raw: String? = nil, capability explicitCapability: String? = nil,
                                          preferShort: Bool? = nil) -> Bool {
        if reviewPending != nil {
            return failSpecifiedCharacter("先重试保存当前进度。")
        }
        let input = raw ?? reviewCharField.stringValue
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        reviewCharField.stringValue = ""
        guard trimmed.count == 1, let scalar = trimmed.unicodeScalars.first, scalar.value >= 0x3400 else {
            refreshSpecifiedCapabilities(for: "")
            return failSpecifiedCharacter("只接受一个随包可练的汉字。")
        }
        let options = specifiedCapabilityOptions(for: trimmed)
        guard !options.isEmpty else {
            refreshSpecifiedCapabilities(for: "")
            return failSpecifiedCharacter("只接受一个随包可练的汉字。")
        }
        let capability: String
        if let explicitCapability {
            guard options.contains(where: { $0.capability == explicitCapability }) else {
                refreshSpecifiedCapabilities(for: "")
                return failSpecifiedCharacter("这个字没有该练习槽。")
            }
            capability = explicitCapability
        } else if preferShort == true {
            guard let firstShort = options.first(where: { $0.capability != "code" })?.capability else {
                refreshSpecifiedCapabilities(for: "")
                return failSpecifiedCharacter("这个字没有可用的简码槽；请选择完整码。")
            }
            capability = firstShort
        } else if preferShort == false {
            guard options.contains(where: { $0.capability == "code" }) else {
                refreshSpecifiedCapabilities(for: "")
                return failSpecifiedCharacter("这个字没有可用的完整码。")
            }
            capability = "code"
        } else if options.contains(where: { $0.capability == reviewSpecifiedCapability }) {
            capability = reviewSpecifiedCapability
        } else if let first = options.first?.capability {
            capability = first
        } else {
            refreshSpecifiedCapabilities(for: "")
            return failSpecifiedCharacter("这个字没有可用的练习槽。")
        }
        let title: String
        switch capability {
        case "code1": title = "一级简码"
        case "code2": title = "二级简码"
        case "code3": title = "三级简码"
        default: title = "完整码"
        }
        reviewMessage = "指定\(title)：开始作答才保存记录"
        let base = PracticeReviewPlanner.plan(
            now: reviewNow(),
            weakEnabled: weakEnabled,
            weakRows: weakEnabled ? weakStore.rows : [:],
            progressRows: progress.rows,
            reviewRows: Array(reviewStore.rows.values),
            available: { [weak self] prompt, capability in
                self?.reviewAvailable(prompt, capability) ?? false
            },
            specified: [(trimmed, capability)])
        if let first = base.first(where: { $0.reasons.contains("specified") }) {
            var merged = base
            merged.removeAll { $0.promptID == first.promptID && $0.capability == first.capability }
            merged.insert(first, at: 0)
            reviewItems = Array(merged.prefix(PracticeReviewPlanner.maxGroup))
        } else {
            reviewItems = [PracticeReviewPlanner.PlanItem(promptID: trimmed,
                                                          capability: capability,
                                                          reasons: ["specified"])]
        }
        reviewSpecifying = false
        reviewIndex = 0
        reviewSettled = false
        reviewRevealed = false
        reviewHelpUsed = false
        reviewAwaitingRetry = false
        reviewRetrySolved = false
        pendingStroke = nil
        pendingStructure = nil
        updateSelectionTitle()
        splitQuestion = nil
        splitSession = nil
        splitContextKey = nil
        refreshSpecifiedCapabilities(for: "")
        answerView.clear()
        answerView.isAnswered = false
        feedbackLabel.stringValue = ""
        bumpReviewAnnouncement()
        renderReview()
        feedbackLabel.stringValue = reviewMessage
        return true
    }

    private func renderReview() {
        guard reviewMode, content != nil else { return }
        if reviewItems.isEmpty || reviewSpecifying {
            let specifying = reviewSpecifying
            let unavailable = !specifying && reviewUnavailableDueCount > 0
            setResponseVisibility(.hidden)
            glyphCaption.isHidden = false
            glyphCaption.stringValue = specifying ? "复习 · 指定一个字" : "复习"
            questionLabel.text = ""
            if unavailable {
                promptLabel.stringValue = "有到期内容暂时不可练"
                explanation.showPlaceholder("有 \(reviewUnavailableDueCount) 条到期摘要缺少可练资料；摘要已保留，补齐资源后可继续。")
            } else {
                promptLabel.stringValue = specifying ? "输入一个字，选择想练的能力" : "暂时没有待复习的字"
                explanation.showPlaceholder(specifying
                    ? "只接受一个随包可练的汉字；指定本身不保存成绩。"
                    : "先完成专项练习或指定一个字；到期后会在这里提醒。")
            }
            answerView.isHidden = true
            explanation.isHidden = false
            let defaultFeedback = unavailable
                ? "缺少可练资料，已保留原复习摘要"
                : (specifying ? "输入一个字后回车；取消可返回原队列。" : "暂时没有待复习的字")
            feedbackLabel.stringValue = reviewMessage.isEmpty ? defaultFeedback : reviewMessage
            revealButton.isHidden = true
            forwardButton.isHidden = true
            reviewCharField.isHidden = false
            reviewSpecifyButton.isHidden = false
            reviewSpecifyButton.title = specifying ? "取消指定" : "指定一个字"
            reviewCapabilityControl.isHidden = false
            refreshSpecifiedCapabilities(for: reviewCharField.stringValue)
            goalLabel.stringValue = specifying ? "复习 · 指定" : "复习 · 空"
            progressLabel.stringValue = specifying ? "指定不写成绩，取消返回原队列" : "不自动开启记录；可随时回专项"
            relayout()
            let announcement = feedbackLabel.stringValue.isEmpty
                ? (specifying ? "指定一个字。输入一个字后回车；取消可返回原队列。" : "暂时没有待复习的字。")
                : feedbackLabel.stringValue
            commitReviewRenderAnnouncement(announcement)
            return
        }
        reviewCharField.isHidden = true
        reviewCapabilityControl.isHidden = true
        reviewSpecifyButton.isHidden = false
        reviewSpecifyButton.title = "指定一个字"
        if reviewIndex >= reviewItems.count {
            glyphCaption.isHidden = false
            glyphCaption.stringValue = "复习"
            questionLabel.text = ""
            promptLabel.stringValue = "本轮复习完成"
            setResponseVisibility(.hidden)
            explanation.isHidden = false
            explanation.showPlaceholder("下一次到期时会在这里出现；现在可回去写字。")
            feedbackLabel.stringValue = "已复习 \(reviewItems.count) 项 · 明天再练" + (reviewItems.first.map { "『\($0.promptID)』" } ?? "")
            revealButton.isHidden = true
            forwardButton.isHidden = false
            forwardButton.title = "回专项"
            forwardButton.isEnabled = true
            goalLabel.stringValue = "复习 · 本轮结束"
            progressLabel.stringValue = "专项进度保持不变"
            relayout()
            commitReviewRenderAnnouncement(feedbackLabel.stringValue)
            return
        }
        let item = reviewItems[reviewIndex]
        guard let target = currentReviewTarget(item) else { advanceReview(); return }
        let hint = LearningHints.hint(for: item.promptID)
        glyphCaption.isHidden = false
        glyphCaption.stringValue = "复习 · \(lessonCapabilityTitle(item.capability == "code2" ? "short2" : item.capability == "roots" ? "root_key" : item.capability))"
        questionLabel.text = item.promptID
        promptLabel.stringValue = reviewReason(item)
        forwardButton.isHidden = false
        let responseKind = currentResponseKind()
        if reviewSettled && !(reviewAwaitingRetry && !reviewRetrySolved) {
            switch responseKind {
            case .split:
                setResponseVisibility(.split)
                if ensureReviewSplitResponse(for: item) {
                    updateReviewSplitView(enabled: false, revealedAnswer: target.answer)
                }
                explanation.isHidden = false
                explanation.show(char: item.promptID, roots: hint?.roots ?? [],
                                 recognition: nil, code: hint?.code ?? "",
                                 short1: hint?.short1, short2: hint?.short2, short3: hint?.short3,
                                 target: "根序 \(target.answer)", revealsAnswer: true)
            case .recognition:
                setResponseVisibility(.hidden)
                explanation.isHidden = false
                explanation.show(char: item.promptID, roots: hint?.roots ?? [],
                                 recognition: hint?.recognition, code: hint?.code ?? "",
                                 short1: hint?.short1, short2: hint?.short2, short3: hint?.short3,
                                 target: "识别码 \(target.answer.uppercased())", revealsAnswer: true)
            default:
                setResponseVisibility(.text)
                answerView.showAnswer(target.answer)
                explanation.isHidden = false
                if item.capability == "phrase" {
                    let roots = PhraseTraining.verify(word: item.promptID)?.contributions.map {
                        (glyph: $0.glyph, key: $0.code)
                    } ?? []
                    explanation.show(char: item.promptID, roots: roots, recognition: nil,
                                     code: target.answer, short1: nil, short2: nil, short3: nil,
                                     target: "词组码 \(target.answer.uppercased())", revealsAnswer: true)
                } else {
                    explanation.show(char: item.promptID, roots: hint?.roots ?? [],
                                     recognition: hint?.recognition, code: hint?.code ?? "",
                                     short1: hint?.short1, short2: hint?.short2, short3: hint?.short3,
                                     target: "答案 \(target.answer.uppercased())", revealsAnswer: true)
                }
            }
            revealButton.isHidden = true
            forwardButton.title = "下一项"
            forwardButton.isEnabled = true
        } else {
            switch responseKind {
            case .split:
                setResponseVisibility(.split)
                if ensureReviewSplitResponse(for: item) {
                    updateReviewSplitView(enabled: true)
                    explanation.isHidden = false
                    if reviewRevealed {
                        explanation.show(char: item.promptID, roots: hint?.roots ?? [],
                                         recognition: nil, code: hint?.code ?? "",
                                         short1: hint?.short1, short2: hint?.short2, short3: hint?.short3,
                                         target: "根序 \(target.answer)", revealsAnswer: true)
                    } else {
                        explanation.showPlaceholder(reviewAwaitingRetry
                            ? "再试一次；首错已保留，可看答案。"
                            : "按书写顺序选择字根，再按核对。")
                    }
                } else {
                    explanation.showPlaceholder(SplitTraining.availabilityMessage(for: item.promptID))
                }
            case .recognition:
                setResponseVisibility(.recognition)
                updateSelectionTitle()
                explanation.isHidden = false
                if let rec = hint?.recognition {
                    explanation.show(char: item.promptID, roots: hint?.roots ?? [],
                                     recognition: hint?.recognition, code: hint?.code ?? "",
                                     short1: hint?.short1, short2: hint?.short2, short3: hint?.short3,
                                     target: "识别码 \(rec.letter)",
                                     revealsAnswer: reviewRevealed)
                } else {
                    explanation.showPlaceholder("缺少识别码资料，可跳过这一项。")
                }
            default:
                setResponseVisibility(.text)
                explanation.isHidden = false
                if reviewRevealed {
                    if item.capability == "phrase" {
                        let roots = PhraseTraining.verify(word: item.promptID)?.contributions.map {
                            (glyph: $0.glyph, key: $0.code)
                        } ?? []
                        explanation.show(char: item.promptID, roots: roots, recognition: nil,
                                         code: target.answer, short1: nil, short2: nil, short3: nil,
                                         target: "词组码 \(target.answer.uppercased())", revealsAnswer: true)
                    } else {
                        explanation.show(char: item.promptID, roots: hint?.roots ?? [],
                                         recognition: hint?.recognition, code: hint?.code ?? "",
                                         short1: hint?.short1, short2: hint?.short2, short3: hint?.short3,
                                         target: "答案 \(target.answer.uppercased())", revealsAnswer: true)
                    }
                } else {
                    explanation.showPlaceholder(reviewAwaitingRetry
                        ? "再试一次；首错已保留，可看答案。"
                        : "先独立作答；错答或揭答会标记为有提示。")
                }
                if answerView.text.isEmpty {
                    answerView.capacity = target.capacity
                    answerView.isAnswered = false
                    answerView.setActive(true)
                }
            }
            revealButton.isHidden = false
            revealButton.isEnabled = true
            forwardButton.title = reviewPending != nil
                ? "重试保存"
                : (reviewSettled ? "下一项" : "跳过")
            forwardButton.isEnabled = true
        }
        goalLabel.stringValue = "复习 · 第 \(reviewIndex + 1)/\(reviewItems.count) 项"
        progressLabel.stringValue = "专项进度与解锁保持不变"
        relayout()
        let questionText = "复习，\(item.promptID)，\(lessonCapabilityTitle(item.capability == "code2" ? "short2" : item.capability == "roots" ? "root_key" : item.capability))。\(reviewReason(item))"
        let announcement: String
        if reviewSaveFailureActive || reviewPending != nil {
            announcement = "这次进度未保存；请检查练习数据目录后重试。"
        } else if !feedbackLabel.stringValue.isEmpty {
            announcement = feedbackLabel.stringValue
        } else {
            announcement = questionText
        }
        commitReviewRenderAnnouncement(announcement)
    }

    private func submitReview(_ text: String, clueOverride: String? = nil) {
        guard reviewMode, reviewIndex < reviewItems.count else { return }
        let item = reviewItems[reviewIndex]
        guard let target = currentReviewTarget(item) else { return }
        bumpReviewAnnouncement()
        let correct = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == target.answer
        let clue: String?
        if !correct {
            if let clueOverride {
                clue = clueOverride
            } else if item.capability == "phrase" {
                clue = PracticeDiagnosis.phraseFeedback(word: item.promptID,
                                                        expectedCode: target.answer,
                                                        input: text).clue
            } else {
                clue = nil
            }
        } else {
            clue = nil
        }
        if reviewSettled {
            guard reviewAwaitingRetry, !reviewRetrySolved else { return }
            if correct {
                reviewAwaitingRetry = false
                reviewRetrySolved = true
                answerView.showAnswer(target.answer)
                feedbackLabel.stringValue = "重试完成；首错仍保留"
                feedbackLabel.textColor = .secondaryLabelColor
                renderReview()
            } else {
                answerView.clear()
                answerView.isAnswered = false
                answerView.setActive(true)
                feedbackLabel.stringValue = clue ?? "再试一次；首错已保留"
                feedbackLabel.textColor = .systemOrange
                renderReview()
            }
            return
        }
        if !correct {
            let saved = settleReview("wrong")
            if saved {
                reviewAwaitingRetry = true
                reviewRetrySolved = false
                answerView.clear()
                answerView.isAnswered = false
                answerView.setActive(true)
                feedbackLabel.stringValue = clue ?? "✗ 再试一次；首错已保留"
                feedbackLabel.textColor = .systemOrange
            }
            renderReview()
            if !saved {
                feedbackLabel.stringValue = "这次进度未保存；请检查练习数据目录后重试。"
                feedbackLabel.textColor = .systemOrange
            }
            return
        }
        let outcome = (reviewRevealed || reviewHelpUsed) ? "help" : "solo"
        let saved = settleReview(outcome)
        if saved {
            feedbackLabel.stringValue = reviewRevealed ? "看提示后完成" : "独立答对"
            feedbackLabel.textColor = .secondaryLabelColor
        }
        renderReview()
        if !saved {
            feedbackLabel.stringValue = "这次进度未保存；请检查练习数据目录后重试。"
            feedbackLabel.textColor = .systemOrange
        }
    }

    @discardableResult
    private func settleReview(_ outcome: String) -> Bool {
        guard !reviewSettled, reviewIndex < reviewItems.count else { return false }
        let item = reviewItems[reviewIndex]
        let slot = "\(item.promptID)\t\(item.capability)"
        let pending: PendingReviewWrite
        if let existingPending = reviewPending, existingPending.slot == slot {
            pending = existingPending
        } else {
            let existing = reviewStore.row(promptID: item.promptID, capability: item.capability)
            let row = PracticeReviewPlanner.settle(
                existing: existing, promptID: item.promptID, capability: item.capability,
                outcome: outcome, now: reviewNow())
            pending = PendingReviewWrite(slot: slot, promptID: item.promptID,
                                         capability: item.capability, outcome: outcome, row: row)
            reviewPending = pending
        }
        do {
            try reviewStore.record(pending.row)
            reviewSettled = true
            reviewPending = nil
            if reviewSaveFailureActive {
                reviewSaveFailureActive = false
                bumpReviewAnnouncement()
            }
            if pending.outcome == "help" || pending.outcome == "solo" || pending.outcome == "wrong" {
                session.setWeak(nil)
            }
            return true
        } catch {
            if !reviewSaveFailureActive {
                reviewSaveFailureActive = true
                bumpReviewAnnouncement()
            }
            feedbackLabel.stringValue = "这次进度未保存；请检查练习数据目录后重试。"
            feedbackLabel.textColor = .systemOrange
            return false
        }
    }

    private func revealReview() {
        guard reviewMode, reviewIndex < reviewItems.count else { return }
        guard !reviewSettled || (reviewAwaitingRetry && !reviewRetrySolved) else { return }
        reviewRevealed = true
        feedbackLabel.stringValue = reviewAwaitingRetry
            ? "已展示答案；重试仍保留首错。"
            : "已揭答；请再独立作答。"
        bumpReviewAnnouncement()
        renderReview()
    }

    private func advanceReview() {
        guard reviewMode else { return }
        if reviewItems.isEmpty || reviewIndex >= reviewItems.count {
            exitReview()
            return
        }
        if !reviewSettled {
            guard settleReview("skip") else {
                renderReview()
                return
            }
        }
        if feedbackLabel.stringValue.contains("进度未保存") {
            feedbackLabel.stringValue = ""
        }
        reviewIndex += 1
        reviewSettled = false
        reviewRevealed = false
        reviewAwaitingRetry = false
        reviewRetrySolved = false
        reviewHelpUsed = false
        reviewSpecifying = false
        pendingStroke = nil
        pendingStructure = nil
        updateSelectionTitle()
        splitQuestion = nil
        splitSession = nil
        splitContextKey = nil
        feedbackLabel.stringValue = ""
        resetKeymapHighlight()
        answerView.clear()
        bumpReviewAnnouncement()
        renderReview()
    }

    // MARK: 短课（ADR-478/479）

    @objc private func openLessonFromToolbar() {
        enterLesson()
    }

    @objc private func openCourseGroup(_ sender: NSMenuItem) {
        guard let groupID = sender.representedObject as? String else { return }
        if lessonMode { exitLesson() }
        if reviewMode { exitReview() }
        _ = enterLesson(courseGroupID: groupID)
    }

    @objc private func openCourseUnit(_ sender: NSMenuItem) {
        guard let unit = sender.representedObject as? String else { return }
        if lessonMode { exitLesson() }
        if reviewMode { exitReview() }
        _ = enterLesson(courseUnit: unit)
    }

    private func unitTitle(_ unit: String) -> String {
        switch unit {
        case "L1": return "L1 找键"
        case "L2": return "L2 日常简码"
        case "L3": return "L3 自己拆"
        case "L4": return "L4 补最后一位"
        case "L5": return "L5 遇到复杂字"
        case "L6": return "L6 词组"
        case "L7": return "L7 连句"
        default: return unit
        }
    }

    private func populateCourseMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let course = LessonCourse.load() else {
            let item = NSMenuItem(title: "课程数据暂不可用", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            return
        }
        let groups = course.teachingGroups
        for unit in LessonCourse.units {
            let unitGroups = groups.filter { $0.unit == unit }
            guard !unitGroups.isEmpty else { continue }
            let unitItem = NSMenuItem(title: unitTitle(unit), action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: unit)
            for group in unitGroups {
                let targets = group.rows.map(\.ref).joined(separator: "/")
                let item = NSMenuItem(title: "\(group.id) · \(targets)",
                                      action: #selector(openCourseGroup(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = group.id
                if group.id == lessonCourseGroupID { item.state = .on }
                submenu.addItem(item)
            }
            unitItem.submenu = submenu
            menu.addItem(unitItem)
        }
    }

    private func makeCourseMenu() -> NSMenu {
        let menu = NSMenu(title: "课程")
        menu.delegate = self
        populateCourseMenu(menu)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu.title == "课程" { populateCourseMenu(menu) }
    }

    private func showCourseMenu(from anchor: NSView) {
        let menu = makeCourseMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 2), in: anchor)
    }

    @discardableResult
    private func enterLesson(courseUnit: String? = nil, courseGroupID: String? = nil) -> Bool {
        guard !lessonMode else { return false }
        if window == nil { build() }
        let receiver: (FirstLessonSession.Event) -> Void = { [weak self] event in
            self?.receiveLessonEvent(event)
        }
        let created: FirstLessonSession?
        let stepCount: Int
        var stepsByID: [String: FirstLessonSession.Step] = [:]
        var groupID = "first-lesson"
        var resolvedUnit: String?
        var resolvedGroupID: String?
        var completionTarget = "明"
        if courseGroupID != nil || courseUnit != nil {
            let course = LessonCourse.load()
            let group: LessonCourse.Group?
            if let requested = courseGroupID {
                group = course?.group(id: requested)
            } else if let unit = courseUnit {
                group = course?.firstGroup(for: unit)
            } else {
                group = nil
            }
            guard let course, let group,
                  LessonCourse.units.contains(group.unit),
                  let steps = course.steps(for: group) else {
                feedbackLabel.stringValue = "课程组数据暂不可用，请检查随包数据文件。"
                feedbackLabel.textColor = .systemOrange
                relayout()
                return false
            }
            groupID = group.id
            resolvedUnit = group.unit
            resolvedGroupID = group.id
            completionTarget = group.rows.last?.ref ?? group.rows.first?.ref ?? "明"
            created = FirstLessonSession(steps: steps, receiver: receiver)
            stepsByID = Dictionary(uniqueKeysWithValues: steps.map { ($0.id, $0) })
            stepCount = steps.count
        } else {
            created = FirstLessonSession(receiver: receiver)
            if let loaded = FirstLessonScript.load() {
                stepsByID = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
                stepCount = loaded.count
            } else {
                stepCount = 0
            }
        }
        guard let created else {
            feedbackLabel.stringValue = "首课数据暂不可用，请检查随包数据文件。"
            feedbackLabel.textColor = .systemOrange
            relayout()
            return false
        }
        lessonReturnState = LessonReturnState(
            answerText: answerView.text, capacity: answerView.capacity,
            isAnswered: answerView.isAnswered, isActive: answerView.isActive,
            pendingStroke: pendingStroke, pendingStructure: pendingStructure)
        lessonMode = true
        lessonSession = created
        lessonStepsByID = stepsByID
        lessonCourseUnit = resolvedUnit
        lessonCourseGroupID = resolvedGroupID
        lessonCompletionTargetOverride = completionTarget
        lessonTotalSteps = stepCount
        lessonFeedback = ""
        lessonShowingDemo = false
        lessonAwaitingContinue = false
        lessonHoldingStep = nil
        lessonRevealedStepID = nil
        lessonStepID = nil
        lessonTrialField.stringValue = ""
        lessonTrialField.isHidden = true
        resetLessonTrialTracking()
        lessonGroupID = groupID
        lessonPendingReviews = [:]
        lessonReviewConsumed = []
        splitQuestion = nil
        splitSession = nil
        splitContextKey = nil
        phraseSession = nil
        phraseContextKey = nil
        phraseUsedHelp = false
        lessonSaveFailureActive = false
        lessonAnnounceRevision += 1
        lastLessonAnnouncedRevision = -1
        configureLessonControls()
        kindControl.isHidden = true
        strokeTitle.isHidden = true
        structureTitle.isHidden = true
        for button in strokeButtons + structureButtons { button.isHidden = true }
        unlockLabel.isHidden = true
        progressBar.isHidden = true
        created.start()
        renderLesson()
        focusLessonCurrentControl()
        return true
    }

    private func exitLesson() {
        guard lessonMode else { return }
        let snapshot = lessonReturnState
        lessonMode = false
        restoreKeymapPreference()
        resetKeymapHighlight()
        lastLessonAnnouncedRevision = -1
        lessonSaveFailureActive = false
        lessonSession = nil
        lessonShowingDemo = false
        lessonDemo = nil
        lessonAwaitingContinue = false
        lessonHoldingStep = nil
        lessonFeedback = ""
        lessonRevealedStepID = nil
        lessonStepID = nil
        lessonReturnState = nil
        lessonTrialField.stringValue = ""
        lessonTrialField.isHidden = true
        resetLessonTrialTracking()
        lessonPendingReviews = [:]
        lessonReviewConsumed = []
        lessonGroupID = ""
        lessonCourseUnit = nil
        lessonCourseGroupID = nil
        lessonCompletionTargetOverride = "明"
        splitQuestion = nil
        splitSession = nil
        splitContextKey = nil
        phraseSession = nil
        phraseContextKey = nil
        phraseUsedHelp = false
        reviewMode = false
        reviewItems = []
        reviewIndex = 0
        reviewSettled = false
        reviewRevealed = false
        reviewPending = nil
        reviewCharField.stringValue = ""
        reviewCharField.isHidden = true
        reviewSpecifyButton.isHidden = true
        reviewCapabilityControl.isHidden = true
        reviewMessage = ""
        restoreSpecialtyControls()
        kindControl.isHidden = false
        progressBar.isHidden = false
        if let snapshot {
            pendingStroke = snapshot.pendingStroke
            pendingStructure = snapshot.pendingStructure
            if let entry = session.currentEntry {
                present(entry, retry: retrying)
                if !retrying {
                    answerView.restore(text: entry.answer, capacity: snapshot.capacity,
                                       isAnswered: true, isActive: false)
                } else {
                    answerView.restore(text: "", capacity: snapshot.capacity,
                                       isAnswered: false, isActive: true)
                }
            } else {
                showCurrent()
                answerView.restore(text: snapshot.answerText, capacity: snapshot.capacity,
                                   isAnswered: snapshot.isAnswered, isActive: snapshot.isActive)
                updateSelectionTitle()
            }
        }
        applyKindVisibility()
        relayout()
        if kind.isTyping { window?.makeFirstResponder(answerView) }
    }

    private func configureLessonControls() {
        backButton.title = "回专项"
        backButton.target = self
        backButton.action = #selector(lessonExitPressed)
        backButton.setAccessibilityLabel("回专项")
        revealButton.title = "看答案"
        revealButton.target = self
        revealButton.action = #selector(lessonRevealPressed)
        revealButton.setAccessibilityLabel("看答案")
        forwardButton.title = "继续"
        forwardButton.target = self
        forwardButton.action = #selector(lessonAdvancePressed)
        forwardButton.setAccessibilityLabel("继续")
        revealButton.isHidden = false
        backButton.isHidden = false
        forwardButton.isHidden = false
    }

    private func restoreSpecialtyControls() {
        backButton.title = "← 上一题"
        backButton.target = self
        backButton.action = #selector(previousQuestion)
        backButton.setAccessibilityLabel("上一题（←）")
        revealButton.title = "看答案"
        revealButton.target = self
        revealButton.action = #selector(revealAnswer)
        revealButton.setAccessibilityLabel("看答案（⌘↩）")
        forwardButton.title = "下一题 →"
        forwardButton.target = self
        forwardButton.action = #selector(nextQuestion)
        forwardButton.setAccessibilityLabel("下一题（已作答后空格或 →）")
        backButton.isHidden = false
        revealButton.isHidden = false
        forwardButton.isHidden = false
    }

    @objc private func lessonExitPressed() {
        if reviewMode {
            if reviewSpecifying { cancelReviewSpecify() } else { exitReview() }
        } else {
            exitLesson()
        }
    }
    @objc private func lessonRevealPressed() {
        if reviewMode { revealReview() } else { revealLesson() }
    }
    @objc private func lessonAdvancePressed() {
        if reviewMode { advanceReview() } else { advanceLesson() }
    }

    private func submitLesson(_ text: String) {
        guard lessonMode, !lessonShowingDemo, !lessonAwaitingContinue,
              let session = lessonSession, let step = session.currentStep,
              step.kind != .trial, step.kind != .demo else { return }
        guard step.capability != "split", step.capability != "recognition" else { return }
        lessonHoldingStep = step
        lessonStepID = step.id
        _ = session.submit(text)
        if step.capability == "code", let diagnosis = PracticeDiagnosis.codeFeedback(char: step.target, input: text),
           diagnosis.status == .wrong {
            lessonFeedback = diagnosis.clue
        } else if step.capability == "phrase" {
            let diagnosis = PracticeDiagnosis.phraseFeedback(word: step.target, expectedCode: step.answer, input: text)
            if !diagnosis.correct { lessonFeedback = diagnosis.clue }
        }
        renderLesson()
    }

    private func revealLesson() {
        guard lessonMode, !lessonShowingDemo, !lessonAwaitingContinue,
              let session = lessonSession, let step = session.currentStep,
              step.kind != .trial, step.kind != .demo else { return }
        lessonHoldingStep = step
        lessonStepID = step.id
        if let answer = session.reveal() {
            lessonRevealedStepID = step.id
            lessonFeedback = "已揭答：\(answer.uppercased())，请再独立打一次。"
        }
        renderLesson()
    }

    private func advanceLesson() {
        guard lessonMode else { return }
        if !lessonPendingReviews.isEmpty {
            syncLessonOutcomesToReview()
            if !lessonPendingReviews.isEmpty {
                renderLesson()
                return
            }
            renderLesson()
        }
        if lessonShowingDemo {
            lessonShowingDemo = false
            lessonDemo = nil
            lessonFeedback = ""
            bumpLessonAnnouncement()
            renderLesson()
            return
        }
        if lessonAwaitingContinue {
            lessonAwaitingContinue = false
            lessonHoldingStep = nil
            lessonFeedback = ""
            bumpLessonAnnouncement()
            renderLesson()
            return
        }
        guard let session = lessonSession else { return }
        if let step = session.currentStep {
            if step.kind == .trial {
                _ = session.skip()
                lessonFeedback = "已跳过试打，下一项继续。"
                bumpLessonAnnouncement()
                renderLesson()
            } else {
                _ = session.skip()
                lessonFeedback = "已跳过当前题，下一项继续。"
                bumpLessonAnnouncement()
                renderLesson()
            }
            return
        }
        if session.isFinished {
            if let next = nextCourseGroupID() {
                exitLesson()
                _ = enterLesson(courseGroupID: next)
            } else {
                exitLesson()
            }
        } else {
            _ = session.finish()
            renderLesson()
        }
    }

    @objc private func submitTrialField() {
        guard lessonMode, !lessonShowingDemo, !lessonAwaitingContinue,
              let session = lessonSession, let step = session.currentStep,
              step.kind == .trial else { return }
        guard InHostTextInput.shared.practiceAvailable else {
            lessonFeedback = "缺少练习码表，试打不可用；可跳过或回专项。"
            bumpLessonAnnouncement()
            renderLesson()
            return
        }
        if lessonTrialForceComposingForTesting || InHostTextInput.shared.isComposing(field: lessonTrialField) {
            lessonFeedback = "先完成合成，再按回车核对文字。"
            bumpLessonAnnouncement()
            renderLesson()
            return
        }
        let text = lessonTrialField.stringValue
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            lessonFeedback = "先输入文字，再按回车核对。"
            bumpLessonAnnouncement()
            renderLesson()
            return
        }
        if lessonTrialPaste || lessonTrialUsedPinyin { _ = session.requestHint() }
        lessonHoldingStep = step
        lessonStepID = step.id
        _ = session.submit(text)
        renderLesson()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if control === lessonTrialField, commandSelector == #selector(NSTextView.paste(_:)) {
            lessonTrialPasteCommandPending = true
        }
        return false
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        if field === reviewCharField {
            refreshSpecifiedCapabilities(for: field.stringValue)
            return
        }
        guard field === lessonTrialField else { return }
        let commits = InHostTextInput.shared.takeCompositionCommits(for: field)
        let newText = field.stringValue
        if !commits.isEmpty {
            for commit in commits {
                if commit.source == .pinyin {
                    lessonTrialUsedPinyin = true
                } else if commit.source == nil {
                    lessonTrialUsedUnknown = true
                }
            }
            lessonTrialPasteCommandPending = false
            lessonTrialObservedText = newText
            return
        }
        if InHostTextInput.shared.isComposing(field: field) { return }
        if lessonTrialPasteCommandPending {
            lessonTrialPaste = true
            lessonTrialPasteCommandPending = false
        } else if newText != lessonTrialObservedText, newText.count >= lessonTrialObservedText.count {
            lessonTrialUsedUnknown = true
        }
        lessonTrialObservedText = newText
    }

    private func receiveLessonEvent(_ event: FirstLessonSession.Event) {
        bumpLessonAnnouncement()
        switch event {
        case .demonstrated(let stepID, let target, let roots, let shortCode, let fullCode):
            lessonShowingDemo = true
            lessonDemo = (stepID, target, roots, shortCode, fullCode)
            lessonDemoPrompt = lessonStepsByID[stepID]?.prompt
                ?? "先看示范：按拆字顺序看键位，跟着按一个亮一个；初次照打不计成绩。"
        case .firstAttempt(_, _, let correct):
            if correct {
                lessonAwaitingContinue = true
            } else {
                answerView.clear()
                answerView.setActive(true)
                lessonFeedback = "再试一次。"
            }
        case .hinted(_, _, let message):
            lessonFeedback = message
        case .revealed(_, let answer):
            lessonFeedback = "已揭答：\(answer.uppercased())，请再独立打一次。"
        case .retried(_, _, let correct):
            lessonAwaitingContinue = correct
            if !correct {
                answerView.clear()
                answerView.setActive(true)
                lessonFeedback = "再试一次。"
            }
        case .reviewed(let stepID, _):
            lessonFeedback = "回看：\(stepID)"
        case .skipped(let stepID):
            lessonFeedback = "已跳过：\(stepID)"
        case .trial(_, let target, let input, let matches, let mismatch):
            if matches {
                lessonAwaitingContinue = true
                var message = "文字一致：\(target)（只说明文字匹配，不代表掌握五笔）"
                if lessonTrialPaste { message += " · 粘贴不计独立" }
                if lessonTrialUsedPinyin { message += " · 用了拼音兜底" }
                lessonTrialMessage = message
                lessonFeedback = message
            } else {
                lessonTrialMessage = "第 \((mismatch ?? 0) + 1) 个字不一致（输入：\(input)），可修改后重打。"
                lessonFeedback = lessonTrialMessage
            }
        case .finished(let settlement):
            lessonFeedback = settlement.summary
        }
        syncLessonOutcomesToReview()
    }

    private func reviewCapability(for capability: String) -> String? {
        switch capability {
        case "short1", "code1": return "code1"
        case "short2", "code2": return "code2"
        case "short3", "code3": return "code3"
        case "code": return "code"
        case "root_key": return "roots"
        case "recognition": return "recognition"
        case "split": return "split"
        case "phrase": return "phrase"
        default: return nil
        }
    }

    private func syncLessonOutcomesToReview() {
        guard let session = lessonSession else { return }
        var failed = false
        for outcome in session.outcomesInOrder where outcome.role == .quiz {
            let consumeKey = "\(lessonGroupID)\t\(outcome.target)\t\(outcome.capability)"
            guard !lessonReviewConsumed.contains(consumeKey) else { continue }
            guard let capability = reviewCapability(for: outcome.capability) else { continue }
            let slot = "\(outcome.target)\t\(capability)"
            let pending: PendingReviewWrite
            if let existingPending = lessonPendingReviews[slot] {
                pending = existingPending
            } else {
                let existing = reviewStore.row(promptID: outcome.target, capability: capability)
                let row = PracticeReviewPlanner.settle(
                    existing: existing, promptID: outcome.target, capability: capability,
                    outcome: outcome.result.rawValue, now: reviewNow())
                pending = PendingReviewWrite(slot: slot, promptID: outcome.target,
                                             capability: capability,
                                             outcome: outcome.result.rawValue, row: row)
                lessonPendingReviews[slot] = pending
            }
            do {
                try reviewStore.record(pending.row)
                lessonPendingReviews.removeValue(forKey: slot)
                lessonReviewConsumed.insert(consumeKey)
            } catch {
                failed = true
            }
        }
        let failedNow = failed || !lessonPendingReviews.isEmpty
        if failedNow != lessonSaveFailureActive {
            lessonSaveFailureActive = failedNow
            bumpLessonAnnouncement()
        }
        if failedNow {
            lessonFeedback = "这次进度未保存；请检查练习数据目录后重试。"
        } else if lessonFeedback.hasPrefix("这次进度未保存") {
            lessonFeedback = ""
        }
    }

    private func lessonAnswerTarget(_ step: FirstLessonSession.Step) -> String {
        switch step.capability {
        case "root_key": return "键位 \(step.answer.uppercased())"
        case "word", "phrase": return "词组 \(step.answer.uppercased())"
        case "code1", "short1": return "一级 \(step.answer.uppercased())"
        case "code3", "short3": return "三级 \(step.answer.uppercased())"
        case "code": return "完整码 \(step.answer.uppercased())"
        case "recognition": return "识别码 \(step.answer.uppercased())"
        case "split": return "根序 \(step.answer)"
        default: return "二级 \(step.answer.uppercased())"
        }
    }

    private func lessonCompletionTarget() -> String {
        if lessonCourseGroupID != nil { return lessonCompletionTargetOverride }
        return "明"
    }

    private func nextCourseGroupID() -> String? {
        guard let groupID = lessonCourseGroupID, let course = LessonCourse.load() else { return nil }
        return course.nextGroup(after: groupID)?.id
    }

    @objc private func lessonCompletionForwardPressed() {
        if !lessonPendingReviews.isEmpty {
            advanceLesson()
            return
        }
        guard let session = lessonSession, session.isFinished else {
            advanceLesson()
            return
        }
        if let next = nextCourseGroupID() {
            exitLesson()
            _ = enterLesson(courseGroupID: next)
            return
        }
        if lessonCourseGroupID != nil {
            showCourseMenu(from: forwardButton)
            return
        }
        exitLesson()
    }

    private func renderLesson() {
        guard lessonMode, let session = lessonSession, content != nil else { return }
        syncLessonOutcomesToReview()
        let saveFailed = !lessonPendingReviews.isEmpty
        if lessonShowingDemo, let demo = lessonDemo {
            glyphCaption.stringValue = "短课 · 示范"
            glyphCaption.isHidden = false
            questionLabel.text = demo.target
            promptLabel.stringValue = lessonDemoPrompt
            setResponseVisibility(.hidden)
            lessonTrialField.isHidden = true
            explanation.isHidden = false
            let hint = LearningHints.hint(for: demo.target)
            let isRecognitionDemo = lessonStepsByID[demo.id]?.capability == "recognition"
            explanation.show(char: demo.target, roots: demo.roots,
                             recognition: isRecognitionDemo ? hint?.recognition : nil,
                             code: demo.fullCode ?? "",
                             short1: hint?.short1, short2: demo.shortCode, short3: hint?.short3,
                             target: isRecognitionDemo
                                ? hint?.recognition.map { "识别码 \($0.letter)" }
                                : demo.shortCode.map { "二级 \($0.uppercased())" },
                             revealsAnswer: true)
            feedbackLabel.stringValue = "示范不计成绩；看完点继续。"
            revealButton.isHidden = true
            backButton.isEnabled = true
            forwardButton.title = "开始练习"
            forwardButton.isEnabled = true
            goalLabel.stringValue = "短课 · 示范"
            progressLabel.stringValue = "跟着看字根和键位，不计入专项进度"
            relayout()
            commitLessonRenderAnnouncement("示范，\(demo.target)。\(lessonDemoPrompt)")
            return
        }
        if lessonAwaitingContinue, let step = lessonHoldingStep {
            glyphCaption.isHidden = false
            glyphCaption.stringValue = "短课 · \(lessonCapabilityTitle(step.capability))"
            questionLabel.text = step.target
            promptLabel.stringValue = step.prompt
            if step.kind == .trial {
                setResponseVisibility(.trial)
                let available = InHostTextInput.shared.practiceAvailable
                lessonTrialField.isHidden = !available
                lessonTrialField.isEnabled = available
                explanation.isHidden = false
                explanation.showPlaceholder(lessonTrialMessage.isEmpty ? "文字一致" : lessonTrialMessage)
                feedbackLabel.stringValue = lessonTrialMessage.isEmpty
                    ? "文字一致。空格或继续下一项。"
                    : lessonTrialMessage + "。空格或继续下一项。"
            } else {
                lessonTrialField.isHidden = true
                switch lessonResponseKind(step) {
                case .split:
                    setResponseVisibility(.split)
                    if ensureLessonSplitResponse(for: step) {
                        updateLessonSplitView(for: step, enabled: false, revealedAnswer: step.answer)
                    }
                case .recognition:
                    setResponseVisibility(.hidden)
                default:
                    setResponseVisibility(.text)
                    answerView.showAnswer(step.answer)
                }
                explanation.isHidden = false
                let hint = LearningHints.hint(for: step.target)
                explanation.show(char: step.target, roots: step.roots,
                                 recognition: hint?.recognition,
                                 code: hint?.code ?? step.fullCode ?? "",
                                 short1: hint?.short1, short2: hint?.short2, short3: hint?.short3,
                                 target: lessonAnswerTarget(step), revealsAnswer: true)
                let outcome = session.outcome(for: step.id)
                let completion = session.completion(for: step.id)
                let resultText: String
                switch step.role {
                case .guided:
                    resultText = completion?.skipped == true ? "已跳过" : "跟上了"
                case .reinforcement:
                    resultText = completion?.skipped == true ? "已跳过" : "找到了"
                case .quiz:
                    switch outcome?.result {
                    case .solo: resultText = "独立答对"
                    case .help: resultText = "看提示后完成"
                    case .wrong: resultText = "重试完成"
                    case .skip: resultText = "已跳过"
                    case nil: resultText = "完成"
                    }
                case .trial:
                    resultText = lessonTrialMessage.isEmpty ? "完成" : lessonTrialMessage
                case .demo:
                    resultText = "完成"
                }
                feedbackLabel.stringValue = "\(resultText)。空格或继续下一项。"
            }
            if saveFailed {
                feedbackLabel.stringValue = "这次进度未保存；请检查练习数据目录后重试。"
                feedbackLabel.textColor = .systemOrange
            }
            revealButton.isHidden = true
            forwardButton.title = saveFailed ? "重试保存" : "继续"
            forwardButton.isEnabled = true
            goalLabel.stringValue = "短课 · 已答 \(session.completedCount)/\(max(lessonTotalSteps, 1))"
            progressLabel.stringValue = "不记入专项进度，可随时回专项"
            relayout()
            let announcement = saveFailed
                ? "这次进度未保存；请检查练习数据目录后重试。"
                : feedbackLabel.stringValue
            commitLessonRenderAnnouncement(announcement)
            return
        }
        if let step = session.currentStep {
            if lessonStepID != step.id {
                lessonStepID = step.id
                lessonRevealedStepID = nil
                answerView.clear()
                answerView.isAnswered = false
                answerView.setActive(true)
                resetKeymapHighlight()
                pendingStroke = nil
                pendingStructure = nil
                updateSelectionTitle()
                if step.role == .quiz, showsKeymap {
                    showsKeymap = false
                    keymapTemporarilyHidden = true
                }
                if step.kind != .trial { answerView.capacity = max(1, step.answer.count) }
                if step.kind == .trial {
                    resetLessonTrialTracking(clearText: true)
                }
            }
            glyphCaption.isHidden = false
            glyphCaption.stringValue = "短课 · \(lessonCapabilityTitle(step.capability))"
            questionLabel.text = step.target
            promptLabel.stringValue = step.prompt
            if step.kind == .trial {
                setResponseVisibility(.trial)
                let available = InHostTextInput.shared.practiceAvailable
                lessonTrialField.isHidden = !available
                lessonTrialField.isEnabled = available
                if available {
                    lessonTrialField.placeholderString = "输入「\(step.target)」，完成合成后按回车核对"
                }
                explanation.isHidden = false
                explanation.showPlaceholder(available
                    ? "先完成中文合成，再按回车核对文字；合成中不会提前判分。"
                    : "缺少练习码表，试打不可用；仍可完成纯码练习或跳过。")
                revealButton.isHidden = true
                forwardButton.title = "跳过"
                forwardButton.isEnabled = true
            } else if lessonResponseKind(step) == .phraseChoice {
                lessonTrialField.isHidden = true
                setResponseVisibility(.phraseChoice)
                explanation.isHidden = false
                ensurePhraseChoice(for: step)
                updatePhraseChoiceView(enabled: true)
                if lessonRevealedStepID == step.id {
                    explanation.show(char: step.target, roots: step.roots,
                                     recognition: nil, code: step.fullCode ?? "",
                                     short1: nil, short2: nil, short3: nil,
                                     target: lessonAnswerTarget(step), revealsAnswer: true)
                } else {
                    explanation.showPlaceholder("看候选文字选择目标词，再按确认；可翻页、取消、改逐字或拼音兜底。")
                }
                revealButton.isHidden = false
                revealButton.isEnabled = true
                forwardButton.title = "跳过"
                forwardButton.isEnabled = true
            } else if lessonResponseKind(step) == .split {
                lessonTrialField.isHidden = true
                setResponseVisibility(.split)
                explanation.isHidden = false
                if ensureLessonSplitResponse(for: step) {
                    updateLessonSplitView(for: step, enabled: true)
                    revealButton.isHidden = false
                    if lessonRevealedStepID == step.id {
                        explanation.show(char: step.target, roots: step.roots,
                                         recognition: nil, code: LearningHints.hint(for: step.target)?.code ?? "",
                                         short1: nil, short2: nil, short3: nil,
                                         target: "根序 \(step.answer)", revealsAnswer: true)
                    } else {
                        explanation.showPlaceholder("按书写顺序选择字根，再按核对。")
                    }
                    feedbackLabel.stringValue = lessonFeedback.isEmpty
                        ? "按顺序放入字根；可撤销、核对或跳过。"
                        : lessonFeedback
                } else {
                    splitChoiceView.configure(tiles: [], labels: [], rootCount: 0,
                                              selected: [], enabled: false)
                    explanation.showPlaceholder(SplitTraining.availabilityMessage(for: step.target))
                    feedbackLabel.stringValue = SplitTraining.availabilityMessage(for: step.target)
                    revealButton.isHidden = true
                }
                revealButton.isEnabled = true
                forwardButton.title = "跳过"
                forwardButton.isEnabled = true
            } else if lessonResponseKind(step) == .recognition {
                lessonTrialField.isHidden = true
                setResponseVisibility(.recognition)
                explanation.isHidden = false
                updateSelectionTitle()
                let hint = LearningHints.hint(for: step.target)
                if let rec = hint?.recognition {
                    explanation.show(char: step.target, roots: step.roots,
                                     recognition: hint?.recognition,
                                     code: hint?.code ?? "",
                                     short1: nil, short2: nil, short3: nil,
                                     target: "识别码 \(rec.letter)",
                                     revealsAnswer: lessonRevealedStepID == step.id)
                } else {
                    explanation.showPlaceholder("缺少识别码资料，可跳过。")
                }
                revealButton.isHidden = false
                revealButton.isEnabled = true
                forwardButton.title = "跳过"
                forwardButton.isEnabled = true
            } else {
                lessonTrialField.isHidden = true
                setResponseVisibility(.text)
                explanation.isHidden = false
                let hint = LearningHints.hint(for: step.target)
                if lessonRevealedStepID == step.id {
                    explanation.show(char: step.target, roots: step.roots,
                                     recognition: nil, code: hint?.code ?? "",
                                     short1: hint?.short1, short2: hint?.short2,
                                     short3: hint?.short3,
                                     target: lessonAnswerTarget(step),
                                     revealsAnswer: true)
                } else {
                    explanation.showPlaceholder("先独立作答；答错会提示，⌘↩ 可揭答。")
                }
                revealButton.isHidden = false
                revealButton.isEnabled = true
                forwardButton.title = "跳过"
                forwardButton.isEnabled = true
            }
            if saveFailed {
                forwardButton.title = "重试保存"
                forwardButton.isEnabled = true
            }
            let defaultFeedback: String
            switch lessonResponseKind(step) {
            case .split: defaultFeedback = "按顺序放入字根；可撤销、核对或跳过。"
            case .phraseChoice: defaultFeedback = "按候选文字选择目标词，再按确认。"
            case .recognition: defaultFeedback = "选择末笔和结构。"
            default: defaultFeedback = "看题面作答；答对会停住等你继续。"
            }
            feedbackLabel.stringValue = saveFailed
                ? "这次进度未保存；请检查练习数据目录后重试。"
                : (lessonFeedback.isEmpty ? defaultFeedback : lessonFeedback)
            if saveFailed { feedbackLabel.textColor = .systemOrange }
            backButton.isEnabled = true
            goalLabel.stringValue = "短课 · 第 \(session.completedCount + 1) 项 / \(max(lessonTotalSteps, 1))"
            progressLabel.stringValue = "专项进度与解锁保持不变"
            relayout()
            let questionText = lessonQuestionAnnouncement(step)
            let announcement: String
            if saveFailed {
                announcement = "这次进度未保存；请检查练习数据目录后重试。"
            } else if lessonFeedback.hasPrefix("已跳过") {
                announcement = "\(lessonFeedback)。\(questionText)"
            } else if !lessonFeedback.isEmpty {
                announcement = lessonFeedback
            } else {
                announcement = questionText
            }
            commitLessonRenderAnnouncement(announcement)
            return
        }
        // 完成全部步骤后只结算一次，再点完成回到专项。
        if !session.isFinished { _ = session.finish() }
        glyphCaption.isHidden = false
        glyphCaption.stringValue = "短课 · 完成"
        questionLabel.text = lessonCompletionTarget()
        promptLabel.stringValue = lessonCourseUnit == nil ? "本组首课完成" : "本组课程完成"
        setResponseVisibility(.hidden)
        lessonTrialField.isHidden = true
        explanation.isHidden = false
        let nextText = lessonCourseGroupID == nil
            ? "下一步：回去写字时试着用五笔打出刚学的字；也可以回专项。"
            : "下一步：用五笔试着打出「\(lessonCompletionTarget())」；也可以回去写字或从目录换一组。"
        explanation.showPlaceholder(nextText)
        revealButton.isHidden = true
        let completionTitle: String
        if saveFailed {
            completionTitle = "重试保存"
        } else if lessonCourseGroupID != nil {
            completionTitle = nextCourseGroupID() == nil ? "返回目录" : "下一组"
        } else {
            completionTitle = "完成并回专项"
        }
        forwardButton.title = completionTitle
        forwardButton.isEnabled = true
        forwardButton.target = self
        forwardButton.action = saveFailed ? #selector(lessonAdvancePressed)
            : #selector(lessonCompletionForwardPressed)
        backButton.title = "回去写字"
        backButton.setAccessibilityLabel("回去写字")
        backButton.target = self
        backButton.action = #selector(closeToWriting)
        backButton.isEnabled = true
        feedbackLabel.stringValue = saveFailed
            ? "这次进度未保存；请检查练习数据目录后重试。"
            : lessonFeedback
        if saveFailed { feedbackLabel.textColor = .systemOrange }
        goalLabel.stringValue = "短课 · 本轮结束"
        progressLabel.stringValue = "专项进度保持不变"
        relayout()
        let nextStep = "下一步：回去写字时试着用五笔打出刚学的字；也可以回专项。"
        let announcement = saveFailed
            ? "这次进度未保存；请检查练习数据目录后重试。"
            : "\(lessonFeedback)。\(nextStep)"
        commitLessonRenderAnnouncement(announcement)
    }

    private func lessonQuestionAnnouncement(_ step: FirstLessonSession.Step) -> String {
        let title = lessonCapabilityTitle(step.capability)
        switch step.role {
        case .trial:
            return "试打，\(step.target)。\(step.prompt)"
        case .demo:
            return "示范，\(step.target)。\(step.prompt)"
        default:
            return "\(title)，\(step.target)。\(step.prompt)"
        }
    }

    private func lessonCapabilityTitle(_ capability: String) -> String {
        switch capability {
        case "short1", "code1": return "一级简码"
        case "short2", "code2": return "二级简码"
        case "short3", "code3": return "三级简码"
        case "code": return "完整码"
        case "root_key": return "找键"
        case "word", "phrase": return "词组"
        case "recognition": return "识别码"
        case "split": return "拆根"
        case "roots": return "示范"
        default: return "练习"
        }
    }

    private func relayoutLesson() {
        let width = Self.contentWidth
        let margin = Self.margin
        let inner = width - margin * 2
        setEntryButtonsHidden(true)
        var y = Gap.top
        let cardStart = y
        y += Gap.cardPadding
        glyphCaption.frame = NSRect(x: margin, y: y, width: inner, height: Gap.captionHeight)
        y += Gap.captionHeight + Gap.afterCaption
        questionLabel.frame = NSRect(x: margin, y: y, width: inner, height: questionHeight)
        y += questionHeight + Gap.afterQuestion
        promptLabel.frame = NSRect(x: margin + Gap.cardPadding, y: y,
                                   width: inner - Gap.cardPadding * 2, height: Gap.promptHeight)
        y += Gap.promptHeight + Gap.afterPrompt
        let responseHeight = responseAreaHeight()
        answerView.frame = NSRect(x: margin, y: y, width: inner, height: Gap.codeAnswerHeight)
        lessonTrialField.frame = NSRect(x: margin, y: y, width: inner, height: 28)
        reviewCharField.frame = NSRect(x: margin, y: y, width: inner, height: 28)
        splitChoiceView.frame = NSRect(x: margin, y: y, width: inner, height: SplitChoiceView.height)
        phraseChoiceView.frame = NSRect(x: margin, y: y, width: inner, height: PhraseChoiceView.height)
        if currentResponseKind() == .recognition {
            let titleWidth: CGFloat = 46
            let titleGap: CGFloat = 10
            let strokeButtonWidth: CGFloat = 66
            let strokeButtonGap: CGFloat = 8
            let strokeRowWidth = titleWidth + titleGap
                + CGFloat(strokeButtons.count) * strokeButtonWidth
                + CGFloat(max(0, strokeButtons.count - 1)) * strokeButtonGap
            var strokeX = margin + max(0, (inner - strokeRowWidth) / 2)
            strokeTitle.frame = NSRect(x: strokeX, y: y + 5, width: titleWidth, height: 18)
            strokeX += titleWidth + titleGap
            for button in strokeButtons {
                button.frame = NSRect(x: strokeX, y: y, width: strokeButtonWidth, height: 28)
                strokeX += strokeButtonWidth + strokeButtonGap
            }
            let structureY = y + 32
            let structureButtonWidth: CGFloat = 108
            let structureButtonGap: CGFloat = 8
            let structureRowWidth = titleWidth + titleGap
                + CGFloat(structureButtons.count) * structureButtonWidth
                + CGFloat(max(0, structureButtons.count - 1)) * structureButtonGap
            var structureX = margin + max(0, (inner - structureRowWidth) / 2)
            structureTitle.frame = NSRect(x: structureX, y: structureY + 5, width: titleWidth, height: 18)
            structureX += titleWidth + titleGap
            for button in structureButtons {
                button.frame = NSRect(x: structureX, y: structureY, width: structureButtonWidth, height: 28)
                structureX += structureButtonWidth + structureButtonGap
            }
        }
        y += responseHeight + Gap.afterAnswer
        explanation.frame = NSRect(x: margin, y: y, width: inner, height: PracticeExplanationView.height)
        y += PracticeExplanationView.height + Gap.afterExplanation
        let cardHeight = y + Gap.cardPadding - cardStart
        card.frame = NSRect(x: margin - 2, y: cardStart, width: inner + 4, height: cardHeight)
        y = cardStart + cardHeight + Gap.afterExplanation
        feedbackLabel.frame = NSRect(x: margin, y: y, width: inner, height: Gap.feedbackHeight)
        y += Gap.feedbackHeight + Gap.afterFeedback
        let navWidth: CGFloat = 104
        let revealWidth: CGFloat = 84
        backButton.frame = NSRect(x: margin, y: y, width: navWidth, height: Gap.navHeight)
        forwardButton.frame = NSRect(x: margin + inner - navWidth, y: y, width: navWidth, height: Gap.navHeight)
        revealButton.frame = NSRect(x: margin + inner - navWidth - 8 - revealWidth, y: y,
                                    width: revealWidth, height: Gap.navHeight)
        if reviewMode {
            let showSpecify = reviewItems.isEmpty || reviewSpecifying
            if showSpecify {
                reviewCapabilityControl.frame = NSRect(x: margin + navWidth + 12, y: y + 2,
                                                       width: max(120, inner - navWidth * 2 - 160),
                                                       height: Gap.navHeight - 4)
                reviewSpecifyButton.frame = NSRect(x: margin + inner - 132, y: y,
                                                   width: 132, height: Gap.navHeight)
            } else {
                reviewCapabilityControl.frame = .zero
                reviewSpecifyButton.frame = NSRect(x: margin + navWidth + 12, y: y,
                                                   width: 120, height: Gap.navHeight)
            }
            reviewSpecifyButton.isHidden = false
        }
        y += Gap.navHeight + Gap.afterNav
        goalLabel.frame = NSRect(x: margin + inner / 2, y: y, width: inner / 2, height: Gap.progressHeight)
        progressLabel.frame = NSRect(x: margin, y: y, width: inner / 2, height: Gap.progressHeight)
        y += Gap.progressHeight + Gap.afterProgress
        if handGuideBuilt { handGuide.isHidden = !showsHandGuide }
        if showsHandGuide, handGuideBuilt {
            handGuide.frame = NSRect(x: margin, y: y, width: inner, height: Gap.handGuideHeight)
            y += Gap.handGuideHeight + Gap.afterHandGuide
        }
        if keymapPanelBuilt { keymapPanel.isHidden = !showsKeymap }
        if showsKeymap, keymapPanelBuilt {
            let panelHeight = keymapPanel.height(forWidth: inner)
            keymapPanel.frame = NSRect(x: margin, y: y, width: inner, height: panelHeight)
        }
        resizeWindowToFit()
    }

    // MARK: 测试

    /// 生命周期回归（P1-M2）：走真实构建 + 布局 + 首帧绘制，但不激活、不送前台。
    /// 关窗必须走 `closeForTesting()`（= 用户点关闭），否则测不到 `windowWillClose` 的拆卸。
    func prepareForTesting(progressURL: URL) {
        stagedUnlockOverride = nil
        weakEnabledOverrideForTesting = false
        let directory = progressURL.deletingLastPathComponent()
        practiceWeak = WeakChars(url: directory.appendingPathComponent("weak-chars.tsv"))
        practiceReview = PracticeReviewStore(url: directory.appendingPathComponent("practice-review.tsv"))
        let isolated = PracticeProgress(url: progressURL)
        practiceProgress = isolated
        session = PracticeSession(kind: .roots, progress: isolated, weak: weakEnabled ? weakStore : nil)
        if window == nil { build() }
        kindControl.selectedSegment = 0
        applyStagedUnlock()
        applyKindVisibility()
        reload()
        window?.contentView?.layoutSubtreeIfNeeded()
        window?.displayIfNeeded()
    }

    /// 仍然活着的窗口（null 表示已拆卸）。
    var windowForTesting: NSWindow? { window }

    /// 键位图面板是否已付出构造 + 布局开销（P1-M2：默认应为 false）。
    var keymapPanelBuiltForTesting: Bool { keymapPanelBuilt }

    /// 走真实关窗路径：`close()` → `windowWillClose` → `dismantle()`。
    func closeForTesting() {
        window?.close()
    }

    /// 离屏渲染（测试用）：建一个不显示的窗口承载视图（AppKit 控件需要 window 才能绘制）。
    func renderForTesting(kind: PracticeKind, progressURL: URL, light: Bool,
                          allUnlocked: Bool = false) -> NSBitmapImageRep? {
        // allUnlocked 只给"看非首个题型的版式/文案"用：否则未达标的题型会被锁回第一个。
        stagedUnlockOverride = !allUnlocked
        weakEnabledOverrideForTesting = false
        let reviewDir = progressURL.deletingLastPathComponent()
        practiceWeak = WeakChars(url: reviewDir.appendingPathComponent("weak-chars.tsv"))
        practiceReview = PracticeReviewStore(url: reviewDir.appendingPathComponent("practice-review.tsv"))
        practiceProgress = PracticeProgress(url: progressURL)
        session = PracticeSession(kind: kind, progress: practiceProgress!, weak: weakEnabled ? weakStore : nil)
        let view = buildContent()
        kindControl.selectedSegment = PracticeKind.allCases.firstIndex(of: kind) ?? 0
        applyStagedUnlock()
        applyKindVisibility()
        if let question = current {
            // 离屏渲染共用同一批控件对象：先清掉上一次渲染残留的作答内容。
            answerView.clear()
            answerView.isAnswered = false
            answerView.capacity = capacity(for: question)
            questionLabel.text = question.char
            applyQuestionChrome()
            unlockLabel.stringValue = ""
            promptLabel.stringValue = promptText(for: question)
            feedbackLabel.stringValue = kind.isTyping
                ? "✓ 正确 · \(kind.title) \(kind.answer(for: question)?.uppercased() ?? "")"
                : "选一个末笔和一个结构"
        }
        updateStats()
        let host = NSWindow(contentRect: view.frame,
                            styleMask: [.titled], backing: .buffered, defer: false)
        if let appearance = NSAppearance(named: light ? .aqua : .darkAqua) { host.appearance = appearance }
        host.backgroundColor = .windowBackgroundColor
        host.contentView = view
        view.appearance = host.effectiveAppearance
        host.orderFrontRegardless()
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    /// 测试用：返回构建好的内容视图（用于离屏或真实窗口截图）。
    /// 测试用：按当前题作答一次（走真实判分/进度/解锁刷新，ADR-366）。
    @discardableResult
    func answerForTesting(correct: Bool) -> Bool {
        guard let question = current else { return false }
        let answer = correct ? (kind.answer(for: question) ?? "") : "zzzz"
        let masteredBefore = isMasteredNow(kind)
        guard let result = session.submitCode(answer) else { return false }
        finish(masteredBefore: masteredBefore)
        return result.correct
    }

    /// 测试用：像真实键盘一样往作答框敲字母（打满位数即自动判分，ADR-370）。
    func typeForTesting(_ letters: String) {
        for character in letters {
            let text = String(character)
            guard let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, characters: text,
                charactersIgnoringModifiers: text, isARepeat: false, keyCode: 0)
            else { continue }
            answerView.keyDown(with: event)
        }
    }

    /// 测试用：当前题的正确作答串（小写）。
    var expectedAnswerForTesting: String {
        guard let question = current else { return "" }
        return (kind.answer(for: question) ?? "").lowercased()
    }

    /// 测试用：作答框当前内容。
    var answerTextForTesting: String { answerView.text }

    /// 测试用：进度行文案（含达标/还差什么）。
    var progressTextForTesting: String { progressLabel.stringValue + " " + goalLabel.stringValue }

    /// 测试用：字根题的字形标注与解锁庆祝文案。
    var glyphCaptionForTesting: String { glyphCaption.isHidden ? "" : glyphCaption.stringValue }
    var unlockBannerForTesting: String { unlockLabel.isHidden ? "" : unlockLabel.stringValue }

    /// 测试用：跳到下一题（等同 → / 工具栏按钮）。
    func nextForTesting() { nextQuestion() }

    /// 测试用：走窗口级键盘导航（识别码题型/无作答框时用这条路）。
    func navigateForTesting(_ keyCode: UInt16) -> Bool {
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, characters: "\u{1f}",
            charactersIgnoringModifiers: "\u{1f}", isARepeat: false, keyCode: keyCode)
        else { return false }
        return handleNavigation(event)
    }

    /// 测试用：某题型的进度统计（已练/次数/正确）。
    func statsForTesting(_ kind: PracticeKind) -> (practiced: Int, attempts: Int, correct: Int) {
        progress.stats(kind: kind)
    }

    /// 测试用：是否处于"答错重试"态（空格/回车都不会跳题）。
    var retryStateForTesting: Bool { retrying }
    /// 测试用：当前题面字/词。
    var questionForTesting: String { current?.char ?? "" }

    /// 测试用：内容区导航行（ADR-362）的标题与启用状态。
    func navigationForTesting() -> [(title: String, enabled: Bool)] {
        [backButton, revealButton, forwardButton].map { ($0.title, $0.isEnabled) }
    }

    /// 测试用：当前进度下解锁的题型与分段启用状态。
    func unlockedKindsForTesting() -> [PracticeKind] {
        let unlocked = unlockedKinds()
        return PracticeKind.allCases.filter { unlocked.contains($0) }
    }

    func kindEnabledForTesting(_ kind: PracticeKind) -> Bool {
        guard let index = PracticeKind.allCases.firstIndex(of: kind) else { return false }
        return kindControl.isEnabled(forSegment: index)
    }

    func contentViewForTesting(kind: PracticeKind, revealed: Bool = false) -> NSView? {
        stagedUnlockOverride = true
        weakEnabledOverrideForTesting = false
        let view = buildContent()
        kindControl.selectedSegment = PracticeKind.allCases.firstIndex(of: kind) ?? 0
        applyStagedUnlock()
        applyKindVisibility()
        showCurrent()
        updateStats()
        if revealed, let question = current {
            showExplanation(question, revealsAnswer: true)
            explanation.isHidden = false
            feedbackLabel.stringValue = "✓ 正确"
            feedbackLabel.textColor = .systemGreen
        }
        return view
    }

    /// 提示语随「键位图是否展开」自适应，避免让用户去看一块没显示的区域。
    private func promptText(for question: PracticeQuestion) -> String {
        switch kind {
        case .recognition:
            return showsKeymap
                ? "按上面的字根与键位，判断末笔与结构"
                : "看拆解出的字根，判断末笔与结构"
        case .roots:
            return showsKeymap
                ? "对照下方键位图，按下对应的字母键"
                : "按下这个字根对应的字母键"
        case .code1: return "打出它的一级简码（1 位）"
        case .code2: return "打出它的二级简码（2 位）"
        case .code3: return "打出它的三级简码（3 位）"
        case .code: return "打出它的完整五笔码（\(question.code.count) 位）"
        case .phrase: return "打出这个词的词组码（4 位）"
        }
    }

    /// 测试用：模拟答完后高亮答案键位。
    func markAnswerForTesting(_ code: String) {
        keymapPanel.map.markAnswer(code)
    }

    /// 测试用：展开面板里的口诀。
    func showMnemonicsForTesting(_ visible: Bool) {
        keymapMnemonics = visible
        keymapPanel.showsMnemonics = visible
        relayout()
    }

    /// 测试用：显示/隐藏键位图面板（等同工具栏「键位图」）。
    func setKeymapVisibleForTesting(_ visible: Bool) {
        setKeymapVisible(visible, marksHelp: true,
                         updatesPreference: !lessonMode && !reviewMode)
    }
    var keymapVisibleForTesting: Bool { showsKeymap }
    var keymapPreferredForTesting: Bool { keymapPreferred }
    func setHandGuideVisibleForTesting(_ visible: Bool) {
        setHandGuideVisible(visible, marksHelp: true)
    }
    var handGuideBuiltForTesting: Bool { handGuideBuilt }
    var handGuideVisibleForTesting: Bool {
        showsHandGuide && handGuideBuilt && !(handGuideStorage?.isHidden ?? true)
    }
    var handGuideNarrativeForTesting: String { handGuide.narrativeForTesting }
    var entryStartVisibleForTesting: Bool { !startLessonButton.isHidden }
    var entrySelfSelectVisibleForTesting: Bool { !selfSelectButton.isHidden }
    var entryReviewSuggestionVisibleForTesting: Bool { !reviewSuggestionButton.isHidden }
    func entryStartLessonForTesting() { entryStartLessonPressed() }
    func entryReviewSuggestionForTesting() { entryReviewSuggestionPressed() }
    func entrySelfSelectOptionsForTesting() -> [String] { selfSelectMenu().items.map(\.title) }
    @discardableResult
    func entryPerformSelfSelectForTesting(_ title: String) -> Bool { performSelfSelect(title) }
    func reactivateForTesting() { bringExistingWindowForward() }

    /// 测试用：把工具栏挂到给定窗口（复现真实外观）。
    func attachToolbarForTesting(to window: NSWindow) {
        let toolbar = NSToolbar(identifier: "Lampyris.Practice.Testing")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        if #available(macOS 11.0, *) { window.toolbarStyle = .unified }
    }

    /// 版式自检（测试用）：所有控件必须落在内容区里，且不与顶部题型控件重叠。
    func layoutProblemsForTesting(kind: PracticeKind) -> [String] {
        weakEnabledOverrideForTesting = false
        let view = buildContent()
        kindControl.selectedSegment = PracticeKind.allCases.firstIndex(of: kind) ?? 0
        applyKindVisibility()
        var problems: [String] = []
        let bounds = view.bounds
        for sub in view.subviews where !sub.isHidden {
            if !bounds.contains(sub.frame) {
                problems.append("\(type(of: sub)) 越界 \(sub.frame)")
            }
            if sub !== kindControl, sub.frame.intersects(kindControl.frame.insetBy(dx: 0, dy: -4)) {
                problems.append("\(type(of: sub)) 与题型控件重叠 \(sub.frame)")
            }
        }
        return problems
    }

    /// T-LOOP-09 离屏短课入口与状态测试钩子。
    func enterLessonForTesting() {
        if window == nil { build() }
        enterLesson()
    }
    func enterCourseForTesting(_ unit: String) {
        if window == nil { build() }
        _ = enterLesson(courseUnit: unit)
    }
    @discardableResult
    func enterCourseGroupForTesting(_ groupID: String) -> Bool {
        if window == nil { build() }
        return enterLesson(courseGroupID: groupID)
    }
    func performLessonForwardForTesting() { forwardButton.performClick(nil) }
    func courseToolbarMenuForTesting() -> NSMenu? {
        guard let toolbar = window?.toolbar else { return nil }
        if let item = toolbar.items.first(where: { $0.itemIdentifier.rawValue == "practice.course" })
            as? NSMenuToolbarItem {
            return item.menu
        }
        return nil
    }
    var lessonCourseGroupForTesting: String? { lessonCourseGroupID }
    var lessonCourseUnitForTesting: String? { lessonCourseUnit }
    var lessonCompletionTargetForTesting: String { lessonCompletionTarget() }
    func courseMenuGroupsForTesting() -> [String] {
        let menu = makeCourseMenu()
        var out: [String] = []
        for unitItem in menu.items {
            guard let submenu = unitItem.submenu else { continue }
            for item in submenu.items {
                if let id = item.representedObject as? String { out.append(id) }
            }
        }
        return out
    }
    func courseMenuSelectedGroupForTesting() -> String? {
        let menu = makeCourseMenu()
        for unitItem in menu.items {
            guard let submenu = unitItem.submenu else { continue }
            for item in submenu.items where item.state == .on {
                return item.representedObject as? String
            }
        }
        return nil
    }
    func leaveCourseForTesting() { exitLesson() }
    func exitLessonForTesting() { exitLesson() }
    var isLessonModeForTesting: Bool { lessonMode }
    var lessonQuestionTextForTesting: String { questionLabel.text }
    var lessonPromptTextForTesting: String { promptLabel.stringValue }
    var lessonFeedbackTextForTesting: String { feedbackLabel.stringValue }
    var lessonAnswerTextForTesting: String { answerView.text }
    var lessonAnswerHiddenForTesting: Bool { answerView.isHidden }
    var lessonExplanationAXForTesting: String { explanation.accessibilityLabel() ?? "" }
    var lessonExplanationHiddenForTesting: Bool { explanation.isHidden }
    func lessonContinueForTesting() { advanceLesson() }
    func lessonRevealForTesting() { revealLesson() }
    func lessonTypeForTesting(_ letters: String) { typeForTesting(letters) }
    var lessonKeymapBuiltForTesting: Bool { keymapPanelBuilt }
    var splitChoiceVisibleForTesting: Bool { !splitChoiceView.isHidden }
    var recognitionControlsVisibleForTesting: Bool { !strokeButtons[0].isHidden }
    func splitChoiceViewForTesting() -> SplitChoiceView { splitChoiceView }
    func lessonStrokeClickForTesting(_ index: Int) -> Bool {
        guard strokeButtons.indices.contains(index) else { return false }
        strokeButtons[index].performClick(nil)
        return true
    }
    func lessonStructureClickForTesting(_ index: Int) -> Bool {
        guard structureButtons.indices.contains(index) else { return false }
        structureButtons[index].performClick(nil)
        return true
    }
    var recognitionSelectionForTesting: (String?, String?) { (pendingStroke, pendingStructure) }
    var phraseChoiceVisibleForTesting: Bool { !phraseChoiceView.isHidden }
    func phraseChoiceViewForTesting() -> PhraseChoiceView { phraseChoiceView }
    func reorderPhraseCandidatesForTesting(_ texts: [String]) -> Bool {
        guard lessonMode, let step = lessonSession?.currentStep,
              step.capability == "phrase", step.id.contains("l6-same-code") else { return false }
        let byText = Dictionary(uniqueKeysWithValues: phraseCandidates(for: step).map { ($0.text, $0) })
        let ordered = texts.compactMap { byText[$0] }
        guard ordered.count == byText.count, !ordered.isEmpty else { return false }
        phraseSession = PhrasePracticeSession(candidates: ordered, pageSize: 1)
        phraseContextKey = "lesson:" + step.id
        phraseUsedHelp = false
        renderLesson()
        return true
    }
    var keymapPanelPressedForTesting: String? {
        keymapPanelBuilt ? keymapPanel.map.pressedLetterForTesting : nil
    }
    var keymapPanelMarkedForTesting: [Character] {
        keymapPanelBuilt ? keymapPanel.map.markedLettersForTesting.sorted().map { $0 } : []
    }
    var lessonAnswerAXValueForTesting: String {
        (answerView.accessibilityValue() as? String) ?? ""
    }
    var specialtyQuestionTextForTesting: String { questionLabel.text }
    var specialtyPromptTextForTesting: String { promptLabel.stringValue }
    var specialtyAnswerTextForTesting: String { answerView.text }
    var lessonNavigationForTesting: [(title: String, enabled: Bool)] {
        [backButton, revealButton, forwardButton].map { ($0.title, $0.isEnabled) }
    }
    var lessonTrialFieldVisibleForTesting: Bool {
        !lessonTrialField.isHidden && lessonTrialField.isEnabled
    }
    var lessonTrialFieldTextForTesting: String { lessonTrialField.stringValue }
    func lessonTrialFieldForTesting() -> NSTextField { lessonTrialField }
    func lessonTrialFocusForTesting() -> Bool {
        window?.makeFirstResponder(lessonTrialField) ?? false
    }
    func lessonTrialSetInputForTesting(_ text: String, origin: String = "typed") {
        lessonTrialField.stringValue = text
        lessonTrialObservedText = text
        if origin == "paste" { lessonTrialPaste = true }
        if origin == "pinyin" { lessonTrialUsedPinyin = true }
        if origin == "unknown" { lessonTrialUsedUnknown = true }
    }
    func lessonTrialSubmitForTesting() { submitTrialField() }
    func lessonTrialSetComposingForTesting(_ composing: Bool) {
        lessonTrialForceComposingForTesting = composing
    }
    var lessonTrialMessageForTesting: String { feedbackLabel.stringValue }
    var lessonLayoutToWindowForTesting: Bool {
        guard let content, let window else { return false }
        let bounds = content.bounds
        let visible = content.subviews.filter { !$0.isHidden && $0.frame.width > 0 && $0.frame.height > 0 }
        return visible.allSatisfy { bounds.contains($0.frame) }
            && window.frame.height > 0 && scrollView.frame.height > 0
    }

    func renderLessonForTesting(progressURL: URL, light: Bool) -> NSBitmapImageRep? {
        prepareForTesting(progressURL: progressURL)
        enterLessonForTesting()
        guard let content else { return nil }
        if let appearance = NSAppearance(named: light ? .aqua : .darkAqua) {
            window?.appearance = appearance
            content.appearance = appearance
        }
        content.layoutSubtreeIfNeeded()
        content.displayIfNeeded()
        let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)
        if let rep { content.cacheDisplay(in: content.bounds, to: rep) }
        let mode = lessonMode
        if mode { exitLessonForTesting() }
        return rep
    }

    @discardableResult
    func specifyCharacterForTesting(_ raw: String, capability: String? = nil,
                                    preferShort: Bool? = nil) -> Bool {
        acceptSpecifiedCharacter(raw, capability: capability, preferShort: preferShort)
    }
    var reviewSpecifyFieldHiddenForTesting: Bool { reviewCharField.isHidden }
    func reviewSpecifyFieldTypeForTesting(_ text: String) {
        reviewCharField.stringValue = text
        refreshSpecifiedCapabilities(for: text)
        reviewCharSubmitted()
    }
    func reviewSpecifyFieldSetForTesting(_ text: String) {
        reviewCharField.stringValue = text
        refreshSpecifiedCapabilities(for: text)
    }
    var reviewSpecifiedCapabilityLabelsForTesting: [String] {
        (0..<reviewCapabilityControl.segmentCount).map {
            reviewCapabilityControl.label(forSegment: $0) ?? ""
        }
    }
    func reviewSelectSpecifiedCapabilityForTesting(_ index: Int) -> Bool {
        let options = specifiedCapabilityOptions(for: reviewCharField.stringValue)
        guard reviewCapabilityControl.isEnabled, options.indices.contains(index) else { return false }
        reviewCapabilityControl.selectedSegment = index
        reviewSpecifiedCapability = options[index].capability
        return true
    }
    func reviewCancelSpecifyForTesting() { cancelReviewSpecify() }
    var reviewSpecifyingForTesting: Bool { reviewSpecifying }
    var reviewAwaitingRetryForTesting: Bool { reviewAwaitingRetry && !reviewRetrySolved }
    var reviewExplanationAXForTesting: String { explanation.accessibilityLabel() ?? "" }
    var reviewAnswerHiddenForTesting: Bool { answerView.isHidden }
    var reviewPlanForTesting: [String] {
        reviewItems.map { "\($0.promptID)|\($0.capability)" }
    }
    var reviewCurrentCapabilityForTesting: String? {
        reviewIndex < reviewItems.count ? reviewItems[reviewIndex].capability : nil
    }
    var reviewExpectedAnswerForTesting: String {
        guard reviewIndex < reviewItems.count,
              let target = currentReviewTarget(reviewItems[reviewIndex]) else { return "" }
        return target.answer
    }
    func reviewSpecifyPressedForTesting() { reviewSpecifyPressed() }
    func reviewSetCapabilityForTesting(short: Bool) {
        let options = specifiedCapabilityOptions(for: reviewCharField.stringValue)
        if short, let index = options.firstIndex(where: { $0.capability != "code" }) {
            reviewCapabilityControl.selectedSegment = index
            reviewSpecifiedCapability = options[index].capability
        } else if !short, let index = options.firstIndex(where: { $0.capability == "code" }) {
            reviewCapabilityControl.selectedSegment = index
            reviewSpecifiedCapability = "code"
        }
    }
    func setWeakEnabledForTesting(_ enabled: Bool?) {
        weakEnabledOverrideForTesting = enabled
        syncWeakPreference()
    }
    func setReviewNowForTesting(_ now: Int?) { reviewNowOverrideForTesting = now }
    func setAnnouncementReceiverForTesting(_ receiver: ((String) -> Void)?) {
        announcementReceiverForTesting = receiver
    }
    var answerViewFocusedForTesting: Bool {
        (window?.firstResponder as AnyObject?) === answerView
    }
    var forwardButtonFocusedForTesting: Bool {
        (window?.firstResponder as AnyObject?) === forwardButton
    }
    var reviewCharFieldFocusedForTesting: Bool {
        guard let responder = window?.firstResponder else { return false }
        if (responder as AnyObject?) === reviewCharField { return true }
        if let editor = reviewCharField.currentEditor(), (responder as AnyObject?) === editor { return true }
        return false
    }
    var lessonTrialFocusedForTesting: Bool {
        guard let responder = window?.firstResponder else { return false }
        if (responder as AnyObject?) === lessonTrialField { return true }
        if let editor = lessonTrialField.currentEditor(), (responder as AnyObject?) === editor { return true }
        return false
    }
    var reviewSavePendingForTesting: Bool { reviewPending != nil || specialtyPendingReview != nil }
    var lessonSavePendingForTesting: Bool { !lessonPendingReviews.isEmpty }
    func rerenderReviewForTesting() { renderReview() }
    func rerenderLessonForTesting() { renderLesson() }
    func enterReviewForTesting() { enterReview() }
    func exitReviewForTesting() { exitReview() }
    var isReviewModeForTesting: Bool { reviewMode }
    var reviewQuestionForTesting: String { questionLabel.text }
    var reviewPromptForTesting: String { promptLabel.stringValue }
    var reviewFeedbackForTesting: String { feedbackLabel.stringValue }
    var reviewAnswerTextForTesting: String { answerView.text }
    var reviewItemCountForTesting: Int { reviewItems.count }
    func reviewTypeForTesting(_ letters: String) { typeForTesting(letters) }
    func reviewRevealForTesting() { revealReview() }
    func reviewAdvanceForTesting() { advanceReview() }

    func setLessonLongPromptForTesting(_ text: String) -> Bool {
        guard lessonMode else { return false }
        promptLabel.stringValue = text
        promptLabel.toolTip = text
        relayout()
        return lessonLayoutToWindowForTesting
    }
}

// MARK: - 工具栏（四个持久动作放窗口顶部；导航与看答案在内容区，ADR-362）

extension PracticeWindow: NSToolbarDelegate {
    private enum ToolbarID {
        static let course = NSToolbarItem.Identifier("practice.course")
        static let reset = NSToolbarItem.Identifier("practice.reset")
        static let export = NSToolbarItem.Identifier("practice.export")
        static let keymap = NSToolbarItem.Identifier("practice.keymap")
        static let passage = NSToolbarItem.Identifier("practice.passage")
        static let lesson = NSToolbarItem.Identifier("practice.lesson")
        static let review = NSToolbarItem.Identifier("practice.review")
        static let hand = NSToolbarItem.Identifier("practice.hand")
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [ToolbarID.lesson, ToolbarID.course, ToolbarID.review, ToolbarID.hand, ToolbarID.passage,
         .flexibleSpace, ToolbarID.keymap, ToolbarID.reset, ToolbarID.export]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: identifier)
        switch identifier {
        case ToolbarID.course:
            let menuItem = NSMenuToolbarItem(itemIdentifier: identifier)
            menuItem.label = "课程"
            menuItem.toolTip = "选择 L1–L5 课程起点"
            menuItem.image = NSImage(systemSymbolName: "list.bullet.rectangle",
                                     accessibilityDescription: "课程")
            menuItem.menu = makeCourseMenu()
            menuItem.toolTip = "选择 L1–L7 课程组"
            return menuItem
        case ToolbarID.reset:
            item.label = "重置进度"
            item.toolTip = "重置练习进度"
            item.image = NSImage(systemSymbolName: "arrow.counterclockwise",
                                 accessibilityDescription: "重置练习进度")
            item.target = self
            item.action = #selector(resetProgress)
        case ToolbarID.export:
            item.label = "进度文件"
            item.toolTip = "打开进度文件"
            item.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: "打开进度文件")
            item.target = self
            item.action = #selector(openProgress)
        case ToolbarID.review:
            item.label = "复习"
            item.toolTip = "复习到期、错题与薄弱字"
            item.image = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: "复习")
            item.target = self
            item.action = #selector(openReviewFromToolbar)
        case ToolbarID.lesson:
            item.label = "短课"
            item.toolTip = "从零开始：先学会打出「明天」"
            item.image = NSImage(systemSymbolName: "graduationcap", accessibilityDescription: "短课")
            item.target = self
            item.action = #selector(openLessonFromToolbar)
        case ToolbarID.passage:
            item.label = "文章跟打"
            item.toolTip = "打开文章跟打窗口"
            item.image = NSImage(systemSymbolName: "text.book.closed", accessibilityDescription: "文章跟打")
            item.target = self
            item.action = #selector(openPassage)
        case ToolbarID.hand:
            item.label = "手位"
            item.toolTip = "查看双手基准位置与移动提示（可跳过、可用自由指法）"
            item.image = NSImage(systemSymbolName: "hand.raised", accessibilityDescription: "手位")
            item.target = self
            item.action = #selector(toggleHandGuide(_:))
        case ToolbarID.keymap:
            item.label = "键位图"
            item.toolTip = "显示或隐藏键位字根图"
            item.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "键位图")
            item.target = self
            item.action = #selector(toggleKeymap(_:))
        default:
            return nil
        }
        return item
    }
}

/// 顶部起算的容器：文字与控件按"距顶部"排，避免出界。
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// 练习窗口：识别码题型答完后没有作答框持焦点，← / → / 空格 在窗口级兑底（ADR-362/371）。
/// ⌘W 由窗口关闭，不交给作答框当字母（ADR-477）。
private final class PracticePanel: NSWindow {
    var onKey: ((NSEvent) -> Bool)?

    private func isCloseCommand(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == [.command] else { return false }
        let text = (event.charactersIgnoringModifiers ?? "").lowercased()
        return event.keyCode == 13 || text == "w"
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if isCloseCommand(event) {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if isCloseCommand(event) {
            performClose(nil)
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.option) {
            super.keyDown(with: event)
            return
        }
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }
}
