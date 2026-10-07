import Foundation
import CoreGraphics

@main
struct CoreTests {
    static var count = 0
    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        count += 1
        if !condition() { fatalError("FAIL: \(message)") }
    }
    static func parse(_ value: String) -> [SSEEvent] {
        var parser = SSEDecoder()
        var events: [SSEEvent] = []
        for byte in value.utf8 { if let event = parser.feed(byte) { events.append(event) } }
        if let event = parser.finish() { events.append(event) }
        return events
    }

    static func providerChecks() throws {
        // Raw values are persisted in preferences and history keys. Keep this
        // check explicit so adding a tab cannot silently rename old data.
        let providers: [(Provider, String)] = [
            (.chatgpt, "chatgpt"),
            (.perplexity, "perplexity"),
            (.copilot, "copilot"),
            (.duckai, "duckai"),
            (.gmail, "gmail")
        ]
        expect(Provider.allCases.map(\.rawValue) == providers.map(\.1), "provider order and raw values are stable")
        for (provider, rawValue) in providers {
            expect(provider.rawValue == rawValue, "provider raw value " + rawValue)
            let encoded = try JSONEncoder().encode(provider)
            expect(String(data: encoded, encoding: .utf8) == "\"" + rawValue + "\"",
                   "provider Codable writes stable raw value " + rawValue)
            let decoded = try JSONDecoder().decode(Provider.self, from: encoded)
            expect(decoded.rawValue == rawValue, "provider Codable round trip " + rawValue)
        }

        expect(Provider.chatgpt.supportsNative && Provider.chatgpt.endpoint != nil,
               "ChatGPT keeps native API capability")
        expect(Provider.perplexity.supportsNative && Provider.perplexity.endpoint != nil,
               "Perplexity keeps native API capability")
        for provider in [Provider.copilot, .duckai, .gmail] {
            expect(!provider.supportsNative && provider.endpoint == nil,
                   provider.rawValue + " is web-only and has no API endpoint")
        }

        expect(Provider.copilot.website.absoluteString == "https://github.com/copilot",
               "Copilot opens its requested home URL")
        expect(Provider.duckai.website.absoluteString == "https://duck.ai/",
               "Duck.ai opens its requested home URL")
        expect(Provider.gmail.website.absoluteString == "https://mail.google.com/mail/u/0/",
               "Gmail opens its requested home URL")

        // These cases exercise host boundaries rather than merely checking the
        // happy-path URL. A lookalike host must never be treated as a service.
        let owned: [(Provider, String)] = [
            (.copilot, "https://github.com/copilot"),
            (.duckai, "https://duck.ai/"),
            (.gmail, "https://mail.google.com/mail/u/0/")
        ]
        for (provider, value) in owned {
            expect(provider.owns(URL(string: value)), "real " + provider.rawValue + " host")
        }
        expect(Provider.copilot.owns(URL(string: "https://gist.github.com/example")),
               "Copilot allows a genuine github.com subdomain")
        expect(Provider.duckai.owns(URL(string: "https://www.duck.ai/")),
               "Duck.ai allows a genuine duck.ai subdomain")
        expect(Provider.gmail.owns(URL(string: "https://mail.google.com/mail/u/0/#inbox")),
               "Gmail owns inbox paths on mail.google.com")
        expect(!Provider.copilot.owns(URL(string: "https://github.com.attacker.test/copilot")),
               "Copilot rejects a suffixed lookalike host")
        expect(!Provider.copilot.owns(URL(string: "https://evilgithub.com/copilot")),
               "Copilot rejects a prefixed lookalike host")
        expect(!Provider.duckai.owns(URL(string: "https://duck.ai.attacker.test/")),
               "Duck.ai rejects a suffixed lookalike host")
        expect(!Provider.gmail.owns(URL(string: "https://mail.google.com.attacker.test/mail/u/0/")),
               "Gmail rejects a suffixed lookalike host")
        expect(!Provider.gmail.owns(URL(string: "https://google.com/mail/u/0/")),
               "Gmail does not broaden ownership to all of google.com")
        expect(!Provider.copilot.owns(URL(string: "http://github.com/copilot")),
               "provider ownership requires HTTPS")

        // Web-only providers must never enter the SSE decoder, including the
        // terminal marker that would otherwise look like a harmless success.
        for provider in [Provider.copilot, .duckai, .gmail] {
            var rejectedDelta = false
            do {
                _ = try decodeEvent(SSEEvent(name: "message", data: "{\"choices\":[{\"delta\":{\"content\":\"unsafe\"}}]}"), provider: provider)
            } catch { rejectedDelta = true }
            expect(rejectedDelta, "native decoder rejects " + provider.rawValue + " payload")

            var rejectedDone = false
            do { _ = try decodeEvent(SSEEvent(name: "message", data: "[DONE]"), provider: provider) }
            catch { rejectedDone = true }
            expect(rejectedDone, "native decoder rejects " + provider.rawValue + " DONE marker")
        }
    }
    static func main() throws {
        let events = parse(": heartbeat\r\nevent: response.output_text.delta\r\ndata: {\"type\":\"response.output_text.delta\",\"delta\":\"Merhaba, dünya 🌍\"}\r\n\r\ndata: [DONE]\n\n")
        expect(events.count == 2, "SSE CRLF and comments")
        let delta = try decodeEvent(events[0], provider: .chatgpt)
        expect(delta.text == "Merhaba, dünya 🌍", "UTF-8 bytes survive chunk boundaries")
        expect(events[0].name == "response.output_text.delta", "named event")
        let done = try decodeEvent(events[1], provider: .chatgpt)
        expect(done.finished, "DONE terminal event")
        let lines = parse("data: one\ndata: two\n\n")
        expect(lines.first?.data == "one\ntwo", "multiline SSE data")
        expect(parse("data: tail").first?.data == "tail", "flush trailing event at EOF")
        expect(parse(": only comment\n\n").isEmpty, "comments do not produce data")
        let sonar = SSEEvent(name: "message", data: "{\"choices\":[{\"delta\":{\"content\":\"Oslo [1]\"},\"finish_reason\":null}],\"citations\":[\"https://example.com\"]}")
        let update = try decodeEvent(sonar, provider: .perplexity)
        expect(update.text == "Oslo [1]", "Sonar delta")
        expect(update.sources == ["https://example.com"], "Sonar citations")
        expect(!update.finished, "null finish reason is not completion")
        let limited = try decodeEvent(SSEEvent(name: "message", data: "{\"choices\":[{\"delta\":{},\"finish_reason\":\"length\"}]}"), provider: .perplexity)
        expect(limited.truncated && limited.finished, "length limit isn't a full answer")
        let incomplete = try decodeEvent(SSEEvent(name: "message", data: "{\"type\":\"response.incomplete\"}"), provider: .chatgpt)
        expect(incomplete.truncated, "OpenAI incomplete response")
        var raised = false
        do { _ = try decodeEvent(SSEEvent(name: "error", data: "{\"type\":\"error\",\"message\":\"Test error\"}"), provider: .chatgpt) }
        catch { raised = true }
        expect(raised, "error events cannot masquerade as success")
        let history = [ChatMessage(role: "user", text: "a"), ChatMessage(role: "assistant", text: "A"),
                       ChatMessage(role: "user", text: "b"), ChatMessage(role: "assistant", text: "", state: .failed),
                       ChatMessage(role: "user", text: "c"), ChatMessage(role: "assistant", text: "C")]
        let context = conversationContext(history)
        expect(context.count == 4 && !context.contains { $0["content"] == "b" }, "failed pairs excluded from context")
        expect(conversationContext(history, limit: 1).first?["content"] == "c", "bounded recent conversation")
        expect(conversationContext(history, limit: 0).isEmpty, "zero context limit")
        expect(Provider.chatgpt.owns(URL(string: "https://chatgpt.com/c/123")), "real ChatGPT host")
        expect(!Provider.chatgpt.owns(URL(string: "https://chatgpt.com.attacker.test")), "host suffix trap")
        expect(!Provider.perplexity.owns(URL(string: "https://notperplexity.ai")), "host prefix trap")
        try providerChecks()
        expect(gmailUnreadCount(title: "Inbox (12) - a@gmail.com - Gmail") == 12, "Gmail unread from title")
        expect(gmailUnreadCount(title: "Gelen Kutusu (1.234) - a@gmail.com - Gmail") == 1234, "Gmail unread with separator")
        expect(gmailUnreadCount(title: "Inbox - a@gmail.com - Gmail") == 0, "Gmail without unread")
        expect(gmailUnreadCount(title: nil) == 0, "Gmail missing title")
        expect(GmailView.search("from:ali  fatura").url.absoluteString == "https://mail.google.com/mail/u/0/#search/from%3Aali+fatura",
               "Gmail search fragment")
        expect(GmailView.search("   ").fragment == "#inbox", "empty Gmail search returns inbox")
        expect(GmailView.compose.url.absoluteString == "https://mail.google.com/mail/u/0/#inbox?compose=new", "Gmail compose URL")
        expect(GmailView.inbox.mobileURL.absoluteString == "https://mail.google.com/mail/mu/mp/", "mobile Gmail inbox URL")
        expect(GmailView.unread.mobileURL.absoluteString == "https://mail.google.com/mail/mu/mp/#tl/search/is%3Aunread%20in%3Ainbox",
               "mobile Gmail unread URL")
        expect(GmailView.starred.url(mobile: true).absoluteString == "https://mail.google.com/mail/mu/mp/#tl/Starred",
               "mobile Gmail starred URL")
        expect(GmailView.compose.url(mobile: true).absoluteString == "https://mail.google.com/mail/mu/mp/#co", "mobile Gmail compose URL")
        expect(GmailView.search("from:ali  fatura").url(mobile: true).absoluteString
               == "https://mail.google.com/mail/mu/mp/#tl/search/from%3Aali%20fatura", "mobile Gmail search URL")
        expect(GmailView.search("  ").mobileFragment.isEmpty, "empty mobile search returns inbox")
        expect(GmailView.starred.url(mobile: false) == GmailView.starred.url, "desktop Gmail URLs unchanged")
        expect(Provider.gmail.owns(GmailView.compose.mobileURL), "Gmail owns mobile URLs")
        expect(isGmailMobileURL(URL(string: "https://mail.google.com/mail/mu/mp/123/#tl/Inbox")), "mobile Gmail URL detected")
        expect(!isGmailMobileURL(URL(string: "https://mail.google.com/mail/u/0/#inbox")), "desktop Gmail URL is not mobile")
        expect(!isGmailMobileURL(URL(string: "https://mail.google.com.attacker.test/mail/mu/mp/")), "lookalike host is not Gmail")
        let mobileAgent = gmailMobileUserAgent(safariVersion: "26.6.2")
        expect(mobileAgent.contains("iPhone") && mobileAgent.contains("Mobile/") && mobileAgent.contains("Version/26.6.2 "),
               "mobile Gmail user agent identifies iPhone Safari")
        expect(gmailMobileUserAgent(safariVersion: nil).contains("Version/18.0 "), "mobile user agent fallback version")
        expect(unwrapGoogleRedirect(URL(string: "https://www.google.com/url?q=https://example.com/a?b%3D1&sa=D")!)?.absoluteString == "https://example.com/a?b=1",
               "Google redirect unwrapped")
        expect(unwrapGoogleRedirect(URL(string: "https://www.google.com/url?q=javascript:alert(1)")!) == nil, "redirect rejects non-web scheme")
        expect(unwrapGoogleRedirect(URL(string: "https://google.com.attacker.test/url?q=https://example.com")!) == nil, "redirect host lookalike")
        expect(unwrapGoogleRedirect(URL(string: "https://accounts.google.com/signin")!) == nil, "non-redirect Google URL untouched")
        let withSources = ChatMessage(role: "assistant", text: "Oslo [1]", sources: ["https://example.com"])
        expect(withSources.copyText == "Oslo [1]\n\n[1] https://example.com", "copy includes numbered source URLs")
        let laptop = CGRect(x: 0, y: 0, width: 1470, height: 956)
        let approach = notchApproachRect(frame: laptop, safeTop: 32, leftWidth: 635, rightWidth: 635)
        expect(approach.contains(CGPoint(x: 735, y: 908)), "approach 16 points below physical notch opens panel")
        expect(approach.contains(CGPoint(x: 735, y: 956)), "absolute screen top edge is included")
        expect(!approach.contains(CGPoint(x: 735, y: 850)), "ordinary desktop movement stays outside trigger")
        let fallback = notchApproachRect(frame: laptop, safeTop: 0, leftWidth: 0, rightWidth: 0)
        expect(fallback.midX == laptop.midX && fallback.width == 280, "invalid auxiliary rectangles use screen center")
        let shifted = notchApproachRect(frame: CGRect(x: -1470, y: -200, width: 1470, height: 956), safeTop: 32, leftWidth: 635, rightWidth: 635)
        expect(shifted.contains(CGPoint(x: -735, y: 708)), "offset and negative monitor coordinates")
        let withoutNotch = notchApproachRect(frame: laptop, safeTop: 0, leftWidth: nil, rightWidth: nil)
        expect(withoutNotch.contains(CGPoint(x: 735, y: 920)), "zero safe area still has reachable approach region")
        print("PASS: \(count) core checks")
    }
}
