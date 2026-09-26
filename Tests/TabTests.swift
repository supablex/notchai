import AppKit
import SwiftUI
import WebKit

/// macOS-only regression checks for the tab store and native/web capability
/// boundary. Every web view in this harness uses a nonpersistent data store
/// and receives local fixture HTML through WebStore's injected loader.
@main
@MainActor
struct TabTests {
    static var count = 0
    static let suiteName = "NotchAI.TabTests." + UUID().uuidString
    // about:blank is allowed by the production navigation policy. A file
    // base URL would be rejected before the local fixture could load.
    static let fixtureBaseURL: URL? = nil

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        count += 1
        if !condition() { fatalError("FAIL: \(message)") }
    }

    static func pump(_ seconds: TimeInterval = 0.30) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    static func evaluate(_ webView: WKWebView, _ script: String,
                         timeout: TimeInterval = 2.0) -> Any? {
        var value: Any?
        var complete = false
        webView.evaluateJavaScript(script) { result, _ in
            value = result
            complete = true
        }
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !complete && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        return value
    }

    static func fixtureHTML(for provider: Provider) -> String {
        let raw = provider.rawValue
        return """
        <!doctype html>
        <meta charset="utf-8">
        <title>NotchAI local fixture \(raw)</title>
        <body data-provider="\(raw)">
          <h1 id="heading">Local fixture · \(raw)</h1>
          <p id="marker">initial-\(raw)</p>
        </body>
        """
    }

    static func makePreferences() -> Preferences {
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return Preferences(defaults: defaults)
    }

    static func testEffectiveModeAndNativeGuard() {
        let prefs = makePreferences()
        prefs.mode = .native
        let webOnly: [Provider] = [.copilot, .duckai, .gmail]
        for provider in webOnly {
            prefs.provider = provider
            expect(prefs.effectiveMode.rawValue == ChatMode.web.rawValue,
                   provider.rawValue + " forces Web while native preference is saved")
        }
        expect(prefs.mode.rawValue == ChatMode.native.rawValue,
               "web-only tabs do not overwrite the saved native preference")
        for provider in [Provider.chatgpt, .perplexity] {
            prefs.provider = provider
            expect(prefs.effectiveMode.rawValue == ChatMode.native.rawValue,
                   provider.rawValue + " restores native mode when selected again")
        }

        // A web-only send must stop before the API-key lookup and request task.
        // The resulting Web-only error and untouched draft distinguish this
        // guard from the normal missing-key path.
        let chat = ChatStore(prefs: prefs)
        for provider in webOnly {
            prefs.showingSettings = false
            chat.drafts[provider.rawValue] = "should stay local"
            chat.send(provider)
            expect(chat.errors[provider.rawValue] == "\(provider.title) yalnızca Web modunu destekler.",
                   provider.rawValue + " send fails at capability guard")
            expect(chat.messages(provider).isEmpty,
                   provider.rawValue + " unsupported send creates no conversation")
            expect(chat.busy.isEmpty,
                   provider.rawValue + " unsupported send starts no request task")
            expect(prefs.showingSettings == false,
                   provider.rawValue + " unsupported send does not open API settings")
            expect(chat.drafts[provider.rawValue] == "should stay local",
                   provider.rawValue + " unsupported send preserves draft")
        }
    }

    static func testWebStoreCachingAndFixtureIsolation() {
        let prefs = makePreferences()
        let providers = Provider.allCases
        var loaderCounts: [Provider: Int] = [:]
        let store = WebStore(
            prefs: prefs,
            websiteDataStore: .nonPersistent(),
            initialRequestLoader: { provider, view in
                loaderCounts[provider, default: 0] += 1
                // No provider.website request is made in this test. This
                // string is the complete local page under test.
                DispatchQueue.main.async {
                    view.loadHTMLString(Self.fixtureHTML(for: provider),
                                        baseURL: Self.fixtureBaseURL)
                }
            }
        )

        var views: [Provider: WKWebView] = [:]
        var fixtureWindows: [NSWindow] = []
        for provider in providers {
            let view = store.view(for: provider)
            views[provider] = view
            // Keep each WebKit view in an owned offscreen window so its
            // content process is scheduled while the harness pumps the main
            // run loop. The window is never ordered on screen.
            let window = NSWindow(contentRect: NSRect(x: -2000, y: -2000,
                                                       width: 420, height: 240),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.displayIfNeeded()
            fixtureWindows.append(window)
        }
        pump(0.7)

        expect(Set(views.values.map { ObjectIdentifier($0) }).count == providers.count,
               "five providers receive five distinct WKWebView objects")
        for provider in providers {
            expect(loaderCounts[provider] == 1,
                   provider.rawValue + " is loaded once through the fixture loader")
            let fixtureProvider = evaluate(views[provider]!,
                                           "document.body && document.body.dataset.provider") as? String
            expect(fixtureProvider == provider.rawValue,
                   provider.rawValue + " renders local fixture HTML")
        }

        // Give each page an in-memory marker, switch through every tab, and
        // read it back. This exercises both identity caching and page state.
        for provider in providers {
            let marker = provider.rawValue + "-visited"
            let script = "document.body.dataset.marker = '\(marker)'; document.querySelector('#marker').textContent = '\(marker)'; true"
            expect((evaluate(views[provider]!, script) as? Bool) == true,
                   provider.rawValue + " accepts local page state")
        }
        pump(0.2)
        for provider in providers {
            let again = store.view(for: provider)
            expect(again === views[provider],
                   provider.rawValue + " returns its cached WKWebView on switch back")
            let marker = evaluate(again, "document.body.dataset.marker") as? String
            expect(marker == provider.rawValue + "-visited",
                   provider.rawValue + " preserves local page state after switching")
        }
        expect(loaderCounts.values.allSatisfy { $0 == 1 },
               "switching tabs never invokes a second initial load")
    }

    static func renderPanelSnapshots() {
        let prefs = makePreferences()
        let store = WebStore(
            prefs: prefs,
            websiteDataStore: .nonPersistent(),
            initialRequestLoader: { provider, view in
                view.loadHTMLString(Self.fixtureHTML(for: provider),
                                    baseURL: Self.fixtureBaseURL)
            }
        )
        let chat = ChatStore(prefs: prefs)
        prefs.mode = .native
        prefs.provider = .chatgpt
        prefs.topInset = 0

        let outputDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("work/testing", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: outputDirectory,
                                                    withIntermediateDirectories: true)
            for (size, name) in [(0, "panel-460.png"), (1, "panel-520.png")] {
                prefs.size = size
                let panelSize = prefs.panelSize
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: panelSize),
                                      styleMask: .borderless, backing: .buffered, defer: true)
                window.isReleasedWhenClosed = false
                let host = NSHostingView(rootView: PanelView(
                    prefs: prefs, web: store, chat: chat, hide: {}, copy: {}
                ))
                host.frame = NSRect(origin: .zero, size: panelSize)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                    continue
                }
                host.cacheDisplay(in: host.bounds, to: bitmap)
                guard let data = bitmap.representation(using: .png, properties: [:]) else {
                    continue
                }
                try data.write(to: outputDirectory.appendingPathComponent(name),
                              options: .atomic)
                print("PNG: " + outputDirectory.appendingPathComponent(name).path)
                window.close()
            }
        } catch {
            print("PNG SKIP: \(error.localizedDescription)")
        }
    }

    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let defaults = UserDefaults(suiteName: suiteName)
        defaults?.removePersistentDomain(forName: suiteName)
        defer { defaults?.removePersistentDomain(forName: suiteName) }

        testEffectiveModeAndNativeGuard()
        print("PASS: \(count) mode/native guard checks")
        fflush(stdout)
        testWebStoreCachingAndFixtureIsolation()
        renderPanelSnapshots()
        print("PASS: \(count) tab/native checks")
    }
}
