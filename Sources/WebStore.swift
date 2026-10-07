import AppKit
import SwiftUI
import WebKit

@MainActor
final class WebStore: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, NSWindowDelegate {
    @Published var loading: [String: Bool] = [:]
    @Published var failures: [String: String] = [:]
    @Published var auxiliaryWindowCount = 0
    @Published var gmailUnread = 0
    private var views: [Provider: WKWebView] = [:]
    private var popups: [NSWindow] = []
    private var titleObservation: NSKeyValueObservation?
    private var gmailTimer: Timer?
    private var gmailLoadedAt: Date?
    private static let safariVersion = Bundle(path: "/Applications/Safari.app")?
        .infoDictionary?["CFBundleShortVersionString"] as? String
    /// Mobile Gmail scrolls an opened message only through touch gestures on an
    /// overflow-hidden box, which a Mac trackpad or mouse wheel cannot reach.
    /// This forwards vertical wheel input to that box when the page itself
    /// cannot scroll, and hides the "get the app" banner. Desktop Gmail is untouched.
    private static let gmailMobileScript = """
    (() => {
      if (!location.pathname.startsWith('/mail/mu/') || window.__notchaiMobileGmail) return;
      window.__notchaiMobileGmail = true;
      const style = document.createElement('style');
      style.textContent = '#speedbump { display: none !important; }';
      (document.head || document.documentElement).appendChild(style);
      const overflow = el => getComputedStyle(el).overflowY;
      const isTouchScroller = el => el.scrollHeight - el.clientHeight > 1 && overflow(el) === 'hidden'
        && el.clientHeight > innerHeight * 0.4 && el.clientHeight < innerHeight - 8 && el.getClientRects().length > 0;
      let lastBox = null;
      const findBox = start => {
        for (let el = start; el; el = el.parentElement) {
          if (el.scrollHeight - el.clientHeight <= 1) continue;
          if (['auto', 'scroll', 'overlay'].includes(overflow(el))) return null;
          if (isTouchScroller(el)) return el;
        }
        if (lastBox && lastBox.isConnected && isTouchScroller(lastBox)) return lastBox;
        return [...document.body.querySelectorAll('div')].filter(isTouchScroller)
          .sort((a, b) => (b.scrollHeight - b.clientHeight) - (a.scrollHeight - a.clientHeight))[0] || null;
      };
      addEventListener('wheel', event => {
        if (event.ctrlKey || event.defaultPrevented || Math.abs(event.deltaY) <= Math.abs(event.deltaX)) return;
        const root = document.scrollingElement;
        if (root && root.scrollHeight - root.clientHeight > 1) return;
        const box = findBox(event.target instanceof Element ? event.target : null);
        if (!box) return;
        lastBox = box;
        const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? box.clientHeight : 1;
        box.scrollTop += event.deltaY * unit;
        event.preventDefault();
      }, { passive: false, capture: true });
    })();
    """
    private let prefs: Preferences
    private let websiteDataStore: WKWebsiteDataStore
    private let initialRequestLoader: ((Provider, WKWebView) -> Void)?

    init(prefs: Preferences, websiteDataStore: WKWebsiteDataStore? = nil,
         initialRequestLoader: ((Provider, WKWebView) -> Void)? = nil) {
        self.prefs = prefs
        self.websiteDataStore = websiteDataStore ?? .default()
        self.initialRequestLoader = initialRequestLoader
        super.init()
    }

    func view(for provider: Provider) -> WKWebView {
        if let view = views[provider] { return view }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = websiteDataStore
        if provider == .gmail {
            // Without a Safari token Gmail treats WebKit as an outdated browser.
            configuration.applicationNameForUserAgent = "Version/\(Self.safariVersion ?? "18.0") Safari/605.1.15"
            configuration.userContentController.addUserScript(WKUserScript(
                source: Self.gmailMobileScript, injectionTime: .atDocumentEnd,
                forMainFrameOnly: true, in: .defaultClient))
        }
        let view = makeView(configuration)
        views[provider] = view
        if provider == .gmail {
            applyGmailUserAgent(view)
            titleObservation = view.observe(\.title, options: [.initial, .new]) { [weak self] view, _ in
                let count = gmailUnreadCount(title: view.title)
                Task { @MainActor [weak self] in
                    // The mobile layout has no count in its title; the feed supplies it.
                    guard let self = self, !self.prefs.gmailMobile else { return }
                    if self.gmailUnread != count { self.gmailUnread = count }
                }
            }
            startGmailKeepAlive()
        }
        if let initialRequestLoader {
            initialRequestLoader(provider, view)
        } else {
            view.load(URLRequest(url: home(provider)))
        }
        return view
    }
    private func home(_ provider: Provider) -> URL {
        provider == .gmail ? GmailView.inbox.url(mobile: prefs.gmailMobile) : provider.website
    }
    private func applyGmailUserAgent(_ view: WKWebView) {
        view.customUserAgent = prefs.gmailMobile ? gmailMobileUserAgent(safariVersion: Self.safariVersion) : nil
    }
    /// Switches an open Gmail tab between the mobile and desktop layouts.
    func applyGmailLayout() {
        guard let view = views[.gmail] else { return }
        applyGmailUserAgent(view)
        failures[Provider.gmail.rawValue] = nil
        gmailUnread = prefs.gmailMobile ? 0 : gmailUnreadCount(title: view.title)
        view.load(URLRequest(url: home(.gmail)))
    }

    // MARK: Gmail session upkeep
    // Google rotates its sign-in cookies only while a Google page is active.
    // A page left frozen in a hidden panel or across sleep can let the session
    // lapse, so an idle Gmail tab is reloaded periodically and after wake.
    private func startGmailKeepAlive() {
        guard gmailTimer == nil else { return }
        let timer = Timer(timeInterval: 120, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.gmailTick() }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        gmailTimer = timer
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(systemDidWake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
    }
    @objc private func systemDidWake() {
        // Give the network a moment to return before reloading.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            self?.refreshGmailIfIdle(olderThan: 5 * 60)
        }
    }
    private func gmailTick() {
        refreshGmailIfIdle(olderThan: 60 * 60)
        updateGmailUnreadFromFeed()
    }
    private func refreshGmailIfIdle(olderThan age: TimeInterval) {
        let key = Provider.gmail.rawValue
        guard let view = views[.gmail], loading[key] != true, popups.isEmpty,
              let url = view.url, Provider.gmail.owns(url) else { return }
        // Never interrupt reading or writing, and leave sign-in pages alone.
        if view.window?.isVisible == true { return }
        if url.fragment?.hasPrefix("co") == true || url.query?.contains("compose") == true
            || url.fragment?.contains("compose=") == true { return }
        let stale = Date().timeIntervalSince(gmailLoadedAt ?? .distantPast) >= age
        guard stale || failures[key] != nil else { return }
        failures[key] = nil
        view.reload()
    }
    /// Reads only the unread total from Gmail's own Atom feed inside the page.
    private func updateGmailUnreadFromFeed() {
        guard prefs.gmailMobile, let view = views[.gmail], Provider.gmail.owns(view.url) else { return }
        let script = """
        const response = await fetch('/mail/u/0/feed/atom', {credentials: 'include', cache: 'no-store'});
        if (!response.ok) return -1;
        const match = (await response.text()).match(/<fullcount>(\\d+)<\\/fullcount>/);
        return match ? Number(match[1]) : -1;
        """
        view.callAsyncJavaScript(script, arguments: [:], in: nil, in: .defaultClient) { [weak self] result in
            guard let self = self, self.prefs.gmailMobile,
                  case .success(let value) = result, let count = (value as? NSNumber)?.intValue, count >= 0 else { return }
            if self.gmailUnread != count { self.gmailUnread = count }
        }
    }
    private func makeView(_ configuration: WKWebViewConfiguration) -> WKWebView {
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.appearance = NSAppearance(named: .aqua)
        view.allowsBackForwardNavigationGestures = true
        view.pageZoom = prefs.webZoom
        view.underPageBackgroundColor = .white
        return view
    }
    func applyZoom() { views.values.forEach { $0.pageZoom = prefs.webZoom } }
    func reload(_ provider: Provider) {
        failures[provider.rawValue] = nil
        let web = view(for: provider)
        if web.url == nil { web.load(URLRequest(url: home(provider))) } else { web.reload() }
    }
    func newChat(_ provider: Provider) { view(for: provider).load(URLRequest(url: home(provider))) }
    /// Loads Gmail early so the unread badge is available before the tab is opened.
    func preloadGmail() { _ = view(for: .gmail) }
    func openGmail(_ target: GmailView) {
        failures[Provider.gmail.rawValue] = nil
        view(for: .gmail).load(URLRequest(url: target.url(mobile: prefs.gmailMobile)))
    }
    func openInBrowser(_ provider: Provider) {
        let current = view(for: provider).url
        let usable = current.flatMap { provider.owns($0) && !isGmailMobileURL($0) ? $0 : nil }
        NSWorkspace.shared.open(usable ?? provider.website)
    }
    func copyLatest(_ provider: Provider) {
        let web = view(for: provider)
        guard provider.owns(web.url),
              let url = Bundle.main.url(forResource: "copy-response", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8) else {
            prefs.toast(provider.supportsNative ? "Önce sohbet sayfasında bir yanıt aç." : "Önce bu servisi açıp metni seç.")
            return
        }
        // No native script-message bridge is exposed to either website.
        // Read only after the user's explicit Copy action, on the service host.
        web.evaluateJavaScript(script) { [weak self] value, error in
            guard let self = self else { return }
            guard error == nil, let text = value as? String,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                if provider.supportsNative {
                    self.prefs.toast("Yanıt bulunamadı. Sitenin Kopyala düğmesini veya metni seçip ⌘C’yi kullan.")
                } else {
                    self.prefs.toast("Metni seçip tekrar dene. Gerekirse sayfanın kendi Kopyala düğmesini kullan.")
                }
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            self.prefs.toast(provider.supportsNative ? "Yanıt kopyalandı" : "Seçili metin kopyalandı")
        }
    }
    private func provider(of view: WKWebView) -> Provider? { views.first { $0.value === view }?.key }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard let provider = provider(of: webView) else { return }
        loading[provider.rawValue] = true
        failures[provider.rawValue] = nil
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let provider = provider(of: webView) else { return }
        loading[provider.rawValue] = false
        if provider == .gmail, Provider.gmail.owns(webView.url) {
            gmailLoadedAt = Date()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.updateGmailUnreadFromFeed() }
        }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(webView, error: error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(webView, error: error) }
    private func failed(_ view: WKWebView, error: Error) {
        guard let provider = provider(of: view), (error as NSError).code != NSURLErrorCancelled else { return }
        loading[provider.rawValue] = false
        failures[provider.rawValue] = "Sayfa yüklenemedi. Bağlantıyı kontrol edip yeniden dene."
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard let provider = provider(of: webView) else { return }
        loading[provider.rawValue] = false
        failures[provider.rawValue] = "Web içeriği durdu. Sayfayı yenileyerek devam edebilirsin."
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "about" || scheme == "blob" { decisionHandler(.allow); return }
        if navigationAction.shouldPerformDownload { decisionHandler(.download); return }
        if let target = unwrapGoogleRedirect(url),
           navigationAction.navigationType == .linkActivated || navigationAction.targetFrame == nil {
            NSWorkspace.shared.open(target)
            decisionHandler(.cancel)
            return
        }
        if scheme != "https" {
            if navigationAction.navigationType == .linkActivated, ["http", "mailto"].contains(scheme) { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
            return
        }
        if let provider = provider(of: webView), navigationAction.navigationType == .linkActivated,
           navigationAction.targetFrame?.isMainFrame != false,
           !provider.owns(url), !isAuthenticationHost(url.host ?? ""), !isGmailContent(url, from: webView) {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
    private func isAuthenticationHost(_ host: String) -> Bool {
        ["openai.com", "auth0.com", "google.com", "apple.com", "microsoftonline.com"].contains {
            host == $0 || host.hasSuffix("." + $0)
        }
    }
    /// Gmail attachments and previews are served from googleusercontent.com.
    private func isGmailContent(_ url: URL, from webView: WKWebView) -> Bool {
        let host = url.host?.lowercased() ?? ""
        let gmail = provider(of: webView) == .gmail || popups.contains { $0.contentView === webView }
        return gmail && (host == "googleusercontent.com" || host.hasSuffix(".googleusercontent.com"))
    }
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let disposition = (navigationResponse.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        if navigationResponse.isForMainFrame, !navigationResponse.canShowMIMEType || disposition.hasPrefix("attachment") {
            decisionHandler(.download)
        } else {
            decisionHandler(.allow)
        }
    }
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        startDownload(download, in: webView)
    }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        startDownload(download, in: webView)
    }
    private func startDownload(_ download: WKDownload, in webView: WKWebView) {
        download.delegate = self
        prefs.toast("İndiriliyor…")
        // A popup opened only to deliver an attachment would otherwise stay blank.
        if webView.backForwardList.currentItem == nil,
           let window = popups.first(where: { $0.contentView === webView }) { window.close() }
    }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        let name = (suggestedFilename as NSString).lastPathComponent
        let safe = name.isEmpty || name.hasPrefix(".") ? "indirilen-dosya" : name
        let base = (safe as NSString).deletingPathExtension
        let ext = (safe as NSString).pathExtension
        var target = folder.appendingPathComponent(safe)
        var index = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)")
            index += 1
        }
        completionHandler(target)
    }
    func downloadDidFinish(_ download: WKDownload) {
        prefs.toast("İndirildi · İndirilenler klasörü")
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        prefs.toast("İndirme başarısız: \(error.localizedDescription)")
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, !["https", "about"].contains(url.scheme?.lowercased() ?? "") {
            return nil
        }
        if let url = navigationAction.request.url, let target = unwrapGoogleRedirect(url) {
            NSWorkspace.shared.open(target)
            return nil
        }
        if let url = navigationAction.request.url, let provider = provider(of: webView),
           !provider.owns(url), !isAuthenticationHost(url.host ?? ""), !isGmailContent(url, from: webView) {
            NSWorkspace.shared.open(url)
            return nil
        }
        let child = makeView(configuration)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 740, height: 740),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "NotchAI · Giriş"
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = child
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.level = .floating
        popups.append(window)
        auxiliaryWindowCount += 1
        window.center()
        window.makeKeyAndOrderFront(nil)
        return child
    }
    func webViewDidClose(_ webView: WKWebView) { popups.first { $0.contentView === webView }?.close() }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        popups.removeAll { $0 === window }
        auxiliaryWindowCount = max(0, auxiliaryWindowCount - 1)
    }
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        auxiliaryWindowCount += 1
        panel.begin { [weak self] response in
            completionHandler(response == .OK ? panel.urls : nil)
            self?.auxiliaryWindowCount = max(0, (self?.auxiliaryWindowCount ?? 1) - 1)
        }
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        showAlert(message, confirm: false) { _ in completionHandler() }
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        showAlert(message, confirm: true, completion: completionHandler)
    }
    private func showAlert(_ message: String, confirm: Bool, completion: @escaping (Bool) -> Void) {
        auxiliaryWindowCount += 1
        let alert = NSAlert()
        alert.messageText = "Web sayfası"
        alert.informativeText = message
        alert.addButton(withTitle: "Tamam")
        if confirm { alert.addButton(withTitle: "İptal") }
        let result = alert.runModal()
        auxiliaryWindowCount = max(0, auxiliaryWindowCount - 1)
        completion(result == .alertFirstButtonReturn)
    }
}

struct WebSurface: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
