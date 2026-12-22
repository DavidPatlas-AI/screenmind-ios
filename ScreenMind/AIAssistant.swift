import Foundation
import Security

/// Opt-in cloud reader. Off is the default and stays on-device.
enum AIProvider: String, Codable, CaseIterable, Identifiable {
    case off, grok, gemini
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "כבוי, רק במכשיר"
        case .grok: return "Grok"
        case .gemini: return "Gemini"
        }
    }
}

enum AIPreferences {
    static let key = "screenmind.ai.provider.v1"
    static var defaults: UserDefaults = .standard
    /// The recognized text and the summary leave the device only when a provider is on.
    /// The photo file is not uploaded. The key lives in the Keychain, never in this store.
    static let privacyNote = "הטקסט המזוהה והסיכום נשלחים רק כשבוחרים Grok או Gemini, ורק לספק הזה. קובץ התמונה לא נשלח. המפתח נשמר במחזיק המפתחות של המכשיר, לא בהגדרות ולא ביומן."

    static var provider: AIProvider {
        get { AIProvider(rawValue: defaults.string(forKey: key) ?? "") ?? .off }
        set { defaults.set(newValue.rawValue, forKey: key) }
    }
}

protocol AISecretStore: AnyObject {
    func save(_ secret: String, account: String) throws
    func load(account: String) -> String?
    func delete(account: String)
}

final class MemorySecretStore: AISecretStore {
    var values: [String: String] = [:]
    func save(_ secret: String, account: String) throws { values[account] = secret }
    func load(account: String) -> String? { values[account] }
    func delete(account: String) { values[account] = nil }
}

final class AIKeychainStore: AISecretStore {
    static let service = "app.screenmind.next.ai"

    func save(_ secret: String, account: String) throws {
        delete(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(secret.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw URLError(.cannotCreateFile) }
    }

    func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum AISecrets {
    static var store: AISecretStore = AIKeychainStore()
    static func account(_ provider: AIProvider) -> String { "key." + provider.rawValue }
}

protocol AITransport: AnyObject {
    func send(url: URL, headers: [String: String], body: Data) async throws -> Data
}

final class LiveAITransport: AITransport {
    func send(url: URL, headers: [String: String], body: Data) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.httpBody = body
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        let (data, response) = try await URLSession(configuration: config).data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}

final class ScriptedAITransport: AITransport {
    var calls: [(url: URL, body: Data)] = []
    var payload: Data
    var error: Error?
    init(payload: Data, error: Error? = nil) {
        self.payload = payload
        self.error = error
    }
    func send(url: URL, headers: [String: String], body: Data) async throws -> Data {
        calls.append((url, body))
        if let error { throw error }
        return payload
    }
}

struct CloudEntity: Equatable, Codable, Sendable {
    var kind: String
    var value: String
    /// Only for links: the model assembled the address from parts seen separately in the screenshot.
    var needsReview: Bool = false
}

struct CloudReading: Equatable, Sendable {
    var whySaved: String
    var intent: String
    var entities: [CloudEntity]
    var insight: String
}

struct CloudAnswer: Equatable, Sendable {
    var sentence: String
    var ids: [String]
    var usedCloud: Bool
}

struct AIExcerpt: Equatable, Sendable {
    var id: String
    var title: String
    var summary: String
    var text: String
}

enum AIRetrieval {
    /// The cloud sees only the locally matched screenshots, and only their text and summary.
    static func top(question: String, captures: [Capture], limit: Int = 6) -> [AIExcerpt] {
        let answer = MemoryAsk.answer(question: question, captures: captures)
        return answer.ids.prefix(limit).compactMap { id in captures.first { $0.id == id } }.map { capture in
            let card = MemoryReading.present(capture)
            return AIExcerpt(id: capture.id, title: card.title, summary: card.summary, text: String(capture.text.prefix(800)))
        }
    }
}

enum CloudMemory {
    static var transport: AITransport = LiveAITransport()
    private static var answers: [String: CloudAnswer] = [:]
    private static var readings: [String: CloudReading] = [:]

    static func resetCache() {
        answers.removeAll()
        readings.removeAll()
    }

    static func answer(question: String, captures: [Capture]) async -> CloudAnswer {
        let local = MemoryAsk.answer(question: question, captures: captures)
        let heuristic = CloudAnswer(sentence: local.sentence, ids: local.ids, usedCloud: false)
        let provider = AIPreferences.provider
        guard provider != .off, let secret = AISecrets.store.load(account: AISecrets.account(provider)), !secret.isEmpty else {
            return heuristic
        }
        let excerpts = AIRetrieval.top(question: question, captures: captures)
        let cacheKey = provider.rawValue + "|" + question + "|" + excerpts.map(\.id).joined(separator: ",")
        if let cached = answers[cacheKey] { return cached }
        do {
            let raw = try await complete(provider: provider, secret: secret, user: answerPrompt(question, excerpts))
            guard let parsed = parseAnswer(raw, allowed: Set(excerpts.map(\.id))) else { return heuristic }
            let result = CloudAnswer(sentence: parsed.sentence, ids: parsed.ids, usedCloud: true)
            answers[cacheKey] = result
            return result
        } catch {
            return heuristic
        }
    }

    static func reading(title: String, text: String) async -> CloudReading? {
        let provider = AIPreferences.provider
        guard provider != .off, let secret = AISecrets.store.load(account: AISecrets.account(provider)), !secret.isEmpty else { return nil }
        let cacheKey = provider.rawValue + "|" + title + "|" + text
        if let cached = readings[cacheKey] { return cached }
        do {
            let raw = try await complete(provider: provider, secret: secret, user: readingPrompt(title: title, text: String(text.prefix(800))))
            guard let parsed = parseReading(raw, source: title + "\n" + text) else { return nil }
            readings[cacheKey] = parsed
            return parsed
        } catch {
            return nil
        }
    }

    static func complete(provider: AIProvider, secret: String, user: String) async throws -> String {
        switch provider {
        case .off:
            throw URLError(.userAuthenticationRequired)
        case .grok:
            let url = URL(string: "https://api.x.ai/v1/chat/completions")!
            let body = try JSONSerialization.data(withJSONObject: [
                "model": "grok-3",
                "temperature": 0,
                "messages": [
                    ["role": "system", "content": "Answer with JSON only. Do not repeat the API key."],
                    ["role": "user", "content": user]
                ]
            ])
            let data = try await transport.send(url: url, headers: [
                "Authorization": "Bearer " + secret,
                "Content-Type": "application/json"
            ], body: body)
            let envelope = try JSONDecoder().decode(GrokEnvelope.self, from: data)
            guard let text = envelope.choices.first?.message.content else { throw URLError(.cannotParseResponse) }
            return text
        case .gemini:
            let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent")!
            let body = try JSONSerialization.data(withJSONObject: [
                "contents": [["role": "user", "parts": [["text": user]]]],
                "generationConfig": ["temperature": 0]
            ])
            let data = try await transport.send(url: url, headers: [
                "x-goog-api-key": secret,
                "Content-Type": "application/json"
            ], body: body)
            let envelope = try JSONDecoder().decode(GeminiEnvelope.self, from: data)
            guard let text = envelope.candidates.first?.content.parts.first?.text else { throw URLError(.cannotParseResponse) }
            return text
        }
    }

    private static func answerPrompt(_ question: String, _ excerpts: [AIExcerpt]) -> String {
        let packed = excerpts.map { "id=\($0.id)\ntitle=\($0.title)\nsummary=\($0.summary)\ntext=\($0.text)" }.joined(separator: "\n---\n")
        return "Question: \(question)\nScreenshots:\n\(packed)\nReturn {\"sentence\":\"...\",\"ids\":[\"...\"]}. ids must be from the list."
    }

    private static func readingPrompt(title: String, text: String) -> String {
        "Title: \(title)\nText: \(text)\nReturn {\"whySaved\":\"...\",\"intent\":\"remember|act|inspiration|evidence\",\"entities\":[{\"kind\":\"product|price|date|place|person|link|phone\",\"value\":\"...\"}],\"insight\":\"...\"}"
    }

    static func parseAnswer(_ raw: String, allowed: Set<String>) -> (sentence: String, ids: [String])? {
        guard let object = jsonObject(raw) as? [String: Any],
              let sentence = object["sentence"] as? String,
              !sentence.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let ids = (object["ids"] as? [String] ?? []).filter { allowed.contains($0) }
        return (sentence, ids)
    }

    /// A link is kept only if it appears word for word in the screenshot text.
    /// Models rebuild URLs from link cards and misspell them, so this is checked in code.
    static func linkAppears(_ value: String, in source: String) -> Bool {
        func normal(_ s: String) -> String {
            var t = s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["https://", "http://"] where t.hasPrefix(prefix) { t.removeFirst(prefix.count) }
            while t.hasSuffix("/") { t.removeLast() }
            return t
        }
        let needle = normal(value)
        return !needle.isEmpty && source.lowercased().contains(needle)
    }

    /// A link that is not in the text as written, but whose every part is (host, path segments).
    /// Seen on link cards: "Motionsites-AI/claude-skill" on one line and "github.com" on another.
    static func linkAssembled(_ value: String, in source: String) -> Bool {
        var t = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://"] where t.hasPrefix(prefix) { t.removeFirst(prefix.count) }
        let parts = t.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        guard parts.count >= 2 else { return false }
        let haystack = source.lowercased()
        return parts.allSatisfy { haystack.contains($0) }
    }

    static func parseReading(_ raw: String, source: String? = nil) -> CloudReading? {
        guard let object = jsonObject(raw) as? [String: Any],
              let why = object["whySaved"] as? String, !why.isEmpty,
              let intent = object["intent"] as? String,
              let insight = object["insight"] as? String else { return nil }
        let allowed = Set(["product", "price", "date", "place", "person", "link", "phone"])
        let entities = (object["entities"] as? [[String: Any]] ?? []).compactMap { item -> CloudEntity? in
            guard let kind = item["kind"] as? String, allowed.contains(kind),
                  let value = item["value"] as? String, !value.isEmpty else { return nil }
            if kind == "link", let source, !linkAppears(value, in: source) {
                guard linkAssembled(value, in: source) else { return nil }
                return CloudEntity(kind: kind, value: value, needsReview: true)
            }
            return CloudEntity(kind: kind, value: value)
        }
        return CloudReading(whySaved: why, intent: intent, entities: entities, insight: insight)
    }

    private static func jsonObject(_ raw: String) -> Any? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            text = text.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "")
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }
}

enum CloudLibrary {
    /// Classifies a small batch and caches the reading on each capture. Offline or Off returns nothing.
    static func analyses(for captures: [Capture], limit: Int = 12) async -> [String: AIAnalysis] {
        var results: [String: AIAnalysis] = [:]
        for capture in captures where !capture.isArchived && capture.currentAIAnalysis?.cloudInsight == nil {
            guard results.count < limit else { break }
            guard let reading = await CloudMemory.reading(title: capture.title, text: capture.text) else { continue }
            var analysis = capture.currentAIAnalysis ?? AIAnalysis(
                sourceDigest: capture.aiSourceDigest,
                title: String(capture.title.prefix(80)),
                summary: String(capture.text.prefix(180)),
                topic: capture.smartTopic?.rawValue ?? SmartTopic.documents.rawValue,
                suggestedTask: "",
                language: "he"
            )
            analysis.whySaved = reading.whySaved
            analysis.cloudInsight = reading.insight
            let links = reading.entities.filter { $0.kind == "link" }.map { SavedLink(value: $0.value, needsReview: $0.needsReview) }
            analysis.cloudLinks = links.isEmpty ? nil : links
            results[capture.id] = analysis
        }
        return results
    }
}

private struct GrokEnvelope: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable { let content: String }
        let message: Message
    }
    let choices: [Choice]
}

private struct GeminiEnvelope: Decodable {
    struct Candidate: Decodable {
        struct Content: Decodable {
            struct Part: Decodable { let text: String }
            let parts: [Part]
        }
        let content: Content
    }
    let candidates: [Candidate]
}
