import SwiftUI

/// A topic, a collection, or an entity pulled out of on-device OCR.
struct NeuralNode: Identifiable, Hashable {
    enum Kind: String, Hashable { case topic, place, product, person, date, price, today }
    var id: String
    var title: String
    var kind: Kind
    var count: Int
    var icon: String
    var red: Double
    var green: Double
    var blue: Double
    var captureIDs: [String]

    var tint: Color { Color(red: red, green: green, blue: blue) }
}

struct NeuralLink: Identifiable, Hashable {
    var id: String
    var from: String
    var to: String
    var reason: String
}

struct NeuralModel: Equatable {
    var nodes: [NeuralNode]
    var links: [NeuralLink]
}

enum NeuralGraph {
    private static let cacheLock = NSLock()
    private static var cachedModel: (signature: Int, model: NeuralModel)?

    /// Same library returns the cached graph, so typing in the ask field does not rebuild it.
    static func build(from captures: [Capture]) -> NeuralModel {
        let signature = fingerprint(captures)
        cacheLock.lock()
        if let cachedModel, cachedModel.signature == signature {
            let model = cachedModel.model
            cacheLock.unlock()
            return model
        }
        cacheLock.unlock()
        let model = assemble(from: captures)
        cacheLock.lock()
        cachedModel = (signature, model)
        cacheLock.unlock()
        return model
    }

    private static func fingerprint(_ captures: [Capture]) -> Int {
        var hasher = Hasher()
        let rows = captures.map { "\($0.id)|\($0.isArchived)|\($0.title)|\($0.text)|\($0.collection)|\($0.intent.rawValue)" }.sorted()
        for row in rows { hasher.combine(row) }
        return hasher.finalize()
    }

    private static func assemble(from captures: [Capture]) -> NeuralModel {
        let active = captures.filter { !$0.isArchived }
        var buckets: [String: (NeuralNode, Set<String>)] = [:]

        func add(_ id: String, title: String, kind: NeuralNode.Kind, icon: String, tint: (Double, Double, Double), capture: String) {
            var entry = buckets[id] ?? (
                NeuralNode(id: id, title: title, kind: kind, count: 0, icon: icon, red: tint.0, green: tint.1, blue: tint.2, captureIDs: []),
                []
            )
            if !entry.1.contains(capture) {
                entry.0.count += 1
                entry.0.captureIDs.append(capture)
                entry.1.insert(capture)
            }
            buckets[id] = entry
        }

        for capture in active {
            let card = MemoryReading.present(capture)
            if let label = card.category {
                add("cat:\(label)", title: label, kind: .topic, icon: V3Icon.topic(label), tint: V3Icon.tint(label), capture: capture.id)
            }
            if capture.hasManualCollection {
                add("col:\(capture.collection)", title: capture.collection, kind: .topic, icon: "V3IconCollections", tint: (0.54, 0.42, 1), capture: capture.id)
            }
            for fact in card.understanding.facts {
                switch fact.kind {
                case .address:
                    let title = short(fact.value)
                    add("place:\(title)", title: title, kind: .place, icon: "V3IconApartments", tint: (0.31, 0.85, 1), capture: capture.id)
                case .person:
                    let title = short(fact.value)
                    add("person:\(title)", title: title, kind: .person, icon: "V3IconChats", tint: (0.54, 0.42, 1), capture: capture.id)
                case .price:
                    let title = fact.raw.isEmpty ? fact.value : fact.raw
                    add("price:\(fact.value)", title: title, kind: .price, icon: "V3IconTag", tint: (0.84, 1, 0.24), capture: capture.id)
                case .date:
                    add("date:\(fact.value)", title: fact.value, kind: .date, icon: "V3IconBell", tint: (1, 0.69, 0.18), capture: capture.id)
                case .product:
                    break
                default:
                    break
                }
            }
            if let product = productTitle(card: card, capture: capture) {
                add("product:\(product)", title: product, kind: .product, icon: "V3IconHeadphones", tint: (1, 0.37, 0.78), capture: capture.id)
            }
            if !card.understanding.openActions.isEmpty {
                add("today", title: "היום", kind: .today, icon: "V3IconToday", tint: (0.84, 1, 0.24), capture: capture.id)
            }
        }

        let ranked = buckets.values.map(\.0).sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.title < rhs.title
        }
        let kept = Array(ranked.prefix(12))
        var titles: [String: String] = [:]
        for capture in active where titles[capture.id] == nil {
            titles[capture.id] = capture.title
        }
        var rankedLinks: [(link: NeuralLink, strength: Int)] = []
        var seen = Set<String>()
        for node in kept {
            for other in kept where other.id > node.id {
                let shared = Set(node.captureIDs).intersection(other.captureIDs)
                guard !shared.isEmpty else { continue }
                let key = node.id + "|" + other.id
                guard seen.insert(key).inserted else { continue }
                let link = NeuralLink(id: key, from: node.id, to: other.id, reason: reason(node, other, shared: shared, titles: titles))
                rankedLinks.append((link, shared.count))
            }
        }
        rankedLinks.sort { lhs, rhs in
            if lhs.strength != rhs.strength { return lhs.strength > rhs.strength }
            return lhs.link.id < rhs.link.id
        }
        return NeuralModel(nodes: kept, links: rankedLinks.prefix(18).map(\.link))
    }

    /// One product per capture. A fact wins, then a model-like mention, then a title that itself looks like a product.
    private static func productTitle(card: MemoryCard, capture: Capture) -> String? {
        if let fact = card.understanding.facts.first(where: { $0.kind == .product }) {
            let title = short(fact.value)
            if NeuralProduct.accept(title) { return title }
        }
        if let mention = NeuralProduct.mention(in: capture.text + "\n" + capture.title) {
            return short(mention)
        }
        if card.understanding.shownContent == .shopping || card.understanding.shownContent == .product {
            let title = short(card.title)
            if NeuralProduct.accept(title) { return title }
        }
        return nil
    }

    private static func reason(_ node: NeuralNode, _ other: NeuralNode, shared: Set<String>, titles: [String: String]) -> String {
        if node.kind == .product { return "שניהם מזכירים \(node.title)" }
        if other.kind == .product { return "שניהם מזכירים \(other.title)" }
        if node.kind == .price || other.kind == .price {
            let price = node.kind == .price ? node.title : other.title
            return "אותו מחיר \(price)"
        }
        if node.kind == .date || other.kind == .date {
            let day = node.kind == .date ? node.title : other.title
            return "אותו יום \(day)"
        }
        if let title = shared.compactMap({ titles[$0] }).first {
            return "מחוברים דרך \(title)"
        }
        return "חולקים צילום"
    }


    static func insights(from captures: [Capture], model: NeuralModel) -> [BrainInsightCard] {
        let active = captures.filter { !$0.isArchived }
        let cards = active.map { ($0, MemoryReading.present($0)) }
        var rows: [BrainInsightCard] = []

        let recipes = cards.filter { $0.1.understanding.shownContent == .recipe }
        let chocolate = recipes.filter { ($0.0.text + "\n" + $0.0.title).contains("שוקולד") }
        if !recipes.isEmpty {
            rows.append(BrainInsightCard(
                id: "recipes",
                nodeID: model.nodes.first { $0.id == "cat:מתכונים" }?.id,
                icon: "V3IconChocolate",
                red: 1, green: 0.60, blue: 0.38,
                title: chocolate.isEmpty
                    ? (recipes.count == 1 ? "יש לך מתכון אחד" : "יש לך \(recipes.count) מתכונים")
                    : (chocolate.count == 1 ? "יש לך מתכון אחד עם שוקולד" : "יש לך \(chocolate.count) מתכונים עם שוקולד"),
                subtitle: recipes.count == 1 ? "אפשר להפוך אותו לרשימת קניות." : "מתוך \(recipes.count) מתכונים ששמרת. אפשר לאחד אותם לרשימה.",
                primary: "צור רשימה",
                secondary: "אחר כך",
                primaryKind: .list
            ))
        }

        let priced = cards.filter { $0.1.understanding.facts.contains { $0.kind == .price } }
        if let sample = priced.first {
            let price = sample.1.understanding.facts.first { $0.kind == .price }
            rows.append(BrainInsightCard(
                id: "price",
                nodeID: price.flatMap { fact in model.nodes.first { $0.id == "price:\(fact.value)" }?.id } ?? model.nodes.first { $0.kind == .price }?.id,
                icon: "V3IconTag",
                red: 0.84, green: 1, blue: 0.24,
                title: priced.count == 1 ? "נשמר מחיר אחד" : "נשמרו \(priced.count) מחירים",
                subtitle: "\(sample.1.title)" + (price.map { " · \($0.raw)" } ?? ""),
                primary: "פתח",
                secondary: "אחר כך",
                primaryKind: .open,
                targetID: sample.0.id
            ))
        }

        let homes = cards.filter { $0.1.understanding.shownContent == .listing }
        if !homes.isEmpty {
            rows.append(BrainInsightCard(
                id: "homes",
                nodeID: model.nodes.first { $0.id == "cat:דירות" }?.id,
                icon: "V3IconApartments",
                red: 0.31, green: 0.85, blue: 1,
                title: homes.count == 1 ? "דירה אחת שמורה" : "\(homes.count) דירות שמורות",
                subtitle: homes.prefix(2).map(\.1.title).joined(separator: " · "),
                primary: "פתח",
                secondary: "אחר כך",
                primaryKind: .open,
                targetID: homes[0].0.id
            ))
        }

        let receipts = cards.filter { $0.1.understanding.shownContent == .receipt }
        if !receipts.isEmpty {
            let price = receipts.first?.1.understanding.facts.first { $0.kind == .price }
            rows.append(BrainInsightCard(
                id: "receipts",
                nodeID: model.nodes.first { $0.id == "cat:קבלות" }?.id,
                icon: "V3IconReceipt",
                red: 1, green: 0.85, blue: 0.29,
                title: receipts.count == 1 ? "קבלה אחת מחכה" : "\(receipts.count) קבלות מחכות",
                subtitle: price.map { "סכום שזוהה: \($0.raw)" } ?? "אפשר לחזור אליהן מהאוסף.",
                primary: "פתח",
                secondary: "אחר כך",
                primaryKind: .open,
                targetID: receipts[0].0.id
            ))
        }

        let open = TodayBoard.actions(active).count + TodayBoard.forgotten(active).count
        if open > 0 {
            rows.append(BrainInsightCard(
                id: "open",
                nodeID: model.nodes.first { $0.id == "today" }?.id,
                icon: "V3IconBell",
                red: 1, green: 0.37, blue: 0.78,
                title: open == 1 ? "דבר אחד שעוד לא טיפלת בו" : "\(open) דברים שעוד לא טיפלת בהם",
                subtitle: "תזכורות ופריטים שלא נפתחו לאחרונה.",
                primary: "פתח",
                secondary: "אחר כך",
                primaryKind: .open,
                targetID: TodayBoard.actions(active).first?.capture.id ?? TodayBoard.forgotten(active).first?.id
            ))
        }
        if let line = active.compactMap({ $0.currentAIAnalysis?.cloudInsight }).first(where: { !$0.isEmpty }) {
            rows.insert(BrainInsightCard(
                id: "cloud",
                nodeID: nil,
                icon: "V3IconSparkle",
                red: 0.84, green: 1, blue: 0.24,
                title: line,
                subtitle: active.compactMap { $0.currentAIAnalysis?.whySaved }.first ?? "מקריאה עם בינה מלאכותית",
                primary: nil,
                secondary: "אחר כך",
                primaryKind: .focus
            ), at: 0)
        }
        return Array(rows.prefix(4))
    }

    private static func short(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 28 else { return trimmed }
        return String(trimmed.prefix(28))
    }
}

enum InsightPrimary: String, Equatable {
    case list, open, focus
}

struct BrainInsightCard: Identifiable, Equatable {
    var id: String
    var nodeID: String?
    var icon: String
    var red: Double
    var green: Double
    var blue: Double
    var title: String
    var subtitle: String
    var primary: String?
    var secondary: String?
    var primaryKind: InsightPrimary = .focus
    var targetID: String?
    var tint: Color { Color(red: red, green: green, blue: blue) }
}

enum InsightEffect: Equatable {
    case list(SavedShoppingList)
    case open(String)
    case focus(String)
}

enum InsightActions {
    static func effect(for card: BrainInsightCard, captures: [Capture]) -> InsightEffect? {
        switch card.primaryKind {
        case .list:
            return .list(ShoppingListBuilder.build(from: captures))
        case .open:
            if let id = card.targetID { return .open(id) }
            if let id = card.nodeID { return .focus(id) }
            return nil
        case .focus:
            guard let id = card.nodeID else { return nil }
            return .focus(id)
        }
    }
}

struct SavedShoppingList: Identifiable, Equatable, Codable {
    var id: String
    var title: String
    var lines: [String]
}

enum ShoppingListBuilder {
    static func build(from captures: [Capture]) -> SavedShoppingList {
        let recipes = captures.filter { !$0.isArchived && MemoryReading.present($0).understanding.shownContent == .recipe }
        var lines: [String] = []
        for capture in recipes {
            for raw in capture.text.split(whereSeparator: \.isNewline) {
                let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard line.count >= 2, !lines.contains(line) else { continue }
                if line.hasPrefix("מתכון") { continue }
                lines.append(line)
            }
        }
        return SavedShoppingList(id: "shopping", title: "רשימת קניות", lines: lines)
    }
}

enum ShoppingListStore {
    static let key = "screenmind.shoppingList.v1"
    static var defaults: UserDefaults = .standard

    static func save(_ list: SavedShoppingList) {
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: key)
        }
    }

    static func load() -> SavedShoppingList? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SavedShoppingList.self, from: data)
    }
}

enum InsightDismissal {
    static let key = "screenmind.hiddenInsights.v1"
    static var defaults: UserDefaults = .standard

    static func load() -> Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    static func save(_ ids: Set<String>) {
        defaults.set(ids.sorted(), forKey: key)
    }

    static func hide(_ id: String) {
        var ids = load()
        ids.insert(id)
        save(ids)
    }
}

/// App names, weekdays and generic words that a capital-letter regex would otherwise call products.
enum NeuralProduct {
    static let denied: Set<String> = [
        "instagram", "whatsapp", "facebook", "telegram", "tiktok", "snapchat", "twitter", "youtube",
        "netflix", "spotify", "settings", "screenshot", "monday", "tuesday", "wednesday", "thursday",
        "friday", "saturday", "sunday", "apple", "google", "iphone", "ipad", "ios", "android", "paypal",
        "safari", "chrome", "gmail", "messenger", "discord", "slack", "reddit", "pinterest", "linkedin",
        "signal", "imessage", "photos", "camera", "total", "pay"
    ]

    private static let pattern: NSRegularExpression? = {
        try? NSRegularExpression(pattern: #"[A-Z][A-Za-z0-9]{2,}(?:[ \-][A-Z0-9][A-Za-z0-9\-]{2,}){0,3}"#)
    }()

    static func mention(in text: String) -> String? {
        guard let pattern else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for match in pattern.matches(in: text, range: range) {
            guard let swift = Range(match.range, in: text) else { continue }
            let found = String(text[swift])
            if accept(found) { return found }
        }
        return nil
    }

    /// A product needs a model number (a digit) or a CamelCase name, and no denied word.
    static func accept(_ found: String) -> Bool {
        let trimmed = found.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 6 else { return false }
        let words = trimmed.split { $0 == " " || $0 == "-" }.map { String($0).lowercased() }
        if words.contains(where: { denied.contains($0) }) { return false }
        if trimmed.contains(where: \.isNumber), trimmed.contains(where: \.isLetter) { return true }
        let parts = trimmed.split(separator: " ")
        guard parts.count >= 2 else { return false }
        return parts.contains { part in
            part.dropFirst().contains { $0.isUppercase }
        }
    }
}

struct NeuralHitPoint: Equatable {
    var id: String
    var point: CGPoint
}

enum NeuralTap {
    enum Result: Equatable {
        case focus(String)
        case reset
        case ignore
    }

    /// A second tap resets the view. It never focuses the node underneath.
    static func resolve(points: [NeuralHitPoint], location: CGPoint, radius: CGFloat, tapCount: Int) -> Result {
        if tapCount >= 2 { return .reset }
        guard let nearest = points.min(by: { distance($0.point, location) < distance($1.point, location) }) else { return .ignore }
        return distance(nearest.point, location) <= radius ? .focus(nearest.id) : .ignore
    }

    private static func distance(_ point: CGPoint, _ location: CGPoint) -> CGFloat {
        hypot(point.x - location.x, point.y - location.y)
    }
}

enum V3Icon {
    static func topic(_ label: String) -> String {
        switch label {
        case "מתכונים": return "V3IconRecipes"
        case "קבלות": return "V3IconReceipt"
        case "קניות": return "V3IconShopping"
        case "לימודים": return "V3IconLearning"
        case "ציטוטים": return "V3IconSparkle"
        case "קישורים": return "V3IconTag"
        case "מסמכים": return "V3IconArticles"
        case "נסיעות": return "V3IconTravel"
        case "עבודה": return "V3IconWork"
        case "דירות": return "V3IconApartments"
        case "קוד": return "V3IconCode"
        case "שיחות": return "V3IconChats"
        case "כתבות": return "V3IconArticles"
        default: return "V3IconSparkle"
        }
    }

    static func color(_ label: String) -> Color {
        let tint = tint(label)
        return Color(red: tint.0, green: tint.1, blue: tint.2)
    }

    static func tint(_ label: String) -> (Double, Double, Double) {
        switch label {
        case "מתכונים": return (1, 0.48, 0.27)
        case "קבלות": return (0.78, 0.85, 1)
        case "קניות": return (1, 0.37, 0.78)
        case "דירות": return (0.31, 0.85, 1)
        case "קוד": return (0.78, 1, 0.23)
        case "שיחות": return (0.54, 0.42, 1)
        case "נסיעות": return (1, 0.62, 0.23)
        case "כתבות": return (0.47, 0.55, 1)
        default: return (0.54, 0.42, 1)
        }
    }
}

/// One drawing for the whole graph: two hemispheres seen from above, the biggest topics
/// near the middle of each lobe. Lines stay faint until a node is focused or searched,
/// then the connections light up and say why they exist.
struct NeuralMap: View {
    var model: NeuralModel
    var focusID: String?
    var query: String = ""
    var onFocus: (NeuralNode) -> Void
    var onReset: () -> Void = {}
    @State private var zoom: CGFloat = 1
    @State private var settledZoom: CGFloat = 1
    @State private var yaw: Double = 0
    @State private var dragYaw: Double = 0
    @State private var grown: CGFloat = MotionGate.quiet ? 1 : 0
    @State private var lastTapAt = Date.distantPast
    @State private var tapTask: Task<Void, Never>?

    var body: some View {
        // Reduce Motion and Low Power keep a still map, but taps, pinch and drag stay.
        // UI tests stay still and non-interactive so XCUITest can go idle.
        let animate = !MotionGate.quiet
        let interactive = !MotionGate.uiTest
        GeometryReader { proxy in
            let canvas = Group {
                if animate {
                    TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: false)) { timeline in
                        stage(size: proxy.size, phase: timeline.date.timeIntervalSinceReferenceDate, quiet: false)
                    }
                } else {
                    stage(size: proxy.size, phase: 0, quiet: true)
                }
            }
            if interactive {
                canvas
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 8).onChanged { value in
                        dragYaw = Double(value.translation.width) / 140
                    }.onEnded { value in
                        yaw += Double(value.translation.width) / 140
                        dragYaw = 0
                    })
                    .simultaneousGesture(MagnificationGesture()
                        .onChanged { value in zoom = min(1.6, max(0.8, settledZoom * value)) }
                        .onEnded { _ in settledZoom = zoom })
                    .simultaneousGesture(SpatialTapGesture().onEnded { value in
                        handleTap(at: value.location, size: proxy.size)
                    })
            } else {
                canvas
            }
        }
        .overlay {
            if model.nodes.isEmpty {
                Text("המוח מתמלא מצילומים.")
                    .font(.body)
                    .foregroundStyle(NativeTheme.secondary)
            } else if !needle.isEmpty && !model.nodes.contains(where: matches) {
                Text("אין התאמה במפה")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NativeTheme.secondary)
            }
        }
        .onAppear {
            guard animate, grown < 1 else { grown = 1; return }
            withAnimation(.easeOut(duration: 1.6)) { grown = 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.nodes.isEmpty ? "המוח מתמלא מצילומים." : "מפת המוח: " + model.nodes.map(\.title).joined(separator: ", "))
    }

    /// A second tap within a third of a second resets. The first tap waits, so it cannot open the sheet.
    private func handleTap(at location: CGPoint, size: CGSize) {
        let now = Date()
        if now.timeIntervalSince(lastTapAt) < 0.32 {
            lastTapAt = .distantPast
            tapTask?.cancel()
            resetView()
            return
        }
        lastTapAt = now
        tapTask?.cancel()
        tapTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            let still = MotionGate.quiet
            let placed = layout(size: size, phase: still ? 0 : Date().timeIntervalSinceReferenceDate, quiet: still)
            let points = placed.map { NeuralHitPoint(id: $0.node.id, point: $0.point) }
            switch NeuralTap.resolve(points: points, location: location, radius: 44, tapCount: 1) {
            case .focus(let id):
                if let node = model.nodes.first(where: { $0.id == id }) { onFocus(node) }
            case .reset:
                resetView()
            case .ignore:
                if focusID != nil { onReset() }
            }
        }
    }

    private func resetView() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
            yaw = 0
            dragYaw = 0
            zoom = 1
            settledZoom = 1
        }
        onReset()
    }

    // MARK: Drawing

    private func stage(size: CGSize, phase: TimeInterval, quiet: Bool) -> some View {
        let placed = layout(size: size, phase: phase, quiet: quiet)
        let byID = Dictionary(uniqueKeysWithValues: placed.map { ($0.node.id, $0) })
        let labels = visibleLabels(placed)
        let explained = explainedLinks(byID)
        return ZStack {
            Canvas { context, canvas in
                drawBrain(in: &context, size: canvas, quiet: quiet, phase: phase)
                for (index, link) in model.links.enumerated() {
                    guard let a = byID[link.from], let b = byID[link.to] else { continue }
                    let reveal = min(1, max(0, Double(grown) * 1.4 - 0.25 - Double(index) * 0.04))
                    guard reveal > 0.02 else { continue }
                    let control = bend(a.point, b.point, size: size)
                    var path = Path()
                    path.move(to: a.point)
                    path.addQuadCurve(to: quad(a.point, control, b.point, t: reveal), control: quad(a.point, control, b.point, t: reveal * 0.5))
                    let hot = edgeHot(link)
                    context.stroke(path,
                                   with: .color((hot ? a.node.tint : Color.white).opacity(hot ? 0.85 : 0.1)),
                                   style: StrokeStyle(lineWidth: hot ? 2.2 : 1, lineCap: .round))
                    if !quiet, hot, grown > 0.9 {
                        let t = (phase * 0.3 + Double(index) * 0.17).truncatingRemainder(dividingBy: 1)
                        let pulse = quad(a.point, control, b.point, t: t)
                        context.fill(Path(ellipseIn: CGRect(x: pulse.x - 3, y: pulse.y - 3, width: 6, height: 6)), with: .color(NativeTheme.lime))
                    }
                }
            }
            .allowsHitTesting(false)

            ForEach(Array(placed.enumerated()), id: \.element.node.id) { index, item in
                let hot = nodeHot(item.node)
                let appear = min(1, max(0, Double(grown) * 1.5 - Double(index) * 0.06))
                let side = (item.node.kind == .topic || item.node.kind == .today ? 50 : 38) * item.scale
                ZStack {
                    Circle()
                        .fill(item.node.tint.opacity(hot ? 0.34 : 0.08))
                        .overlay(Circle().strokeBorder(item.node.tint.opacity(hot ? 0.9 : 0.2), lineWidth: 1.2))
                    Image(item.node.icon).resizable().scaledToFit().padding(side * 0.17)
                }
                .frame(width: side, height: side)
                .scaleEffect(0.3 + 0.7 * appear)
                .opacity(appear * (hot ? 1 : 0.35))
                .position(item.point)
                .allowsHitTesting(false)
            }

            ForEach(placed.filter { labels[$0.node.id] != nil }, id: \.node.id) { item in
                let hot = nodeHot(item.node)
                Text(labelText(item.node))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .overlay(Capsule().strokeBorder(item.node.tint.opacity(0.5), lineWidth: 0.8))
                    .position(labels[item.node.id] ?? labelPoint(item))
                    .opacity(Double(grown) * (hot ? 1 : 0.45))
                    .allowsHitTesting(false)
            }

            ForEach(explained, id: \.link.id) { entry in
                Text(entry.link.reason)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(NativeTheme.canvas)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: 140)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(NativeTheme.lime, in: Capsule())
                    .position(entry.point)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// Two hemispheres with a few folds, so the map reads as a brain at a glance.
    private func drawBrain(in context: inout GraphicsContext, size: CGSize, quiet: Bool, phase: TimeInterval) {
        let breathe = quiet ? 1 : 1 + 0.012 * sin(phase * 0.9)
        for lobe in [-1.0, 1.0] {
            let rect = lobeRect(lobe, size: size, scale: breathe)
            let shell = Path(ellipseIn: rect)
            context.fill(shell, with: .radialGradient(
                Gradient(colors: [Color(red: 0.45, green: 0.35, blue: 0.95).opacity(0.22 * Double(grown)), Color(red: 0.2, green: 0.15, blue: 0.5).opacity(0.06)]),
                center: CGPoint(x: rect.midX, y: rect.midY), startRadius: 4, endRadius: rect.height * 0.6))
            context.stroke(shell, with: .color(Color(red: 0.75, green: 0.7, blue: 1).opacity(0.28 * Double(grown))), lineWidth: 1.2)
            for fold in 1...3 {
                var gyrus = Path()
                let y = rect.minY + rect.height * CGFloat(fold) / 4
                let inset = rect.width * 0.14
                gyrus.move(to: CGPoint(x: rect.minX + inset, y: y))
                let waves = 4
                let step = (rect.width - inset * 2) / CGFloat(waves)
                for wave in 0..<waves {
                    let start = rect.minX + inset + step * CGFloat(wave)
                    gyrus.addQuadCurve(to: CGPoint(x: start + step, y: y),
                                       control: CGPoint(x: start + step / 2, y: y + (wave.isMultiple(of: 2) ? -9 : 9)))
                }
                context.stroke(gyrus, with: .color(Color.white.opacity(0.06 * Double(grown))), lineWidth: 1)
            }
        }
    }

    private func lobeRect(_ lobe: Double, size: CGSize, scale: Double = 1) -> CGRect {
        let few = model.nodes.count < 4
        let width = size.width * (few ? 0.32 : 0.47) * CGFloat(zoom) * CGFloat(scale)
        let height = size.height * (few ? 0.62 : 0.86) * CGFloat(zoom) * CGFloat(scale)
        let gap = size.width * 0.012
        let centerX = size.width / 2 + CGFloat(lobe) * (width / 2 + gap)
        return CGRect(x: centerX - width / 2, y: size.height / 2 - height / 2, width: width, height: height)
    }

    // MARK: Layout

    private struct Placed {
        var node: NeuralNode
        var point: CGPoint
        var scale: CGFloat
    }

    /// Topics alternate between the hemispheres; inside each lobe a sunflower spiral puts
    /// the largest topic in the middle and the rest around it.
    private func layout(size: CGSize, phase: TimeInterval, quiet: Bool) -> [Placed] {
        var left: [NeuralNode] = []
        var right: [NeuralNode] = []
        for (index, node) in model.nodes.enumerated() {
            if index.isMultiple(of: 2) { right.append(node) } else { left.append(node) }
        }
        let maxCount = Double(model.nodes.map(\.count).max() ?? 1)
        var placed: [Placed] = []
        for (lobe, nodes) in [(1.0, right), (-1.0, left)] {
            let rect = lobeRect(lobe, size: size)
            for (slot, node) in nodes.enumerated() {
                let radius = nodes.count <= 1 ? 0 : sqrt(Double(slot) / Double(nodes.count - 1)) * 0.4
                let angle = Double(slot) * 2.39996 + (lobe > 0 ? 0.4 : 2.8)
                let drift = quiet ? 0 : sin(phase * 0.5 + Double(slot) * 1.3 + lobe) * 2.5
                let raw = CGPoint(
                    x: rect.midX + CGFloat(cos(angle) * radius) * rect.width * 0.9 + CGFloat(drift),
                    y: rect.midY + CGFloat(sin(angle) * radius) * rect.height * 0.72 + CGFloat(drift * 0.6)
                )
                let point = spin(raw, size: size, angle: yaw + dragYaw)
                let weight = 0.85 + 0.3 * (Double(node.count) / maxCount)
                placed.append(Placed(node: node, point: point, scale: CGFloat(weight) * min(1.15, zoom)))
            }
        }
        return separate(placed, in: size)
    }

    /// Push icons apart so neither the icons nor their labels sit on top of each other.
    private func separate(_ items: [Placed], in size: CGSize) -> [Placed] {
        var points = items.map(\.point)
        let minDist: CGFloat = 76
        let pad: CGFloat = 30
        for _ in 0..<10 {
            for i in points.indices {
                for j in points.indices where j > i {
                    let dx = points[j].x - points[i].x
                    let dy = points[j].y - points[i].y
                    let dist = max(1, hypot(dx, dy))
                    guard dist < minDist else { continue }
                    let push = (minDist - dist) / 2
                    points[i].x -= dx / dist * push
                    points[i].y -= dy / dist * push
                    points[j].x += dx / dist * push
                    points[j].y += dy / dist * push
                }
            }
            for i in points.indices {
                points[i].x = min(size.width - pad, max(pad, points[i].x))
                points[i].y = min(size.height - pad - 14, max(pad, points[i].y))
            }
        }
        return zip(items, points).map { Placed(node: $0.node, point: $1, scale: $0.scale) }
    }

    /// Long entity names (a product code, an address) are cut so a label stays the width of a word.
    private func labelText(_ node: NeuralNode) -> String {
        node.title.count > 16 ? String(node.title.prefix(15)) + "…" : node.title
    }

    private func labelPoint(_ item: Placed) -> CGPoint {
        let side = (item.node.kind == .topic || item.node.kind == .today ? 50 : 38) * item.scale
        return CGPoint(x: item.point.x, y: item.point.y + side / 2 + 10)
    }

    /// Every node gets a label unless it would collide with a more important one.
    private func visibleLabels(_ placed: [Placed]) -> [String: CGPoint] {
        let ranked = placed.sorted { lhs, rhs in
            let l = nodeHot(lhs.node), r = nodeHot(rhs.node)
            if l != r { return l }
            return lhs.node.count > rhs.node.count
        }
        var taken: [CGRect] = []
        var shown: [String: CGPoint] = [:]
        for item in ranked {
            let width = CGFloat(labelText(item.node).count) * 6.8 + 18
            let icons = placed.filter { $0.node.id != item.node.id }.map { other -> CGRect in
                let side: CGFloat = (other.node.kind == .topic || other.node.kind == .today ? 50 : 38) * other.scale
                return CGRect(x: other.point.x - side / 2, y: other.point.y - side / 2, width: side, height: side)
            }
            let side: CGFloat = (item.node.kind == .topic || item.node.kind == .today ? 50 : 38) * item.scale
            let below = labelPoint(item)
            let above = CGPoint(x: item.point.x, y: item.point.y - side / 2 - 10)
            let free = [below, above].first { point in
                let rect = CGRect(x: point.x - width / 2, y: point.y - 9, width: width, height: 18)
                return !taken.contains(where: { $0.intersects(rect) }) && !icons.contains(where: { $0.insetBy(dx: 6, dy: 6).intersects(rect) })
            }
            guard let spot = free ?? (focusID == item.node.id ? below : nil) else { continue }
            taken.append(CGRect(x: spot.x - width / 2, y: spot.y - 9, width: width, height: 18))
            shown[item.node.id] = spot
        }
        return shown
    }

    private struct Explained {
        var link: NeuralLink
        var point: CGPoint
    }

    /// With a node focused, the reasons for its connections sit on the lines themselves.
    private func explainedLinks(_ byID: [String: Placed]) -> [Explained] {
        guard let focusID else { return [] }
        var result: [Explained] = []
        var taken: [CGRect] = []
        for link in model.links where link.from == focusID || link.to == focusID {
            guard let a = byID[link.from], let b = byID[link.to] else { continue }
            let point = CGPoint(x: (a.point.x + b.point.x) / 2, y: (a.point.y + b.point.y) / 2 - 8)
            let rect = CGRect(x: point.x - 70, y: point.y - 10, width: 140, height: 20)
            guard !taken.contains(where: { $0.intersects(rect) }) else { continue }
            taken.append(rect)
            result.append(Explained(link: link, point: point))
            if result.count == 3 { break }
        }
        return result
    }

    // MARK: Highlight

    private var needle: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func matches(_ node: NeuralNode) -> Bool {
        !needle.isEmpty && node.title.localizedStandardContains(needle)
    }

    private func linked(_ a: String, _ b: String) -> Bool {
        model.links.contains { ($0.from == a && $0.to == b) || ($0.from == b && $0.to == a) }
    }

    /// Search lights the matches and everything one step away from them.
    private func nodeHot(_ node: NeuralNode) -> Bool {
        if !needle.isEmpty {
            let hits = model.nodes.filter(matches)
            if hits.isEmpty { return false }
            return hits.contains { $0.id == node.id || linked($0.id, node.id) }
        }
        guard let focusID else { return true }
        return node.id == focusID || linked(focusID, node.id)
    }

    /// At rest every line is faint. Focus or search lights only the relevant ones.
    private func edgeHot(_ link: NeuralLink) -> Bool {
        if !needle.isEmpty {
            let hits = Set(model.nodes.filter(matches).map(\.id))
            return hits.contains(link.from) || hits.contains(link.to)
        }
        guard let focusID else { return false }
        return link.from == focusID || link.to == focusID
    }

    // MARK: Geometry

    private func bend(_ a: CGPoint, _ b: CGPoint, size: CGSize) -> CGPoint {
        // Lines arc toward the centre line, like fibres crossing between hemispheres.
        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        return CGPoint(x: mid.x + (size.width / 2 - mid.x) * 0.35, y: mid.y - 14)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    private func spin(_ point: CGPoint, size: CGSize, angle: Double) -> CGPoint {
        guard abs(angle) > 0.001 else { return point }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let dx = point.x - center.x
        let dy = point.y - center.y
        let cosA = CGFloat(cos(angle))
        let sinA = CGFloat(sin(angle))
        return CGPoint(x: center.x + dx * cosA - dy * sinA, y: center.y + dx * sinA + dy * cosA)
    }

    private func quad(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, t: Double) -> CGPoint {
        let u = CGFloat(t)
        let p = 1 - u
        return CGPoint(
            x: p * p * a.x + 2 * p * u * b.x + u * u * c.x,
            y: p * p * a.y + 2 * p * u * b.y + u * u * c.y
        )
    }
}

struct NeuralFocusSheet: View {
    var node: NeuralNode
    var links: [NeuralLink] = []
    var onOpen: (Capture) -> Void
    @EnvironmentObject private var library: NativeLibrary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image(node.icon).resizable().scaledToFit().frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(node.title).font(.title3.weight(.heavy)).foregroundStyle(.white)
                            Text("\(node.count) צילומים קשורים").font(.subheadline).foregroundStyle(NativeTheme.secondary)
                        }
                    }
                    let reasons = links.filter { $0.from == node.id || $0.to == node.id }
                    if !reasons.isEmpty {
                        Text("למה זה מחובר")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(NativeTheme.lime)
                        ForEach(reasons) { link in
                            Text(link.reason)
                                .font(.subheadline)
                                .foregroundStyle(.white)
                        }
                    }
                    ForEach(node.captureIDs, id: \.self) { id in
                        if let capture = library.capture(id) {
                            Button { onOpen(capture) } label: {
                                HStack(spacing: 12) {
                                    Group {
                                        if let image = library.thumbnail(capture) {
                                            Image(uiImage: image).resizable().scaledToFill()
                                        } else {
                                            NativeTheme.surface
                                        }
                                    }
                                    .frame(width: 54, height: 54)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(capture.title).font(.body.weight(.semibold)).foregroundStyle(.white)
                                        Text(MemoryReading.present(capture).category ?? capture.title).font(.caption).foregroundStyle(NativeTheme.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(20)
            }
            .scrollContentBackground(.hidden)
            .background(NativeTheme.canvas.ignoresSafeArea())
            .navigationTitle(node.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
