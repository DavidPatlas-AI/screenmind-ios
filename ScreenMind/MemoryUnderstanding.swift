import Foundation

// A reader turns OCR into the five answers on `ItemUnderstanding`.
// Phase 1 ships only the heuristic reader. Two later readers can conform
// to the same protocol without touching the screens:
// TODO: LocalModelMemoryEngine — a small on-device model. Do not require Apple Intelligence.
// TODO: CloudMemoryEngine — Grok or Gemini, only after an explicit consent screen
// that says what leaves the device (image and/or text) and that it can be turned off.
// No API key belongs in the repo.
protocol MemoryEngine: Sendable {
    func understand(title: String, text: String, capturedAt: Date, digest: String) -> ItemUnderstanding
}

enum MemoryEngines {
    static let current: any MemoryEngine = HeuristicMemoryEngine()
}

struct MemoryCard: Equatable, Sendable {
    var title: String
    var summary: String
    var meta: String
    var understanding: ItemUnderstanding
    var category: String? { understanding.shownContent?.categoryLabel }
}

enum MemoryReading {
    private static let cards = CardCache()

    static func present(_ capture: Capture, now: Date = Date()) -> MemoryCard {
        let key = cacheKey(capture)
        if let cached = cards.get(key) { return cached }
        let card = makeCard(capture, now: now)
        cards.set(key, card)
        return card
    }

    private static func makeCard(_ capture: Capture, now: Date) -> MemoryCard {
        let understanding = merged(capture, now: now)
        let keepStored = capture.reviewedAt != nil
        let copy = MemoryCopy.make(
            storedTitle: capture.title,
            text: capture.text,
            date: capture.sourceDate,
            keepStoredTitle: keepStored,
            aiTitle: capture.currentAIAnalysis?.title,
            understanding: understanding
        )
        return MemoryCard(title: copy.title, summary: capture.summary?.nilIfBlank ?? copy.summary,
                          meta: copy.meta, understanding: understanding)
    }

    private static func cacheKey(_ capture: Capture) -> String {
        let saved = capture.understanding
        let actions = saved?.actions.map { "\($0.id):\($0.status.rawValue)" }.joined(separator: ",") ?? ""
        let facts = saved?.facts.map { "\($0.raw):\($0.userOverride ?? "")" }.joined(separator: ",") ?? ""
        return [
            capture.title, capture.text, capture.summary ?? "", capture.collection, capture.projectID ?? "",
            String(capture.sourceDate.timeIntervalSince1970),
            capture.reviewedAt == nil ? "0" : "1",
            capture.currentAIAnalysis?.title ?? "",
            saved?.contentOverride?.rawValue ?? "", saved?.contentDismissed == true ? "d" : "",
            saved?.intentOverride?.rawValue ?? "", saved?.intentDismissed == true ? "d" : "",
            saved?.relationOverride?.projectID ?? "", saved?.relationOverride?.topic ?? "",
            actions, facts
        ].joined(separator: "\u{1e}")
    }

    static func collectionKeys(_ capture: Capture) -> [String] {
        var keys: [String] = []
        if capture.hasManualCollection { keys.append(capture.collection) }
        if let label = present(capture).category, !keys.contains(label) { keys.append(label) }
        return keys
    }

    static func merged(_ capture: Capture, now: Date = Date()) -> ItemUnderstanding {
        let live = MemoryEngines.current.understand(
            title: capture.title, text: capture.text, capturedAt: capture.sourceDate, digest: capture.aiSourceDigest
        )
        guard let saved = capture.understanding else { return live }
        var merged = live
        merged.contentOverride = saved.contentOverride
        merged.contentDismissed = saved.contentDismissed
        merged.intentOverride = saved.intentOverride
        merged.intentDismissed = saved.intentDismissed
        merged.relationOverride = saved.relationOverride
        if let override = saved.relationOverride { merged.relation = Scored(value: override, confidence: 1, origin: .user) }
        let statuses = Dictionary(saved.actions.map { ($0.id, $0.status) }, uniquingKeysWith: { _, latest in latest })
        merged.actions = live.actions.map { action in
            var copy = action
            if let status = statuses[action.id] { copy.status = status }
            return copy
        }
        let factEdits = Dictionary(saved.facts.map { ($0.kind.rawValue + "\u{1f}" + $0.raw, $0.userOverride) }, uniquingKeysWith: { _, latest in latest })
        merged.facts = live.facts.map { fact in
            var copy = fact
            copy.userOverride = factEdits[fact.kind.rawValue + "\u{1f}" + fact.raw] ?? nil
            return copy
        }
        if capture.hasManualCollection, merged.relationOverride == nil, merged.relation?.value.topic == nil {
            merged.relation = Scored(value: ItemRelation(projectID: capture.projectID, topic: capture.collection), confidence: 0.9, origin: .user)
        }
        merged.updatedAt = saved.updatedAt
        _ = now
        return merged
    }
}

enum MemoryCorrections {
    /// Optional one-tap correction. Passing nil dismisses the guess.
    /// The original ranked intents stay on the record.
    static func setIntent(_ capture: inout Capture, _ kind: IntentKind?, at date: Date = Date()) {
        var understanding = MemoryReading.merged(capture)
        understanding.intentOverride = kind
        understanding.intentDismissed = kind == nil
        understanding.updatedAt = date
        capture.understanding = understanding
    }

    static func setContent(_ capture: inout Capture, _ kind: ContentKind?, at date: Date = Date()) {
        var understanding = MemoryReading.merged(capture)
        understanding.contentOverride = kind
        understanding.contentDismissed = kind == nil
        understanding.updatedAt = date
        capture.understanding = understanding
    }

    static func setAction(_ capture: inout Capture, id: String, status: SuggestedAction.Status, at date: Date = Date()) {
        var understanding = MemoryReading.merged(capture)
        understanding.actions = understanding.actions.map { action in
            guard action.id == id else { return action }
            var copy = action
            copy.status = status
            return copy
        }
        understanding.updatedAt = date
        capture.understanding = understanding
    }

    static func noteResurfaced(_ capture: inout Capture, at date: Date = Date()) {
        capture.lastResurfacedAt = date
        capture.viewedAt = date
    }
}

struct HeuristicMemoryEngine: MemoryEngine {
    func understand(title: String, text: String, capturedAt: Date, digest: String) -> ItemUnderstanding {
        let source = title + "\n" + text
        let ranked = ContentScore.rank(source)
        // The stored title is often OCR garbage ("גולמי", "6Guillermo 035").
        // Prices, merchants, and addresses belong to the recognized text.
        let factSource = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? title : text
        let facts = FactExtractor.extract(factSource)
        let top = ranked.first
        var intents = IntentRanker.rank(content: ranked, facts: facts, at: capturedAt)
        intents.sort { lhs, rhs in
            if lhs.confidence != rhs.confidence { return lhs.confidence > rhs.confidence }
            return lhs.kind.rawValue < rhs.kind.rawValue
        }
        let relation = RelationFinder.find(in: source, content: top)
        let actions = ActionFinder.find(content: top, facts: facts)
        return ItemUnderstanding(
            sourceDigest: digest,
            content: top.map { Scored(value: $0.kind, confidence: $0.confidence, origin: .heuristic) },
            contentOverride: nil,
            contentDismissed: false,
            facts: facts,
            intents: intents,
            intentOverride: nil,
            intentDismissed: false,
            relation: relation,
            relationOverride: nil,
            actions: actions,
            updatedAt: capturedAt
        )
    }
}

private struct ContentHit {
    var kind: ContentKind
    var confidence: Double
}

private enum ContentScore {
    private static let strong: [ContentKind: [String]] = [
        .recipe: ["מתכון", "מצרכים", "recipe", "ingredients"],
        .receipt: ["קבלה", "חשבונית", "receipt", "invoice"],
        .lesson: ["שיעור", "קורס", "בחינה", "tutorial", "lecture"],
        .quote: ["ציטוט"],
        .document: ["חוזה", "תעודה"],
        .travel: ["כרטיס טיסה", "boarding", "דרכון"],
        .work: ["קורות חיים", "דרושים", "ישיבת צוות"],
        .shopping: ["הוסף לעגלה", "checkout"],
        .listing: ["חדרים", "שכירות", "להשכרה", "למכירה", "מ״ר", "מ\"ר"],
        .article: ["דקות קריאה", "מאמר"],
        .chat: ["whatsapp", "וואטסאפ", "telegram", "טלגרם"]
    ]
    private static let medium: [ContentKind: [String]] = [
        .recipe: ["בישול", "אפייה", "אפיה", "שמרים", "עוגה", "תבשיל", "cooking"],
        .receipt: ["תשלום"],
        .lesson: ["לימודים", "מדריך", "סיכום", "course"],
        .work: ["עבודה", "משרה", "פרויקט", "meeting"],
        .shopping: ["מחיר", "מבצע", "משלוח", "קניות", "מוצר"],
        .travel: ["טיסה", "מלון", "flight", "hotel"],
        .document: ["מסמך", "טופס", "certificate", "contract"],
        .listing: ["דירה", "דירת"],
        .code: ["func", "let", "var", "const", "import", "return", "def", "class", "public", "private"],
        .article: ["כתבה", "טור"],
        .chat: ["נשלח", "הודעה"]
    ]

    static func rank(_ source: String) -> [ContentHit] {
        let tokens = Set(MemoryText.tokens(source))
        let raw = source.lowercased()
        let money = FactExtractor.firstAmount(in: source) != nil
        let link = MemoryText.firstURL(in: source) != nil
        var hits: [ContentHit] = []
        for kind in ContentKind.allCases where kind != .link && kind != .product {
            let strongHits = (strong[kind] ?? []).filter { match($0, tokens: tokens, raw: raw) }.count
            let mediumHits = (medium[kind] ?? []).filter { match($0, tokens: tokens, raw: raw) }.count
            var score = 0.0
            if strongHits > 0 { score = 0.82 }
            else if mediumHits >= 2 { score = 0.72 }
            else if mediumHits == 1 { score = 0.45 }
            if money && (kind == .shopping || kind == .receipt) && score > 0 {
                score = min(0.9, score + 0.25)
            }
            if score >= 0.4 { hits.append(ContentHit(kind: kind, confidence: score)) }
        }
        if link {
            let best = hits.map(\.confidence).max() ?? 0
            if best < ItemUnderstanding.displayConfidence {
                hits.append(ContentHit(kind: .link, confidence: 0.72))
            }
        }
        if MemoryText.looksLikeQuote(source), !hits.contains(where: { $0.kind == .quote && $0.confidence >= 0.66 }) {
            hits.append(ContentHit(kind: .quote, confidence: 0.7))
        }
        if MemoryText.looksLikeChat(source), !hits.contains(where: { $0.kind == .chat && $0.confidence >= 0.7 }) {
            hits.append(ContentHit(kind: .chat, confidence: 0.74))
        }
        return hits.sorted { lhs, rhs in
            if lhs.confidence != rhs.confidence { return lhs.confidence > rhs.confidence }
            return lhs.kind.rawValue < rhs.kind.rawValue
        }
    }

    private static func match(_ phrase: String, tokens: Set<String>, raw: String) -> Bool {
        if phrase.contains(" ") || phrase.contains("\"") || phrase.contains("״") { return raw.contains(phrase) }
        return tokens.contains(phrase)
    }
}

private enum IntentRanker {
    static func rank(content: [ContentHit], facts: [ItemEntity], at date: Date) -> [ItemIntent] {
        var result: [ItemIntent] = []
        func add(_ kind: IntentKind, _ confidence: Double) {
            let capped = min(0.9, confidence)
            guard capped >= 0.35 else { return }
            if let index = result.firstIndex(where: { $0.kind == kind }) {
                if result[index].confidence < capped { result[index].confidence = capped }
                return
            }
            result.append(ItemIntent(kind: kind, confidence: capped, origin: .heuristic, inferredAt: date))
        }
        for hit in content {
            switch hit.kind {
            case .recipe: add(.recipe, hit.confidence * 0.95)
            case .receipt: add(.receipt, hit.confidence * 0.95)
            case .shopping, .product: add(.product, hit.confidence * 0.9)
            case .lesson: add(.lesson, hit.confidence * 0.9)
            case .quote: add(.quote, hit.confidence * 0.9)
            case .work: add(.projectIdea, hit.confidence * 0.75)
            case .document: add(.task, min(0.55, hit.confidence * 0.7))
            case .listing: add(.product, hit.confidence * 0.85)
            case .code, .article: add(.lesson, hit.confidence * 0.7)
            case .travel, .link, .chat: break
            }
        }
        if facts.contains(where: { $0.kind == .price }) { add(.product, 0.5) }
        return result
    }
}

private enum RelationFinder {
    static func find(in source: String, content: ContentHit?) -> Scored<ItemRelation>? {
        let projects = ProjectIdentity.detect(in: source)
        if projects.count == 1, let project = projects.first {
            return Scored(value: ItemRelation(projectID: project.key, topic: project.title), confidence: 0.8, origin: .heuristic)
        }
        if let content, content.confidence >= ItemUnderstanding.displayConfidence {
            return Scored(value: ItemRelation(projectID: nil, topic: content.kind.categoryLabel), confidence: min(0.84, content.confidence), origin: .heuristic)
        }
        return nil
    }
}

private enum ActionFinder {
    static func find(content: ContentHit?, facts: [ItemEntity]) -> [SuggestedAction] {
        guard let content, content.confidence >= ItemUnderstanding.displayConfidence else {
            return priceAction(facts)
        }
        var actions: [SuggestedAction] = []
        if content.kind == .recipe {
            actions.append(SuggestedAction(
                id: SuggestedAction.Kind.cookThis.rawValue, itemIds: [], kind: .cookThis,
                title: "לבשל את זה?", payload: [:], status: .suggested, confidence: 0.62,
                dueAt: nil, destination: .inApp
            ))
        }
        actions.append(contentsOf: priceAction(facts))
        return actions
    }

    private static func priceAction(_ facts: [ItemEntity]) -> [SuggestedAction] {
        guard let price = facts.first(where: { $0.kind == .price }) else { return [] }
        var payload = ["price": price.value]
        if let currency = price.extra?["currency"] { payload["currency"] = currency }
        return [SuggestedAction(
            id: SuggestedAction.Kind.rememberPrice.rawValue, itemIds: [], kind: .rememberPrice,
            title: "לזכור את המחיר?", payload: payload, status: .suggested, confidence: 0.6,
            dueAt: nil, destination: .inApp
        )]
    }
}

enum FactExtractor {
    struct Amount {
        var value: String
        var symbol: String
        var raw: String
        var currency: String
    }

    static func extract(_ source: String) -> [ItemEntity] {
        var facts: [ItemEntity] = []
        if let amount = preferredAmount(in: source) {
            facts.append(ItemEntity(kind: .price, value: amount.value, raw: amount.raw, confidence: 0.8,
                                    extra: ["currency": amount.currency], userOverride: nil))
        }
        if let minutes = MemoryText.durationMinutes(in: source) {
            facts.append(ItemEntity(kind: .duration, value: String(minutes), raw: "\(minutes) דקות", confidence: 0.75,
                                    extra: ["unit": "minutes"], userOverride: nil))
        }
        if let url = MemoryText.firstURL(in: source) {
            facts.append(ItemEntity(kind: .link, value: MemoryText.hostPath(url), raw: url, confidence: 0.9,
                                    extra: nil, userOverride: nil))
        }
        if let merchant = MemoryText.merchant(in: source) {
            facts.append(ItemEntity(kind: .person, value: merchant, raw: merchant, confidence: 0.7,
                                    extra: ["role": "merchant"], userOverride: nil))
        }
        if let date = MemoryText.dateToken(in: source) {
            facts.append(ItemEntity(kind: .date, value: date, raw: date, confidence: 0.6, extra: nil, userOverride: nil))
        }
        if let address = MemoryText.addressLine(in: source) {
            facts.append(ItemEntity(kind: .address, value: address, raw: address, confidence: 0.65, extra: nil, userOverride: nil))
        }
        return facts
    }

    static func firstAmount(in source: String) -> Amount? { preferredAmount(in: source) }

    private static func preferredAmount(in source: String) -> Amount? {
        let matches = allAmounts(in: source)
        guard !matches.isEmpty else { return nil }
        let lowered = source.lowercased()
        let anchors = ["סה״כ", "סה\"כ", "סה׳כ", "סכום", "total", "לתשלום"]
        if let anchor = anchors.compactMap({ lowered.range(of: $0) }).first {
            return matches.min { lhs, rhs in
                distance(anchor, lhs.range, in: source) < distance(anchor, rhs.range, in: source)
            }?.amount
        }
        return matches.last?.amount
    }

    private static func distance(_ anchor: Range<String.Index>, _ match: NSRange, in source: String) -> Int {
        guard let range = Range(match, in: source) else { return Int.max }
        return abs(source.distance(from: anchor.lowerBound, to: range.lowerBound))
    }

    private static let amountPattern = try? NSRegularExpression(pattern: #"(?:(₪|\$|€)\s*(\d{1,6}(?:[.,]\d{1,2})?)|(\d{1,6}(?:[.,]\d{1,2})?)\s*(₪|\$|€|ש״ח|ש"ח|ש׳ח|שח))"#)

    private static func allAmounts(in source: String) -> [(amount: Amount, range: NSRange)] {
        guard let regex = amountPattern else { return [] }
        return regex.matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap { match in
            func piece(_ index: Int) -> String? {
                let range = match.range(at: index)
                guard range.location != NSNotFound, let swift = Range(range, in: source) else { return nil }
                return String(source[swift])
            }
            let symbol = piece(1) ?? piece(4) ?? "₪"
            guard let rawNumber = piece(2) ?? piece(3) else { return nil }
            let value = displayNumber(rawNumber)
            let currency = symbol == "$" ? "USD" : symbol == "€" ? "EUR" : "ILS"
            let shown = symbol == "$" || symbol == "€" ? symbol + value : value + " ₪"
            return (Amount(value: value, symbol: shown, raw: (piece(1) ?? "") + rawNumber + (piece(4) ?? ""), currency: currency), match.range)
        }
    }

    private static func displayNumber(_ raw: String) -> String {
        let normalized = raw.replacingOccurrences(of: ",", with: ".")
        guard let number = Double(normalized) else { return raw }
        return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), number)
    }
}

enum MemoryText {
    static func tokens(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "he"))
            .lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    static func lines(_ text: String) -> [String] {
        text.components(separatedBy: .newlines).map { line in
            line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }.filter { !$0.isEmpty }
    }

    static func humanLines(_ text: String) -> [String] {
        lines(text).filter(isHumanLine)
    }

    static func isHumanLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let letters = trimmed.filter(\.isLetter)
        guard letters.count >= 2 else { return false }
        guard Double(letters.count) / Double(trimmed.count) >= 0.45 else { return false }
        if !trimmed.contains(" ") && !trimmed.contains("־") && letters.count > 10 { return false }
        let lower = trimmed.lowercased()
        if ["מתכון", "recipe", "מצרכים", "ingredients", "קבלה", "receipt", "invoice", "חשבונית"].contains(lower) { return false }
        if durationMinutes(in: trimmed) != nil && letters.count < 6 { return false }
        return true
    }

    private static let durationPattern = try? NSRegularExpression(pattern: #"(\d{1,3})\s*(?:דקות|דק׳|דק'|דק’|minutes|minute)"#)
    private static let urlPattern = try? NSRegularExpression(pattern: #"https?://[^\s<>]+"#)
    private static let datePattern = try? NSRegularExpression(pattern: #"(?<!\d)\d{1,2}[./]\d{1,2}(?:[./]\d{2,4})?(?!\d)"#)
    private static let timePattern = try? NSRegularExpression(pattern: #"(?<!\d)\d{1,2}:\d{2}(?!\d)"#)

    static func durationMinutes(in text: String) -> Int? {
        guard let match = durationPattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return Int(text[range])
    }

    static func firstURL(in text: String) -> String? {
        guard let match = urlPattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,);"))
    }

    static func hostPath(_ url: String) -> String {
        var value = url
        if let range = value.range(of: "://") { value = String(value[range.upperBound...]) }
        if value.lowercased().hasPrefix("www.") { value = String(value.dropFirst(4)) }
        if let cut = value.firstIndex(of: "?") { value = String(value[..<cut]) }
        return String(value.prefix(48))
    }

    static func merchant(in text: String) -> String? {
        let skip: Set<String> = ["total", "subtotal", "tax", "cash", "visa", "receipt", "invoice", "change", "mastercard", "debit", "amount",
                                 "קבלה", "חשבונית", "פריט", "תאריך", "מזומן", "אשראי", "תודה", "קופה"]
        let allowed = CharacterSet.letters.union(.whitespaces).union(CharacterSet(charactersIn: "-'."))
        let lowered = text.lowercased()
        let receiptLike = lowered.contains("קבלה") || lowered.contains("חשבונית") || lowered.contains("receipt") || lowered.contains("invoice")
        for line in lines(text) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.count >= 2, trimmed.count <= 28,
                  trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }),
                  trimmed.contains(where: \.isLetter),
                  !trimmed.contains(where: \.isNumber) else { continue }
            let key = trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "he")).lowercased()
            if skip.contains(key) || skip.contains(trimmed.lowercased()) { continue }
            let hebrew = trimmed.contains { ("א"..."ת").contains($0) }
            if hebrew && !receiptLike { continue }
            if hebrew { return trimmed }
            return trimmed.lowercased() == trimmed || trimmed.uppercased() == trimmed
                ? trimmed.prefix(1).uppercased() + trimmed.dropFirst().lowercased()
                : trimmed
        }
        return nil
    }

    static func dateToken(in text: String) -> String? {
        guard let match = datePattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { return nil }
        return String(text[range])
    }

    static func looksLikeChat(_ text: String) -> Bool {
        let times = timePattern?.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)) ?? 0
        let rows = lines(text)
        return times >= 2 && rows.count >= 4 && rows.allSatisfy { $0.count <= 80 }
    }

    static func roomCount(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d{1,2})\s*חדרים"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    static func addressLine(in text: String) -> String? {
        lines(text).first { line in
            let lower = line.lowercased()
            return lower.contains("רחוב") || lower.contains("כתובת") || lower.contains("street")
        }
    }

    static func looksLikeQuote(_ text: String) -> Bool {
        let marks = ["״", "\"", "“", "”", "«", "»"]
        return lines(text).contains { line in
            line.filter(\.isLetter).count > 12 && marks.contains { line.contains($0) }
        }
    }

    static func hebrewDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "he_IL")
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        return formatter.string(from: date)
    }
}

enum MemoryCopy {
    struct Result: Equatable {
        var title: String
        var summary: String
        var meta: String
    }

    static func make(storedTitle: String, text: String, date: Date, keepStoredTitle: Bool, aiTitle: String?, understanding: ItemUnderstanding) -> Result {
        let content = understanding.shownContent
        let composed = compose(text: text, content: content, facts: understanding.facts)
        let title: String
        if keepStoredTitle, let stored = usableStored(storedTitle, allowLong: true) {
            title = stored
        } else if let ai = usableStored(aiTitle ?? "", allowLong: true) {
            title = ai
        } else if let composed {
            title = composed
        } else if let line = MemoryText.humanLines(text).first {
            title = clip(line, limit: 42)
        } else if let stored = usableStored(storedTitle, allowLong: false) {
            title = stored
        } else {
            title = "צילום מסך, " + MemoryText.hebrewDate(date)
        }
        let summary = summary(text: text, title: title)
        let meta = meta(facts: understanding.facts, date: date)
        return Result(title: title, summary: summary, meta: meta)
    }

    private static func compose(text: String, content: ContentKind?, facts: [ItemEntity]) -> String? {
        switch content {
        case .recipe:
            guard let name = recipeName(text) else { return nil }
            if let minutes = facts.first(where: { $0.kind == .duration })?.value {
                return clip("מתכון ל\(name), \(minutes) דקות", limit: 64)
            }
            return clip("מתכון ל\(name)", limit: 48)
        case .receipt:
            let merchant = facts.first(where: { $0.kind == .person })?.value
            let price = facts.first(where: { $0.kind == .price })
            if let merchant, let price { return "קבלה מ־\(merchant), \(price.extra?["shown"] ?? priceLabel(price))" }
            if let merchant { return "קבלה מ־\(merchant)" }
            if let price { return "קבלה, \(priceLabel(price))" }
            return "קבלה"
        case .shopping, .product:
            let name = MemoryText.humanLines(text).first.map { clip($0, limit: 28) }
            if let name, let price = facts.first(where: { $0.kind == .price }) {
                return "\(name), \(priceLabel(price))"
            }
            return name
        case .link:
            if let line = MemoryText.humanLines(text).first(where: { !lineLooksLikeURL($0) }) {
                return clip(line, limit: 42)
            }
            if let link = facts.first(where: { $0.kind == .link })?.value { return "קישור · " + link }
            return nil
        case .listing:
            let rooms = MemoryText.roomCount(in: text)
            let price = facts.first(where: { $0.kind == .price })
            if let rooms, let price { return "דירת \(rooms) חדרים, \(priceLabel(price))" }
            if let rooms { return "דירת \(rooms) חדרים" }
            return MemoryText.humanLines(text).first.map { clip($0, limit: 42) }
        case .code:
            if let line = MemoryText.humanLines(text).first(where: { $0.contains("func") || $0.contains("class ") || $0.contains("def ") }) {
                return clip(line, limit: 42)
            }
            return "קטע קוד"
        case .chat:
            return "שיחה"
        case .article:
            return MemoryText.humanLines(text).first.map { clip($0, limit: 48) }
        case .quote:
            return MemoryText.humanLines(text).first.map { clip($0, limit: 42) }
        default:
            return nil
        }
    }

    private static func recipeName(_ text: String) -> String? {
        for line in MemoryText.humanLines(text) {
            var name = line
            if let range = name.range(of: "מתכון ל") { name = String(name[range.upperBound...]) }
            else if name.hasPrefix("מתכון ") { name = String(name.dropFirst("מתכון ".count)) }
            name = name.trimmingCharacters(in: .whitespaces)
            guard name.filter(\.isLetter).count >= 2 else { continue }
            return clip(name, limit: 36)
        }
        return nil
    }

    private static func priceLabel(_ fact: ItemEntity) -> String {
        fact.extra?["currency"] == "USD" ? "$" + fact.value : fact.extra?["currency"] == "EUR" ? "€" + fact.value : fact.value + " ₪"
    }

    private static func summary(text: String, title: String) -> String {
        let titleFold = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "he"))
        let lines = MemoryText.humanLines(text).filter { line in
            let fold = line.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "he"))
            return !titleFold.contains(fold) && !fold.contains(titleFold)
        }
        let joined = lines.prefix(2).joined(separator: " ")
        return clip(joined, limit: 140)
    }

    private static func meta(facts: [ItemEntity], date: Date) -> String {
        if let minutes = facts.first(where: { $0.kind == .duration })?.value { return "\(minutes) דקות" }
        if let price = facts.first(where: { $0.kind == .price }) { return priceLabel(price) }
        return MemoryText.hebrewDate(date)
    }

    private static func usableStored(_ title: String, allowLong: Bool) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.filter(\.isLetter).count >= 2 else { return nil }
        if trimmed == "צילום חדש" || trimmed == "צילום מסך" { return nil }
        if !allowLong && trimmed.contains(where: \.isNumber) { return nil }
        if !allowLong && trimmed.count > 48 { return nil }
        if !allowLong && !trimmed.contains(" ") && !trimmed.contains("־") && trimmed.count > 10 { return nil }
        let limit = allowLong ? 80 : 48
        return clip(trimmed, limit: limit)
    }

    private static func lineLooksLikeURL(_ line: String) -> Bool {
        line.lowercased().contains("http://") || line.lowercased().contains("https://") || line.lowercased().contains("www.")
    }

    private static func clip(_ text: String, limit: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > limit else { return trimmed }
        let end = trimmed.index(trimmed.startIndex, offsetBy: limit)
        let head = trimmed[..<end]
        if let space = head.lastIndex(of: " "), trimmed.distance(from: trimmed.startIndex, to: space) > 12 {
            return String(trimmed[..<space])
        }
        return String(head)
    }
}

struct MemoryInsight: Equatable, Sendable {
    var message: String
    var category: String?
    var keyword: String?
}

enum MemoryInsights {
    static func make(from captures: [Capture]) -> MemoryInsight? {
        let active = captures.filter { !$0.isArchived }
        let cards = active.map { ($0, MemoryReading.present($0)) }
        let recipes = cards.filter { $0.1.understanding.shownContent == .recipe }
        if recipes.count >= 2 {
            let chocolate = recipes.filter { ($0.0.text + "\n" + $0.0.title).contains("שוקולד") }.count
            if chocolate > 0 {
                return MemoryInsight(message: "יש לך \(recipes.count) מתכונים, \(chocolate) עם שוקולד", category: "מתכונים", keyword: "שוקולד")
            }
            return MemoryInsight(message: "יש לך \(recipes.count) מתכונים", category: "מתכונים", keyword: nil)
        }
        let receipts = cards.filter { $0.1.understanding.shownContent == .receipt }
        if receipts.count >= 2 {
            return MemoryInsight(message: "יש לך \(receipts.count) קבלות", category: "קבלות", keyword: nil)
        }
        var counts: [String: Int] = [:]
        for card in cards {
            if let label = card.1.category { counts[label, default: 0] += 1 }
        }
        if let best = counts.max(by: { lhs, rhs in lhs.value == rhs.value ? lhs.key > rhs.key : lhs.value < rhs.value }), best.value >= 3 {
            return MemoryInsight(message: "יש לך \(best.value) \(best.key)", category: best.key, keyword: nil)
        }
        return nil
    }
}

struct MemoryAnswer: Equatable, Sendable {
    var sentence: String
    var ids: [String]
    var suggestion: String?
}

enum MemoryAsk {
    private static let stop: Set<String> = [
        "מה", "יש", "לי", "עם", "את", "של", "על", "איזה", "אני", "זה", "האם", "כל", "או", "גם",
        "איך", "למה", "שלי", "שלך", "החודש", "היום", "עכשיו", "בבקשה", "תמצא", "תראה", "רוצה", "אפשר"
    ]

    static func suggestions(for captures: [Capture]) -> [String] {
        let active = captures.filter { !$0.isArchived }
        guard !active.isEmpty else { return [] }
        var questions: [String] = []
        let cards = active.map { MemoryReading.present($0) }
        let recipes = zip(active, cards).filter { $0.1.understanding.shownContent == .recipe }
        let chocolate = recipes.contains { ($0.0.text + $0.0.title).contains("שוקולד") }
        if !recipes.isEmpty { questions.append("איזה מתכונים שמרתי?") }
        if chocolate { questions.append("מה יש לי עם שוקולד?") }
        if cards.contains(where: { $0.understanding.shownContent == .receipt }) { questions.append("איזה קבלות יש לי החודש?") }
        questions.append("מה שמרתי לאחרונה?")
        return questions
    }

    static func answer(question: String, captures: [Capture], now: Date = Date(), calendar: Calendar = .current) -> MemoryAnswer {
        let active = captures.filter { !$0.isArchived }.sorted { $0.sourceDate > $1.sourceDate }
        let terms = MemoryText.tokens(question).filter { !stop.contains($0) && $0.count >= 2 }
        if question.contains("לאחרונה") || terms.isEmpty {
            let recent = Array(active.prefix(6))
            return MemoryAnswer(sentence: recent.isEmpty ? "עוד אין צילומים בזיכרון." : "אלה הצילומים האחרונים ששמרת.",
                                ids: recent.map(\.id), suggestion: nil)
        }
        var hits = active.filter { capture in
            let card = MemoryReading.present(capture)
            let hay = [card.title, card.summary, card.category ?? "", capture.title, capture.text].joined(separator: "\n").lowercased()
            return terms.contains { term in
                if hay.contains(term) { return true }
                guard term.count >= 5, term.hasSuffix("ים") || term.hasSuffix("ות") else { return false }
                return hay.contains(String(term.dropLast(2)))
            }
        }
        if question.contains("החודש") {
            hits = hits.filter { calendar.isDate($0.sourceDate, equalTo: now, toGranularity: .month) }
        }
        let cards = hits.map { MemoryReading.present($0) }
        let sentence: String
        if hits.isEmpty {
            sentence = "לא מצאתי צילום שמתאים לשאלה."
        } else if terms.contains("שוקולד"), cards.allSatisfy({ $0.understanding.shownContent == .recipe }) {
            let recipes = active.filter { MemoryReading.present($0).understanding.shownContent == .recipe }.count
            sentence = "מצאתי \(hits.count) מתכונים עם שוקולד, מתוך \(recipes) המתכונים שלך."
        } else if let category = cards.first?.category, cards.allSatisfy({ $0.category == category }) {
            sentence = "מצאתי \(hits.count) \(category)."
        } else {
            sentence = "מצאתי \(hits.count) צילומים שקשורים לשאלה."
        }
        let suggestion = !hits.isEmpty && cards.allSatisfy { $0.understanding.shownContent == .recipe } ? "לבנות רשימת קניות?" : nil
        return MemoryAnswer(sentence: sentence, ids: hits.map(\.id), suggestion: suggestion)
    }
}

struct TodayAction: Identifiable, Equatable, Sendable {
    var capture: Capture
    var action: SuggestedAction
    var id: String { capture.id + ":" + action.id }
}

struct TodayGroup: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var actions: [TodayAction]
}

enum TodayBoard {
    static let forgottenAfter: TimeInterval = 21 * 24 * 60 * 60

    static func forgotten(_ captures: [Capture], now: Date = Date()) -> [Capture] {
        captures.filter { capture in
            guard !capture.isArchived else { return false }
            guard now.timeIntervalSince(capture.sourceDate) > forgottenAfter else { return false }
            if let viewed = capture.viewedAt, now.timeIntervalSince(viewed) < forgottenAfter { return false }
            if let surfaced = capture.lastResurfacedAt, now.timeIntervalSince(surfaced) < 7 * 24 * 60 * 60 { return false }
            return true
        }
        .sorted { $0.sourceDate < $1.sourceDate }
        .prefix(6)
        .map { $0 }
    }

    static func actions(_ captures: [Capture]) -> [TodayAction] {
        var rows: [TodayAction] = []
        for capture in captures where !capture.isArchived {
            for action in MemoryReading.present(capture).understanding.openActions {
                rows.append(TodayAction(capture: capture, action: action))
                if rows.count == 6 { return rows }
            }
        }
        return rows
    }

    /// Repeated cook suggestions are one card. Every other suggestion stays on its own.
    static func groups(from rows: [TodayAction]) -> [TodayGroup] {
        let cook = rows.filter { $0.action.kind == .cookThis }
        let rest = rows.filter { $0.action.kind != .cookThis }
        var result: [TodayGroup] = []
        if !cook.isEmpty {
            result.append(TodayGroup(id: SuggestedAction.Kind.cookThis.rawValue, title: "לבשל את זה?", actions: cook))
        }
        result.append(contentsOf: rest.map { TodayGroup(id: $0.id, title: $0.action.title, actions: [$0]) })
        return result
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Gallery, ask, and today all reread every item. A library of 1,700 screenshots
/// was rebuilding the same cards on each SwiftUI pass.
private final class CardCache: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: MemoryCard] = [:]

    func get(_ key: String) -> MemoryCard? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    func set(_ key: String, _ card: MemoryCard) {
        lock.lock()
        defer { lock.unlock() }
        if storage.count > 4_000 { storage.removeAll(keepingCapacity: true) }
        storage[key] = card
    }
}
