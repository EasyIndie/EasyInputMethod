// 离屏渲染候选 / 关于 / 设置 / 诊断面板，供改 UI 时快速看效果。
// 不显示窗口、不读真实配置、不依赖安装包；由 `make macos-ui-snapshots` 调用。
//
// 同一文件编译出两个变体（脚本按 `-D` 切换），这样只调候选窗时不必重新编译设置面板：
//   默认        → 候选窗（candidate-single / pager / long / hint，亮暗各一份）
//   -DUI_PANELS → 关于 / 设置 / 诊断面板
import Cocoa
import ime

let application = NSApplication.shared
application.setActivationPolicy(.prohibited)

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
guard ime_config_init(root.appendingPathComponent("config.toml").path) == IME_OK else {
    FileHandle.standardError.write(Data("FAIL: 私有配置初始化失败\n".utf8))
    exit(1)
}
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

let themes: [(String, NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
let caret = NSRect(x: 16, y: 20, width: 2, height: 20)
let area = NSRect(x: 0, y: 0, width: 1000, height: 800)

func save(_ rep: NSBitmapImageRep?, _ name: String) {
    guard let rep, let data = rep.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write(Data("FAIL: \(name) 渲染失败\n".utf8))
        exit(1)
    }
    let url = output.appendingPathComponent(name + ".png")
    do { try data.write(to: url) } catch { exit(1) }
    print(String(format: "  %-28@ %4d×%-4d  %@", (name + ".png" as NSString), rep.pixelsWide, rep.pixelsHigh, url.path))
}

#if UI_PANELS

print("关于页")
guard let icon = NSImage(contentsOfFile: root.appendingPathComponent("icon.icns").path)
    ?? NSImage(named: NSImage.applicationIconName)
else {
    FileHandle.standardError.write(Data("FAIL: 缺少图标\n".utf8))
    exit(1)
}
for (theme, appearance) in themes {
    guard ImeConfig.setString("appearance.theme", theme) else { exit(1) }
    save(AboutPanel.shared.renderForTesting(appearance: NSAppearance(named: appearance)!, icon: icon),
         "about-\(theme)")
}

print("设置面板")
SettingsPanel.shared.prepare()
SettingsPanel.shared.bindSessionForTesting(nil)
let sections = ["input", "candidates", "shortcuts", "dictionary"]
for (theme, appearance) in themes {
    guard ImeConfig.setString("appearance.theme", theme) else { exit(1) }
    for (index, name) in sections.enumerated() {
        SettingsPanel.shared.selectSectionForTesting(index)
        let rep = SettingsPanel.shared.renderSnapshotForTesting(appearance: NSAppearance(named: appearance)!)
        save(rep, "settings-\(theme)-\(name)")
    }
    print("  ↳ settings/\(theme) 分区：" + sections.joined(separator: "/") + "（快捷键页可直接看默认 ⌥ 绑定）")
    let hotkeys = ["hotkey.toggle_mode", "hotkey.toggle_english", "hotkey.toggle_width",
                   "hotkey.toggle_punctuation", "hotkey.toggle_variant", "hotkey.open_settings",
                   "hotkey.open_about", "hotkey.toggle_wubi_learning"]
    print("  ↳ 快捷键显示：" + hotkeys.map { key in
        (key.replacingOccurrences(of: "hotkey.", with: "") + "="
            + (SettingsPanel.shared.rowForTesting(key)?.shortcutTitleForTesting ?? "missing"))
    }.joined(separator: " "))
}

print("使用指南")
for (theme, appearance) in themes {
    for step in [0, 3] {
        save(OnboardingWindow.shared.renderForTesting(appearance: NSAppearance(named: appearance)!, step: step),
             "guide-\(theme)-step\(step + 1)")
    }
    print("  ↳ guide/\(theme)：欢迎页与练习页（两栏布局，右侧步骤图示）")
}

print("诊断面板")
InfoWindow.preparePresentationForTesting(title: "诊断信息", text: AboutUI.text(), allowsCopy: true,
    links: [InfoLink(title: "报告问题", url: FeedbackUI.issuesURL),
            InfoLink(title: "报告安全漏洞", url: FeedbackUI.securityURL)])
for (theme, appearance) in themes {
    guard ImeConfig.setString("appearance.theme", theme) else { exit(1) }
    save(InfoWindow.renderSnapshotForTesting(appearance: NSAppearance(named: appearance)!),
         "diagnostics-\(theme)")
}

print("状态反馈 HUD")
for (theme, appearance) in themes {
    for message in ["英文", "全角", "混输模式"] {
        save(StateHUDView.renderForTesting(message: message,
            appearance: NSAppearance(named: appearance)!), "state-hud-\(message)-\(theme)")
    }
}
print("  ↳ 文案：中英/全半角/简繁/标点/模式/学习区统一走 StateFeedback")

print("PASS ui-snapshots(panels): 关于/设置/诊断/状态反馈离屏渲染完成，未显示窗口、未改动真实配置")

#else

let resources = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("data/generated")
guard let session = ImeSession.load(resources: resources, extended: false).session else { exit(1) }
session.setMode("mixed")
session.setPageSize(ImeConfig.int("candidate.count") ?? 7)
for key in "ni".unicodeScalars { _ = session.feed(key.value) }
let mixed = session.candidates(limit: 7)
guard mixed.count == 7, mixed[5].text == "你", mixed[5].source == .pinyin else { exit(1) }
let short = Array(mixed.prefix(3))
let longWords = (0..<7).map {
    ImeCandidate(text: "中华人民共和国第" + String($0 + 1) + "项", code: "", source: .phrase, isPrefix: false)
}

func reportCandidate(_ window: CandidateWindow, _ theme: String, _ variant: String) {
    let pages = window.pageFramesForTesting
    let top = pages.count == 3 ? window.frame.height - pages[2].maxY : -1
    let bottom = window.candidateViewportFrameForTesting.minY
    print(String(format: "  ↳ %@/%@ 面板 %.0f×%.0f 顶/底留白 %.0f/%.0f 行高 %.0f 页码 %@ 状态 %@",
                 variant, theme, window.frame.width, window.frame.height, top, bottom,
                 window.candidateViewportFrameForTesting.height,
                 window.pageStateForTesting.visible ? window.pageStateForTesting.text : "（单页）",
                 window.stateChipsForTesting.joined(separator: " ")))
}

print("候选窗")
for (theme, appearance) in themes {
    guard ImeConfig.setString("appearance.theme", theme) else { exit(1) }
    let window = CandidateWindow()
    window.setAppearanceForTesting(NSAppearance(named: appearance)!)
    window.updateStatus(CandidateStatus(mode: "mixed", fullWidth: false,
        traditional: false, chinesePunctuation: true))
    window.update(candidates: short, input: "ni")
    window.layout(at: caret, within: area)
    save(window.renderSnapshotForTesting(), "candidate-single-\(theme)")
    reportCandidate(window, theme, "single")
    window.updateStatus(CandidateStatus(mode: "mixed", fullWidth: true,
        traditional: false, chinesePunctuation: false))
    window.update(candidates: mixed, pageIndex: 0, pageCount: session.pageCount, selectedIndex: 5, input: "ni")
    guard window.pinyinStartForTesting == 5 else { exit(1) }
    window.layout(at: caret, within: area)
    window.simulateHover(at: 1, true)
    save(window.renderSnapshotForTesting(), "candidate-pager-\(theme)")
    window.simulateHover(at: 1, false)
    reportCandidate(window, theme, "pager")
    window.updateStatus(CandidateStatus(mode: "wubi", fullWidth: false,
        traditional: true, chinesePunctuation: true))
    window.update(candidates: longWords, pageIndex: 0, pageCount: 2, input: "kwwl")
    window.layout(at: caret, within: area)
    save(window.renderSnapshotForTesting(), "candidate-long-\(theme)")
    reportCandidate(window, theme, "long")
    window.updateStatus(CandidateStatus(mode: "mixed", fullWidth: false,
        traditional: false, chinesePunctuation: false))
    window.update(candidates: mixed, pageIndex: 0, pageCount: session.pageCount, input: "ni", hint: "键位提示：N 已 · I 水")
    window.layout(at: caret, within: area)
    save(window.renderSnapshotForTesting(), "candidate-hint-\(theme)")
    reportCandidate(window, theme, "hint")
    window.hide()
}

print("PASS ui-snapshots(candidate): 候选窗离屏渲染完成，未显示窗口、未改动真实配置")

#endif
