import AppKit
import Carbon

@main
@MainActor
struct NotchAILauncher {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Preferences()
    private var web: WebStore!
    private var chat: ChatStore!
    private var controller: PanelController!
    private var status: NSStatusItem!
    private var hotKey: GlobalHotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        web = WebStore(prefs: prefs)
        chat = ChatStore(prefs: prefs)
        controller = PanelController(prefs: prefs, web: web, chat: chat)
        web.preloadGmail()
        installMainMenu()
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "NotchAI")
        status.button?.toolTip = "NotchAI · Üst orta alana yaklaş, tıkla veya ⌥2"
        status.button?.target = self
        status.button?.action = #selector(statusClick)
        status.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        hotKey = GlobalHotKey(keyCode: UInt32(kVK_ANSI_2), modifiers: UInt32(optionKey)) { [weak self] in
            self?.controller.toggle()
        }
        if hotKey == nil { prefs.toast("⌥2 kısayolu başka bir uygulamada kullanılıyor.") }
        if !UserDefaults.standard.bool(forKey: "didWelcome") {
            UserDefaults.standard.set(true, forKey: "didWelcome")
            controller.show()
            prefs.toast("Fareyi notch’a yaklaştır. 📌 paneli açık tutar.")
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { controller?.shutdown() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { controller?.show(); return false }

    private func installMainMenu() {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(item("NotchAI’yi göster", action: #selector(show), key: ""))
        appMenu.addItem(item("Ayarlar…", action: #selector(settings), key: ","))
        appMenu.addItem(.separator())
        appMenu.addItem(item("NotchAI’den çık", action: #selector(quit), key: "q"))
        appItem.submenu = appMenu
        bar.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Düzenle")
        for (title, selector, key) in [("Geri al", "undo:", "z"), ("Kes", "cut:", "x"),
                                      ("Kopyala", "copy:", "c"), ("Yapıştır", "paste:", "v"), ("Tümünü seç", "selectAll:", "a")] {
            edit.addItem(NSMenuItem(title: title, action: NSSelectorFromString(selector), keyEquivalent: key))
        }
        editItem.submenu = edit
        bar.addItem(editItem)
        NSApp.mainMenu = bar
    }
    private func item(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let value = NSMenuItem(title: title, action: action, keyEquivalent: key)
        value.target = self
        return value
    }
    @objc private func statusClick() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(item("Göster / gizle  ⌥2", action: #selector(toggle)))
            menu.addItem(item("Ayarlar…", action: #selector(settings)))
            menu.addItem(.separator())
            menu.addItem(item("NotchAI’den çık", action: #selector(quit)))
            if let button = status.button { menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button) }
        } else { controller.toggle() }
    }
    @objc private func toggle() { controller.toggle() }
    @objc private func show() { controller.show() }
    @objc private func settings() { controller.showSettings() }
    @objc private func quit() { NSApp.terminate(nil) }
}
