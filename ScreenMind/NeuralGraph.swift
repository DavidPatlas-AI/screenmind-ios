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
            if !card.understanding.openActions.isEmpty {
                add("today", title: "היום", kind: .today, icon: "V3IconToday", tint: (0.84, 1, 0.24), capture: capture.id)
            }
        }

        let ranked = buckets.values.map(\.0).sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.title < rhs.title
        }
        let kept = Array(ranked.prefix(14))
        let ids = Set(kept.map(\.id))
        var links: [NeuralLink] = []
        var seen = Set<String>()
        for node in kept {
            for other in kept where other.id > node.id {
                let shared = Set(node.captureIDs).intersection(other.captureIDs)
                guard !shared.isEmpty, ids.contains(node.id), ids.contains(other.id) else { continue }
                let key = node.id + "|" + other.id
                if seen.insert(key).inserted {
                    links.append(NeuralLink(id: key, from: node.id, to: other.id))
                }
            }
        }
        return NeuralModel(nodes: kept, links: Array(links.prefix(22)))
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
    var onFocus: (NeuralNode) -> Void
    @State private var yaw: Double = 0.4
    @State private var pitch: Double = 0.25
    @State private var zoom: CGFloat = 1
    @State private var drag: CGSize = .zero

    var body: some View {
        let quiet = MotionGate.quiet
        ZStack {
            RadialGradient(colors: [Color(red: 0.16, green: 0.12, blue: 0.42).opacity(0.55), .clear], center: .center, startRadius: 10, endRadius: 220)
                .allowsHitTesting(false)
            GeometryReader { proxy in
                let phaseView = quiet
                    ? AnyView(stage(size: proxy.size, phase: 0, quiet: true))
                    : AnyView(TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
                        stage(size: proxy.size, phase: timeline.date.timeIntervalSinceReferenceDate, quiet: false)
                    })
                phaseView
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        drag = value.translation
                    }.onEnded { value in
                        let moved = hypot(value.translation.width, value.translation.height)
                        if moved < 10 {
                            let placed = layout(size: proxy.size, yaw: yaw, pitch: pitch, phase: 0, quiet: true)
                            if let hit = placed.min(by: { hypot($0.point.x - value.startLocation.x, $0.point.y - value.startLocation.y) < hypot($1.point.x - value.startLocation.x, $1.point.y - value.startLocation.y) }),
                               hypot(hit.point.x - value.startLocation.x, hit.point.y - value.startLocation.y) < 48 {
                                onFocus(hit.node)
                            }
                        } else {
                            yaw += Double(value.translation.width) / 140
                            pitch = min(1.1, max(-1.1, pitch + Double(value.translation.height) / 180))
                        }
                        drag = .zero
                    })
                    .simultaneousGesture(MagnificationGesture().onChanged { value in
                        zoom = min(1.8, max(0.7, value))
                    })
            }
            if model.nodes.isEmpty {
                Text("המוח מתמלא מצילומים.")
                    .font(.body)
                    .foregroundStyle(NativeTheme.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.nodes.isEmpty ? "המוח מתמלא מצילומים." : model.nodes.map(\.title).joined(separator: ", "))
    }

    private func stage(size: CGSize, phase: TimeInterval, quiet: Bool) -> some View {
        let yawNow = yaw + Double(drag.width) / 140 + (quiet ? 0 : phase * 0.08)
        let pitchNow = pitch + Double(drag.height) / 180
        let placed = layout(size: size, yaw: yawNow, pitch: pitchNow, phase: phase, quiet: quiet)
        let byID = Dictionary(uniqueKeysWithValues: placed.map { ($0.node.id, $0) })
        return ZStack {
            Canvas { context, _ in
                for link in model.links {
                    guard let a = byID[link.from], let b = byID[link.to] else { continue }
                    var path = Path()
                    path.move(to: a.point)
                    let mid = CGPoint(x: (a.point.x + b.point.x) / 2, y: (a.point.y + b.point.y) / 2 - 26)
                    path.addQuadCurve(to: b.point, control: mid)
                    let hot = focused(link.from) && focused(link.to)
                    context.stroke(path, with: .color((hot ? a.node.tint : Color.white).opacity(hot ? 0.85 : 0.14)), lineWidth: hot ? 1.8 : 1)
                    if !quiet, hot {
                        let t = (phase * 0.35).truncatingRemainder(dividingBy: 1)
                        let pulse = quad(a.point, mid, b.point, t: t)
                        let rect = CGRect(x: pulse.x - 3.5, y: pulse.y - 3.5, width: 7, height: 7)
                        context.fill(Path(ellipseIn: rect), with: .color(NativeTheme.lime))
                    }
                }
            }
            .allowsHitTesting(false)
            ForEach(placed.sorted { $0.depth < $1.depth }, id: \.node.id) { item in
                let hot = focusID == nil || focused(item.node.id)
                let side = (item.node.kind == .topic ? 58 : 44) * item.scale * (0.75 + 0.25 * CGFloat(min(item.node.count, 6)) / 6)
                ZStack {
                    Circle().fill(item.node.tint.opacity(hot ? 0.38 : 0.08)).frame(width: side + 16, height: side + 16).blur(radius: hot ? 8 : 2)
                    RoundedRectangle(cornerRadius: side * 0.28, style: .continuous)
                        .fill(Color.white.opacity(hot ? 0.12 : 0.04))
                        .overlay(RoundedRectangle(cornerRadius: side * 0.28, style: .continuous).strokeBorder(item.node.tint.opacity(hot ? 0.7 : 0.15), lineWidth: 1))
                    Image(item.node.icon).resizable().scaledToFit().padding(side * 0.16)
                    Text("\(item.node.count)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(NativeTheme.lime)
                        .padding(.horizontal, 5)
                        .background(Capsule().fill(Color.black.opacity(0.45)))
                        .offset(y: side * 0.42)
                }
                .frame(width: side, height: side)
                .position(item.point)
                .opacity(hot ? 1 : 0.28)
                .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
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
        return model.nodes.enumerated().map { index, node in
            let turns = Double(index) / Double(count)
            let angle = turns * .pi * 2
            let radius = 0.55 + 0.35 * (1 - Double(min(node.count, 8)) / 8)
            var x = cos(angle) * radius
            var y = sin(angle * 2) * 0.42
            var z = sin(angle) * 0.7
            if let focus, node.id != focus.id, !focused(node.id) {
                x *= 1.25; y *= 1.25; z *= 1.15
            } else if focus != nil, node.id != focusID {
                x *= 0.72; y *= 0.72
            }
            let drift = quiet ? 0 : sin(phase * 0.35 + Double(index)) * 0.04
            let cy = cos(yaw); let sy = sin(yaw)
            let cp = cos(pitch); let sp = sin(pitch)
            let x1 = x * cy - z * sy
            let z1 = x * sy + z * cy
            let y1 = (y + drift) * cp - z1 * sp
            let z2 = (y + drift) * sp + z1 * cp
            let depth = 2.6 + z2
            let scale = CGFloat(zoom) * CGFloat(1.15 / depth)
            let point = CGPoint(
                x: size.width / 2 + CGFloat(x1) * min(size.width, size.height) * 0.42 * scale,
                y: size.height / 2 + CGFloat(y1) * min(size.width, size.height) * 0.42 * scale
            )
            return Placed(node: node, point: point, depth: z2, scale: max(0.55, min(1.35, scale)))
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
