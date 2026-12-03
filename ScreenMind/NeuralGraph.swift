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
    static func build(from captures: [Capture]) -> NeuralModel {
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
                    let title = short(fact.value)
                    add("product:\(title)", title: title, kind: .product, icon: "V3IconHeadphones", tint: (1, 0.37, 0.78), capture: capture.id)
                default:
                    break
                }
            }
            if card.understanding.shownContent == .shopping || card.understanding.shownContent == .product {
                let title = short(card.title)
                add("product:\(title)", title: title, kind: .product, icon: "V3IconHeadphones", tint: (1, 0.37, 0.78), capture: capture.id)
            }
            if let product = productMention(in: capture.text + "\n" + capture.title) {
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
        let titles = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0.title) })
        var links: [NeuralLink] = []
        var seen = Set<String>()
        for node in kept {
            for other in kept where other.id > node.id {
                let shared = Set(node.captureIDs).intersection(other.captureIDs)
                guard !shared.isEmpty else { continue }
                let key = node.id + "|" + other.id
                guard seen.insert(key).inserted else { continue }
                links.append(NeuralLink(id: key, from: node.id, to: other.id, reason: reason(node, other, shared: shared, titles: titles)))
            }
        }
        return NeuralModel(nodes: kept, links: Array(links.prefix(18)))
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

    /// A product written in the screenshot, such as Sony WH-1000XM5. Classification stays in the extractor.
    private static func productMention(in text: String) -> String? {
        let pattern = #"[A-Z][A-Za-z0-9]{2,}(?:[ \-][A-Z0-9][A-Za-z0-9\-]{2,}){0,3}"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range), let swift = Range(match.range, in: text) else { return nil }
        let found = String(text[swift])
        return found.count >= 6 ? found : nil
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
                title: chocolate.isEmpty ? "יש לך \(recipes.count) מתכונים" : "יש לך \(chocolate.count) מתכונים עם שוקולד",
                subtitle: "מתוך \(recipes.count) מתכונים ששמרת. אפשר לאחד אותם לרשימה.",
                primary: "צור רשימה",
                secondary: "אחר כך"
            ))
        }

        let priced = cards.filter { $0.1.understanding.facts.contains { $0.kind == .price } }
        if let sample = priced.first {
            let price = sample.1.understanding.facts.first { $0.kind == .price }
            rows.append(BrainInsightCard(
                id: "price",
                nodeID: price.flatMap { fact in model.nodes.first { $0.id == "price:\(fact.value)" }?.id } ?? model.nodes.first { $0.kind == .price }?.id,
                icon: "V3IconHeadphones",
                red: 0.84, green: 1, blue: 0.24,
                title: "נשמרו \(priced.count) מחירים",
                subtitle: "\(sample.1.title)" + (price.map { " · \($0.raw)" } ?? ""),
                primary: nil,
                secondary: nil
            ))
        }

        let homes = cards.filter { $0.1.understanding.shownContent == .listing }
        if !homes.isEmpty {
            rows.append(BrainInsightCard(
                id: "homes",
                nodeID: model.nodes.first { $0.id == "cat:דירות" }?.id,
                icon: "V3IconApartments",
                red: 0.31, green: 0.85, blue: 1,
                title: "\(homes.count) דירות שמורות",
                subtitle: homes.prefix(2).map(\.1.title).joined(separator: " · "),
                primary: nil,
                secondary: nil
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
                title: "\(receipts.count) קבלות מחכות",
                subtitle: price.map { "סכום שזוהה: \($0.raw)" } ?? "אפשר לחזור אליהן מהאוסף.",
                primary: "פתח",
                secondary: "אחר כך"
            ))
        }

        let open = TodayBoard.actions(active).count + TodayBoard.forgotten(active).count
        if open > 0 {
            rows.append(BrainInsightCard(
                id: "open",
                nodeID: model.nodes.first { $0.id == "today" }?.id,
                icon: "V3IconBell",
                red: 1, green: 0.37, blue: 0.78,
                title: "\(open) דברים שעוד לא טיפלת בהם",
                subtitle: "תזכורות ופריטים שלא נפתחו לאחרונה.",
                primary: nil,
                secondary: nil
            ))
        }
        return Array(rows.prefix(4))
    }

    private static func short(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 28 else { return trimmed }
        return String(trimmed.prefix(28))
    }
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
    var tint: Color { Color(red: red, green: green, blue: blue) }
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

/// One drawing for the whole graph. Nodes are projected from a slow 3D drift, not a scene per card.
struct NeuralMap: View {
    var model: NeuralModel
    var focusID: String?
    var query: String = ""
    var onFocus: (NeuralNode) -> Void
    var onReset: () -> Void = {}
    @State private var yaw: Double = 0.15
    @State private var pitch: Double = 0.2
    @State private var zoom: CGFloat = 1
    @State private var drag: CGSize = .zero
    @State private var grown: CGFloat = MotionGate.quiet ? 1 : 0

    var body: some View {
        let quiet = MotionGate.quiet
        ZStack {
            RadialGradient(colors: [Color(red: 0.16, green: 0.12, blue: 0.42).opacity(0.55), .clear], center: .center, startRadius: 10, endRadius: 220)
                .allowsHitTesting(false)
            GeometryReader { proxy in
                if quiet {
                    stage(size: proxy.size, phase: 0, quiet: true)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
                        stage(size: proxy.size, phase: timeline.date.timeIntervalSinceReferenceDate, quiet: false)
                    }
                    .gesture(DragGesture(minimumDistance: 8).onChanged { value in
                        drag = value.translation
                    }.onEnded { value in
                        yaw += Double(value.translation.width) / 140
                        pitch = min(1.1, max(-1.1, pitch + Double(value.translation.height) / 180))
                        drag = .zero
                    })
                    .simultaneousGesture(MagnificationGesture().onChanged { value in
                        zoom = min(1.8, max(0.7, value))
                    })
                    .simultaneousGesture(SpatialTapGesture().onEnded { value in
                        let placed = layout(size: proxy.size, yaw: yaw, pitch: pitch, phase: 0, quiet: false)
                        if let hit = placed.min(by: { hypot($0.point.x - value.location.x, $0.point.y - value.location.y) < hypot($1.point.x - value.location.x, $1.point.y - value.location.y) }),
                           hypot(hit.point.x - value.location.x, hit.point.y - value.location.y) < 52 {
                            onFocus(hit.node)
                        }
                    })
                    .simultaneousGesture(TapGesture(count: 2).onEnded {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
                            yaw = 0.15
                            pitch = 0.2
                            zoom = 1
                        }
                        onReset()
                    })
                }
            }
            if model.nodes.isEmpty {
                Text("המוח מתמלא מצילומים.")
                    .font(.body)
                    .foregroundStyle(NativeTheme.secondary)
            }
        }
        .onAppear {
            guard !quiet, grown < 1 else { grown = 1; return }
            withAnimation(.easeOut(duration: 1.35)) { grown = 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.nodes.isEmpty ? "המוח מתמלא מצילומים." : model.nodes.map(\.title).joined(separator: ", "))
    }

    private func stage(size: CGSize, phase: TimeInterval, quiet: Bool) -> some View {
        let yawNow = yaw + Double(drag.width) / 140 + (quiet ? 0 : phase * 0.08)
        let pitchNow = pitch + Double(drag.height) / 180
        let placed = layout(size: size, yaw: yawNow, pitch: pitchNow, phase: phase, quiet: quiet)
        let byID = Dictionary(uniqueKeysWithValues: placed.map { ($0.node.id, $0) })
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return ZStack {
            Canvas { context, _ in
                for (index, link) in model.links.enumerated() {
                    guard let a = byID[link.from], let b = byID[link.to] else { continue }
                    let reveal = min(1, max(0, Double(grown) * 1.35 - Double(index) * 0.05))
                    guard reveal > 0.02 else { continue }
                    let mid = CGPoint(x: (a.point.x + b.point.x) / 2, y: min(a.point.y, b.point.y) - 18)
                    let end = quad(a.point, mid, b.point, t: reveal)
                    var path = Path()
                    path.move(to: a.point)
                    path.addQuadCurve(to: end, control: quad(a.point, mid, b.point, t: reveal * 0.5))
                    let hot = edgeHot(link)
                    context.stroke(path, with: .color((hot ? a.node.tint : Color.white).opacity(hot ? 0.9 : 0.16)), lineWidth: hot ? 2 : 1)
                    if !quiet, hot, grown > 0.85 {
                        let t = (phase * 0.32 + Double(index) * 0.17).truncatingRemainder(dividingBy: 1)
                        let pulse = quad(a.point, mid, b.point, t: t * reveal)
                        let rect = CGRect(x: pulse.x - 3.5, y: pulse.y - 3.5, width: 7, height: 7)
                        context.fill(Path(ellipseIn: rect), with: .color(NativeTheme.lime))
                    }
                }
            }
            .allowsHitTesting(false)
            ForEach(placed.sorted { $0.depth < $1.depth }, id: \.node.id) { item in
                let hot = nodeHot(item.node)
                let side = (item.node.kind == .topic ? 52 : 40) * item.scale
                VStack(spacing: 2) {
                    ZStack {
                        Circle().fill(item.node.tint.opacity(hot ? 0.45 : 0.1)).frame(width: side + 10, height: side + 10)
                        Image(item.node.icon).resizable().scaledToFit().frame(width: side * 0.72, height: side * 0.72)
                    }
                    .frame(width: side, height: side)
                    Text(item.node.title)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: 78)
                        .foregroundStyle(.white)
                        .opacity(labelShown(item.node, hot: hot) ? 1 : 0)
                }
                .position(item.point)
                .opacity(hot ? 1 : (searching ? 0.18 : 0.38))
                .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func labelShown(_ node: NeuralNode, hot: Bool) -> Bool {
        guard hot else { return false }
        if node.kind == .topic || node.kind == .product || node.kind == .today { return zoom >= 0.85 }
        return focusID == node.id || zoom > 1.2
    }

    private func nodeHot(_ node: NeuralNode) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty {
            return node.title.localizedStandardContains(needle)
        }
        guard let focusID else { return true }
        if node.id == focusID { return true }
        return model.links.contains { ($0.from == focusID && $0.to == node.id) || ($0.to == focusID && $0.from == node.id) }
    }

    private func edgeHot(_ link: NeuralLink) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty {
            guard let a = model.nodes.first(where: { $0.id == link.from }),
                  let b = model.nodes.first(where: { $0.id == link.to }) else { return false }
            return nodeHot(a) && nodeHot(b)
        }
        return focused(link.from) && focused(link.to)
    }

    private func focused(_ id: String) -> Bool {
        guard let focusID else { return true }
        if id == focusID { return true }
        return model.links.contains { ($0.from == focusID && $0.to == id) || ($0.to == focusID && $0.from == id) }
    }

    private struct Placed {
        var node: NeuralNode
        var point: CGPoint
        var depth: Double
        var scale: CGFloat
    }

    private func layout(size: CGSize, yaw: Double, pitch: Double, phase: TimeInterval, quiet: Bool) -> [Placed] {
        let count = max(model.nodes.count, 1)
        let focus = model.nodes.first { $0.id == focusID }
        let raw = model.nodes.enumerated().map { index, node in
            let lobe: Double = index.isMultiple(of: 2) ? -1 : 1
            let along = Double(index / 2) / Double(max(1, (count + 1) / 2))
            let cortex = -1.05 + along * 2.15
            var x = lobe * (0.42 + 0.22 * sin(cortex))
            var y = cos(cortex) * 0.62
            var z = sin(cortex * 1.4 + lobe) * 0.45
            if let focus, node.id != focus.id, !focused(node.id) {
                x *= 1.2; y *= 1.15; z *= 1.1
            } else if focus != nil, node.id != focusID {
                x *= 0.78; y *= 0.78
            }
            let drift = quiet ? 0 : sin(phase * 0.35 + Double(index)) * 0.04
            let cy = cos(yaw); let sy = sin(yaw)
            let cp = cos(pitch); let sp = sin(pitch)
            let x1 = x * cy - z * sy
            let z1 = x * sy + z * cy
            let y1 = (y + drift) * cp - z1 * sp
            let z2 = (y + drift) * sp + z1 * cp
            let depth = 2.4 + z2
            let perspective = CGFloat(1.35 / depth)
            let spread = min(size.width, size.height) * 0.62 * CGFloat(zoom)
            let point = CGPoint(
                x: size.width / 2 + CGFloat(x1) * spread * perspective,
                y: size.height / 2 + CGFloat(y1) * spread * perspective
            )
            let scale = max(0.72, min(1.25, perspective * CGFloat(zoom)))
            return Placed(node: node, point: point, depth: z2, scale: scale)
        }
        return separate(raw, in: size)
    }

    /// Push icons apart so the captions do not sit on top of each other.
    private func separate(_ items: [Placed], in size: CGSize) -> [Placed] {
        var points = items.map(\.point)
        let minDist: CGFloat = 76
        let pad: CGFloat = 36
        for _ in 0..<8 {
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
                points[i].x = min(size.width - pad, max(pad, points[i].x))
                points[i].y = min(size.height - pad, max(pad, points[i].y))
            }
        }
        return zip(items, points).map { item, point in
            Placed(node: item.node, point: point, depth: item.depth, scale: item.scale)
        }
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
