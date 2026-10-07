import AppKit
import SwiftUI
import Combine

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class ClickableHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class PanelController: NSObject {
    private(set) var panel: NotchPanel
    private let prefs: Preferences
    private let web: WebStore
    private let chat: ChatStore
    private var timer: Timer?
    private var screen: NSScreen?
    private var exitedAt: TimeInterval?
    private var suppressUntilExit = false
    private var awaitingPointerEntry = false
    private var eventMonitor: Any?
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var hoverActivity: NSObjectProtocol?
    private var menuTracking = false
    private var subscriptions: Set<AnyCancellable> = []

    init(prefs: Preferences, web: WebStore, chat: ChatStore) {
        self.prefs = prefs; self.web = web; self.chat = chat
        panel = Self.makePanel()
        super.init()
        let root = PanelView(prefs: prefs, web: web, chat: chat,
                             hide: { [weak self] in self?.hide(manual: true) },
                             copy: { [weak self] in self?.copyLatest() })
        panel.contentView = ClickableHostingView(rootView: root)
        prefs.$size.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.reposition() }
        }.store(in: &subscriptions)
        prefs.$webZoom.dropFirst().sink { [weak web] _ in
            DispatchQueue.main.async { web?.applyZoom() }
        }.store(in: &subscriptions)
        prefs.$gmailMobile.dropFirst().removeDuplicates().sink { [weak web] _ in
            DispatchQueue.main.async { web?.applyGmailLayout() }
        }.store(in: &subscriptions)
        prefs.$keepHistory.dropFirst().sink { [weak chat] _ in
            DispatchQueue.main.async { chat?.saveHistory() }
        }.store(in: &subscriptions)
        prefs.$opacity.dropFirst().sink { [weak self] value in
            guard let self = self, self.prefs.expanded else { return }
            self.panel.alphaValue = value
        }.store(in: &subscriptions)
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        nc.addObserver(self, selector: #selector(menuBegan), name: NSMenu.didBeginTrackingNotification, object: nil)
        nc.addObserver(self, selector: #selector(menuEnded), name: NSMenu.didEndTrackingNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activeSpaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake), name: name, object: nil)
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
            guard let self = self, event.window === self.panel else { return event }
            if event.type == .leftMouseDown { self.panel.makeKey(); return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if event.keyCode == 53 {
                if self.prefs.showingSettings { self.prefs.showingSettings = false }
                else { self.hide(manual: true) }
                return nil
            }
            if flags == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "c" {
                self.copyLatest(); return nil
            }
            return event
        }
        startHoverDetection()
    }
    private static func makePanel() -> NotchPanel {
        let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.acceptsMouseMovedEvents = true
        panel.animationBehavior = .none
        // "Hide Others" (⌥⌘H) used to hide the app; later orderFront calls
        // then silently failed until relaunch.
        panel.canHide = false
        panel.appearance = NSAppearance(named: .aqua)
        return panel
    }
    /// After long uptimes / display or Space reconfigurations the WindowServer
    /// can pin the panel to the Spaces that existed at that moment, dropping its
    /// "all Spaces" membership. It then never appears over full-screen apps
    /// created later (e.g. Brave in full screen) until relaunch. Re-asserting
    /// collectionBehavior or re-ordering does not heal it, so move the live
    /// content (chats, web views) into a freshly created window.
    private func rebuildPanel() {
        let old = panel
        let content = old.contentView
        let frame = old.frame
        let alpha = old.alphaValue
        old.contentView = nil
        old.orderOut(nil)
        let fresh = Self.makePanel()
        fresh.contentView = content
        fresh.setFrame(frame, display: false)
        fresh.alphaValue = alpha
        panel = fresh
        old.close()
    }
    private func ensureOnActiveSpace() {
        guard panel.isVisible, !panel.isOnActiveSpace else { return }
        rebuildPanel()
        panel.orderFrontRegardless()
    }
    private func startHoverDetection() {
        // Continuous hover is the user-facing task even while the panel is
        // hidden. Keep App Nap from delaying it; allow normal system sleep.
        if hoverActivity == nil {
            hoverActivity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Respond to pointer approach at the notch")
        }
        if globalMouseMonitor == nil {
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
                Task { @MainActor [weak self] in self?.tick() }
            }
        }
        if localMouseMonitor == nil {
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
                Task { @MainActor [weak self] in self?.tick() }
                return event
            }
        }
        startTimer()
    }
    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        timer.tolerance = 0.012
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    private func trigger(on screen: NSScreen) -> NSRect {
        notchApproachRect(frame: screen.frame, safeTop: screen.safeAreaInsets.top,
                          leftWidth: screen.auxiliaryTopLeftArea?.width,
                          rightWidth: screen.auxiliaryTopRightArea?.width)
    }
    private func targetFrame(on screen: NSScreen) -> NSRect {
        let frame = screen.frame
        let width = min(prefs.panelSize.width, frame.width - 32)
        let height = min(prefs.panelSize.height, frame.height - 60)
        let center = trigger(on: screen).midX
        let x = max(frame.minX + 16, min(center - width / 2, frame.maxX - width - 16))
        return NSRect(x: x, y: frame.maxY - height, width: width, height: height)
    }
    private func tick() {
        let point = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime
        if prefs.expanded && !panel.isVisible {
            // The system removed the panel behind our back; never stay "open" invisibly.
            prefs.expanded = false
            exitedAt = nil
            awaitingPointerEntry = false
        }
        if !prefs.expanded {
            guard let candidate = NSScreen.screens.first(where: { trigger(on: $0).contains(point) }) else {
                suppressUntilExit = false
                return
            }
            guard !suppressUntilExit else { return }
            show(on: candidate, focus: false)
            return
        }
        guard let screen = screen else { return }
        let frame = targetFrame(on: screen)
        // No invisible margin outside the panel. Include the top screen edge.
        let inside = point.x >= frame.minX && point.x <= frame.maxX &&
                     point.y >= frame.minY && point.y <= frame.maxY
        if inside { awaitingPointerEntry = false }
        // A menu-opened panel must remain reachable before the first entry.
        if awaitingPointerEntry { return }
        if inside || prefs.pinned || prefs.showingSettings || web.auxiliaryWindowCount > 0 || menuTracking || NSEvent.pressedMouseButtons != 0 {
            exitedAt = nil
            return
        }
        if exitedAt == nil { exitedAt = now }
        if now - (exitedAt ?? now) >= prefs.hideDelay { hide(manual: false) }
    }
    func show(on chosenScreen: NSScreen? = nil, focus: Bool = true) {
        guard let target = chosenScreen ?? NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let wasExpanded = prefs.expanded
        screen = target
        prefs.topInset = max(8, target.safeAreaInsets.top)
        prefs.expanded = true
        exitedAt = nil
        let frame = targetFrame(on: target)
        awaitingPointerEntry = focus && !frame.contains(NSEvent.mouseLocation)
        if !wasExpanded {
            panel.alphaValue = 0
            panel.setFrame(frame.offsetBy(dx: 0, dy: 8), display: true)
        }
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        panel.orderFrontRegardless()
        ensureOnActiveSpace()
        if focus { panel.makeKey() }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = prefs.opacity
        }
    }
    func hide(manual: Bool) {
        guard prefs.expanded else { return }
        if manual { prefs.pinned = false; prefs.showingSettings = false; suppressUntilExit = true }
        prefs.expanded = false
        exitedAt = nil
        awaitingPointerEntry = false
        // No fade-out or delayed completion. Keep the panel and chats alive.
        panel.orderOut(nil)
        panel.alphaValue = 0
    }
    func toggle() { if prefs.expanded { hide(manual: true) } else { show() } }
    func showSettings() { prefs.showingSettings = true; show() }
    func copyLatest() {
        if prefs.effectiveMode == .web { web.copyLatest(prefs.provider); return }
        guard let answer = chat.lastAnswer(prefs.provider) else { prefs.toast("Henüz kopyalanacak bir yanıt yok."); return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(answer.copyText, forType: .string)
        prefs.toast(answer.state == .streaming ? "Gelen bölüm kopyalandı" : "Yanıt kopyalandı")
    }
    private func reposition() {
        guard prefs.expanded, let screen = screen else { return }
        prefs.topInset = max(8, screen.safeAreaInsets.top)
        panel.setFrame(targetFrame(on: screen), display: true)
    }
    @objc private func screensChanged() {
        suppressUntilExit = false
        if prefs.expanded { show() }
    }
    @objc private func activeSpaceChanged() {
        guard prefs.expanded else { return }
        let wasKey = panel.isKeyWindow
        ensureOnActiveSpace()
        if wasKey { panel.makeKey() }
    }
    @objc private func menuBegan() { menuTracking = true }
    @objc private func menuEnded() { menuTracking = false; exitedAt = nil }
    @objc private func willSleep() {
        hide(manual: false)
    }
    @objc private func didWake() {
        screen = nil
        suppressUntilExit = false
        exitedAt = nil
        menuTracking = false
        if !prefs.expanded { awaitingPointerEntry = false }
        startHoverDetection()
    }
    func shutdown() {
        timer?.invalidate()
        if let monitor = eventMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = globalMouseMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = localMouseMonitor { NSEvent.removeMonitor(monitor) }
        if let activity = hoverActivity { ProcessInfo.processInfo.endActivity(activity); hoverActivity = nil }
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        chat.saveHistory()
    }
}
