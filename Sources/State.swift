import AppKit
import SwiftUI
import Security

@MainActor
final class Preferences: ObservableObject {
    private let defaults: UserDefaults
    @Published var provider: Provider { didSet { defaults.set(provider.rawValue, forKey: "provider") } }
    @Published var mode: ChatMode { didSet { defaults.set(mode.rawValue, forKey: "mode") } }
    @Published var fontSize: Double { didSet { defaults.set(fontSize, forKey: "fontSize") } }
    @Published var size: Int { didSet { defaults.set(size, forKey: "panelSize") } }
    @Published var hideDelay: Double { didSet { defaults.set(hideDelay, forKey: "hideDelay") } }
    @Published var webZoom: Double { didSet { defaults.set(webZoom, forKey: "webZoom") } }
    @Published var openAIModel: String { didSet { defaults.set(openAIModel, forKey: "openAIModel") } }
    @Published var perplexityModel: String { didSet { defaults.set(perplexityModel, forKey: "perplexityModel") } }
    @Published var keepHistory: Bool { didSet { defaults.set(keepHistory, forKey: "keepHistory") } }
    @Published var opacity: Double { didSet { defaults.set(opacity, forKey: "opacity") } }
    @Published var gmailMobile: Bool { didSet { defaults.set(gmailMobile, forKey: "gmailMobile") } }
    @Published var pinned = false
    @Published var showingSettings = false
    @Published var expanded = false
    @Published var topInset: CGFloat = 32
    @Published var banner = ""
    private var bannerTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["fontSize": 13.0, "panelSize": 1, "hideDelay": 0.0,
                                     "webZoom": 0.85, "keepHistory": false, "opacity": 0.9,
                                     "gmailMobile": true])
        // Apply the requested immediate-hide behavior to existing installs too.
        // Later choices in Settings remain persistent.
        if !defaults.bool(forKey: "instantHideDefaultApplied") {
            defaults.set(0.0, forKey: "hideDelay")
            defaults.set(true, forKey: "instantHideDefaultApplied")
        }
        provider = Provider(rawValue: defaults.string(forKey: "provider") ?? "") ?? .chatgpt
        mode = ChatMode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .web
        fontSize = min(16, max(11, defaults.double(forKey: "fontSize")))
        size = min(2, max(0, defaults.integer(forKey: "panelSize")))
        hideDelay = min(1.5, max(0, defaults.double(forKey: "hideDelay")))
        webZoom = min(1.1, max(0.65, defaults.double(forKey: "webZoom")))
        openAIModel = defaults.string(forKey: "openAIModel") ?? Provider.chatgpt.defaultModel
        perplexityModel = defaults.string(forKey: "perplexityModel") ?? Provider.perplexity.defaultModel
        keepHistory = defaults.bool(forKey: "keepHistory")
        opacity = min(1, max(0.4, defaults.double(forKey: "opacity")))
        gmailMobile = defaults.bool(forKey: "gmailMobile")
    }
    /// New web-only services keep a persisted native preference untouched so
    /// returning to ChatGPT or Perplexity restores the user's previous mode.
    var effectiveMode: ChatMode { provider.supportsNative ? mode : .web }
    var panelSize: NSSize {
        switch size {
        case 0: return NSSize(width: 460, height: 420)
        case 2: return NSSize(width: 600, height: 560)
        default: return NSSize(width: 520, height: 460)
        }
    }
    func model(for provider: Provider) -> String {
        guard provider.supportsNative else { return provider.defaultModel }
        let value = (provider == .chatgpt ? openAIModel : perplexityModel).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? provider.defaultModel : value
    }
    func toast(_ message: String) {
        bannerTask?.cancel()
        banner = message
        bannerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { self?.banner = "" }
        }
    }
}

enum KeychainStore {
    private static let service = "local.notchai.personal.apikey"
    private static func query(_ provider: Provider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: provider.rawValue]
    }
    static func load(_ provider: Provider) -> String {
        var request = query(provider)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
    static func save(_ key: String, for provider: Provider) throws {
        let request = query(provider)
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            let status = SecItemDelete(request as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw failure(status) }
            return
        }
        let attributes: [String: Any] = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(request as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = request.merging(attributes) { _, new in new }
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw failure(status) }
    }
    private static func failure(_ status: OSStatus) -> ServiceError {
        ServiceError(message: "Anahtar Zinciri hatası (\(status)). Anahtar kaydedilemedi.")
    }
}

@MainActor
final class ChatStore: ObservableObject {
    @Published private(set) var conversations: [String: [ChatMessage]] = [:]
    @Published private(set) var busy: Set<Provider> = []
    @Published var drafts: [String: String] = [:]
    @Published var errors: [String: String] = [:]
    private var tasks: [Provider: Task<Void, Never>] = [:]
    let prefs: Preferences
    private let historyURL: URL

    init(prefs: Preferences) {
        self.prefs = prefs
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        historyURL = base.appendingPathComponent("NotchAI", isDirectory: true).appendingPathComponent("history.json")
        if prefs.keepHistory, let data = try? Data(contentsOf: historyURL),
           let history = try? JSONDecoder().decode([String: [ChatMessage]].self, from: data) {
            conversations = history.mapValues { messages in
                messages.map { value in
                    var result = value
                    if result.state == .streaming { result.state = .interrupted }
                    return result
                }
            }
        }
    }
    func messages(_ provider: Provider) -> [ChatMessage] { conversations[provider.rawValue] ?? [] }
    func draft(_ provider: Provider) -> Binding<String> {
        Binding(get: { self.drafts[provider.rawValue] ?? "" }, set: { self.drafts[provider.rawValue] = $0 })
    }
    func lastAnswer(_ provider: Provider) -> ChatMessage? {
        messages(provider).last { $0.role == "assistant" && !$0.text.isEmpty }
    }
    func newChat(_ provider: Provider) {
        stop(provider)
        conversations[provider.rawValue] = []
        errors[provider.rawValue] = nil
        saveHistory()
    }
    func stop(_ provider: Provider) { tasks[provider]?.cancel() }
    func send(_ provider: Provider) {
        guard provider.supportsNative else {
            errors[provider.rawValue] = "\(provider.title) yalnızca Web modunu destekler."
            return
        }
        let question = (drafts[provider.rawValue] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !busy.contains(provider) else { return }
        let key = KeychainStore.load(provider)
        guard !key.isEmpty else {
            errors[provider.rawValue] = "Sade sohbet için Ayarlar’dan \(provider.apiTitle) API anahtarını ekle. Web modu anahtar istemez."
            prefs.showingSettings = true
            return
        }
        var context = conversationContext(messages(provider))
        context.append(["role": "user", "content": question])
        let answer = ChatMessage(role: "assistant", text: "", state: .streaming)
        conversations[provider.rawValue, default: []].append(contentsOf: [ChatMessage(role: "user", text: question), answer])
        drafts[provider.rawValue] = ""
        errors[provider.rawValue] = nil
        busy.insert(provider)
        let model = prefs.model(for: provider)
        tasks[provider] = Task { @MainActor [weak self] in
            guard let self = self else { return }
            var text = ""
            var sources: [String] = []
            var finished = false
            var truncated = false
            var lastPaint = Date.distantPast
            defer {
                self.busy.remove(provider)
                self.tasks[provider] = nil
                self.saveHistory()
            }
            do {
                guard let endpoint = provider.endpoint else {
                    throw ServiceError(message: "\(provider.title) yalnızca Web modunu destekler.")
                }
                var request = URLRequest(url: endpoint)
                request.httpMethod = "POST"
                request.timeoutInterval = 180
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                let instructions = "Reply in the user's language. Be clear and concise unless more detail is requested. Use short paragraphs."
                var body: [String: Any] = ["model": model, "stream": true]
                if provider == .chatgpt {
                    body["input"] = context
                    body["instructions"] = instructions
                    body["store"] = false
                    body["max_output_tokens"] = 4096
                } else {
                    body["messages"] = [["role": "system", "content": instructions]] + context
                    body["max_tokens"] = 4096
                }
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                guard let http = response as? HTTPURLResponse else { throw ServiceError(message: "Sunucuya bağlanılamadı.") }
                guard (200...299).contains(http.statusCode) else {
                    // Do not echo remote error bodies, which may contain request data.
                    throw ServiceError(message: Self.httpError(http.statusCode))
                }
                guard http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/event-stream") == true else {
                    throw ServiceError(message: "Sunucu akış biçiminde yanıt vermedi. Model ve bağlantı ayarlarını kontrol et.")
                }
                var decoder = SSEDecoder()
                @MainActor func accept(_ event: SSEEvent) throws {
                    let update = try decodeEvent(event, provider: provider)
                    text += update.text
                    if let citations = update.sources { sources = citations }
                    finished = finished || update.finished
                    truncated = truncated || update.truncated
                    if Date().timeIntervalSince(lastPaint) >= 0.045 {
                        self.update(answer.id, provider: provider, text: text, sources: sources, state: .streaming)
                        lastPaint = Date()
                    }
                }
                for try await byte in bytes {
                    try Task.checkCancellation()
                    if let event = decoder.feed(byte) { try accept(event) }
                }
                if let event = decoder.finish() { try accept(event) }
                try Task.checkCancellation()
                guard finished else { throw ServiceError(message: "Bağlantı yanıt tamamlanmadan kesildi. Gelen bölüm korundu.") }
                guard !text.isEmpty else { throw ServiceError(message: "Servis metin döndürmedi. Başka bir model veya yeni bir soru dene.") }
                self.update(answer.id, provider: provider, text: text, sources: sources, state: truncated ? .interrupted : .complete)
                if truncated { self.errors[provider.rawValue] = "Yanıt uzunluk sınırına ulaştı; görünen bölüm tam yanıt olmayabilir." }
            } catch {
                let cancelled = Task.isCancelled || (error as NSError).code == NSURLErrorCancelled
                self.update(answer.id, provider: provider, text: text, sources: sources, state: cancelled ? .interrupted : .failed)
                if self.messages(provider).contains(where: { $0.id == answer.id }) {
                    self.errors[provider.rawValue] = cancelled ? "Yanıt durduruldu." : error.localizedDescription
                    if text.isEmpty, (self.drafts[provider.rawValue] ?? "").isEmpty { self.drafts[provider.rawValue] = question }
                }
            }
        }
    }
    private func update(_ id: UUID, provider: Provider, text: String, sources: [String], state: MessageState) {
        var list = messages(provider)
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        list[index].text = text
        list[index].sources = sources
        list[index].state = state
        conversations[provider.rawValue] = list
    }
    func saveHistory() {
        do {
            if !prefs.keepHistory {
                if FileManager.default.fileExists(atPath: historyURL.path) { try FileManager.default.removeItem(at: historyURL) }
                return
            }
            try FileManager.default.createDirectory(at: historyURL.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let limited = conversations.mapValues { Array($0.suffix(100)) }
            let data = try JSONEncoder().encode(limited)
            try data.write(to: historyURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyURL.path)
        } catch { prefs.toast("Sohbet geçmişi kaydedilemedi: \(error.localizedDescription)") }
    }
    private static func httpError(_ status: Int) -> String {
        switch status {
        case 401, 403: return "API anahtarı veya model erişimi reddedildi (\(status)). Ayarlar’dan kontrol et."
        case 402, 429: return "API bakiyesi, kotası veya hız sınırı nedeniyle istek kabul edilmedi (\(status))."
        case 400, 404, 422: return "Model veya istek kabul edilmedi (\(status)). Ayarlar’daki model adını kontrol et."
        case 500...599: return "Serviste geçici bir hata var (\(status)). Biraz sonra tekrar dene."
        default: return "İstek tamamlanamadı (HTTP \(status))."
        }
    }
}
