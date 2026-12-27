import Cocoa

/// 窗口落点（ADR-365 / 报告 290 P2-6）：练习、指南、设置这类"自建窗口"统一按
/// **鼠标所在屏优先、否则主屏**居中，并把整窗夹进该屏可见区域。
///
/// 为什么不用 `NSWindow.center()`：它只按窗口当前所在屏（新建窗口按主屏）居中，
/// 双屏/上下排列时窗口会落到另一块屏（甚至负坐标），用户看起来像"窗口没打开"。
enum WindowPlacement {
    /// 鼠标落在哪块屏；不在任何屏内返回 nil（调用方回退主屏/第一块）。
    static func screenIndex(mouse: NSPoint, frames: [NSRect]) -> Int? {
        frames.firstIndex { NSMouseInRect(mouse, $0, false) }
    }

    /// 在给定可见区域内居中的窗口原点，并把整窗夹进可见区域（超大窗口贴左上）。
    static func origin(size: NSSize, visible: NSRect) -> NSPoint {
        let maxX = max(visible.minX, visible.maxX - size.width)
        let maxY = max(visible.minY, visible.maxY - size.height)
        let x = min(max(visible.midX - size.width / 2, visible.minX), maxX)
        let y = min(max(visible.midY - size.height / 2, visible.minY), maxY)
        return NSPoint(x: x, y: y)
    }

    /// 选中屏幕：鼠标所在屏 → 主屏 → 第一块；然后按 `origin(size:visible:)` 落点。
    static func place(_ window: NSWindow, screens: [NSScreen] = NSScreen.screens,
                      mouse: NSPoint = NSEvent.mouseLocation) {
        guard !screens.isEmpty else {
            window.center()
            return
        }
        let index = screenIndex(mouse: mouse, frames: screens.map(\.frame))
            ?? screens.firstIndex(where: { $0 == NSScreen.main })
            ?? 0
        let visible = screens[min(index, screens.count - 1)].visibleFrame
        var frame = window.frame
        frame.origin = origin(size: frame.size, visible: visible)
        window.setFrame(frame, display: false)
    }
}

/// 宿主自建窗口的前台激活与焦点归还（报告 344）。
///
/// 输入法宿主带 `LSBackgroundOnly + LSUIElement`：自建窗口需要临时切到 accessory 并激活宿主，
/// 窗口才能成为 key window 接收键盘事件。关闭最后一个宿主窗口时必须把前台还给打开前的应用；
/// 否则宿主会停在「active 但没有 key window」的状态，用户的按键无处可去。
enum HostFocus {
    private static var previousApplication: NSRunningApplication?
    private static var observing = false

    /// 记录当前前台应用（不是宿主自己时），供关闭窗口后归还。
    static func noteCurrentFrontmost() {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != selfPID {
            previousApplication = front
        }
    }

    /// 切到 accessory（若仍在后台）并激活宿主；窗口随后 `makeKeyAndOrderFront`。
    static func activate() {
        installObserverIfNeeded()
        noteCurrentFrontmost()
        if NSApp.activationPolicy() == .prohibited { NSApp.setActivationPolicy(.accessory) }
        // macOS 14+ 的无参 activate() 是协作式激活，后台宿主没有获得 yield 时不会生效；
        // 这里沿用宿主既有路径（报告 262/344 实测能把窗口切成 key/前台）。
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 只有「当前仍是宿主前台、没有别的可见宿主窗口、且打开前的应用还在」时才归还焦点。
    static func shouldRestore(selfIsFrontmost: Bool, anotherHostWindowVisible: Bool,
                              previousApplicationAvailable: Bool) -> Bool {
        selfIsFrontmost && !anotherHostWindowVisible && previousApplicationAvailable
    }

    /// 关闭窗口后调用：把键盘焦点交还给打开宿主窗口前的应用。
    static func restorePreviousApplication(afterClosing closing: NSWindow?) {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        let selfIsFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == selfPID
        let anotherHostWindowVisible = NSApp.windows.contains { window in
            window !== closing && window.isVisible && window.canBecomeKey && !window.isMiniaturized
        }
        guard let previous = previousApplication, !previous.isTerminated,
              previous.processIdentifier != selfPID else { return }
        guard shouldRestore(selfIsFrontmost: selfIsFrontmost,
                            anotherHostWindowVisible: anotherHostWindowVisible,
                            previousApplicationAvailable: true) else { return }
        previousApplication = nil
        if #available(macOS 14.0, *) {
            NSApp.yieldActivation(to: previous)
            _ = previous.activate(options: [])
        } else {
            _ = previous.activate(options: [.activateIgnoringOtherApps])
        }
    }

    private static func installObserverIfNeeded() {
        guard !observing else { return }
        observing = true
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication else { return }
            if app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                previousApplication = app
            }
        }
    }
}
