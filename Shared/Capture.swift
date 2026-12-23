import Foundation
import CryptoKit

enum SaveIntent: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case remember, act, inspiration, evidence
    var id: String { rawValue }
    var title: String {
        switch self {
        case .remember: return "לזכור ולחזור"
        case .act: return "לעשות עם זה משהו"
        case .inspiration: return "לשמור כהשראה"
        case .evidence: return "לשמור כתיעוד"
        }
    }
}
struct Capture: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var originalName: String
    var photoIdentifier: String?
    var createdAt: Date
    var photoCreatedAt: Date?
    var title: String
    var text: String
    var collection: String = "כללי"
    var intent: SaveIntent = .remember
    var reviewedAt: Date?
    var viewedAt: Date?
    var photoDeletedAt: Date?
    var isArchived: Bool = false
    var isFavorite: Bool = false
    var textStatus: String = "pending"
    var source: String
    /// Human summary. Nil until a reader fills it. Never a raw OCR dump.
    var summary: String? = nil
    /// Answers to the five memory questions. Nil on older records.
    var understanding: ItemUnderstanding? = nil
    var projectID: String? = nil
    var relatedItemIDs: [String]? = nil
    /// Nil means the item is a screenshot, the only source Phase 1 ingests.
    var origin: ItemOrigin? = nil
    var lastResurfacedAt: Date? = nil
    var taskTitle: String?
    var taskDueAt: Date?
    var taskCompletedAt: Date?
    var aiAnalysis: AIAnalysis?
    var digest: String { id }
    var needsReview: Bool { reviewedAt == nil }
    var hasTask: Bool { intent == .act && !(taskTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
enum NativeError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(value) = self { return value }; return nil }
}
struct CleanupFacts {
    let reviewed: Bool
    let viewedOriginal: Bool
    let archiveMatches: Bool
    let externalBackupMatches: Bool
    let exactPhotoMatches: Bool
    let isUneditedScreenshot: Bool
    var permitsDeletion: Bool {
        reviewed && viewedOriginal && archiveMatches && externalBackupMatches && exactPhotoMatches && isUneditedScreenshot
    }
}


// Conservative multilingual local baseline. Not a semantic AI model.
enum SmartTopic: String, CaseIterable, Sendable {
    case technology, learning, finance, shopping, work, media, travel, food, documents
    var label: String {
        switch self {
        case .technology: return "טכנולוגיה ופיתוח"
        case .learning: return "למידה ומדריכים"
        case .finance: return "כספים ותשלומים"
        case .shopping: return "קניות ומוצרים"
        case .work: return "עבודה ועסקים"
        case .media: return "תוכן ויצירה"
        case .travel: return "נסיעות ומקומות"
        case .food: return "אוכל ומתכונים"
        case .documents: return "מסמכים ותיעוד"
        }
    }
    private var keywords: [String] {
        switch self {
        case .technology: return ["github","swiftui","python","javascript","claude","chatgpt","gemini","api","codex","docker","typescript","programming","repository","קוד","תכנות","מפתחים","בינה מלאכותית","программирование","репозиторий","programación","programmation","programmierung","برمجة","ذكاء اصطناعي"]
        case .learning: return ["tutorial","course","lecture","curriculum","exam","study guide","lesson","מדריך","קורס","לימודים","שיעור","בגרות","מחקר","учебник","курс","лекция","tutoriales","curso","cours","examen","unterricht","درس","دورة"]
        case .finance: return ["invoice","receipt","payment","banking","mortgage","salary","budget","חשבונית","קבלה","תשלום","משכנתא","משכנתה","תקציב","оплата","квитанция","ипотека","factura","pago","paiement","facture","rechnung","zahlung","فاتورة","دفع"]
        case .shopping: return ["shopping","product","discount","black friday","checkout","קניות","מוצר","מבצע","הנחה","משלוח","скидка","покупка","товар","descuento","compra","achat","réduction","rabatt","einkauf","تسوق","خصم"]
        case .work: return ["job vacancy","resume","recruitment","hiring","supplier","project management","משרה","דרושים","קורות חיים","ספק","עסקים","вакансия","резюме","поставщик","empleo","recrutement","stellenangebot","وظيفة","توظيف"]
        case .media: return ["youtube","tiktok","instagram","podcast","video editing","thumbnail","סרטון","עריכה","פודקאסט","יוטיוב","תוכן","видео","подкаст","vidéo","vídeo","video","فيديو","بودكاست"]
        case .travel: return ["flight","hotel","boarding pass","itinerary","passport","טיסה","מלון","מסלול טיול","דרכון","рейс","отель","билет","vuelo","vol","hôtel","flug","رحلة","فندق"]
        case .food: return ["recipe","ingredients","cooking","pasta","מתכון","מצרכים","בישול","פסטה","рецепт","ингредиенты","receta","recette","rezept","وصفة","مكونات"]
        case .documents: return ["certificate","contract","application form","passport number","תעודה","חוזה","טופס","מסמך","договор","справка","contrato","certificado","contrat","vertrag","شهادة","عقد"]
        }
    }
    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
    private static let vocabulary: [SmartTopic: [[String]]] =
        Dictionary(uniqueKeysWithValues: allCases.map { topic in (topic, Array(Set(topic.keywords.map { words($0) }))) })
    // Bounded in-memory cache: exact bounded input is the key, so edits invalidate
    // the result. NSCache is thread-safe and evicts under memory pressure.
    private static let cache: NSCache<NSString, NSString> = {
        let result = NSCache<NSString, NSString>()
        result.countLimit = 3000
        result.totalCostLimit = 12 * 1024 * 1024
        return result
    }()
    static func classify(title: String, text: String) -> SmartTopic? {
        let head = String(title.prefix(240))
        let body = String(text.prefix(6000))
        let key = "\(head.utf16.count):\(head)\(body)" as NSString
        if let saved = cache.object(forKey: key) {
            return SmartTopic(rawValue: saved as String)
        }
        let result = classifyUncached(head + " " + body)
        cache.setObject((result?.rawValue ?? "") as NSString, forKey: key, cost: key.length * 2 + 64)
        return result
    }
    private static func classifyUncached(_ source: String) -> SmartTopic? {
        let tokens = words(source)
        let unique = Set(tokens)
        guard !unique.isEmpty else { return nil }
        let padded = " " + tokens.joined(separator: " ") + " "
        let ranked = allCases.map { topic -> (SmartTopic, Int) in
            let score = (vocabulary[topic] ?? []).reduce(0) { score, phrase in
                if phrase.count == 1, let word = phrase.first { return score + (unique.contains(word) ? 1 : 0) }
                return score + (padded.contains(" " + phrase.joined(separator: " ") + " ") ? 2 : 0)
            }
            return (topic, score)
        }.sorted { $0.1 == $1.1 ? $0.0.rawValue < $1.0.rawValue : $0.1 > $1.1 }
        guard let best = ranked.first, best.1 > 0,
              ranked.dropFirst().first?.1 != best.1 else { return nil }
        return best.0
    }
    static func readableTitle(title: String, text: String) -> String {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let line = lines.first { value in
            value.count >= 18 && words(value).count >= 3 && value.filter(\.isLetter).count >= 10
        }
        if let line { return String(line.prefix(100)) }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 5 ? String(trimmed.prefix(100)) : "צילום מסך"
    }
}
extension Capture {
    var hasManualCollection: Bool {
        let value = collection.trimmingCharacters(in: .whitespacesAndNewlines)
        return !value.isEmpty && value != "כללי"
    }
    var smartTopic: SmartTopic? {
        if let result = currentAIAnalysis, let topic = SmartTopic(rawValue: result.topic) { return topic }
        return SmartTopic.classify(title: title, text: text)
    }
    var effectiveCollection: String { hasManualCollection ? collection : (smartTopic?.label ?? "רעיונות פתוחים") }
    var displayTitle: String {
        if reviewedAt != nil { return title }
        return currentAIAnalysis?.title ?? SmartTopic.readableTitle(title: title, text: text)
    }
    var sourceDate: Date { photoCreatedAt ?? createdAt }
    var needsTextAttention: Bool { textStatus == "failed" || textStatus == "noText" }
    var itemOrigin: ItemOrigin { origin ?? .screenshot }
    var linkedItemIDs: [String] { relatedItemIDs ?? [] }
}


// Separate from original OCR and user-authored fields. Old archives decode
// without this optional field; editing a source invalidates its AI analysis.
struct AIAnalysis: Codable, Hashable, Sendable {
    let sourceDigest: String
    let title: String
    let summary: String
    let topic: String
    let suggestedTask: String
    let language: String
    /// Why the screenshot was saved, from an opt-in cloud reading. Nil for on-device records.
    var whySaved: String? = nil
    /// A short insight the cloud reading produced. Nil until a provider is on and a reading is cached.
    var cloudInsight: String? = nil
    /// Links the cloud reading found. A link the model assembled from separate parts is kept with needsReview.
    var cloudLinks: [SavedLink]? = nil
}

struct SavedLink: Codable, Hashable, Sendable {
    var value: String
    /// True when the address does not appear as written in the screenshot but was put together from its parts.
    var needsReview: Bool
}
extension Capture {
    var aiInputTitle: String { String(title.prefix(200)) }
    var aiInputText: String { String(text.prefix(2800)) }
    var aiSourceDigest: String {
        let source = "\(title.utf8.count):\(title)\(text)"
        return SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    var currentAIAnalysis: AIAnalysis? {
        guard let value = aiAnalysis, value.sourceDigest == aiSourceDigest else { return nil }
        return value
    }
}

// Where an answer came from. A later local model or an opt-in cloud model
// can write the same fields. Phase 1 only writes `.heuristic` and `.user`.
enum UnderstandingOrigin: String, Codable, Hashable, Sendable {
    case heuristic, localModel, cloud, user
}

enum ItemOrigin: String, Codable, Hashable, Sendable {
    case screenshot, note, reminder, calendar, other
}

enum ContentKind: String, Codable, Hashable, Sendable, CaseIterable {
    case recipe, receipt, product, lesson, quote, link, document, travel, work, shopping
    case listing, code, chat, article
    var categoryLabel: String {
        switch self {
        case .recipe: return "מתכונים"
        case .receipt: return "קבלות"
        case .product, .shopping: return "קניות"
        case .lesson: return "לימודים"
        case .quote: return "ציטוטים"
        case .link: return "קישורים"
        case .document: return "מסמכים"
        case .travel: return "נסיעות"
        case .work: return "עבודה"
        case .listing: return "דירות"
        case .code: return "קוד"
        case .chat: return "שיחות"
        case .article: return "כתבות"
        }
    }
}

enum IntentKind: String, Codable, Hashable, Sendable, CaseIterable {
    case recipe, product, projectIdea, quote, lesson, receipt, task
    var suggestionLabel: String {
        switch self {
        case .recipe: return "מתכון"
        case .product: return "מוצר"
        case .projectIdea: return "רעיון לפרויקט"
        case .quote: return "ציטוט"
        case .lesson: return "שיעור"
        case .receipt: return "קבלה"
        case .task: return "משימה"
        }
    }
}

struct Scored<Value: Codable & Hashable & Sendable>: Codable, Hashable, Sendable {
    var value: Value
    var confidence: Double
    var origin: UnderstandingOrigin
}

struct ItemEntity: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Hashable, Sendable {
        case price, currency, address, date, person, place, product, duration, link, ingredient, amount
    }
    var kind: Kind
    var value: String
    var raw: String
    var confidence: Double
    var extra: [String: String]?
    /// A later one-tap edit. Nil until the user changes the fact.
    var userOverride: String?
}

struct ItemIntent: Codable, Hashable, Sendable {
    var kind: IntentKind
    var confidence: Double
    var origin: UnderstandingOrigin
    var inferredAt: Date
}

struct ItemRelation: Codable, Hashable, Sendable {
    var projectID: String?
    var topic: String?
}

enum ActionDestination: String, Codable, Hashable, Sendable {
    /// Phase 1–3 stay inside the app.
    /// TODO: `.reminders`, `.notes`, and `.calendar` wait for an explicit connection. No EventKit in this phase.
    case inApp, reminders, notes, calendar
}

struct SuggestedAction: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Hashable, Sendable {
        case cookThis, shoppingList, rememberPrice, remindLater, linkToProject, addToNotebook, resurface
    }
    enum Status: String, Codable, Hashable, Sendable {
        case suggested, accepted, dismissed, completed
    }
    var id: String
    var itemIds: [String]
    var kind: Kind
    var title: String
    var payload: [String: String]
    var status: Status
    var confidence: Double
    var dueAt: Date?
    var destination: ActionDestination
}

struct MemoryProject: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var itemIds: [String]
}

struct NotebookThread: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var topic: String
    var itemIds: [String]
}

/// Five questions about a screenshot. Each answer carries a confidence.
/// User corrections sit beside the suggestion so a later reader can learn
/// from them. A missing understanding is valid: nothing has been decided.
struct ItemUnderstanding: Codable, Hashable, Sendable {
    var sourceDigest: String
    /// What is in the screenshot.
    var content: Scored<ContentKind>?
    var contentOverride: ContentKind?
    var contentDismissed: Bool
    /// Key facts. Each fact has its own confidence and an optional correction.
    var facts: [ItemEntity]
    /// Why it was likely saved, best guess first. Never treated as certain.
    var intents: [ItemIntent]
    var intentOverride: IntentKind?
    var intentDismissed: Bool
    /// What it relates to: a project id, a topic, or both.
    var relation: Scored<ItemRelation>?
    var relationOverride: ItemRelation?
    /// What could be done. Status starts as `.suggested`.
    var actions: [SuggestedAction]
    var updatedAt: Date

    static let displayConfidence = 0.66

    var shownContent: ContentKind? {
        if let contentOverride { return contentOverride }
        if contentDismissed { return nil }
        guard let content, content.confidence >= Self.displayConfidence else { return nil }
        return content.value
    }

    /// The guess the screen may offer. Nil when the user already corrected it,
    /// dismissed it, or the best confidence is too low to mention.
    var suggestedIntent: ItemIntent? {
        guard intentOverride == nil, !intentDismissed else { return nil }
        return intents.first { $0.confidence >= 0.6 }
    }

    var effectiveIntent: IntentKind? {
        if let intentOverride { return intentOverride }
        if intentDismissed { return nil }
        return intents.first?.kind
    }

    var openActions: [SuggestedAction] {
        actions.filter { $0.status == .suggested }
    }
}
