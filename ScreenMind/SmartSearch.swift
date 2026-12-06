import Foundation
import NaturalLanguage

/// Free-text search over OCR text, the five-question understanding, and on-device
/// embeddings. Everything runs on the phone. Each result says why it matched.
struct SmartReason: Hashable, Sendable, Identifiable {
    enum Kind: String, Sendable { case word, related, content, intent, fact, meaning }
    var kind: Kind
    var text: String
    var id: String { kind.rawValue + ":" + text }
    var symbol: String {
        switch kind {
        case .word: return "text.magnifyingglass"
        case .related: return "arrow.left.arrow.right"
        case .content: return "tag"
        case .intent: return "target"
        case .fact: return "number"
        case .meaning: return "sparkles"
        }
    }
}

struct SmartHit: Identifiable, Sendable {
    var id: String
    var score: Double
    var reasons: [SmartReason]
    var snippet: String?
    var highlight: [String]
}

struct SmartSearchResult: Sendable {
    var hits: [SmartHit]
    /// Query words nothing in the library mentions, shown honestly under the results.
    var missing: [String]
    var semantic: Bool
}

/// Concepts that bridge Hebrew and English, and words that often stand in for each other.
struct SmartConcept: Sendable {
    var id: String
    var label: String
    var terms: [String]
    var content: ContentKind?
    var intent: IntentKind?
}

enum SmartLexicon {
    static let concepts: [SmartConcept] = [
        SmartConcept(id: "recipe", label: "מתכון",
                     terms: ["מתכון", "מתכונים", "recipe", "recipes", "לבשל", "בישול", "cook", "cooking", "לאפות", "אפייה", "bake", "baking", "מצרכים", "ingredients"],
                     content: .recipe, intent: .recipe),
        SmartConcept(id: "dough", label: "בצק",
                     terms: ["בצק", "dough", "שמרים", "yeast", "קמח", "flour", "לחם", "bread", "פיצה", "pizza", "מאפה", "pastry", "עוגה", "עוגת", "cake"],
                     content: nil, intent: nil),
        SmartConcept(id: "family", label: "משפחה",
                     terms: ["אמא", "אימא", "אמי", "mom", "mother", "mum", "mama", "סבתא", "grandma", "אבא", "dad", "משפחה", "family"],
                     content: nil, intent: nil),
        SmartConcept(id: "chocolate", label: "שוקולד",
                     terms: ["שוקולד", "chocolate", "קקאו", "cocoa"], content: nil, intent: nil),
        SmartConcept(id: "pasta", label: "פסטה",
                     terms: ["פסטה", "pasta", "ספגטי", "spaghetti", "ניוקי", "gnocchi", "לזניה", "lasagna", "רביולי", "ravioli"],
                     content: nil, intent: nil),
        SmartConcept(id: "price", label: "מחיר",
                     terms: ["מחיר", "מחירים", "price", "prices", "עלות", "cost", "שקל", "שקלים", "דולר", "מבצע", "sale", "הנחה", "discount", "deal", "לקנות", "buy"],
                     content: .product, intent: .product),
        SmartConcept(id: "receipt", label: "קבלה",
                     terms: ["קבלה", "קבלות", "receipt", "receipts", "חשבונית", "invoice", "תשלום", "payment"],
                     content: .receipt, intent: .receipt),
        SmartConcept(id: "idea", label: "רעיון",
                     terms: ["רעיון", "רעיונות", "idea", "ideas", "פרויקט", "project", "תוכנית", "plan", "השראה", "inspiration"],
                     content: nil, intent: .projectIdea),
        SmartConcept(id: "quote", label: "ציטוט",
                     terms: ["ציטוט", "ציטוטים", "quote", "quotes", "אמרה", "משפט"], content: .quote, intent: .quote),
        SmartConcept(id: "lesson", label: "שיעור",
                     terms: ["שיעור", "שיעורים", "lesson", "קורס", "course", "מדריך", "tutorial", "ללמוד", "learn"],
                     content: .lesson, intent: .lesson),
        SmartConcept(id: "travel", label: "נסיעה",
                     terms: ["טיסה", "flight", "מלון", "hotel", "טיול", "trip", "נסיעה", "travel", "דרכון", "passport"],
                     content: .travel, intent: nil),
        SmartConcept(id: "home", label: "בית",
                     terms: ["בית", "home", "רהיט", "רהיטים", "furniture", "שולחן", "table", "כורסה", "sofa", "מנורה", "lamp", "מדף", "shelf"],
                     content: nil, intent: nil),
        SmartConcept(id: "task", label: "משימה",
                     terms: ["משימה", "task", "לעשות", "todo", "תזכורת", "reminder", "להתקשר", "call"],
                     content: nil, intent: .task)
    ]

    static let stop: Set<String> = [
        "של", "עם", "את", "על", "זה", "זאת", "מה", "איזה", "איזו", "אני", "לי", "שלי", "יש", "היה", "אותו", "אותה",
        "איפה", "תמצא", "תראה", "מצא", "שמרתי", "ששמרתי", "שראיתי", "רוצה", "אפשר", "או", "גם", "כל", "רק", "בבקשה",
        "the", "a", "an", "of", "with", "my", "for", "that", "to", "in", "on", "from", "where", "what", "find", "show", "saved", "i", "me"
    ]

    private static let lookup: [String: Int] = {
        var map: [String: Int] = [:]
        for (index, concept) in concepts.enumerated() {
            for term in concept.terms {
                let key = finals(term)
                if map[key] == nil { map[key] = index }
            }
        }
        return map
    }()

    static func concept(for variants: [String]) -> SmartConcept? {
        for variant in variants {
            if let index = lookup[variant] { return concepts[index] }
        }
        return nil
    }

    /// Hebrew glues prepositions and the article to the word: "והמתכון" → "מתכון".
    /// English plurals lose their "s". The word itself is always the first variant.
    static func variants(_ raw: String) -> [String] {
        let word = raw.lowercased()
        var result = [word]
        func add(_ value: String) { if value.count >= 2, !result.contains(value) { result.append(value) } }
        let prefixes: Set<Character> = ["ו", "ה", "ב", "ל", "מ", "ש", "כ"]
        var stripped = word
        for _ in 0..<2 {
            guard stripped.count >= 4, let first = stripped.first, prefixes.contains(first) else { break }
            stripped = String(stripped.dropFirst())
            add(stripped)
        }
        for base in result {
            if base.count >= 5, base.hasSuffix("ים") || base.hasSuffix("ות") { add(String(base.dropLast(2))) }
            if base.count >= 4, base.hasSuffix("s"), base.allSatisfy({ $0.isASCII }) { add(String(base.dropLast())) }
        }
        var normalized: [String] = []
        for value in result {
            let plain = finals(value)
            if !normalized.contains(plain) { normalized.append(plain) }
        }
        return normalized
    }

    /// "מתכון" and "מתכונים" share a stem only once the final letters are written plainly.
    /// The mapping is one character to one character, so offsets stay the same.
    static func finals(_ text: String) -> String {
        String(text.map { character -> Character in
            switch character {
            case "ך": return "כ"
            case "ם": return "מ"
            case "ן": return "נ"
            case "ף": return "פ"
            case "ץ": return "צ"
            default: return character
            }
        })
    }

    /// The forms to look for when highlighting a plain stem inside real text.
    static func displayForms(_ term: String) -> [String] {
        guard let last = term.last else { return [] }
        let finalForm: [Character: Character] = ["כ": "ך", "מ": "ם", "נ": "ן", "פ": "ף", "צ": "ץ"]
        guard let swap = finalForm[last] else { return [term] }
        return [String(term.dropLast()) + String(swap), term]
    }
}

actor SmartSearchEngine {
    static let shared = SmartSearchEngine()

    private var sentenceModels: [String: NLEmbedding] = [:]
    private var contextualModels: [String: NLContextualEmbedding] = [:]
    private var missingModels: Set<String> = []
    private var noSentenceModel: Set<String> = []
    private var vectors: [String: [Double]] = [:]

    /// The semantic pass embeds at most this many sources per query. Vectors are
    /// cached, so a second question about the same library costs almost nothing.
    private let semanticBudget = 60

    func search(_ query: String, captures: [Capture], semantic: Bool = true) -> SmartSearchResult {
        let cleaned = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        let active = captures.filter { !$0.isArchived }
        let terms = MemoryText.tokens(cleaned)
            .filter { $0.count >= 2 && !SmartLexicon.stop.contains($0) }
        guard !cleaned.isEmpty, !active.isEmpty else { return SmartSearchResult(hits: [], missing: [], semantic: false) }

        var unique: [String] = []
        for term in terms where !unique.contains(term) { unique.append(term) }
        let parsed = unique.map { term -> (word: String, variants: [String], concept: SmartConcept?) in
            let variants = SmartLexicon.variants(term)
            return (term, variants, SmartLexicon.concept(for: variants))
        }

        var hits: [String: SmartHit] = [:]
        var mentioned: Set<String> = []
        for capture in active {
            if Task.isCancelled { break }
            let card = MemoryReading.present(capture)
            let titleTokens = Set(MemoryText.tokens(card.title + " " + capture.title).flatMap(SmartLexicon.variants))
            let topicTokens = Set(MemoryText.tokens([capture.effectiveCollection, card.category ?? ""].joined(separator: " ")).flatMap(SmartLexicon.variants))
            let textTokens = Set(MemoryText.tokens([card.summary, capture.text].joined(separator: "\n")).flatMap(SmartLexicon.variants))
            let bodyTokens = topicTokens.union(textTokens)
            let everything = titleTokens.union(bodyTokens)
            var score = 0.0
            var reasons: [SmartReason] = []
            var highlight: [String] = []

            for item in parsed {
                if let found = item.variants.first(where: { titleTokens.contains($0) }) {
                    score += 4.5
                    reasons.append(SmartReason(kind: .word, text: "„\(SmartLexicon.displayForms(found).first ?? item.word)“ מופיע בכותרת"))
                    highlight.append(found)
                    mentioned.insert(item.word)
                } else if let found = item.variants.first(where: { bodyTokens.contains($0) }) {
                    score += 3
                    let shown = SmartLexicon.displayForms(found).first ?? item.word
                    reasons.append(SmartReason(kind: .word, text: textTokens.contains(found)
                        ? "„\(shown)“ מופיע בטקסט שזוהה"
                        : "שייך לנושא „\(card.category ?? capture.effectiveCollection)“"))
                    highlight.append(found)
                    mentioned.insert(item.word)
                } else if let concept = item.concept,
                          let other = concept.terms.first(where: { term in
                              let plain = SmartLexicon.finals(term)
                              return !item.variants.contains(plain) && everything.contains(plain)
                          }) {
                    score += 2.5
                    reasons.append(SmartReason(kind: .related, text: "„\(other)“ קשור ל„\(item.word)“"))
                    highlight.append(SmartLexicon.finals(other))
                    mentioned.insert(item.word)
                }
                if let concept = item.concept {
                    if let kind = concept.content, card.understanding.shownContent == kind {
                        score += 3.5
                        reasons.append(SmartReason(kind: .content, text: "זוהה כ\(concept.label)"))
                        mentioned.insert(item.word)
                    } else if let intent = concept.intent, card.understanding.effectiveIntent == intent {
                        score += 2.5
                        reasons.append(SmartReason(kind: .intent, text: "נשמר כנראה בתור \(intent.suggestionLabel)"))
                        mentioned.insert(item.word)
                    }
                    if concept.id == "price", let price = card.understanding.facts.first(where: { $0.kind == .price }) {
                        score += 1.5
                        reasons.append(SmartReason(kind: .fact, text: "מחיר שזוהה: \(price.userOverride ?? price.value)"))
                    }
                }
                for fact in card.understanding.facts where fact.kind == .ingredient || fact.kind == .product {
                    let value = SmartLexicon.finals((fact.userOverride ?? fact.value).lowercased())
                    if item.variants.contains(where: { value.contains($0) }) {
                        score += 1.5
                        reasons.append(SmartReason(kind: .fact, text: "פרט שזוהה: \(fact.userOverride ?? fact.value)"))
                        break
                    }
                }
            }
            guard score > 0 else { continue }
            hits[capture.id] = SmartHit(id: capture.id, score: score, reasons: Self.unique(reasons), snippet: nil, highlight: highlight)
        }

        var usedSemantic = false
        if semantic, !Task.isCancelled {
            let lexicalOrder = hits.values.sorted { $0.score > $1.score }.map(\.id)
            let recent = active.sorted { $0.createdAt > $1.createdAt }.map(\.id)
            var pool: [String] = []
            for id in lexicalOrder + recent where !pool.contains(id) {
                pool.append(id)
                if pool.count >= semanticBudget { break }
            }
            let byID = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
            if let similarities = meaning(cleaned, candidates: pool.compactMap { byID[$0] }) {
                usedSemantic = true
                for (id, similarity) in similarities {
                    let percent = Int((similarity * 100).rounded())
                    var hit = hits[id] ?? SmartHit(id: id, score: 0, reasons: [], snippet: nil, highlight: [])
                    hit.score += 1.5 + similarity * 4
                    hit.reasons.append(SmartReason(kind: .meaning, text: "קרוב במשמעות לשאלה (\(percent)%)"))
                    hits[id] = hit
                }
            }
        }

        let dates = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0.sourceDate) })
        let texts = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0.text) })
        let ranked = hits.values
            .filter { $0.score >= 2.5 }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return (dates[lhs.id] ?? .distantPast) > (dates[rhs.id] ?? .distantPast)
            }
            .prefix(24)
            .map { hit -> SmartHit in
                var copy = hit
                copy.snippet = Self.snippet(texts[hit.id] ?? "", terms: hit.highlight)
                return copy
            }
        let missing = ranked.isEmpty ? [] : parsed.map(\.word).filter { !mentioned.contains($0) }
        return SmartSearchResult(hits: Array(ranked), missing: missing, semantic: usedSemantic)
    }

    // MARK: Meaning

    /// Cosine similarity for sources that stand out from the rest. Returns nil when the
    /// phone has no embedding model for the query language yet.
    private func meaning(_ query: String, candidates: [Capture]) -> [(String, Double)]? {
        guard !candidates.isEmpty, let language = NLLanguageRecognizer.dominantLanguage(for: query) else { return nil }
        guard let queryVector = embed(query, language: language) else { return nil }
        var scored: [(String, Double)] = []
        for capture in candidates {
            if Task.isCancelled { break }
            let sample = String((capture.title + "\n" + capture.text).prefix(420))
            let key = language.rawValue + "\u{1f}" + capture.aiSourceDigest
            let vector: [Double]
            if let cached = vectors[key] {
                vector = cached
            } else if let fresh = embed(sample, language: language) {
                if vectors.count > 3_000 { vectors.removeAll(keepingCapacity: true) }
                vectors[key] = fresh
                vector = fresh
            } else {
                continue
            }
            if let similarity = MemorySearchEngine.cosine(queryVector, vector) { scored.append((capture.id, similarity)) }
        }
        guard scored.count >= 2 else { return scored.isEmpty ? nil : [] }
        // Contextual vectors sit close together. Keep only the sources that are clearly
        // nearer than the average, and never below an absolute floor.
        let values = scored.map(\.1)
        let mean = values.reduce(0, +) / Double(values.count)
        let spread = sqrt(values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count))
        let floor = max(0.55, mean + spread * 1.1)
        return scored.filter { $0.1 >= floor }.sorted { $0.1 > $1.1 }.prefix(8).map { $0 }
    }

    private func embed(_ text: String, language: NLLanguage) -> [Double]? {
        let key = language.rawValue
        if !noSentenceModel.contains(key) {
            if let model = sentenceModels[key] ?? NLEmbedding.sentenceEmbedding(for: language) {
                sentenceModels[key] = model
                if let vector = model.vector(for: text), !vector.isEmpty { return vector }
            } else {
                noSentenceModel.insert(key)
            }
        }
        guard !missingModels.contains(key) else { return nil }
        let model: NLContextualEmbedding
        if let cached = contextualModels[key] {
            model = cached
        } else if let created = NLContextualEmbedding(language: language) {
            guard created.hasAvailableAssets else {
                // Ask the system to fetch the model in the background. Lexical search still answers now.
                created.requestAssets { _, _ in }
                missingModels.insert(key)
                return nil
            }
            do { try created.load() } catch { missingModels.insert(key); return nil }
            contextualModels[key] = created
            model = created
        } else {
            missingModels.insert(key)
            return nil
        }
        guard let result = try? model.embeddingResult(for: text, language: language) else { return nil }
        var sum = [Double](repeating: 0, count: model.dimension)
        var tokens = 0
        result.enumerateTokenVectors(in: text.startIndex..<text.endIndex) { vector, _ in
            if vector.count == sum.count {
                for index in vector.indices { sum[index] += vector[index] }
                tokens += 1
            }
            return true
        }
        guard tokens > 0 else { return nil }
        return sum.map { $0 / Double(tokens) }
    }

    // MARK: Presentation helpers

    private static func unique(_ reasons: [SmartReason]) -> [SmartReason] {
        var seen: Set<String> = []
        return reasons.filter { seen.insert($0.id).inserted }
    }

    /// The OCR line that contains a matched word, so the reader sees the evidence.
    static func snippet(_ text: String, terms: [String]) -> String? {
        let lines = MemoryText.lines(text)
        guard !lines.isEmpty else { return nil }
        guard let line = lines.first(where: { line in
            let lower = SmartLexicon.finals(line.lowercased())
            return terms.contains { lower.contains($0) }
        }) else { return nil }
        return line.count > 110 ? String(line.prefix(110)) + "…" : line
    }
}
