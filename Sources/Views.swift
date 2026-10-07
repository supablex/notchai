import AppKit
import SwiftUI
import ServiceManagement

// Explicitly select the longstanding property wrapper. Newer SDKs also expose
// a State macro whose plugin may not ship with Command Line Tools.
private typealias ViewState<Value> = SwiftUI.State<Value>

private let accent = Color(red: 0.08, green: 0.42, blue: 0.31)
private let muted = Color(white: 0.40)
private let surface = Color(red: 0.95, green: 0.96, blue: 0.96)

struct NotchShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 24
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct SmallIcon: View {
    let symbol: String
    let help: String
    var active = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(active ? accent : Color(white: 0.38))
                .frame(width: 26, height: 26)
                .background(active ? accent.opacity(0.12) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

struct PanelView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var web: WebStore
    @ObservedObject var chat: ChatStore
    var hide: () -> Void
    var copy: () -> Void
    @ViewState private var gmailQuery = ""

    var body: some View {
        VStack(spacing: 0) {
            Color.white.frame(height: prefs.topInset)
            header
            Rectangle().fill(Color.black.opacity(0.09)).frame(height: 1)
            ZStack(alignment: .bottom) {
                Group {
                    if prefs.showingSettings {
                        SettingsView(prefs: prefs)
                    } else if prefs.effectiveMode == .web {
                        webContent
                    } else {
                        NativeChatView(prefs: prefs, chat: chat)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if !prefs.banner.isEmpty {
                    Text(prefs.banner)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(accent)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color(red: 0.91, green: 0.96, blue: 0.93), in: RoundedRectangle(cornerRadius: 9))
                        .padding(10)
                        .allowsHitTesting(false)
                }
            }
            Rectangle().fill(Color.black.opacity(0.09)).frame(height: 1)
            footer
        }
        .background(Color.white)
        .clipShape(NotchShape())
        .overlay(NotchShape().stroke(Color.black.opacity(0.10), lineWidth: 1))
        .preferredColorScheme(.light)
        .font(.system(size: 12))
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(Provider.allCases) { provider in
                    Button { prefs.provider = provider } label: {
                        HStack(spacing: 5) {
                            if prefs.provider == provider { Circle().fill(accent).frame(width: 5, height: 5) }
                            Text(provider.compactTitle)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                            if provider == .gmail && web.gmailUnread > 0 {
                                Text(web.gmailUnread > 99 ? "99+" : "\(web.gmailUnread)")
                                    .font(.system(size: 9, weight: .semibold)).foregroundColor(.white)
                                    .padding(.horizontal, 5).frame(height: 15)
                                    .background(accent, in: Capsule())
                                    .fixedSize()
                            }
                        }
                        .foregroundColor(prefs.provider == provider ? Color(white: 0.10) : muted)
                        .frame(maxWidth: .infinity).frame(height: 27)
                        .background(prefs.provider == provider ? Color(white: 0.93) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .help(provider.title)
                    .accessibilityLabel(provider.title)
                    .accessibilityAddTraits(prefs.provider == provider ? .isSelected : [])
                }
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity)
            .frame(height: 31)
            HStack(spacing: 6) {
                Circle().fill(accent).frame(width: 5, height: 5)
                Text(prefs.provider.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityLabel(prefs.provider.title)
                Spacer(minLength: 2)
                HStack(spacing: 4) {
                    Image(systemName: "circle.lefthalf.filled").font(.system(size: 10)).foregroundColor(muted)
                    Slider(value: $prefs.opacity, in: 0.4...1).controlSize(.mini).tint(accent).frame(width: 72)
                }
                .help("Saydamlık · %\(Int((1 - prefs.opacity) * 100))")
                .accessibilityLabel("Panel saydamlığı")
                SmallIcon(symbol: prefs.provider.homeActionSymbol, help: prefs.provider.homeActionTitle) {
                    if prefs.effectiveMode == .web { web.newChat(prefs.provider) } else { chat.newChat(prefs.provider) }
                }
                SmallIcon(symbol: prefs.pinned ? "pin.fill" : "pin", help: "Paneli açık tut", active: prefs.pinned) { prefs.pinned.toggle() }
                SmallIcon(symbol: "slider.horizontal.3", help: "Ayarlar", active: prefs.showingSettings) { prefs.showingSettings.toggle() }
                SmallIcon(symbol: "chevron.up", help: "Gizle · Esc", action: hide)
            }
            .padding(.horizontal, 13)
            .frame(height: 34)
        }
        .frame(height: 65)
    }

    private var webContent: some View {
        VStack(spacing: 0) {
            if prefs.provider == .gmail {
                HStack(spacing: 3) {
                    SmallIcon(symbol: "tray", help: "Gelen kutusu") { web.openGmail(.inbox) }
                    SmallIcon(symbol: "envelope.badge", help: "Okunmamışlar") { web.openGmail(.unread) }
                    SmallIcon(symbol: "star", help: "Yıldızlılar") { web.openGmail(.starred) }
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass").font(.system(size: 10)).foregroundColor(muted)
                        TextField("Postalarda ara (ör. from:ali fatura)", text: $gmailQuery)
                            .textFieldStyle(.plain).font(.system(size: 11))
                            .onSubmit { web.openGmail(.search(gmailQuery)) }
                        if !gmailQuery.isEmpty {
                            Button { gmailQuery = ""; web.openGmail(.inbox) } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 10)).foregroundColor(muted)
                            }.buttonStyle(.plain).help("Aramayı temizle")
                        }
                    }
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(Color(white: 0.93), in: RoundedRectangle(cornerRadius: 7))
                    Button { web.openGmail(.compose) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.pencil").font(.system(size: 11))
                            Text("Yaz").font(.system(size: 11, weight: .medium))
                        }
                        .foregroundColor(.white).padding(.horizontal, 9).frame(height: 24)
                        .background(accent, in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain).help("Yeni e-posta")
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.97))
            }
            ZStack(alignment: .top) {
                WebSurface(webView: web.view(for: prefs.provider)).id(prefs.provider)
                if web.loading[prefs.provider.rawValue] == true {
                    ProgressView().progressViewStyle(.linear).tint(accent).frame(height: 2)
                }
                if let error = web.failures[prefs.provider.rawValue] {
                    VStack(spacing: 12) {
                        Image(systemName: "wifi.exclamationmark").font(.system(size: 24)).foregroundColor(muted)
                        Text(error).font(.system(size: 12)).multilineTextAlignment(.center)
                        Button("Yeniden dene") { web.reload(prefs.provider) }
                        Button("Tarayıcıda aç") { web.openInBrowser(prefs.provider) }.buttonStyle(.plain).foregroundColor(accent)
                    }
                    .padding(30).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if prefs.provider.supportsNative {
                HStack(spacing: 2) {
                    modeButton("Web", mode: .web)
                    modeButton("Sade", mode: .native)
                }.padding(2).background(Color(white: 0.94), in: RoundedRectangle(cornerRadius: 7))
            } else {
                Text("Web")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(Color(white: 0.10))
                    .padding(.horizontal, 9).frame(height: 22)
                    .background(Color(white: 0.85), in: RoundedRectangle(cornerRadius: 5))
                    .padding(2).background(Color(white: 0.94), in: RoundedRectangle(cornerRadius: 7))
                    .accessibilityLabel("Web modu")
            }
            if prefs.effectiveMode == .web {
                SmallIcon(symbol: "arrow.clockwise", help: "Sayfayı yenile") { web.reload(prefs.provider) }
                SmallIcon(symbol: "arrow.up.right", help: "Tarayıcıda aç") { web.openInBrowser(prefs.provider) }
            } else {
                Text("API").font(.system(size: 9, weight: .medium)).foregroundColor(muted)
            }
            Spacer(minLength: 0)
            Button(action: copy) {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.doc").font(.system(size: 11))
                    Text(prefs.provider.supportsNative ? "Yanıtı kopyala" : "Seçimi kopyala")
                        .font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Text("⌘⇧C").font(.system(size: 10)).foregroundColor(muted)
                }.foregroundColor(Color(white: 0.20)).padding(.horizontal, 8).frame(height: 28)
            }
            .buttonStyle(.plain)
            .help(prefs.provider.supportsNative ? "Son yanıtı kopyala · ⌘⇧C" : "Seçili metni kopyala · ⌘⇧C")
            .accessibilityLabel(prefs.provider.supportsNative ? "Son yanıtı kopyala" : "Seçili metni kopyala")
        }.padding(.horizontal, 15).frame(height: 43)
    }
    private func modeButton(_ title: String, mode: ChatMode) -> some View {
        Button { prefs.mode = mode } label: {
            Text(title).font(.system(size: 10, weight: .medium))
                .foregroundColor(prefs.mode == mode ? Color(white: 0.10) : muted)
                .padding(.horizontal, 9).frame(height: 22)
                .background(prefs.mode == mode ? Color(white: 0.85) : .clear, in: RoundedRectangle(cornerRadius: 5))
        }.buttonStyle(.plain).help(mode == .web ? "Kendi hesabınla web sohbeti" : "API anahtarıyla kompakt sohbet")
    }
}

struct NativeChatView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var chat: ChatStore

    var body: some View {
        let provider = prefs.provider
        let messages = chat.messages(provider)
        let busy = chat.busy.contains(provider)
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 17) {
                        if messages.isEmpty { welcome }
                        ForEach(messages) { message in
                            MessageRow(message: message, provider: provider, fontSize: prefs.fontSize) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(message.copyText, forType: .string)
                                prefs.toast("Yanıt kopyalandı")
                            }
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }.padding(18)
                }
                .onChange(of: messages.last?.text) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
                .onChange(of: messages.count) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
            }
            if let error = chat.errors[provider.rawValue] {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "info.circle")
                    Text(error).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { chat.errors[provider.rawValue] = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                }
                .font(.system(size: 11)).foregroundColor(Color(red: 0.48, green: 0.29, blue: 0.08))
                .padding(10).background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                .padding(.horizontal, 14).padding(.bottom, 8)
            }
            HStack(alignment: .bottom, spacing: 7) {
                ZStack(alignment: .topLeading) {
                    if (chat.drafts[provider.rawValue] ?? "").isEmpty {
                        Text("Bir şey sor…").font(.system(size: prefs.fontSize)).foregroundColor(muted)
                            .padding(.leading, 7).padding(.top, 7).allowsHitTesting(false)
                    }
                    Composer(text: chat.draft(provider), fontSize: prefs.fontSize) { chat.send(provider) }
                        .frame(height: 54)
                }
                Button { if busy { chat.stop(provider) } else { chat.send(provider) } } label: {
                    Image(systemName: busy ? "stop.fill" : "arrow.up")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white).frame(width: 29, height: 29)
                        .background(accent, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain).padding(.bottom, 5)
                .disabled(!busy && (chat.drafts[provider.rawValue] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help(busy ? "Yanıtı durdur" : "Gönder · Enter")
            }
            .padding(7).background(surface, in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(Color.black.opacity(0.09), lineWidth: 1))
            .padding(.horizontal, 14)
            HStack {
                Text("Enter gönderir · ⇧Enter yeni satır")
                Spacer()
                Text(busy ? "Yanıt yazılıyor…" : prefs.model(for: provider)).lineLimit(1)
            }.font(.system(size: 9)).foregroundColor(muted).padding(.horizontal, 18).padding(.vertical, 7)
        }
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "sparkle").font(.system(size: 19)).foregroundColor(accent)
                .frame(width: 38, height: 38).background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            Text("Küçük bir alan.\nİhtiyacın olan cevap.")
                .font(.system(size: 17, weight: .medium)).lineSpacing(2)
            Text("Sorunu yaz; yanıtı buradan kopyala.\nSade mod için API anahtarını Ayarlar’a ekle.")
                .font(.system(size: 12)).foregroundColor(muted).lineSpacing(3)
            HStack(spacing: 7) {
                suggestion("Metni özetle", prompt: "Aşağıdaki metni kısaca özetle:\n")
                suggestion("Çeviri yap", prompt: "Aşağıdaki metni Norveççeye çevir:\n")
            }.padding(.top, 3)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
    }
    private func suggestion(_ label: String, prompt: String) -> some View {
        Button { chat.drafts[prefs.provider.rawValue] = prompt } label: {
            Text(label).font(.system(size: 11)).foregroundColor(Color(white: 0.30))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Color.black.opacity(0.045), in: Capsule())
        }.buttonStyle(.plain)
    }
}

struct MessageRow: View {
    let message: ChatMessage
    let provider: Provider
    let fontSize: Double
    let copy: () -> Void
    var body: some View {
        if message.role == "user" {
            HStack {
                Spacer(minLength: 35)
                Text(message.text).font(.system(size: fontSize)).textSelection(.enabled)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(surface, in: RoundedRectangle(cornerRadius: 12))
            }
        } else {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: provider == .chatgpt ? "sparkle" : "asterisk").foregroundColor(accent)
                    Text(provider.apiTitle).foregroundColor(muted)
                    if message.state == .interrupted || message.state == .failed { Text("· tamamlanmadı").foregroundColor(muted) }
                    Spacer()
                    if !message.text.isEmpty { SmallIcon(symbol: "doc.on.doc", help: "Bu yanıtı kopyala", action: copy) }
                }.font(.system(size: 10, weight: .medium)).frame(height: 17)
                if message.text.isEmpty {
                    Text(message.state == .streaming ? "Yanıt hazırlanıyor…" : "Yanıt alınamadı.")
                        .font(.system(size: 12)).foregroundColor(muted)
                } else {
                    Text(markdown(message.text)).font(.system(size: fontSize)).lineSpacing(4)
                        .foregroundColor(Color(white: 0.13)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !message.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(message.sources.enumerated()), id: \.offset) { index, value in
                            if let url = URL(string: value), ["http", "https"].contains(url.scheme ?? "") {
                                Link("[\(index + 1)] \(url.host ?? value)", destination: url)
                                    .font(.system(size: 10)).foregroundColor(accent).lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
    }
    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

final class ComposerTextView: NSTextView {
    var submit: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76), !event.modifierFlags.contains(.shift), !hasMarkedText() {
            submit?(); return
        }
        super.keyDown(with: event)
    }
}

struct Composer: NSViewRepresentable {
    @Binding var text: String
    let fontSize: Double
    let send: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        let editor = ComposerTextView(frame: .zero)
        editor.delegate = context.coordinator
        editor.isRichText = false
        editor.allowsUndo = true
        editor.drawsBackground = false
        editor.textColor = NSColor(calibratedWhite: 0.13, alpha: 1)
        editor.insertionPointColor = .black
        editor.font = .systemFont(ofSize: fontSize)
        editor.textContainerInset = NSSize(width: 2, height: 6)
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = true
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        editor.minSize = .zero
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.setAccessibilityLabel("Sorunu yaz")
        editor.string = text
        editor.submit = send
        scroll.documentView = editor
        return scroll
    }
    func updateNSView(_ view: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = view.documentView as? ComposerTextView else { return }
        if editor.string != text { editor.string = text; editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0)) }
        editor.font = .systemFont(ofSize: fontSize)
        editor.submit = send
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: Composer
        init(_ parent: Composer) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            if let editor = notification.object as? NSTextView { parent.text = editor.string }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var prefs: Preferences
    @ViewState private var openAIKey = ""
    @ViewState private var perplexityKey = ""
    @ViewState private var loginEnabled = SMAppService.mainApp.status == .enabled
    @ViewState private var keyError = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Tam sana göre.").font(.system(size: 16, weight: .medium))
                    Spacer()
                    Button("Bitti") { prefs.showingSettings = false }.buttonStyle(.plain).foregroundColor(accent)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("PANEL").font(.system(size: 9, weight: .semibold)).foregroundColor(muted)
                    Picker("Boyut", selection: $prefs.size) {
                        Text("Küçük · 460").tag(0)
                        Text("Kompakt · 520").tag(1)
                        Text("Rahat · 600").tag(2)
                    }.pickerStyle(.segmented).labelsHidden()
                    HStack { Text("Sade mod yazısı"); Spacer(); Text("\(Int(prefs.fontSize)) pt").foregroundColor(muted) }
                    Slider(value: $prefs.fontSize, in: 11...16, step: 1).tint(accent)
                    HStack { Text("Web ölçeği"); Spacer(); Text("%\(Int(prefs.webZoom * 100))").foregroundColor(muted) }
                    Slider(value: $prefs.webZoom, in: 0.65...1.1, step: 0.05).tint(accent)
                    HStack { Text("Gizlenme gecikmesi"); Spacer(); Text(prefs.hideDelay == 0 ? "Anında" : String(format: "%.1f sn", prefs.hideDelay)).foregroundColor(muted) }
                    Slider(value: $prefs.hideDelay, in: 0...1.5, step: 0.1).tint(accent)
                    Toggle("Gmail’i mobil görünümde aç", isOn: $prefs.gmailMobile).toggleStyle(.switch).controlSize(.small)
                    Text("Dar panelde daha okunaklı dokunmatik Gmail arayüzü. Kapatınca masaüstü Gmail açılır.")
                        .font(.system(size: 10)).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
                    Toggle("Mac açılınca başlat", isOn: $loginEnabled).toggleStyle(.switch).controlSize(.small)
                        .onChange(of: loginEnabled) { enabled in
                            do {
                                if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                                if SMAppService.mainApp.status == .requiresApproval {
                                    prefs.toast("Sistem Ayarları → Giriş Öğeleri’nde NotchAI’yi etkinleştir.")
                                    SMAppService.openSystemSettingsLoginItems()
                                }
                            } catch { prefs.toast("Başlangıç ayarı değiştirilemedi: \(error.localizedDescription)") }
                        }
                }
                Divider().overlay(Color.black.opacity(0.08))
                VStack(alignment: .leading, spacing: 10) {
                    Text("SADE SOHBET · İSTEĞE BAĞLI API").font(.system(size: 9, weight: .semibold)).foregroundColor(muted)
                    Text("Web modunda hesabına giriş yapman yeterli. Sade mod ayrı bir API anahtarı ve kullanım bakiyesi gerektirir.")
                        .font(.system(size: 11)).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
                    SecureField("OpenAI API anahtarı", text: $openAIKey).textFieldStyle(.roundedBorder)
                    TextField("OpenAI modeli", text: $prefs.openAIModel).textFieldStyle(.roundedBorder)
                    SecureField("Perplexity API anahtarı", text: $perplexityKey).textFieldStyle(.roundedBorder)
                    TextField("Perplexity modeli", text: $prefs.perplexityModel).textFieldStyle(.roundedBorder)
                    HStack {
                        Link("OpenAI anahtarı", destination: URL(string: "https://platform.openai.com/api-keys")!)
                        Text("·").foregroundColor(muted)
                        Link("Perplexity anahtarı", destination: URL(string: "https://www.perplexity.ai/account/api/keys")!)
                        Spacer()
                    }.font(.system(size: 10)).tint(accent)
                    Text("Anahtarlar macOS Anahtar Zinciri’nde tutulur. Bir anahtarı silmek için alanını boşaltıp kaydet.")
                        .font(.system(size: 10)).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
                    if !keyError.isEmpty { Text(keyError).font(.system(size: 11)).foregroundColor(.orange) }
                    Button("Anahtarları kaydet") {
                        do {
                            try KeychainStore.save(openAIKey, for: .chatgpt)
                            try KeychainStore.save(perplexityKey, for: .perplexity)
                            keyError = ""; prefs.toast("Anahtarlar kaydedildi")
                        } catch { keyError = error.localizedDescription }
                    }.controlSize(.small)
                    Toggle("Sade sohbet geçmişini bu Mac’te sakla", isOn: $prefs.keepHistory)
                        .toggleStyle(.switch).controlSize(.small)
                    Text("Kapalıyken sohbet yalnızca uygulama açık olduğu sürece korunur. Web oturumları ve geçmişi ilgili site tarafından yönetilir.")
                        .font(.system(size: 10)).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                Text("Giriş sayfası açılmıyorsa site gömülü tarayıcıyı desteklemiyor olabilir. E-posta ile girişi deneyebilir veya Sade modu kullanabilirsin. Gmail için gerekirse Tarayıcıda aç düğmesini kullan. Harici tarayıcı oturumu bu panele aktarılmaz.")
                    .font(.system(size: 10)).foregroundColor(muted).fixedSize(horizontal: false, vertical: true)
                Text("NotchAI 1.0.8 · ⌥2 göster/gizle · Bağımsız kişisel uygulama").font(.system(size: 9)).foregroundColor(muted)
            }.font(.system(size: 12)).padding(18)
        }.onAppear { openAIKey = KeychainStore.load(.chatgpt); perplexityKey = KeychainStore.load(.perplexity) }
    }
}
