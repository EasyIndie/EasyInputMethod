// 候选窗：纯代码绘制的无边框 NSPanel（不使用 Interface Builder）。
//
// 当前页候选共享渲染，超过屏幕宽度时自动竖排。
// ADR-165：输入码、极简候选与非激活分页；来源留在辅助标签，模式留在菜单。

import Cocoa
import CoreText

/// 候选内容分段（ADR-258，计时 schema3）。默认不启用，启用时由调用方注入计时闭包。
enum CandidatePhase: String {
    case state
    case measure
    case set
    case layout
}

/// Readable display only; candidate identity and commit text remain in ImeSession.
enum CandidateTextPresentation {
    private static var cache: [String: Bool] = [:]

    static func display(_ text: String, font: NSFont = .systemFont(ofSize: 17)) -> String {
        text.map { character in
            let value = String(character)
            let key = font.fontName + ":" + value
            let supported: Bool
            if let saved = cache[key] { supported = saved }
            else {
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: [.font: font]))
                let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
                supported = !runs.contains { run in
                    let attributes = CTRunGetAttributes(run) as NSDictionary
                    guard let fallback = attributes[kCTFontAttributeName] else { return false }
                    let name = CTFontCopyPostScriptName(fallback as! CTFont) as String
                    return name.lowercased().contains("lastresort")
                }
                if cache.count >= 256 { cache.removeAll(keepingCapacity: true) }
                cache[key] = supported
            }
            return supported ? value : "〔缺字 " + value.unicodeScalars.map { String(format: "U+%X", $0.value) }.joined(separator: "+") + "〕"
        }.joined()
    }
}

/// Colors used by custom text; resolve them in the view's actual appearance.
enum ImeAppearance {
    static func isHighContrast(_ appearance: NSAppearance) -> Bool {
        NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            || appearance.name == .accessibilityHighContrastAqua
            || appearance.name == .accessibilityHighContrastDarkAqua
    }

    static func applyTheme(to window: NSWindow) {
        let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        switch ImeConfig.string("appearance.theme") {
        case "light": window.appearance = NSAppearance(named: highContrast ? .accessibilityHighContrastAqua : .aqua)
        case "dark": window.appearance = NSAppearance(named: highContrast ? .accessibilityHighContrastDarkAqua : .darkAqua)
        default: window.appearance = nil
        }
    }

    static func secondaryTextColor(for appearance: NSAppearance, highContrast: Bool) -> NSColor {
        var resolved = NSColor.labelColor
        appearance.performAsCurrentDrawingAppearance {
            resolved = NSColor.labelColor.usingColorSpace(.sRGB) ?? .labelColor
        }
        return resolved.withAlphaComponent(highContrast ? 1 : 0.78)
    }
    static let secondaryText = NSColor(name: nil) { appearance in
        secondaryTextColor(for: appearance, highContrast: isHighContrast(appearance))
    }
    static func candidateBorderColor(highContrast: Bool) -> NSColor {
        highContrast ? NSColor.labelColor.withAlphaComponent(0.5) : .separatorColor
    }
    static let errorText = NSColor(name: nil) { appearance in
        if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
            return NSColor(srgbRed: 1, green: 0.6, blue: 0.6, alpha: 1)
        }
        return NSColor(srgbRed: 0.65, green: 0.1, blue: 0.1, alpha: 1)
    }

    static func contrast(_ foreground: NSColor, over background: NSColor) -> CGFloat {
        guard let fg = foreground.usingColorSpace(.sRGB), let bg = background.usingColorSpace(.sRGB) else { return 0 }
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func luminance(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGFloat {
            0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        let alpha = fg.alphaComponent
        let top = luminance(fg.redComponent * alpha + bg.redComponent * (1 - alpha),
            fg.greenComponent * alpha + bg.greenComponent * (1 - alpha),
            fg.blueComponent * alpha + bg.blueComponent * (1 - alpha))
        let bottom = luminance(bg.redComponent, bg.greenComponent, bg.blueComponent)
        return (max(top, bottom) + 0.05) / (min(top, bottom) + 0.05)
    }

    static func hoverBackground() -> NSColor {
        guard let bg = NSColor.windowBackgroundColor.usingColorSpace(.sRGB),
            let tint = NSColor.selectedContentBackgroundColor.usingColorSpace(.sRGB)
        else { return .windowBackgroundColor }
        return NSColor(srgbRed: bg.redComponent * 0.7 + tint.redComponent * 0.3,
            green: bg.greenComponent * 0.7 + tint.greenComponent * 0.3,
            blue: bg.blueComponent * 0.7 + tint.blueComponent * 0.3, alpha: 1)
    }

    static func opaqueSnapshot(_ image: NSBitmapImageRep, background: NSColor) -> NSBitmapImageRep? {
        guard let output = NSBitmapImageRep(bitmapDataPlanes: nil,
            pixelsWide: image.pixelsWide, pixelsHigh: image.pixelsHigh, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: output)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let bounds = NSRect(x: 0, y: 0, width: image.pixelsWide, height: image.pixelsHigh)
        background.setFill()
        bounds.fill()
        image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        return output
    }
}

/// 候选文字四周留白：悬停高亮覆盖 label 全框，文字通过 cell 的 drawingRect 内缩。
final class PaddedCandidateCell: NSTextFieldCell {
    static let horizontal: CGFloat = 6
    static let vertical: CGFloat = 2
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        guard rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.width.isFinite, rect.height.isFinite,
              rect.width >= 0, rect.height >= 0 else { return .zero }
        var rect = rect
        rect.size.width = max(0, rect.width - ((controlView as? CandidateLabel)?.badgeWidth ?? 0))
        return rect.insetBy(dx: min(Self.horizontal, rect.width / 2),
                            dy: min(Self.vertical, rect.height / 2))
    }
}

/// Click commits the pointed candidate; only keyboard focus receives a filled background.
final class CandidateLabel: NSTextField {
    var onClick: (() -> Void)?
    /// ADR-398：悬停即预览（学习区跟着鼠标走），不改变键盘高亮、不提交。
    var onHover: ((Bool) -> Void)?
    private(set) var isHovered = false
    private(set) var isKeyboardSelected = false
    private var hoverTrackingArea: NSTrackingArea?
    var marksPinyinStart = false {
        didSet { if marksPinyinStart != oldValue { needsDisplay = true } }
    }

    var badgeWidth: CGFloat { marksPinyinStart ? 22 : 0 }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard marksPinyinStart else { return }
        let x = min(bounds.width - badgeWidth,
                    PaddedCandidateCell.horizontal + ceil(attributedStringValue.size().width) + 5)
        let box = NSRect(x: x, y: floor((bounds.height - 16) / 2), width: 17, height: 16)
        NSColor.controlAccentColor.withAlphaComponent(0.16).setFill()
        NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
        let badge = "拼" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor.labelColor,
        ]
        let size = badge.size(withAttributes: attributes)
        badge.draw(at: NSPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2),
                   withAttributes: attributes)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUpLayer()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUpLayer()
    }

    private func setUpLayer() {
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.actions = ["backgroundColor": NSNull(), "borderColor": NSNull(), "borderWidth": NSNull()]
        setAccessibilityRole(.button)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func accessibilityPerformPress() -> Bool {
        guard let onClick, !isHidden else { return false }
        onClick()
        return true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    /// 悬停跟踪：`.inVisibleRect` 让系统在标签被复用/移动后自动更新区域。
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { setHovered(true) }
    override func mouseExited(with event: NSEvent) { setHovered(false) }

    /// 切换悬停高亮；重复设置同一状态不触发重绘。
    func setHovered(_ hovered: Bool) {
        guard isHovered != hovered else { return }
        isHovered = hovered
        paintSelection()
        onHover?(hovered)
    }

    func setKeyboardSelected(_ selected: Bool) {
        guard isKeyboardSelected != selected else { return }
        isKeyboardSelected = selected
        setAccessibilitySelected(selected)  // ADR-291：辅助技术可直接读 `AXSelected`
        paintSelection()
    }

    private func paintSelection() {
        guard wantsLayer else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let alpha: CGFloat = isKeyboardSelected ? 0.18 : 0
            layer?.backgroundColor = alpha > 0
                ? NSColor.selectedContentBackgroundColor.withAlphaComponent(alpha).cgColor : nil
            let showsHoverOutline = isHovered && !isKeyboardSelected
            layer?.borderWidth = showsHoverOutline ? 1 : 0
            layer?.borderColor = showsHoverOutline ? NSColor.secondaryLabelColor.cgColor : nil
        }
    }
    func refreshSelectionAppearance() { paintSelection() }
}

private final class CandidatePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class CandidatePageButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, !isHidden else { return false }
        performClick(nil)
        return true
    }
}

private final class CandidateDocument: NSView {
    override var isFlipped: Bool { true }
    weak var selectedCandidateView: NSView?

    override func accessibilitySelectedChildren() -> [Any]? {
        guard let selectedCandidateView, !selectedCandidateView.isHidden else { return [] }
        return [selectedCandidateView]
    }
}

/// ADR-291：辅助技术读到的是滚动区（`AXScrollArea`）而不是文档视图——文档视图不是 AX 元素，
/// 在它上面实现 `accessibilitySelectedChildren` 对 VoiceOver 完全不可见（报告207 实测）。
private final class CandidateScrollView: NSScrollView {
    weak var selectedCandidateView: NSView?

    override func accessibilitySelectedChildren() -> [Any]? {
        guard let selectedCandidateView, !selectedCandidateView.isHidden else { return [] }
        return [selectedCandidateView]
    }
}

/// ADR-291：把「该播报什么」抽成纯函数，便于离屏单测。
enum CandidateAnnouncement {
    static func text(
        input: String, previousInput: String,
        selectedIndex: Int, previousSelected: Int,
        pageIndex: Int, previousPage: Int, pageCount: Int,
        candidate: ImeCandidate?
    ) -> String? {
        guard let candidate else { return nil }
        // 新的一次组合由输入编码自身的值变化告知辅助技术，不重复播报。
        guard input == previousInput else { return nil }
        let pageChanged = pageIndex != previousPage
        guard selectedIndex != previousSelected || pageChanged else { return nil }
        let item = "第\(selectedIndex + 1)项，\(candidate.text)，\(candidate.source.label)"
        guard pageChanged else { return item }
        return "第\(pageIndex + 1)页，共\(pageCount)页，\(item)"
    }
}

/// Nonactivating teaching extension. It never owns an input session or commits text.
final class WubiLearningView: NSView {
    private var model: WubiLearning?
    private var identity = ""
    private var queryUnavailable = false
    private var expanded = false
    private var expandedCharacters: Set<Int> = []
    /// ADR-398：词内逐字焦点（键盘 Tab/⇧Tab 在同一次展开里换字）。
    private var focusedCharacter: Int?
    private var buttons: [String: NSButton] = [:]
    private var detailScroll: NSScrollView?
    private var detailOrigin = NSPoint.zero
    var onResize: (() -> Void)?
    override var isFlipped: Bool { true }
    var hasContent: Bool { model != nil }
    var expandedForTesting: Bool { expanded }

    /// 当前显示对象（候选文本）；离屏用例读它判断"学习区跟的是哪个候选"。
    private(set) var subject = ""

    func update(_ text: String?) {
        if text != identity {
            clearContent()
            detailOrigin = .zero
            identity = text ?? ""
            if text == nil { expanded = false }
            expandedCharacters.removeAll()
            focusedCharacter = nil
        }
        subject = text ?? ""
        guard let text else {
            update(model: nil)
            return
        }
        let result = WubiLearning.lookup(text)
        update(model: result ?? WubiLearning(code: nil, rule: "学习说明暂缺", characters: []),
               missing: result == nil)
    }

    /// 直接注入模型（离屏用例不走 `ime_wubi_learning`，避免依赖包内资源）。
    func update(model injected: WubiLearning?, missing: Bool = false) {
        queryUnavailable = missing && injected == nil
        model = injected
        isHidden = model == nil
        if model == nil { clearContent() }
    }

    var focusedCharacterForTesting: Int? { focusedCharacter }

    /// ADR-398：词内逐字（键盘 Tab/⇧Tab）。只有多字词才有意义。
    @discardableResult
    func focusCharacter(forward: Bool) -> Bool {
        guard let model, model.characters.count > 1 else { return false }
        let next: Int
        if let focusedCharacter {
            next = forward
                ? (focusedCharacter + 1) % model.characters.count
                : (focusedCharacter - 1 + model.characters.count) % model.characters.count
        } else {
            next = forward ? 0 : model.characters.count - 1
        }
        focusedCharacter = next
        expanded = true
        expandedCharacters = [next]
        onResize?()
        return true
    }

    private func clearContent(dropButtons: Bool = true) {
        func clear(_ view: NSView) {
            if let control = view as? NSControl { control.target = nil; control.action = nil }
            view.subviews.forEach(clear)
        }
        subviews.forEach { clear($0); $0.removeFromSuperview() }
        detailScroll = nil
        if dropButtons { buttons.removeAll() }
    }
    var detailOriginForTesting: NSPoint { detailScroll?.contentView.bounds.origin ?? .zero }
    func scrollDetailsForTesting(_ y: CGFloat) {
        guard let scroll = detailScroll, let document = scroll.documentView else { return }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, min(y, document.frame.height - scroll.contentSize.height))))
        scroll.reflectScrolledClipView(scroll.contentView)
    }
    var actionForTesting: NSButton? {
        func find(_ view: NSView) -> NSButton? {
            if let button = view as? NSButton { return button }
            return view.subviews.lazy.compactMap(find).first
        }
        return subviews.lazy.compactMap(find).first
    }
    var minimumContrastForTesting: CGFloat {
        func values(_ view: NSView) -> [CGFloat] {
            let own = (view as? NSTextField).map { [ImeAppearance.contrast($0.textColor ?? .labelColor, over: .windowBackgroundColor)] } ?? []
            return own + view.subviews.flatMap(values)
        }
        return values(self).min() ?? 100
    }

    @discardableResult
    private func label(_ text: String, in parent: NSView, x: CGFloat, y: CGFloat,
                       width: CGFloat, size: CGFloat = 11, mono: Bool = false,
                       strong: Bool = false) -> CGFloat {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = mono ? .monospacedSystemFont(ofSize: size, weight: strong ? .medium : .regular)
            : .systemFont(ofSize: size, weight: strong ? .semibold : .regular)
        label.textColor = ImeAppearance.secondaryText
        label.preferredMaxLayoutWidth = max(1, width)
        let height = max(size + 4, ceil(label.attributedStringValue.boundingRect(
            with: NSSize(width: max(1, width), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]).height) + 2)
        label.frame = NSRect(x: x, y: y, width: max(1, width), height: height)
        label.setAccessibilityLabel(text)
        parent.addSubview(label)
        return height
    }

    private func rootRow(_ roots: [WubiLearning.Root], in parent: NSView,
                         y: CGFloat, width: CGFloat) -> CGFloat {
        guard !roots.isEmpty else { return 0 }
        let cellWidth = min(52, max(32, width / CGFloat(roots.count)))
        var x: CGFloat = 0
        var rowY = y
        for root in roots {
            if x + cellWidth > width && x > 0 { x = 0; rowY += 42 }
            let column = NSView(frame: NSRect(x: x, y: rowY, width: cellWidth, height: 40))
            // Root/code are one accessible unit, preserving their correspondence.
            column.setAccessibilityElement(true)
            column.setAccessibilityRole(.group)
            column.setAccessibilityLabel("\(root.text)，键\(root.key)")
            let upper = NSTextField(labelWithString: root.text)
            upper.font = .systemFont(ofSize: root.text == "识别码" ? 11 : 15)
            upper.textColor = ImeAppearance.secondaryText
            upper.alignment = .center
            upper.frame = NSRect(x: 0, y: 18, width: cellWidth, height: 21)
            let lower = NSTextField(labelWithString: root.key)
            lower.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
            lower.textColor = ImeAppearance.secondaryText
            lower.alignment = .center
            lower.frame = NSRect(x: 0, y: 1, width: cellWidth, height: 16)
            upper.setAccessibilityElement(false); lower.setAccessibilityElement(false)
            column.setAccessibilityChildren([])
            column.addSubview(upper); column.addSubview(lower)
            parent.addSubview(column)
            x += cellWidth
        }
        return rowY - y + 42
    }

    private func button(_ title: String, x: CGFloat, y: CGFloat, width: CGFloat,
                        in parent: NSView, action: Selector, tag: Int = 0,
                        showsChevron: Bool = true) {
        let isCharacter = action == #selector(toggleCharacter(_:))
        let cacheKey = isCharacter ? "character-\(tag)" : "summary"
        let button = buttons[cacheKey] ?? NSButton()
        buttons[cacheKey] = button
        button.title = title
        button.target = self
        button.action = action
        button.isBordered = false
        button.font = .systemFont(ofSize: 11)
        button.refusesFirstResponder = true
        button.tag = tag
        button.alignment = isCharacter ? .left : .right
        let open = isCharacter ? expandedCharacters.contains(tag) : expanded
        if showsChevron {
            button.image = NSImage(systemSymbolName: open ? "chevron.down" : "chevron.right",
                                   accessibilityDescription: nil)
            button.imagePosition = .imageLeading
        } else {
            button.image = nil
        }
        button.imageScaling = .scaleProportionallyDown
        button.setAccessibilityValue(open ? "已展开" : "已收起")
        button.setAccessibilityLabel(title)
        button.frame = NSRect(x: x, y: y, width: width, height: 24)
        parent.addSubview(button)
    }

    /// 词组按"实际输入码对应到字"取格子：2 字各占 2 码、3 字第 3 字占 2 码、4 字以上第 4 位归末字。
    private func wordCells(_ model: WubiLearning) -> [(glyph: String, key: String)] {
        let characters = model.characters.map(\.text)
        guard let code = model.code?.uppercased(), code.count >= 2 else { return [] }
        let letters = Array(code)
        func letter(_ index: Int) -> String { index < letters.count ? String(letters[index]) : "" }
        switch characters.count {
        case 0:
            return []
        case 1:
            return [(characters[0], code)]
        case 2:
            guard letters.count >= 4 else { return [(characters[0], code)] }
            return [(characters[0], letter(0) + letter(1)), (characters[1], letter(2) + letter(3))]
        case 3:
            guard letters.count >= 4 else { return [(characters[0], code)] }
            return [(characters[0], letter(0)), (characters[1], letter(1)),
                    (characters[2], letter(2) + letter(3))]
        default:
            guard letters.count >= 4 else { return [(characters[0], code)] }
            return [(characters[0], letter(0)), (characters[1], letter(1)),
                    (characters[2], letter(2)), (characters[characters.count - 1], letter(3))]
        }
    }

    /// 两行布局（`docs/design/l3-hint.md`）：第一行"完整码 + 简码"，第二行"字根格 + 识别码两行"。
    /// 单字与词组同构，保证学习区高度稳定；候选窗本身零改动。
    func arrange(width: CGFloat, maxHeight: CGFloat) -> CGFloat {
        if let detailScroll { detailOrigin = detailScroll.contentView.bounds.origin }
        clearContent(dropButtons: false)
        guard let model, maxHeight >= 56 else { isHidden = true; return 0 }
        isHidden = false

        let single = model.characters.count == 1 ? model.characters.first : nil
        let hint = single.flatMap { LearningHints.hint(for: $0.text) }
        let code = hint?.code ?? model.code?.uppercased()
        let isWord = model.characters.count > 1
        let height: CGFloat = 76

        let separator = NSBox(frame: NSRect(x: 0, y: 0, width: width, height: 1))
        separator.boxType = .separator
        addSubview(separator)

        // ── 第一行：完整码（左）＋ 简码 / 拆解待核验 / 逐字（右）
        let codeLabel = NSTextField(labelWithString: "完整码")
        codeLabel.font = .systemFont(ofSize: 11)
        codeLabel.textColor = ImeAppearance.secondaryText
        codeLabel.frame = NSRect(x: 0, y: 8, width: 44, height: 18)
        addSubview(codeLabel)

        let codeField = NSTextField(labelWithString: code ?? (queryUnavailable ? "学习说明暂缺" : "五笔编码暂缺"))
        codeField.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .medium)
        codeField.textColor = ImeAppearance.secondaryText
        codeField.frame = NSRect(x: 46, y: 7, width: max(1, width - 150), height: 18)
        codeField.setAccessibilityLabel("完整码 " + (code ?? "暂缺"))
        addSubview(codeField)

        if isWord {
            button("逐字 ▸", x: max(0, width - 62), y: 4, width: 62, in: self,
                   action: #selector(toggleDetails), showsChevron: false)
        } else if let hint, hint.isPartial {
            let pending = NSTextField(labelWithString: "拆解待核验")
            pending.font = .systemFont(ofSize: 10)
            pending.textColor = .systemOrange
            pending.alignment = .right
            pending.frame = NSRect(x: max(0, width - 86), y: 9, width: 86, height: 16)
            pending.setAccessibilityLabel("拆解待核验")
            addSubview(pending)
        } else if let shortText = hint?.shortSummary {
            let label = NSTextField(labelWithString: shortText)
            label.font = .systemFont(ofSize: 10.5, weight: .medium)
            label.textColor = ImeAppearance.secondaryText
            label.alignment = .right
            label.frame = NSRect(x: max(0, width - 130), y: 9, width: 130, height: 16)
            label.setAccessibilityLabel(shortText)
            addSubview(label)
        }

        // ── 第二行：字根格子 + 识别码 / 规则
        let y: CGFloat = 34
        let cells: [(glyph: String, key: String)]
        if isWord {
            cells = wordCells(model)
        } else if let hint, !hint.roots.isEmpty {
            cells = hint.roots.map { ($0.glyph, $0.key) }
        } else {
            cells = (single?.roots ?? []).map { ($0.text, $0.key.uppercased()) }
        }

        let cellWidth = min(46, floor(width / CGFloat(max(1, cells.count + 1))))
        var cellX: CGFloat = 2
        for cell in cells.prefix(6) {
            let column = NSView(frame: NSRect(x: cellX, y: y, width: cellWidth, height: 40))
            column.setAccessibilityElement(true)
            column.setAccessibilityRole(.group)
            column.setAccessibilityLabel("\(cell.glyph)，键 \(cell.key)")
            let upper = NSTextField(labelWithString: cell.glyph)
            upper.font = .systemFont(ofSize: 15)
            upper.textColor = ImeAppearance.secondaryText
            upper.alignment = .center
            upper.frame = NSRect(x: 0, y: 18, width: cellWidth, height: 21)
            let lower = NSTextField(labelWithString: cell.key)
            lower.font = .monospacedSystemFont(ofSize: 11.5, weight: .medium)
            lower.textColor = NSColor.labelColor
            lower.alignment = .center
            lower.frame = NSRect(x: 0, y: 1, width: cellWidth, height: 16)
            upper.setAccessibilityElement(false); lower.setAccessibilityElement(false)
            column.setAccessibilityChildren([])
            column.addSubview(upper); column.addSubview(lower)
            addSubview(column)
            cellX += cellWidth
        }

        // 识别码两行（字母大写）；旧数据退化为规则文本
        if let recognition = hint?.recognition {
            let title = "识别码"
            let description = ((hint?.isPartial ?? false) ? "参考 · " : "") + recognition.stroke + " · " + recognition.structure + "结构"
            let upper = NSTextField(labelWithString: title)
            upper.font = .systemFont(ofSize: 11, weight: .medium)
            upper.alignment = .center
            upper.frame = NSRect(x: cellX, y: y + 3, width: cellWidth, height: 16)
            upper.toolTip = title + "：" + description
            upper.setAccessibilityLabel(title + "：" + description)
            addSubview(upper)
            let lower = NSTextField(labelWithString: recognition.letter)
            lower.font = .monospacedSystemFont(ofSize: 11.5, weight: .medium)
            lower.alignment = .center
            lower.frame = NSRect(x: cellX, y: y + 23, width: cellWidth, height: 16)
            lower.setAccessibilityLabel("识别码字母 " + recognition.letter)
            addSubview(lower)
            let start = cellX + cellWidth + 6
            let note = NSTextField(labelWithString: description)
            note.font = .systemFont(ofSize: 11)
            note.textColor = ImeAppearance.secondaryText
            note.frame = NSRect(x: start, y: y + 3, width: max(0, width - start), height: 16)
            note.isHidden = note.fittingSize.width > note.frame.width
            note.setAccessibilityElement(false)
            addSubview(note)
        } else if let single, let rule = single.rule, !isWord {
            let detailX = cellX + 8
            let text = NSTextField(labelWithString: rule)
            text.font = .systemFont(ofSize: 10.5)
            text.textColor = ImeAppearance.secondaryText
            text.usesSingleLineMode = true
            text.lineBreakMode = .byTruncatingTail
            text.frame = NSRect(x: detailX, y: y + 6, width: max(60, width - detailX), height: 16)
            text.setAccessibilityLabel(rule)
            addSubview(text)
        }

        // 词的"逐字拆分"展开区（保持原行为，位置在第二行下方）
        if isWord, expanded {
            var offset: CGFloat = 0
            let inner = max(1, width - 16)
            let scroll = NSScrollView()
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            let document = LearningDetailsView()
            for (index, item) in model.characters.enumerated() {
                let open = expandedCharacters.contains(index)
                let heading = "\(item.text)" + (open ? "" : "  \(item.code?.uppercased() ?? "编码暂缺")")
                button(heading, x: 0, y: offset, width: inner, in: document,
                       action: #selector(toggleCharacter(_:)), tag: index)
                offset += 27
                if open {
                    offset += label("完整码 \(item.code?.uppercased() ?? "暂缺")   \(item.rule ?? "拆字说明暂缺")",
                                    in: document, x: 12, y: offset, width: inner - 12)
                    if item.roots.isEmpty {
                        offset += label("拆字说明暂缺", in: document, x: 12, y: offset, width: inner - 12)
                    } else {
                        offset += rootRow(item.roots.map { WubiLearning.Root(text: $0.text, key: $0.key) },
                                          in: document, y: offset, width: inner)
                    }
                    offset += 5
                }
            }
            let available = max(0, min(137, maxHeight - y - 44))
            if available > 20 {
                scroll.frame = NSRect(x: 0, y: y + 40, width: width, height: available)
                document.frame = NSRect(x: 0, y: 0, width: inner, height: offset)
                scroll.documentView = document
                addSubview(scroll)
                detailScroll = scroll
                scroll.tile()
                let origin = NSPoint(x: 0, y: max(0, min(detailOrigin.y, offset - available)))
                scroll.contentView.scroll(to: origin)
                scroll.reflectScrolledClipView(scroll.contentView)
                return min(maxHeight, y + 40 + available + 4)
            }
        }
        return min(maxHeight, height)
    }

    @objc private func toggleDetails() { expanded.toggle(); onResize?() }
    @objc private func toggleCharacter(_ sender: NSButton) {
        if expandedCharacters.contains(sender.tag) { expandedCharacters.remove(sender.tag) }
        else { expandedCharacters.insert(sender.tag) }
        onResize?()
    }
    func toggleForTesting() { toggleDetails() }
    func toggleCharacterForTesting(_ index: Int) { let button = NSButton(); button.tag = index; toggleCharacter(button) }
}
private final class LearningDetailsView: NSView {
    override var isFlipped: Bool { true }
}

/// 候选窗顶部右侧的状态摘要；单字芯片，压缩到不抢候选与翻页的注意力。
struct CandidateStatus: Equatable {
    var mode: String
    var fullWidth: Bool
    var traditional: Bool
    var chinesePunctuation: Bool

    /// 两字状态 + 标点符号；学习区不在这里显示（下方学习区本身就是状态）。
    ///
    /// 不显示中英芯片（ADR-303）：候选窗只在组合态出现，而组合只可能在中文输入下产生
    /// （英文模式每键立即上屏、不建缓冲区），所以这枚芯片永远是「中文」，纯占位置。
    /// 中英切换的反馈由 HUD 承担，屏幕阅读器仍能听到「语言：中文/英文」。
    var chips: [(text: String, active: Bool)] {
        [
            (mode == "wubi" ? "五笔" : mode == "pinyin" ? "拼音" : "混输", mode != "mixed"),
            (fullWidth ? "全角" : "半角", fullWidth),
            (traditional ? "繁体" : "简体", traditional),
            (chinesePunctuation ? "。" : ".", !chinesePunctuation),
        ]
    }

    func accessibilityLabel(for text: String) -> String {
        switch text {
        case "混输", "五笔", "拼音": return "输入模式：" + text
        case "全角", "半角": return "宽度：" + text
        case "简体", "繁体": return "字形：" + text
        case "。": return "标点：中文标点"
        case ".": return "标点：英文标点"
        default: return text
        }
    }
}

/// 芯片行：只读、不接收鼠标；宽度由内容决定，右对齐到翻页区左侧。
final class CandidateStateStrip: NSView {
    static let chipHeight: CGFloat = 16
    static let spacing: CGFloat = 3
    private var chips: [(text: String, active: Bool)] = []
    private let labels = (0..<6).map { _ in NSTextField(labelWithString: "") }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        for label in labels {
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.alignment = .center
            label.usesSingleLineMode = true
            label.lineBreakMode = .byClipping
            label.wantsLayer = true
            label.layer?.cornerRadius = 5
            label.layer?.actions = ["backgroundColor": NSNull()]
            label.isHidden = true
            addSubview(label)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func update(_ status: CandidateStatus) {
        chips = status.chips
        for (index, label) in labels.enumerated() {
            guard index < chips.count else {
                label.isHidden = true
                continue
            }
            let chip = chips[index]
            label.stringValue = chip.text
            label.isHidden = false
            label.setAccessibilityElement(true)
            label.setAccessibilityRole(.staticText)
            label.setAccessibilityLabel(status.accessibilityLabel(for: chip.text))
            label.toolTip = label.accessibilityLabel()
        }
        layoutChips()
    }

    var preferredWidth: CGFloat {
        chips.reduce(0) { $0 + chipWidth($1.text) } + CGFloat(max(0, chips.count - 1)) * Self.spacing
    }

    private func chipWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium)]).width) + 12
    }

    private func layoutChips() {
        var x: CGFloat = 0
        for (index, chip) in chips.enumerated() {
            let width = chipWidth(chip.text)
            labels[index].frame = NSRect(x: x, y: 0, width: width, height: Self.chipHeight)
            x += width + Self.spacing
        }
    }

    func paint(for appearance: NSAppearance) {
        appearance.performAsCurrentDrawingAppearance {
            for (index, label) in labels.enumerated() where index < chips.count {
                let active = chips[index].active
                label.textColor = active ? .labelColor : ImeAppearance.secondaryText
                label.layer?.backgroundColor = active
                    ? NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
                    : NSColor.clear.cgColor
            }
        }
    }

    var chipTextsForTesting: [String] { chips.map(\.text) }
    var chipFramesForTesting: [NSRect] { labels.prefix(chips.count).map(\.frame) }
}

final class CandidateWindow: NSObject {
    private let panel: CandidatePanel
    private let inputLabel = NSTextField(labelWithString: "")
    private let learningView = WubiLearningView()
    private var learningAnchor: (NSRect, NSRect)?
    private let pageLabel = NSTextField(labelWithString: "")
    private let stateStrip = CandidateStateStrip()
    private var status: CandidateStatus?
    private let hintLabel = NSTextField(labelWithString: "")
    private let warningLabel = NSTextField(labelWithString: "")
    private let previousButton = CandidatePageButton()
    private let nextButton = CandidatePageButton()
    private let scrollView = CandidateScrollView()
    private let document = CandidateDocument()
    /// 分段计时闭包；nil 时零开销（ADR-258）。
    var phaseTiming: ((CandidatePhase, () -> Void) -> Void)?

    private func timed(_ phase: CandidatePhase, _ body: () -> Void) {
        if let phaseTiming {
            phaseTiming(phase, body)
        } else {
            body()
        }
    }

    private var labels: [CandidateLabel] = []
    private var renderedCount = 0
    private var pageIndex = 0
    private var pageCount = 0
    private var selectedIndex = 0
    /// ADR-291：上一次的组入文本/选中项/页码，用于判定该不该播报。
    private var announcedInput = ""
    private var announcedSelected = 0
    private var announcedPage = 0
    private var lastAnnouncement: (text: String, at: Date)?
    /// 本次组合是否已经播报过输入编码（ADR-300）：只在组合开始时报一次。
    private var announcedSessionStart = false
    var observeAnnouncement: ((String) -> Void)?
    private var themeTimer: Timer?
    private var available = NSSize(width: 640, height: 800)
    private var arrangedSize: NSSize?
    private var input = ""
    private var hint: String?
    private var showsNavigationHint = false
    private(set) var isVertical = false
    /// ADR-398：⌥1–9（主键盘数字行与小键盘）= 只把焦点移到第 N 项（学习区随之显示拆字），不提交。
    ///
    /// 只认"**只有 ⌥**"的组合：带 ⌘/⌃/⇧ 的交回系统；不组合时不拦截（⌥5 仍是 ∞）。越界由调用方吞掉，
    /// 避免 `⌥5` 作为符号打进客户端并打断组合。
    static func previewIndex(for event: NSEvent) -> Int? {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard flags == .option else { return nil }
        switch event.keyCode {
        case 18: return 0
        case 19: return 1
        case 20: return 2
        case 21: return 3
        case 23: return 4
        case 22: return 5
        case 26: return 6
        case 28: return 7
        case 25: return 8
        case 83: return 0
        case 84: return 1
        case 85: return 2
        case 86: return 3
        case 87: return 4
        case 88: return 5
        case 89: return 6
        case 91: return 7
        case 92: return 8
        default: return nil
        }
    }

    /// ADR-397：本组合内一旦判成竖排就锁住，翻页换了候选也不突变回横排。
    /// 只在「输入变了（新组合）」或「可用宽度变了（屏幕/布局真的变了）」时重新判定。
    private var pinnedVertical = false
    /// ADR-398：鼠标悬停中的候选（预览拆字用）；离开后回到键盘高亮。
    private var hoveredIndex: Int?
    private var warning: String?

    /// 浏览轴跟随实际排版（ADR-233）；**另一根轴负责翻页**（ADR-395），不再只是空消费。
    var navigationHint: String {
        let selection = isVertical ? "↑↓" : "←→"
        let paging = isVertical ? "←→" : "↑↓"
        // ADR-398：学习区开着时才提示"⌥1–9 只看"，否则按键没有意义、白占宽度。
        let preview = learningEnabled() ? " · ⌥1–9看拆字" : ""
        return "\(selection)浏览 · \(paging)翻页 · 空格确认 · 数字直选\(preview)"
    }

    /// ADR-291：向辅助技术播报；250ms 内同一条文本不重播，避免面板重排连播。
    private func announce(_ text: String, element: Any? = nil) {
        let now = Date()
        if let lastAnnouncement, lastAnnouncement.text == text,
           now.timeIntervalSince(lastAnnouncement.at) < 0.25 { return }
        lastAnnouncement = (text, now)
        observeAnnouncement?(text)
        if element == nil {
            guard panel.isVisible, renderedCount > 0 else { return }
        }
        NSAccessibility.post(element: element ?? document, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    /// 离屏套件用：本进程内实际发出的播报文本序列（`AXAnnouncementRequested` 只投递给辅助技术，观察器收不到）。

    /// ADR-291：上屏后播报（此时面板已隐藏，发在 App 元素上）。
    func announceCommitted(_ text: String) {
        guard !text.isEmpty else { return }
        announce("\(text)，已上屏", element: NSApp)
    }

    /// Use the axis of the last rendered layout, shared by preview and IMK.
    func navigationDelta(for event: NSEvent) -> Int? {
        guard event.type == .keyDown,
            event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        else { return nil }
        switch event.keyCode {
        case isVertical ? 126 : 123: return -1
        case isVertical ? 125 : 124: return 1
        default: return nil
        }
    }

    /// 与 `navigationDelta` 互补：当前布局**不用于浏览**的那根轴负责翻页（ADR-395）。
    ///
    /// 竖排时 ↑↓ 浏览、←→ 翻页；横排时 ←→ 浏览、↑↓ 翻页。原本被"只消费以保护预编辑"
    /// 吃掉的那两根键因此有了明确用途，页边界仍不循环（`Session::page` 自行夹紧）。
    func pageDelta(for event: NSEvent) -> Int? {
        guard event.type == .keyDown,
            event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        else { return nil }
        switch event.keyCode {
        case isVertical ? 123 : 126: return -1
        case isVertical ? 124 : 125: return 1
        default: return nil
        }
    }

    var onSelect: ((Int) -> Void)?
    var onPage: ((Int) -> Void)?
    var frame: NSRect { panel.frame }
    var isVisible: Bool { panel.isVisible }
    /// A following candidate update can complete the shared layout in the same call stack.
    func updateStatus(_ status: CandidateStatus, relayout: Bool = true) {
        guard self.status != status else { return }
        self.status = status
        stateStrip.update(status)
        if relayout { arrange() }
    }
    /// 芯片数量/宽度变化后按最近一次光标与屏幕重新定位。
    func refreshLayout() {
        arrangedSize = nil
        guard let (caret, area) = learningAnchor else { return }
        layout(at: caret, within: area)
    }
    var stateChipsForTesting: [String] { stateStrip.chipTextsForTesting }
    var stateStripFrameForTesting: NSRect { stateStrip.frame }
    var inputFrameForTesting: NSRect { inputLabel.frame }
    var displayedInput: String { inputLabel.stringValue }
    var displayedHintForTesting: String { hintLabel.stringValue }
    var displayedWarning: String? { warningLabel.isHidden ? nil : warningLabel.stringValue }
    var pinyinStartForTesting: Int? { labels.prefix(renderedCount).firstIndex { $0.marksPinyinStart } }
    var displayedCandidateTexts: [String] { labels.prefix(renderedCount).map(\.stringValue) }
    var candidateAccessibilityLabelsForTesting: [String] { labels.prefix(renderedCount).map { $0.accessibilityLabel() ?? "" } }
    var configuredAppearanceForTesting: NSAppearance.Name? { panel.appearance?.name }
    var pageStateForTesting: (visible: Bool, previous: Bool, next: Bool, text: String) {
        (!pageLabel.isHidden, previousButton.isEnabled, nextButton.isEnabled, pageLabel.stringValue)
    }
    var selectedCandidateIndexForTesting: Int { selectedIndex }
    /// ADR-291：容器必须自己是 AX 元素。否则 `AXSelectedChildren` 与播报都发在一个不可见元素上，
    /// 辅助技术收不到（报告207：0.1.14 首次装机就是踩了这个）。
    var candidateContainerIsAccessibilityElementForTesting: Bool { document.isAccessibilityElement() }
    var accessibilitySelectedCandidatesForTesting: [String] {
        (document.accessibilitySelectedChildren() ?? []).compactMap { ($0 as? NSView)?.accessibilityLabel() }
    }
    var keyboardSelectedCandidatesForTesting: [Int] {
        labels.prefix(renderedCount).enumerated().compactMap { $0.element.isKeyboardSelected ? $0.offset : nil }
    }
    var pageFramesForTesting: [NSRect] { [previousButton.frame, pageLabel.frame, nextButton.frame] }
    var scrollingForTesting: Bool { scrollView.hasVerticalScroller }
    var permitsKeyboardFocusForTesting: Bool { panel.canBecomeKey || panel.canBecomeMain }
    var collectionBehaviorForTesting: NSWindow.CollectionBehavior { panel.collectionBehavior }
    func candidateFontForTesting(at index: Int) -> NSFont? {
        guard index >= 0, index < renderedCount else { return nil }
        return labels[index].attributedStringValue.attribute(.font, at: labels[index].attributedStringValue.length - 1, effectiveRange: nil) as? NSFont
    }

    override init() {
        panel = CandidatePanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 40),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        // 报告 333：候选窗必须「跟着当前 Space 走」，否则全屏 App 里字打进去了、候选框却留在桌面 Space：
        // - `.fullScreenAuxiliary`：SDK 原话 "Windows with this collection behavior can be shown with the
        //   fullscreen window"，缺它面板进不了别人的原生全屏 Space（HUD 一直有这一位，所以同一个 Space 里
        //   HUD 能显示、候选窗不能）；
        // - `.moveToActiveSpace`：面板**每次显示时**都挪到当前活跃 Space。真机日志里 Lark 全屏时
        //   `isVisible=true onActiveSpace=false`（面板在旧 Space），Herdr 全屏时却是 true——差的就是这一步；
        // - 不用 `.stationary`：它的语义是「像桌面窗口一样定住」，正是把面板钉在旧 Space 的原因。
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 8
        container.layer?.borderWidth = 1
        container.layer?.actions = ["backgroundColor": NSNull(), "borderColor": NSNull()]
        panel.contentView = container
        for field in [inputLabel, pageLabel, hintLabel, warningLabel] {
            field.usesSingleLineMode = true
            field.lineBreakMode = .byTruncatingMiddle
            container.addSubview(field)
        }
        container.addSubview(stateStrip)
        inputLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        inputLabel.textColor = .labelColor
        inputLabel.setAccessibilityLabel("输入编码")
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        pageLabel.alignment = .center
        pageLabel.textColor = ImeAppearance.secondaryText
        hintLabel.font = .systemFont(ofSize: 11)
        hintLabel.textColor = ImeAppearance.secondaryText
        warningLabel.font = .systemFont(ofSize: 11)
        warningLabel.textColor = ImeAppearance.errorText
        for (button, symbol, title, action) in [
            (previousButton, "chevron.left", "上一页", #selector(previousPage)),
            (nextButton, "chevron.right", "下一页", #selector(nextPage)),
        ] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
                .withSymbolConfiguration(.init(pointSize: 12.5, weight: .medium))
            button.title = button.image == nil ? title : ""
            button.isBordered = false
            button.refusesFirstResponder = true
            button.controlSize = .small
            button.target = self
            button.action = action
            button.setAccessibilityLabel(title)
            container.addSubview(button)
        }
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.autohidesScrollers = true
        scrollView.hasHorizontalScroller = false
        scrollView.setAccessibilityHelp("内容较长时可滚动查看全部候选，数字序号保持不变")
        scrollView.documentView = document
        // ADR-291：文档视图默认不是 AX 元素，候选按钮会被滚动区“拍平”，
        // 于是在它上面暴露的 AXSelectedChildren 对辅助技术不可见（报告207 实测）。
        document.setAccessibilityElement(true)
        document.setAccessibilityRole(.group)
        document.setAccessibilityLabel("候选字词")
        container.addSubview(scrollView)
        container.addSubview(learningView)
        learningView.onResize = { [weak self] in
            self?.refreshLayout()
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(displayOptionsChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        // Warm native Chinese font layout without showing a window.
        update(candidates: [ImeCandidate(text: "萤火虫", code: "", source: .codeTable, isPrefix: false)])
        update(candidates: [])
    }

    deinit { themeTimer?.invalidate(); NSWorkspace.shared.notificationCenter.removeObserver(self) }
    @objc private func displayOptionsChanged() { refreshAppearance() }

    private func startThemeTimer() {
        guard themeTimer == nil else { return }
        themeTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            // 报告 327 / P1-W1：定时器是唯一「没有任何事件也会跑」的地方，先自查可见性不变量再重绘。
            // 以前只重绘，于是任何漏掉 hide() 的路径都会让面板以 .popUpMenu 层永久浮在桌面上。
            self?.enforceVisibilityInvariant()
            self?.refreshAppearance()
        }
    }

    func refreshAppearance() {
        ImeAppearance.applyTheme(to: panel)
        paintResolvedAppearance()
    }
    func setAppearanceForTesting(_ appearance: NSAppearance) {
        panel.appearance = appearance
        paintResolvedAppearance()
    }
    private func paintResolvedAppearance() {
        panel.effectiveAppearance.performAsCurrentDrawingAppearance {
            panel.contentView?.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            panel.contentView?.layer?.borderColor = ImeAppearance.candidateBorderColor(highContrast: ImeAppearance.isHighContrast(panel.effectiveAppearance)).cgColor
            for label in labels.prefix(renderedCount) where label.isHovered {
                label.refreshSelectionAppearance()
            }
            for label in labels.prefix(renderedCount) where !label.isHovered {
                label.refreshSelectionAppearance()
            }
            stateStrip.paint(for: panel.effectiveAppearance)
        }
    }

    private static func render(index: Int, selected: Bool, _ candidate: ImeCandidate) -> NSAttributedString {
        let number = "\(index + 1)"
        let weight: NSFont.Weight = selected ? .semibold : .regular
        let ordinalFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: weight)
        let text = NSMutableAttributedString(string: number, attributes: [
            .font: ordinalFont,
            .foregroundColor: ImeAppearance.secondaryText,
        ])
        let prefixWidth = ((number + " ") as NSString).size(withAttributes: [.font: ordinalFont]).width
        text.append(NSAttributedString(string: " ", attributes: [.font: ordinalFont,
            .kern: max(0, 20 - prefixWidth), .foregroundColor: ImeAppearance.secondaryText]))
        text.append(NSAttributedString(string: CandidateTextPresentation.display(candidate.text, font: .systemFont(ofSize: 17, weight: weight)), attributes: [
            .font: NSFont.systemFont(ofSize: 17, weight: weight),
            .foregroundColor: NSColor.labelColor,
        ]))
        return text
    }

    func update(candidates: [ImeCandidate], pageIndex: Int = 0, pageCount: Int = 1,
                selectedIndex: Int = 0,
                input: String = "", hint: String? = nil, showsNavigationHint: Bool = false,
                warning: String? = nil, relayout: Bool = true) {
        refreshAppearance()
        let previousInput = self.input
        if candidates.isEmpty || previousInput != input {
            // 新的一次组合（或收窗）：允许重新判定横/竖排。
            pinnedVertical = false
        }
        timed(.state) {
        self.input = candidates.isEmpty ? "" : input
        self.hint = candidates.isEmpty ? nil : hint
        self.showsNavigationHint = !candidates.isEmpty && showsNavigationHint
        self.warning = candidates.isEmpty ? nil : warning
        self.pageCount = candidates.isEmpty ? 0 : max(1, pageCount)
        self.pageIndex = min(max(0, pageIndex), max(0, self.pageCount - 1))
        self.selectedIndex = candidates.isEmpty ? 0 : min(max(0, selectedIndex), candidates.count - 1)
        if candidates.isEmpty { hoveredIndex = nil }
        currentCandidates = candidates
        refreshLearning(candidates)
        inputLabel.stringValue = self.input
        inputLabel.toolTip = self.input
        inputLabel.setAccessibilityValue(self.input)
        hintLabel.stringValue = self.hint ?? ""
        hintLabel.toolTip = self.hint
        hintLabel.setAccessibilityLabel(self.hint)
        warningLabel.stringValue = self.warning == nil ? "" : "繁体不可用，当前简体"
        warningLabel.toolTip = self.warning
        warningLabel.setAccessibilityLabel(self.warning)
        pageLabel.stringValue = self.pageCount > 1 ? "\(self.pageIndex + 1)/\(self.pageCount)" : ""
        pageLabel.setAccessibilityLabel("第\(self.pageIndex + 1)页，共\(self.pageCount)页")
        for label in labels.dropFirst(candidates.count) {
            label.onClick = nil
            label.setAccessibilityElement(false)
            label.isHidden = true
        }
        }
        let pinyinStart = candidates.contains { $0.source == .codeTable }
            ? candidates.firstIndex { $0.source == .pinyin } : nil
        for (index, candidate) in candidates.enumerated() {
            if index == labels.count {
                let label = CandidateLabel(labelWithString: "")
                label.cell = PaddedCandidateCell(textCell: "")
                label.isEditable = false
                label.isBordered = false
                label.drawsBackground = false
                label.alignment = .left
                labels.append(label)
                document.addSubview(label)
            }
            let label = labels[index]
            label.marksPinyinStart = index == pinyinStart
            label.isHidden = false
            let selected = index == self.selectedIndex
            var visibleText = ""
            var missing = false
            timed(.measure) {
                label.font = .systemFont(ofSize: 17, weight: selected ? .semibold : .regular)
                label.attributedStringValue = Self.render(index: index, selected: selected, candidate)
                visibleText = CandidateTextPresentation.display(candidate.text, font: label.font ?? .systemFont(ofSize: 17))
                missing = visibleText != candidate.text
            }
            timed(.set) {
                let detail = missing ? "系统字体缺字；选择仍输入原字符" : candidate.source.label
                label.toolTip = "\(visibleText) · \(detail)"
                label.setAccessibilityElement(true)
                label.setAccessibilityLabel("第\(index + 1)项，\(visibleText)，\(candidate.source.label)\(missing ? "，" + detail : "")\(selected ? "，键盘焦点" : "")\(index == 0 ? "，首选" : "")")
                label.onClick = { [weak self] in self?.onSelect?(index) }
                label.onHover = { [weak self] inside in
                    self?.hoverChanged(index: index, inside: inside)
                }
                label.setKeyboardSelected(selected)
                label.setAccessibilitySelected(selected)
                label.setHovered(false)
            }
        }
        // ADR-291：选中项/翻页变化时主动播报，并告知辅助技术选中项已变。
        let current = candidates.indices.contains(selectedIndex) ? candidates[selectedIndex] : nil
        if let current,
           let announcement = CandidateAnnouncement.text(
                input: self.input, previousInput: announcedInput,
                selectedIndex: selectedIndex, previousSelected: announcedSelected,
                pageIndex: self.pageIndex, previousPage: announcedPage,
                pageCount: self.pageCount, candidate: current)
        {
            announce(announcement)
            NSAccessibility.post(element: document, notification: .selectedChildrenChanged)
        }
        announcedInput = self.input
        announcedSelected = selectedIndex
        announcedPage = self.pageIndex
        // ADR-300：新的一次组合由**显式播报**告知辅助技术。
        // 只挂 AXValueChanged 时 VoiceOver 不会读出编码（报告216 §9.1 的 AX 流水里没有编码播报）。
        if candidates.isEmpty {
            announcedSessionStart = false
        } else if !announcedSessionStart, !self.input.isEmpty {
            announcedSessionStart = true
            announce("编码 \(self.input)")
        }
        let selectedView = labels.indices.contains(selectedIndex) ? labels[selectedIndex] : nil
        document.selectedCandidateView = selectedView
        scrollView.selectedCandidateView = selectedView
        renderedCount = candidates.count
        // 不变量 2：内容清空即收窗（relayout=false 是 hide() 的路径，此时面板已 orderOut，不会重复计数）。
        if candidates.isEmpty { enforceVisibilityInvariant() }
        if relayout {
            timed(.layout) { arrange() }
        } else {
            // Only hide uses this path: revoke actions now, defer invisible geometry.
            arrangedSize = nil
            pageLabel.isHidden = true
            previousButton.isHidden = true
            nextButton.isHidden = true
            previousButton.isEnabled = false
            nextButton.isEnabled = false
            inputLabel.isHidden = true
            hintLabel.isHidden = true
            warningLabel.isHidden = true
            stateStrip.isHidden = true
        }
    }

    @objc private func previousPage() {
        guard pageCount > 1, pageIndex > 0 else { return }
        onPage?(-1)
    }
    @objc private func nextPage() {
        guard pageCount > 1, pageIndex + 1 < pageCount else { return }
        onPage?(1)
    }

    /// 学习区显示谁：优先鼠标悬停项（预览），否则键盘高亮项；学习区关闭时传 nil。
    /// 离屏用例可以强制开关，避免依赖（或写入）用户的真实配置。
    var learningEnabledOverrideForTesting: Bool?

    private func learningEnabled() -> Bool {
        learningEnabledOverrideForTesting ?? ImeConfig.bool("candidate.show_wubi_learning")
    }

    private func refreshLearning(_ candidates: [ImeCandidate]) {
        guard learningEnabled(), !candidates.isEmpty else {
            learningView.update(nil)
            return
        }
        let index = min(max(hoveredIndex ?? selectedIndex, 0), candidates.count - 1)
        learningView.update(candidates[index].text)
    }

    /// ADR-398：悬停即预览拆字（不改键盘高亮、不提交）；离开后回到高亮项。
    private func hoverChanged(index: Int, inside: Bool) {
        let next = inside ? index : nil
        guard hoveredIndex != next else { return }
        hoveredIndex = next
        refreshLearning(currentCandidates)
        // 学习区高度可能变了：重新排版（位置仍由 CaretPlacement 决定）。
        if learningEnabled() { arrange() }
    }

    private var currentCandidates: [ImeCandidate] = []

    /// ADR-398：词内逐字拆字键盘化（Tab / ⇧Tab）；只有多字词才消费。
    func focusNextLearningCharacter(forward: Bool) -> Bool {
        learningView.focusCharacter(forward: forward)
    }

    var learningSubjectForTesting: String { learningView.subject }
    /// 离屏用例模拟鼠标进出某一项（走与真实悬停同一条路径）。
    func hoverCandidateForTesting(_ index: Int?) {
        if let index { hoverChanged(index: index, inside: true) } else { hoverChanged(index: 0, inside: false) }
    }
    var learningFocusedCharacterForTesting: Int? { learningView.focusedCharacterForTesting }

    private func arrange() {
        defer { arrangedSize = available }
        let margin: CGFloat = 16
        let maxWidth = max(1, min(640, available.width))
        let innerLimit = max(1, maxWidth - margin * 2)
        let visible = Array(labels.prefix(renderedCount))
        let widths = visible.map { ceil($0.attributedStringValue.size().width) + 2 * PaddedCandidateCell.horizontal + 2 + $0.badgeWidth }
        let horizontalWidth = widths.reduce(0, +) + CGFloat(max(0, renderedCount - 1)) * 14
        // ADR-397：装不下就必须竖排；装得下也保持本组合已定的竖排（翻页不突变）。
        // 锁定只对**正在组合**的输入生效——空输入（无组合/列表回显）不锁，否则一次窄排版会把
        // 后续无关的候选集也钉成竖排（预览与离屏用例都靠这条保持"排版跟随真实宽度"）。
        let canPin = !input.isEmpty
        let vertical = horizontalWidth > innerLimit || (canPin && pinnedVertical)
        isVertical = vertical
        if vertical && canPin { pinnedVertical = true }
        let displayedHint = showsNavigationHint ? navigationHint : hint
        hintLabel.stringValue = displayedHint ?? ""
        hintLabel.toolTip = displayedHint
        hintLabel.setAccessibilityLabel(displayedHint)
        let pagesVisible = renderedCount > 0 && pageCount > 1
        let pageSize = pageLabel.cell?.cellSize ?? pageLabel.intrinsicContentSize
        let pageWidth = ceil(pageSize.width)
        let navigationWidth: CGFloat = pagesVisible ? pageWidth + 56 : 0
        let headerVisible = !input.isEmpty || pagesVisible
        let statusVisible = headerVisible && status != nil
        let statusWidth = statusVisible ? stateStrip.preferredWidth : 0
        let reservedHeader = navigationWidth + (statusVisible ? statusWidth + 8 : 0)
        let inputWidth = ceil((input as NSString).size(withAttributes: [.font: inputLabel.font ?? .monospacedSystemFont(ofSize: 12, weight: .regular)]).width) + 4
        let hintWidth = ceil((hintLabel.stringValue as NSString).size(withAttributes: [.font: hintLabel.font ?? .systemFont(ofSize: 11)]).width) + 4
        let warningWidth = warning == nil ? 0 : ceil(warningLabel.intrinsicContentSize.width)
        let naturalWidth = max(horizontalWidth, inputWidth + reservedHeader + 8, hintWidth, warningWidth, max(0, min(400, maxWidth) - margin * 2))
        let width = min(maxWidth, max(54, (vertical ? innerLimit : naturalWidth) + margin * 2))
        let inner = max(1, width - margin * 2)
        let headerHeight: CGFloat = headerVisible ? 26 : 0
        let hintHeight: CGFloat = displayedHint?.isEmpty == false ? 18 : 0
        let warningHeight: CGFloat = warning == nil ? 0 : 18
        // 只有真的要显示附行/警告时才保留底部 22pt 区（hint 下留 8pt 边距）；
        // 否则底部只留 10pt，避免窗口比内容“多出”一大截、整体显得上移（报告 073）。
        let bottomReserve: CGFloat = (hintHeight + warningHeight) > 0 ? 22 : 12
        let baseExtra = CGFloat(headerVisible ? bottomReserve : 16) + headerHeight + hintHeight + warningHeight + (headerVisible ? 6 : 0)
        func heights(for bodyWidth: CGFloat) -> [CGFloat] {
            visible.map { label in
                if !vertical {
                    return ceil(label.attributedStringValue.size().height) + 2 * PaddedCandidateCell.vertical + 2
                }
                return ceil(label.attributedStringValue.boundingRect(with: NSSize(width: max(1, bodyWidth - label.badgeWidth - 2 * PaddedCandidateCell.horizontal), height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading]).height) + 2 * PaddedCandidateCell.vertical + 2
            }
        }
        var bodyWidth = inner
        var rowHeights = heights(for: bodyWidth)
        func totalHeight() -> CGFloat {
            vertical ? rowHeights.reduce(0, +) + CGFloat(max(0, renderedCount - 1)) * 8 : (rowHeights.max() ?? 0)
        }
        var naturalHeight = totalHeight()
        let preferredBody = min(naturalHeight, max(1, min(320, available.height - baseExtra)))
        let learningBudget = min(270, max(0, available.height - baseExtra - preferredBody - 8))
        let learningHeight = learningView.arrange(width: inner, maxHeight: learningBudget)
        let extraHeight = baseExtra + learningHeight + (learningHeight > 0 ? 8 : 0)
        let maxBody = max(1, min(320, available.height - extraHeight))
        scrollView.hasVerticalScroller = naturalHeight > maxBody
        if scrollView.hasVerticalScroller {
            bodyWidth = max(1, inner - NSScroller.scrollerWidth(for: .small, scrollerStyle: scrollView.scrollerStyle))
            rowHeights = heights(for: bodyWidth)
            naturalHeight = totalHeight()
        }
        let bodyHeight = min(maxBody, naturalHeight)
        let total = max(32, min(available.height, bodyHeight + extraHeight))
        let contentSize = NSSize(width: width, height: total)
        if panel.contentView?.bounds.size != contentSize {
            panel.setContentSize(contentSize)
        }
        let top = total - 8
        inputLabel.isHidden = !headerVisible
        pageLabel.isHidden = !pagesVisible
        previousButton.isHidden = !pagesVisible
        nextButton.isHidden = !pagesVisible
        previousButton.isEnabled = pagesVisible && pageIndex > 0
        nextButton.isEnabled = pagesVisible && pageIndex + 1 < pageCount
        let navigationCenterY = top - headerHeight / 2
        inputLabel.frame = NSRect(x: margin, y: navigationCenterY - 10,
            width: max(1, inner - reservedHeader - (pagesVisible ? 8 : 0)), height: 20)
        let pageHeight = ceil(pageSize.height)
        // 光学对齐：数字/雪佛龙的墨迹比汉字矮，基线相同仍显低；整体上提 1.5pt。
        let pagerOpticalLift: CGFloat = 1.5
        nextButton.frame = NSRect(x: width - margin - 24,
            y: navigationCenterY - 12 + pagerOpticalLift, width: 24, height: 24)
        pageLabel.frame = NSRect(x: nextButton.frame.minX - pageWidth - 4,
            y: navigationCenterY - pageHeight / 2 + pagerOpticalLift,
            width: pageWidth, height: pageHeight)
        previousButton.frame = NSRect(x: pageLabel.frame.minX - 28,
            y: navigationCenterY - 12 + pagerOpticalLift, width: 24, height: 24)
        stateStrip.isHidden = !statusVisible
        if statusVisible {
            let right = (pagesVisible ? previousButton.frame.minX : width - margin) - 8
            stateStrip.frame = NSRect(x: max(margin, right - statusWidth),
                y: navigationCenterY - CandidateStateStrip.chipHeight / 2,
                width: statusWidth, height: CandidateStateStrip.chipHeight)
        }
        let bodyTop = top - headerHeight - 2
        scrollView.frame = NSRect(x: margin, y: bodyTop - bodyHeight, width: inner, height: bodyHeight)
        scrollView.tile()
        document.frame = NSRect(x: 0, y: 0, width: max(bodyWidth, scrollView.contentSize.width), height: naturalHeight)
        let pitch = renderedCount > 0 ? (inner + 8) / CGFloat(renderedCount) : 0
        let equalColumns = !vertical && (widths.max() ?? 0) <= pitch - 8
        var offset: CGFloat = 0
        for (index, label) in visible.enumerated() {
            label.usesSingleLineMode = !vertical
            label.lineBreakMode = vertical ? .byWordWrapping : .byClipping
            label.cell?.wraps = vertical
            label.preferredMaxLayoutWidth = bodyWidth
            label.frame = vertical
                ? NSRect(x: 0, y: offset, width: bodyWidth, height: rowHeights[index])
                : NSRect(x: offset, y: 0, width: equalColumns ? pitch - 8 : widths[index], height: rowHeights[index])
            offset += vertical ? rowHeights[index] + 8 : equalColumns ? pitch : widths[index] + 14
        }
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        hintLabel.isHidden = hintHeight == 0
        warningLabel.isHidden = warningHeight == 0
        warningLabel.frame = NSRect(x: margin, y: 8 + hintHeight, width: inner, height: warningHeight)
        hintLabel.frame = NSRect(x: margin, y: 8, width: inner, height: hintHeight)
        learningView.frame = NSRect(x: margin, y: 8 + hintHeight + warningHeight, width: inner, height: learningHeight)
    }

    var learningVisibleForTesting: Bool { !learningView.isHidden }
    var learningDetailsExpandedForTesting: Bool { learningView.expandedForTesting }
    var learningSummaryForTesting: String {
        learningView.subviews.compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: " ")
    }
    var learningActionForTesting: NSButton? { learningView.actionForTesting }
    var candidateViewportForTesting: NSSize { scrollView.frame.size }
    var candidateViewportFrameForTesting: NSRect { scrollView.frame }
    var learningScrollOriginForTesting: NSPoint { learningView.detailOriginForTesting }
    func scrollLearningForTesting(_ y: CGFloat) { learningView.scrollDetailsForTesting(y) }
    var learningTextContrastForTesting: CGFloat {
        var value: CGFloat = 100
        panel.effectiveAppearance.performAsCurrentDrawingAppearance { value = learningView.minimumContrastForTesting }
        return value
    }
    func toggleLearningDetailsForTesting() { learningView.toggleForTesting() }
    func toggleLearningCharacterForTesting(_ index: Int) { learningView.toggleCharacterForTesting(index) }
    func simulateClick(at index: Int) {
        guard index >= 0, index < renderedCount else { return }
        onSelect?(index)
    }
    func accessiblePressForTesting(at index: Int) -> Bool {
        guard index >= 0, index < labels.count else { return false }
        return labels[index].accessibilityPerformPress()
    }
    func pagePressForTesting(_ delta: Int) -> Bool {
        (delta < 0 ? previousButton : nextButton).accessibilityPerformPress()
    }
    func simulateHover(at index: Int, _ hovered: Bool) {
        guard index >= 0, index < renderedCount else { return }
        labels[index].setHovered(hovered)
    }
    func isHovered(at index: Int) -> Bool {
        index >= 0 && index < renderedCount && labels[index].isHovered
    }
    func isHoverRenderable(at index: Int) -> Bool {
        index >= 0 && index < renderedCount && labels[index].wantsLayer
    }
    func layoutForTesting() -> (container: NSRect, labels: [NSRect])? {
        guard let container = panel.contentView else { return nil }
        return (container.bounds, labels.prefix(renderedCount).map { $0.convert($0.bounds, to: container) })
    }
    func renderSnapshotForTesting() -> NSBitmapImageRep? {
        guard let view = panel.contentView, view.bounds.width > 1, view.bounds.height > 1,
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.layoutSubtreeIfNeeded()
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    static func bestScreenIndex(for caret: NSRect, among frames: [NSRect]) -> Int? {
        guard !frames.isEmpty else { return nil }
        var bestIndex: Int?
        var bestOverlap: CGFloat = 0
        for (index, frame) in frames.enumerated() where frame.intersects(caret) {
            let overlap = frame.intersection(caret)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            if bestIndex == nil || area > bestOverlap { bestIndex = index; bestOverlap = area }
        }
        if let bestIndex { return bestIndex }
        let center = NSPoint(x: caret.midX, y: caret.midY)
        return frames.firstIndex { $0.contains(center) } ?? 0
    }
    func show(at caret: NSRect) {
        // 不变量 1：没有候选就不显示。空面板一旦 orderFront 就是幽灵窗口，没有任何内容可供用户关闭。
        guard renderedCount > 0 else {
            ImeDiag.log(.emptyPanel)
            hide()
            return
        }
        refreshAppearance()
        if themeTimer == nil { startThemeTimer() }
        let screens = NSScreen.screens
        let index = Self.bestScreenIndex(for: caret, among: screens.map(\.frame))
        let screen = index.flatMap { $0 < screens.count ? screens[$0] : nil } ?? NSScreen.main
        let area = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)
        layout(at: caret, within: area)
        panel.orderFront(nil)
        ImeDiag.log(.shown(caret: caret, area: area, frame: panel.frame,
                           visible: panel.isVisible, activeSpace: panel.isOnActiveSpace))
    }
    /// 与插入点行的间距（报告216 §11.1、ADR-301）：几何决策全部交给 `CaretPlacement`，
    /// 这里只负责「优先向下、左对齐插入点」。
    static let gap: CGFloat = 8

    func layout(at caret: NSRect, within area: NSRect) {
        learningAnchor = (caret, area)
        if area.size != available {
            // 屏幕/可用宽度真的变了：ADR-233 的"方向取自真实布局"重新生效。
            pinnedVertical = false
        }
        available = area.size
        if arrangedSize != available { arrange() }
        let frame = CaretPlacement.frame(CaretPlacement.Request(
            caret: caret, panelSize: panel.frame.size, visible: area,
            preferBelow: true, align: .leading, gap: Self.gap))
        if panel.frame.origin != frame.origin { panel.setFrameOrigin(frame.origin) }
    }
    func hide() {
        if panel.isVisible { ImeDiag.log(.hidden) }
        themeTimer?.invalidate()
        themeTimer = nil
        panel.orderOut(nil)
        update(candidates: [], relayout: false)
    }

    // MARK: - 可见性不变量（报告 327 / P1-W1）

    /// 「可见的候选窗必须有内容，而且宿主仍然需要我们」。
    ///
    /// 面板是 `.popUpMenu` 层、`hidesOnDeactivate = false`、`.moveToActiveSpace` + `.fullScreenAuxiliary`——这几个属性是候选窗必须的
    /// （IMK 进程长期不是 active app，而且要能进别人的原生全屏 Space，报告 333），但也意味着**任何漏掉 `hide()` 的路径都会永久浮在桌面上**，
    /// 用户点它、切输入源、宿主失焦都不会自己消失（2026-11-20 真机取证：layer 101、进程未卡死）。
    ///
    /// 因此这里给三条彼此冗余的兜底，任一条成立就不会漏：
    /// 1. `show(at:)` 拒绝显示空内容；
    /// 2. `update(candidates:)` 在内容清空时立即收窗；
    /// 3. 0.2 s 的主题定时器每次 tick 自查一次（覆盖"没有任何后续调用"的路径），
    ///    其中一个条件是 `shouldStayVisible`——由控制器回答"还在组合吗/输入源还是我吗"。
    ///    报告 327 §6 的真机复现正是这一条：组合态里切走输入源，没有任何键盘事件，面板原地留着。
    /// 面板该不该在，只能由"发起者"回答：候选窗不知道会话是否还在组合、不知道当前输入源是不是自己。
    /// 定时器每次 tick 问一次；返回 false 就直接收窗（覆盖"用户切走输入源、没有任何键盘事件"这种漏法）。
    var shouldStayVisible: (() -> Bool)?
    /// 被兜底收窗时通知宿主收尾（清标记文本/结束组合），避免只收窗、留下悬空的预编辑。
    var onStranded: (() -> Void)?

    @discardableResult
    func enforceVisibilityInvariant() -> Bool {
        guard panel.isVisible else { return false }
        let empty = renderedCount == 0
        let stays = shouldStayVisible?() ?? true
        guard empty || !stays else { return false }
        ImeDiag.log(.invalidated(empty: empty, stays: stays, activeSpace: panel.isOnActiveSpace))
        themeTimer?.invalidate()
        themeTimer = nil
        panel.orderOut(nil)
        update(candidates: [], relayout: false)
        visibilityInvariantHideCount += 1
        onStranded?()
        return true
    }

    /// 兜底触发次数（测试与现场取证用；正常输入路径下应为 0）。
    private(set) var visibilityInvariantHideCount = 0
}
