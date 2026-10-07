import Foundation
import CoreGraphics

/// A reachable approach region below and beside the physical camera housing.
/// Auxiliary rectangles can be absent or unusable during display transitions.
func notchApproachRect(frame: CGRect, safeTop: CGFloat,
                       leftWidth: CGFloat?, rightWidth: CGFloat?) -> CGRect {
    var center = frame.midX
    var notchWidth: CGFloat = 200
    if let left = leftWidth, let right = rightWidth, left > 0, right > 0 {
        let gap = frame.width - left - right
        if gap >= 80 && gap <= 400 {
            notchWidth = gap
            center = frame.minX + left + gap / 2
        }
    }
    let width = min(notchWidth + 80, frame.width)
    let depth = min(max(32, safeTop) + 32, 132)
    // Include the absolute screen edge as CGRect.contains excludes maxY.
    return CGRect(x: center - width / 2, y: frame.maxY - depth,
                  width: width, height: depth + 2)
}

enum Provider: String, CaseIterable, Codable, Identifiable {
    case chatgpt, perplexity, copilot, duckai, gmail
    var id: String { rawValue }
    var title: String {
        switch self {
        case .chatgpt: return "ChatGPT"
        case .perplexity: return "Perplexity"
        case .copilot: return "GitHub Copilot"
        case .duckai: return "Duck.ai"
        case .gmail: return "Gmail"
        }
    }
    /// The compact label is used only in the five-button service strip.
    var compactTitle: String {
        switch self {
        case .chatgpt: return "ChatGPT"
        case .perplexity: return "Perplexity"
        case .copilot: return "Copilot"
        case .duckai: return "Duck.ai"
        case .gmail: return "Gmail"
        }
    }
    var apiTitle: String {
        switch self {
        case .chatgpt: return "OpenAI"
        case .perplexity: return "Perplexity"
        case .copilot: return "GitHub Copilot"
        case .duckai: return "Duck.ai"
        case .gmail: return "Gmail"
        }
    }
    var website: URL {
        switch self {
        case .chatgpt: return URL(string: "https://chatgpt.com/")!
        case .perplexity: return URL(string: "https://www.perplexity.ai/")!
        case .copilot: return URL(string: "https://github.com/copilot")!
        case .duckai: return URL(string: "https://duck.ai/")!
        case .gmail: return URL(string: "https://mail.google.com/mail/u/0/")!
        }
    }
    var endpoint: URL? {
        switch self {
        case .chatgpt: return URL(string: "https://api.openai.com/v1/responses")!
        case .perplexity: return URL(string: "https://api.perplexity.ai/v1/sonar")!
        case .copilot, .duckai, .gmail: return nil
        }
    }
    var defaultModel: String {
        switch self {
        case .chatgpt: return "gpt-4.1-mini"
        case .perplexity: return "sonar"
        case .copilot, .duckai, .gmail: return ""
        }
    }
    var supportsNative: Bool {
        switch self {
        case .chatgpt, .perplexity: return true
        case .copilot, .duckai, .gmail: return false
        }
    }
    var homeActionTitle: String {
        switch self {
        case .gmail: return "Gelen kutusu"
        case .chatgpt, .perplexity, .copilot, .duckai: return "Yeni sohbet"
        }
    }
    var homeActionSymbol: String {
        switch self {
        case .gmail: return "tray"
        case .chatgpt, .perplexity, .copilot, .duckai: return "plus"
        }
    }
    func owns(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        let roots: [String]
        switch self {
        case .chatgpt: roots = ["chatgpt.com"]
        case .perplexity: roots = ["perplexity.ai"]
        case .copilot: roots = ["github.com"]
        case .duckai: roots = ["duck.ai", "duckduckgo.com"]
        case .gmail: roots = ["mail.google.com"]
        }
        return roots.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

enum GmailView: Equatable {
    case inbox, unread, starred, compose
    case search(String)
    var fragment: String {
        switch self {
        case .inbox: return "#inbox"
        case .unread: return "#search/is%3Aunread+in%3Ainbox"
        case .starred: return "#starred"
        case .compose: return "#inbox?compose=new"
        case .search(let query):
            let words = query.split(whereSeparator: \.isWhitespace).map {
                String($0).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            }
            return words.isEmpty ? "#inbox" : "#search/" + words.joined(separator: "+")
        }
    }
    var url: URL { URL(string: Provider.gmail.website.absoluteString + fragment)! }

    /// Gmail's touch layout fits the narrow panel; it uses its own hash routes.
    static let mobileHome = URL(string: "https://mail.google.com/mail/mu/mp/")!
    var mobileFragment: String {
        switch self {
        case .inbox: return ""
        case .unread: return "#tl/search/is%3Aunread%20in%3Ainbox"
        case .starred: return "#tl/Starred"
        case .compose: return "#co"
        case .search(let query):
            let words = query.split(whereSeparator: \.isWhitespace).map {
                String($0).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            }
            return words.isEmpty ? "" : "#tl/search/" + words.joined(separator: "%20")
        }
    }
    var mobileURL: URL { URL(string: Self.mobileHome.absoluteString + mobileFragment)! }
    func url(mobile: Bool) -> URL { mobile ? mobileURL : url }
}

/// iPhone Safari identity so Gmail serves its mobile web layout.
/// Safari keeps the OS token frozen at 18_6 from Safari 26 onward.
func gmailMobileUserAgent(safariVersion: String?) -> String {
    let version = safariVersion.flatMap { $0.isEmpty ? nil : $0 } ?? "18.0"
    return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/\(version) Mobile/15E148 Safari/604.1"
}

/// Mobile Gmail URLs do not open in desktop browsers; those use the desktop inbox.
func isGmailMobileURL(_ url: URL?) -> Bool {
    guard let url, Provider.gmail.owns(url) else { return false }
    return url.path.hasPrefix("/mail/mu/")
}

/// Gmail titles look like "Inbox (12) - name@gmail.com - Gmail".
func gmailUnreadCount(title: String?) -> Int {
    guard let first = title?.components(separatedBy: " - ").first,
          let open = first.lastIndex(of: "("),
          let close = first[open...].firstIndex(of: ")") else { return 0 }
    return Int(first[first.index(after: open)..<close].filter(\.isNumber)) ?? 0
}

/// Gmail wraps message links in google.com/url?q=…; open the destination directly.
func unwrapGoogleRedirect(_ url: URL) -> URL? {
    guard let host = url.host?.lowercased(), host == "google.com" || host.hasSuffix(".google.com"),
          url.path == "/url",
          let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
          let value = items.first(where: { $0.name == "q" || $0.name == "url" })?.value,
          let target = URL(string: value),
          ["http", "https"].contains(target.scheme?.lowercased() ?? "") else { return nil }
    return target
}

enum ChatMode: String, CaseIterable { case web, native }
enum MessageState: String, Codable { case complete, streaming, interrupted, failed }

struct ChatMessage: Identifiable, Codable {
    var id = UUID()
    var role: String
    var text: String
    var sources: [String] = []
    var state: MessageState = .complete

    var copyText: String {
        let links = sources.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
        return text + (links.isEmpty ? "" : "\n\n" + links)
    }
}

/// Only complete exchanges enter context. A failed request never leaves an
/// orphan user message in a later request. Provider histories stay separate.
func conversationContext(_ messages: [ChatMessage], limit: Int = 10) -> [[String: String]] {
    var pairs: [[[String: String]]] = []
    var question: ChatMessage?
    for message in messages {
        if message.role == "user" { question = message; continue }
        if message.role == "assistant", message.state == .complete,
           !message.text.isEmpty, let user = question {
            pairs.append([["role": "user", "content": user.text],
                          ["role": "assistant", "content": message.text]])
        }
        question = nil
    }
    return Array(pairs.suffix(max(0, limit))).flatMap { $0 }
}

struct SSEEvent { var name: String; var data: String }

/// Parses byte boundaries, CRLF, comments and multi-line SSE data without
/// splitting a UTF-8 character. Independent of AppKit for command-line tests.
struct SSEDecoder {
    private var line: [UInt8] = []
    private var dataLines: [String] = []
    private var eventName = "message"
    mutating func feed(_ byte: UInt8) -> SSEEvent? {
        guard byte == 10 else { line.append(byte); return nil }
        return consumeLine()
    }
    mutating func finish() -> SSEEvent? {
        if !line.isEmpty { _ = consumeLine() }
        return dispatch()
    }
    private mutating func consumeLine() -> SSEEvent? {
        if line.last == 13 { line.removeLast() }
        let value = String(decoding: line, as: UTF8.self)
        line.removeAll(keepingCapacity: true)
        if value.isEmpty { return dispatch() }
        if value.hasPrefix(":") { return nil }
        let parts = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let field = String(parts[0])
        var payload = parts.count > 1 ? String(parts[1]) : ""
        if payload.hasPrefix(" ") { payload.removeFirst() }
        if field == "data" { dataLines.append(payload) }
        if field == "event" { eventName = payload }
        return nil
    }
    private mutating func dispatch() -> SSEEvent? {
        defer { dataLines.removeAll(keepingCapacity: true); eventName = "message" }
        guard !dataLines.isEmpty else { return nil }
        return SSEEvent(name: eventName, data: dataLines.joined(separator: "\n"))
    }
}

struct StreamUpdate {
    var text = ""
    var sources: [String]? = nil
    var finished = false
    var truncated = false
}

struct ServiceError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

func decodeEvent(_ event: SSEEvent, provider: Provider) throws -> StreamUpdate {
    guard provider.supportsNative else {
        throw ServiceError(message: "\(provider.title) yalnızca Web modunu destekler.")
    }
    if event.data == "[DONE]" { return StreamUpdate(finished: true) }
    guard let data = event.data.data(using: .utf8),
          let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw ServiceError(message: "Sunucudan okunamayan bir yanıt geldi.")
    }
    if let error = object["error"] as? [String: Any] {
        throw ServiceError(message: error["message"] as? String ?? "Servis isteği başarısız oldu.")
    }
    if provider == .chatgpt {
        let type = object["type"] as? String ?? event.name
        switch type {
        case "response.output_text.delta", "response.refusal.delta":
            return StreamUpdate(text: object["delta"] as? String ?? "")
        case "response.completed": return StreamUpdate(finished: true)
        case "response.incomplete": return StreamUpdate(finished: true, truncated: true)
        case "error", "response.failed":
            let response = object["response"] as? [String: Any]
            let error = response?["error"] as? [String: Any]
            throw ServiceError(message: error?["message"] as? String ?? object["message"] as? String ?? "OpenAI yanıtı tamamlayamadı.")
        default: return StreamUpdate()
        }
    }
    let choice = (object["choices"] as? [[String: Any]])?.first
    let delta = choice?["delta"] as? [String: Any]
    let reason = choice?["finish_reason"] as? String
    return StreamUpdate(text: delta?["content"] as? String ?? "",
                        sources: object["citations"] as? [String],
                        finished: reason != nil, truncated: reason == "length")
}
