import SwiftUI

struct MemoryGallery: View {
    @EnvironmentObject private var library: NativeLibrary
    @Binding var filter: String?
    @Binding var keyword: String?
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var showCleanupOptions = false
    @State private var openedID: String?
    @State private var opens = 0
    @State private var pageWidth: CGFloat = 390
    @State private var favoritesOnly = false
    var hero: Namespace.ID
    let onSearch: () -> Void
    let onAsk: (String) -> Void
    let onScan: () -> Void
    let onScanAll: () -> Void

    private var visible: [Capture] {
        library.active.filter { capture in
            if favoritesOnly, !capture.isFavorite { return false }
            if let filter, !MemoryReading.collectionKeys(capture).contains(filter) { return false }
            if let keyword, !keyword.isEmpty {
                let card = MemoryReading.present(capture)
                let hay = card.title + "\n" + card.summary + "\n" + capture.text + "\n" + capture.title
                if !hay.contains(keyword) { return false }
            }
            return true
        }
        .sorted { lhs, rhs in
            if lhs.sourceDate != rhs.sourceDate { return lhs.sourceDate > rhs.sourceDate }
            return lhs.id < rhs.id
        }
    }

    private struct Chip: Identifiable {
        var name: String
        var count: Int
        var id: String { name }
    }

    private var chips: [Chip] {
        var counts: [String: Int] = [:]
        for capture in library.active {
            for key in MemoryReading.collectionKeys(capture) { counts[key, default: 0] += 1 }
        }
        return counts.map { Chip(name: $0.key, count: $0.value) }.sorted { lhs, rhs in
            lhs.count == rhs.count ? lhs.name < rhs.name : lhs.count > rhs.count
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if library.captures.isEmpty && library.albumScan.status != .running {
                    empty
                        .padding(.horizontal, 20)
                } else {
                    gemHome
                }
                if continueScan { continueButton.padding(.horizontal, 20) }
                if library.spaceOffer != nil {
                    DisclosureGroup("פינוי תמונות (רשות)", isExpanded: $showCleanupOptions) {
                        Text("לפני מחיקת צילום חשוב, שמור עותק מלא מחוץ לאפליקציה. סריקת אלבום שומרת תמונה מוקטנת.")
                            .font(.caption).foregroundStyle(NativeTheme.secondary)
                        SpaceOfferBar()
                    }
                    .padding(16)
                    .padding(.horizontal, 20)
                    .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 124)
            .frame(width: max(pageWidth, 1), alignment: .leading)
            .clipped()
        }
        .scrollContentBackground(.hidden)
        .background(AuroraField().ignoresSafeArea())
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: PageWidthKey.self, value: proxy.size.width)
            }
        }
        .onPreferenceChange(PageWidthKey.self) { if $0 > 1 { pageWidth = $0 } }
        .accessibilityIdentifier("home.gallery")
        .navigationDestination(item: $openedID) { id in
            CaptureDetail(id: id, hero: id == visible.first?.id ? hero : nil, onAsk: { question in
                openedID = nil
                onAsk(question)
            })
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: opens)
    }

    private func openCapture(_ id: String) {
        opens += 1
        withAnimation(reduce ? nil : .spring(response: 0.46, dampingFraction: 0.86)) { openedID = id }
    }

    private var gemHome: some View {
        let shots = library.active.count
        let step = 8
        let level = max(1, (shots + step - 1) / step)
        let remain = shots % step == 0 ? step : step - shots % step
        let today = TodayBoard.actions(library.captures).count + TodayBoard.forgotten(library.captures).count
        let scanning = library.albumScan.status == .running && library.albumScan.total > 0
        let growth = scanning ? max(0.55, library.albumScan.fraction) : 1
        let caption = scanning
            ? "הפנינה מתמלאת · \(library.albumScan.done) מתוך \(library.albumScan.total)"
            : "הפנינה שלך גדלה · רמה \(level) · עוד \(remain) צילומים לרמה הבאה"
        return VStack(spacing: 8) {
            Text("Rembloom")
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
            ZStack {
                Image("V3ShardRock1").resizable().scaledToFit().frame(width: 64).offset(x: -140, y: 10).opacity(0.9)
                Image("V3ShardCrystal1").resizable().scaledToFit().frame(width: 32).offset(x: 130, y: -24)
                Image("V3ShardRock3").resizable().scaledToFit().frame(width: 48).offset(x: 146, y: 28).opacity(0.75)
                Image("V3GemPedestal")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 132)
                    .scaleEffect(growth, anchor: .bottom)
                    .shadow(color: Color(red: 0.24, green: 0.47, blue: 1).opacity(0.45), radius: 18, y: 8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 148)
            .accessibilityHidden(true)
            Text(caption)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color(red: 0.86, green: 0.93, blue: 1))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 16)
                .accessibilityLabel(caption)
                .accessibilityIdentifier("import.gem")
            HStack(spacing: 0) {
                gemStat("צילומים", shots, Color(red: 0.56, green: 0.82, blue: 1))
                gemStat("לטיפול היום", today, NativeTheme.lime)
                gemStat("נושאים", chips.count, Color(red: 0.72, green: 0.61, blue: 1))
            }
            .padding(.horizontal, 8)
            timelineEntry
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
            VStack(alignment: .leading, spacing: 12) {
                Text("נוסף לאחרונה")
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                search.padding(.horizontal, 16)
                if !chips.isEmpty { chipRow }
                if let insight = MemoryInsights.make(from: library.captures) {
                    insightLine(insight).padding(.horizontal, 16)
                }
                if visible.isEmpty {
                    ContentUnavailableView("אין צילומים בנושא הזה.", systemImage: "photo")
                        .padding(.horizontal, 16)
                } else {
                    masonry
                }
            }
            .padding(.bottom, 8)
            .background(alignment: .top) {
                UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 30, style: .continuous)
                    .fill(Color(red: 0.04, green: 0.06, blue: 0.12).opacity(0.94))
                UnevenRoundedRectangle(topLeadingRadius: 30, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 30, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            }
        }
    }

    private func gemStat(_ title: String, _ value: Int, _ tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(Color(red: 0.78, green: 0.86, blue: 1).opacity(0.6))
            Text("\(value)")
                .font(.system(size: 26, weight: .heavy, design: .rounded))
                .foregroundStyle(tint)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            ScreenTitle(text: "הזיכרון")
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                CountLine(value: library.active.count, suffix: "צילומים")
                    .font(.subheadline)
                    .foregroundStyle(NativeTheme.secondary)
                Spacer(minLength: 8)
                if library.active.count > 1 { timelineEntry }
            }
        }
    }

    private var search: some View {
        Button(action: onSearch) {
            HStack(spacing: 8) {
                BloomGlyph(name: "IconSearch", side: 22)
                Text("חפש לפי מה שזכור לך…")
                    .foregroundStyle(NativeTheme.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        }
        .buttonStyle(DepthPressStyle())
        .accessibilityIdentifier("home.memoryChat")
        .accessibilityLabel("חפש או שאל את הזיכרון")
    }

    private var timelineEntry: some View {
        NavigationLink {
            DepthTimelineView(onAsk: onAsk)
        } label: {
            HStack(spacing: 4) {
                Text("לפי חודשים")
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NativeTheme.accent)
        }
        .accessibilityLabel("לפי חודשים")
        .accessibilityIdentifier("home.timeline")
    }

    /// Two columns of small thumbs. The giant poster covered the fold and its left edge ran off the screen.
    private var masonry: some View {
        let columns = split(visible)
        return HStack(alignment: .top, spacing: 10) {
            column(columns.0, start: 0)
            column(columns.1, start: 1)
                .padding(.top, 18)
        }
        .padding(.horizontal, 16)
    }

    private func split(_ items: [Capture]) -> ([Capture], [Capture]) {
        var leading: [Capture] = []
        var trailing: [Capture] = []
        for (index, item) in items.enumerated() {
            if index.isMultiple(of: 2) { leading.append(item) } else { trailing.append(item) }
        }
        return (leading, trailing)
    }

    private func column(_ items: [Capture], start: Int) -> some View {
        VStack(spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.element.id) { offset, capture in
                let index = offset * 2 + start
                MemoryTile(capture: capture, photoHeight: index % 3 == 0 ? 168 : 122, hero: index == 0 ? hero : nil) {
                    openCapture(capture.id)
                }
                .riseIn(index: index)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("הכל", count: library.active.count, glyph: nil, selected: filter == nil && !favoritesOnly) {
                    filter = nil
                    keyword = nil
                    favoritesOnly = false
                }
                if library.active.contains(where: \.isFavorite) {
                    chip("מועדפים", count: library.active.filter(\.isFavorite).count, glyph: nil, selected: favoritesOnly) {
                        favoritesOnly.toggle()
                        if favoritesOnly { filter = nil; keyword = nil }
                    }
                }
                ForEach(chips) { item in
                    chip(item.name, count: item.count, glyph: item.name, selected: filter == item.name) {
                        filter = item.name
                        keyword = nil
                    }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
    }

    private func chip(_ title: String, count: Int, glyph: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let glyph {
                    BloomCategoryMark(label: glyph, side: 16)
                }
                Text(title)
                Text("\(count)")
                    .font(.caption.weight(.bold))
                    .opacity(selected ? 0.9 : 0.7)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(selected ? Color(red: 0.04, green: 0.07, blue: 0) : NativeTheme.ink)
            .background {
                if selected {
                    Capsule().fill(NativeTheme.lime)
                } else {
                    Capsule().fill(Color.white.opacity(0.08))
                }
            }
            .overlay(Capsule().strokeBorder(selected ? Color.clear : Color.white.opacity(0.14), lineWidth: 1))
            .shadow(color: selected ? NativeTheme.lime.opacity(0.45) : .clear, radius: 10, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func insightLine(_ insight: MemoryInsight) -> some View {
        Button {
            filter = insight.category
            keyword = insight.keyword
        } label: {
            InsightLine(message: insight.message)
                .font(.subheadline)
                .foregroundStyle(NativeTheme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(insight.message)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            BloomEmpty(symbol: "photo")
            Text("מתחילים בכמה צילומים.")
                .font(.body)
                .foregroundStyle(NativeTheme.ink)
            if library.albumScan.status == .idle || library.albumScan.status == .finished {
                Button(action: onScanAll) {
                    Text("סרוק את כל צילומי המסך")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(AuroraProminentButtonStyle())
                Button(action: onScan) {
                    Text("סרוק צילומי מסך")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var continueScan: Bool {
        switch library.albumScan.status {
        case .paused, .interrupted, .cancelled: return true
        default: return false
        }
    }

    private var continueButton: some View {
        Button(action: onScanAll) {
            Label("המשך סריקה", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(AuroraProminentButtonStyle())
    }
}

struct MemoryPoster: View {
    @EnvironmentObject private var library: NativeLibrary
    let capture: Capture
    var hero: Namespace.ID? = nil
    let action: () -> Void
    private var card: MemoryCard { MemoryReading.present(capture) }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                MemoryPhoto(capture: capture, height: 280, tilt: true)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(alignment: .bottomLeading) { categoryBadge(card.category) }
                    .modifier(HeroMatch(namespace: hero, id: capture.id))
                Text(card.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NativeTheme.ink)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(DepthPressStyle())
        .accessibilityLabel(card.title)
    }
}

struct MemoryTile: View {
    @EnvironmentObject private var library: NativeLibrary
    let capture: Capture
    var photoHeight: CGFloat = 148
    var hero: Namespace.ID? = nil
    let action: () -> Void
    private var card: MemoryCard { MemoryReading.present(capture) }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                MemoryPhoto(capture: capture, height: photoHeight, tilt: true)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(alignment: .bottomLeading) { categoryBadge(card.category) }
                    .overlay(alignment: .topTrailing) {
                        if capture.isFavorite {
                            Image(systemName: "star.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(NativeTheme.lime)
                                .padding(8)
                                .accessibilityHidden(true)
                        }
                    }
                    .modifier(HeroMatch(namespace: hero, id: capture.id))
                Text(card.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NativeTheme.ink)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(DepthPressStyle())
        .accessibilityLabel(card.title)
        .accessibilityValue(capture.isFavorite ? "מועדף" : "")
    }
}

private func categoryBadge(_ label: String?) -> some View {
    let name = label ?? ""
    return HStack(spacing: 4) {
        if let asset = BloomIcon.asset(forCategory: name) {
            Image(asset).resizable().renderingMode(.original).scaledToFit().frame(width: 14, height: 14)
        }
        if !name.isEmpty {
            Text(name).font(.caption2.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
        }
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .background(.ultraThinMaterial, in: Capsule())
    .padding(8)
    .opacity(name.isEmpty ? 0 : 1)
}

struct MemoryPhoto: View {
    @EnvironmentObject private var library: NativeLibrary
    let capture: Capture
    var height: CGFloat
    var tilt: Bool = false
    var body: some View {
        Group {
            if let image = library.thumbnail(capture) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(NativeTheme.canvas)
                    .overlay { Image(systemName: "photo").font(.title2).foregroundStyle(NativeTheme.accent) }
            }
        }
        .frame(maxWidth: .infinity).frame(height: height).clipped()
        .overlay(alignment: .bottom) {
            if tilt {
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                    .frame(height: height * 0.42)
                    .allowsHitTesting(false)
            }
        }
        .modifier(OptionalTilt(enabled: tilt))
    }
}

private struct OptionalTilt: ViewModifier {
    var enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.modifier(ParallaxTilt()) } else { content }
    }
}

struct AskMemoryView: View {
    @EnvironmentObject private var library: NativeLibrary
    @Environment(\.layoutDirection) private var layoutDirection
    let open: (Capture) -> Void
    var draft: String
    var nonce: Int
    var onOpenTopic: (String) -> Void
    @State private var question = ""
    @State private var turns: [AskTurn] = []
    @State private var note = ""
    @State private var consumedNonce = 0
    @State private var showMap = true
    @State private var focus: NeuralNode?
    @State private var hiddenInsights: Set<String> = InsightDismissal.load()
    @State private var mapQuery = ""
    @State private var queryTask: Task<Void, Never>?
    @State private var shoppingList: SavedShoppingList?

    private struct AskTurn: Identifiable {
        let id = UUID()
        let question: String
        var answer: MemoryAnswer
        var smart: SmartSearchResult?
        var searching: Bool
        var usedCloud = false
    }

    var body: some View {
        let model = NeuralGraph.build(from: library.captures)
        let cards = NeuralGraph.insights(from: library.captures, model: model).filter { !hiddenInsights.contains($0.id) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        ScreenTitle(text: "המוח")
                        Text("תובנות עוד לפני ששאלת")
                            .font(.subheadline)
                            .foregroundStyle(NativeTheme.secondary)
                    }
                    Spacer(minLength: 8)
                    Image("V3Gem")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 58, height: 58)
                        .shadow(color: Color(red: 0.35, green: 0.7, blue: 1).opacity(0.55), radius: 12)
                        .accessibilityHidden(true)
                }
                if !library.active.isEmpty {
                    HStack(spacing: 8) {
                        brainMode("מפה", on: showMap) { showMap = true }
                        brainMode("תובנות", on: !showMap) { showMap = false }
                    }
                    if !MemoryAsk.suggestions(for: library.captures).isEmpty {
                        GeometryReader { geo in
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(MemoryAsk.suggestions(for: library.captures), id: \.self) { suggestion in
                                        Button { ask(suggestion) } label: {
                                            Text(suggestion).font(.subheadline).lineLimit(1)
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(NativeTheme.lime)
                                    }
                                }
                                .padding(.horizontal, 2)
                            }
                            .frame(width: geo.size.width, alignment: .leading)
                        }
                        .frame(height: 44)
                    }
                    if showMap {
                        NeuralMap(model: model, focusID: focus?.id, query: mapQuery, onFocus: { node in
                            focus = node
                        }, onReset: { focus = nil })
                        .frame(height: 380)
                    }
                }
                if library.active.isEmpty {
                    // The header already shows the gem; a second logo here competed with it.
                    Text("המוח מתמלא מצילומים.")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(NativeTheme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 24)
                    Text("סרוק צילומי מסך בלשונית הזיכרון, וכל נושא יצמח כאן כצומת במפה. הכול נשאר במכשיר.")
                        .font(.subheadline)
                        .foregroundStyle(NativeTheme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    if !showMap {
                        insightFeed(cards)
                    }
                    ForEach(turns) { turn in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(turn.question)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(NativeTheme.brand, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .shadow(color: NativeTheme.pink.opacity(0.45), radius: 12, y: 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if turn.searching {
                                ProgressView()
                                    .tint(NativeTheme.accent)
                            } else {
                                Text(sentence(for: turn))
                                    .font(.body)
                                    .foregroundStyle(NativeTheme.secondary)
                            }
                        }
                        if let smart = turn.smart, !smart.hits.isEmpty {
                            ForEach(Array(smart.hits.prefix(8))) { hit in
                                if let capture = library.capture(hit.id) {
                                    SmartResultRow(capture: capture, hit: hit, best: smart.hits.first?.score ?? hit.score,
                                                   ranked: Set(smart.hits.map(\.score)).count > 1) { open(capture) }
                                }
                            }
                        } else if !turn.searching {
                            ForEach(turn.answer.ids, id: \.self) { id in
                                if let capture = library.capture(id) {
                                    AskRow(capture: capture) { open(capture) }
                                }
                            }
                        }
                        if let suggestion = turn.answer.suggestion {
                            Button(suggestion) {
                                let list = ShoppingListBuilder.build(from: library.captures)
                                ShoppingListStore.save(list)
                                shoppingList = list
                                note = list.lines.isEmpty ? "אין שורות מצרכים בצילומים." : "נשמרה רשימת קניות של \(list.lines.count) שורות."
                            }
                            .buttonStyle(.bordered)
                            .tint(NativeTheme.accent)
                        }
                    }
                    if !note.isEmpty {
                        Text(note).font(.footnote).foregroundStyle(NativeTheme.secondary)
                    }
                }
            }
            .padding(20)
            .padding(.bottom, 12)
        }
        .scrollContentBackground(.hidden)
        .background(AuroraField().ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !library.active.isEmpty {
                HStack(spacing: 10) {
                    TextField("שאל או חפש חופשי…", text: $question)
                        .textFieldStyle(.plain)
                        .submitLabel(.send)
                        .onSubmit { ask(question) }
                        .accessibilityLabel("שאל את הזיכרון")
                    Button { ask(question) } label: {
                        BloomGlyph(name: "IconSend", side: 28)
                            .padding(4)
                            .background(NativeTheme.lime, in: Circle())
                            .opacity(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
                    }
                    .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("שלח שאלה")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity)
                .background(NativeTheme.canvas)
            }
        }
        .sheet(item: $focus) { node in
            NeuralFocusSheet(node: node, links: NeuralGraph.build(from: library.captures).links) { capture in
                focus = nil
                open(capture)
            }
        }
        .onChange(of: turns.count) { _, _ in showMap = false }
        .onChange(of: question) { _, newValue in
            queryTask?.cancel()
            queryTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 180_000_000)
                guard !Task.isCancelled else { return }
                mapQuery = newValue
            }
        }
        .sheet(item: $shoppingList) { list in
            NavigationStack {
                List(list.lines, id: \.self) { line in
                    Text(line)
                }
                .navigationTitle(list.title)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("סגור") { shoppingList = nil }
                    }
                }
            }
        }
        .onAppear {
            consumeDraft()
            if question.isEmpty, let query = UITestLaunch.brainQuery {
                question = query
                mapQuery = query
            }
            if focus == nil, UITestLaunch.brainFocus {
                let model = NeuralGraph.build(from: library.captures)
                focus = model.nodes.first { node in
                    model.links.contains { $0.from == node.id || $0.to == node.id }
                } ?? model.nodes.first
            }
        }
        .onChange(of: nonce) { _, _ in consumeDraft() }
        .sensoryFeedback(.success, trigger: turns.count)
    }

    private func consumeDraft() {
        guard nonce != consumedNonce else { return }
        consumedNonce = nonce
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        ask(text)
    }

    private func brainMode(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .foregroundStyle(on ? Color(red: 0.04, green: 0.07, blue: 0) : .white)
                .background(Capsule().fill(on ? NativeTheme.lime : Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    private func insightFeed(_ cards: [BrainInsightCard]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image("V3IconSparkle").resizable().scaledToFit().frame(width: 18, height: 18)
                Text("עוזר המוח").font(.caption.weight(.heavy)).foregroundStyle(Color(red: 0.79, green: 0.73, blue: 1))
            }
            Text("עברתי על \(library.active.count) הצילומים שלך, ויש כמה דברים שבלטו.")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
            ForEach(cards) { card in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 12) {
                        Image(card.icon).resizable().scaledToFit().frame(width: 48, height: 48)
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(card.tint.opacity(0.22)))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(card.title).font(.body.weight(.heavy)).foregroundStyle(.white)
                            Text(card.subtitle).font(.caption).foregroundStyle(NativeTheme.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 8) {
                        if let primary = card.primary {
                            Button(primary) { perform(card) }
                            .buttonStyle(.borderedProminent)
                            .tint(card.tint)
                        }
                        if let secondary = card.secondary {
                            Button(secondary) {
                                hiddenInsights.insert(card.id)
                                InsightDismissal.hide(card.id)
                            }
                                .buttonStyle(.bordered)
                                .tint(NativeTheme.secondary)
                        }
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(card.tint.opacity(focus?.id == card.nodeID ? 0.9 : 0.25), lineWidth: 1))
            }
        }
    }

    private func perform(_ card: BrainInsightCard) {
        switch InsightActions.effect(for: card, captures: library.captures) {
        case .list(let list):
            ShoppingListStore.save(list)
            shoppingList = list
            note = list.lines.isEmpty ? "אין שורות מצרכים בצילומים." : "נשמרה רשימת קניות של \(list.lines.count) שורות."
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) { focusNode(card.nodeID) }
        case .open(let id):
            if let capture = library.capture(id) { open(capture) }
            else { focusNode(card.nodeID) }
        case .focus(let id):
            withAnimation(.spring(response: 0.45, dampingFraction: 0.82)) { focusNode(id) }
        case nil:
            focusNode(card.nodeID)
        }
    }

    private func focusNode(_ id: String?) {
        guard let id else { return }
        let model = NeuralGraph.build(from: library.captures)
        focus = model.nodes.first { $0.id == id }
        showMap = true
    }

    private func ask(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let answer = MemoryAsk.answer(question: text, captures: library.captures)
        // "What did I save lately" is a list by date, not a search.
        let wantsSmart = !text.contains("לאחרונה")
        let turn = AskTurn(question: text, answer: answer, smart: nil, searching: wantsSmart)
        turns.append(turn)
        question = ""
        note = ""
        guard wantsSmart else { return }
        let snapshot = library.captures
        let id = turn.id
        Task {
            let cloud = await CloudMemory.answer(question: text, captures: snapshot)
            if cloud.usedCloud, let index = turns.firstIndex(where: { $0.id == id }) {
                turns[index].answer = MemoryAnswer(sentence: cloud.sentence, ids: cloud.ids.isEmpty ? turns[index].answer.ids : cloud.ids, suggestion: nil)
                turns[index].usedCloud = true
            }
            let result = await SmartSearchEngine.shared.search(text, captures: snapshot)
            guard let index = turns.firstIndex(where: { $0.id == id }) else { return }
            turns[index].smart = result
            turns[index].searching = false
        }
    }

    private func sentence(for turn: AskTurn) -> String {
        if turn.usedCloud { return turn.answer.sentence }
        guard let smart = turn.smart, !smart.hits.isEmpty else { return turn.answer.sentence }
        if smart.hits.count == 1 { return "מצאתי צילום אחד שמתאים." }
        return "מצאתי \(smart.hits.count) צילומים שמתאימים, מהקרוב ביותר."
    }
}

private struct MatchRing: View {
    var percent: Int
    var tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 3)
            Circle()
                .trim(from: 0, to: CGFloat(percent) / 100)
                .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: tint.opacity(0.9), radius: 4)
            Text("\(percent)")
                .font(.caption2.weight(.bold))
                .foregroundStyle(NativeTheme.ink)
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

private struct AskRow: View {
    @EnvironmentObject private var library: NativeLibrary
    let capture: Capture
    let action: () -> Void
    private var card: MemoryCard { MemoryReading.present(capture) }

    var body: some View {
        Button(action: action) {
            // No match ring here: this row is a plain answer, and a fixed number would be invented.
            resultCard(photo: 72, trailing: Image(systemName: "chevron.left").font(.caption.weight(.semibold)).foregroundStyle(NativeTheme.secondary))
        }
        .buttonStyle(DepthPressStyle())
        .accessibilityLabel(card.title)
    }

    private func resultCard<Badge: View>(photo: CGFloat, trailing: Badge) -> some View {
        HStack(spacing: 12) {
            MemoryPhoto(capture: capture, height: photo)
                .frame(width: photo)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(card.title).font(.body.weight(.semibold)).foregroundStyle(NativeTheme.ink).lineLimit(2)
                if let label = card.category, !label.isEmpty {
                    Text(label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NativeTheme.category(label))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(NativeTheme.category(label).opacity(0.18), in: Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(12)
        .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(NativeTheme.hairline, lineWidth: 1))
    }
}

/// A search result that shows its evidence: the matched line and the reasons.
private struct SmartResultRow: View {
    @EnvironmentObject private var library: NativeLibrary
    let capture: Capture
    let hit: SmartHit
    /// The top score in this search. The ring shows each result against it, so equal
    /// results show equal rings and the best one reads 100.
    let best: Double
    /// False when every result scored the same; then a ring would only repeat "100".
    let ranked: Bool
    let action: () -> Void
    private var card: MemoryCard { MemoryReading.present(capture) }

    var body: some View {
        let tint = NativeTheme.category(card.category)
        VStack(alignment: .leading, spacing: 8) {
            Button(action: action) {
                HStack(alignment: .top, spacing: 12) {
                    MemoryPhoto(capture: capture, height: 72)
                        .frame(width: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.title).font(.body.weight(.semibold)).foregroundStyle(NativeTheme.ink).lineLimit(2)
                        if let label = card.category, !label.isEmpty {
                            Text(label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(tint.opacity(0.18), in: Capsule())
                        }
                        if let snippet = hit.snippet {
                            Text(highlighted(snippet))
                                .font(.caption)
                                .foregroundStyle(NativeTheme.secondary)
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if ranked {
                        MatchRing(percent: matchPercent, tint: tint)
                    }
                }
            }
            .buttonStyle(DepthPressStyle())
            .accessibilityLabel(card.title)
            if let first = hit.reasons.first {
                // The main reason is always visible; the rest fold away.
                Label(first.text, systemImage: first.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NativeTheme.lime)
                    .lineLimit(2)
                if hit.reasons.count > 1 {
                    DisclosureGroup("עוד \(min(hit.reasons.count - 1, 3)) סיבות") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(hit.reasons.dropFirst().prefix(3))) { reason in
                                Label(reason.text, systemImage: reason.symbol)
                                    .font(.caption)
                                    .foregroundStyle(NativeTheme.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.top, 4)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NativeTheme.secondary)
                    .tint(NativeTheme.secondary)
                }
            }
        }
        .padding(12)
        .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(NativeTheme.hairline, lineWidth: 1))
    }

    private var matchPercent: Int {
        guard best > 0 else { return 0 }
        return Int((min(1, hit.score / best) * 100).rounded())
    }

    private func highlighted(_ text: String) -> AttributedString {
        var output = AttributedString(text)
        let accent: Color = NativeTheme.accent
        for term in hit.highlight where term.count >= 2 {
            for form in SmartLexicon.displayForms(term) {
                var start = output.startIndex
                while start < output.endIndex,
                      let range = output[start...].range(of: form, options: [.caseInsensitive, .diacriticInsensitive]) {
                    output[range].foregroundColor = accent
                    output[range].inlinePresentationIntent = .stronglyEmphasized
                    start = range.upperBound
                }
            }
        }
        return output
    }
}

private enum CollectionDestination: Hashable {
    case topic(String)
    case project(String)
}

struct CollectionsGalleryView: View {
    @EnvironmentObject private var library: NativeLibrary
    let open: (Capture) -> Void
    @Binding var focus: String?
    @State private var destination: CollectionDestination?

    private struct Topic: Identifiable {
        var name: String
        var items: [Capture]
        var id: String { name }
    }

    private var topics: [Topic] {
        var groups: [String: [Capture]] = [:]
        for capture in library.active {
            for key in MemoryReading.collectionKeys(capture) {
                groups[key, default: []].append(capture)
            }
        }
        return groups.map { name, items in
            Topic(name: name, items: items.sorted { $0.sourceDate > $1.sourceDate })
        }.sorted { lhs, rhs in
            lhs.items.count == rhs.items.count ? lhs.name < rhs.name : lhs.items.count > rhs.items.count
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ScreenTitle(text: "האוספים")
                    .padding(.bottom, 8)
                let projects = ProjectCluster.build(from: library.active)
                if topics.isEmpty && projects.isEmpty {
                    BloomEmpty(symbol: "square.grid.2x2")
                    Text("האוספים יופיעו אחרי כמה צילומים.")
                        .font(.body)
                        .foregroundStyle(NativeTheme.ink)
                        .padding(.top, 8)
                }
                if !projects.isEmpty {
                    ForEach(Array(projects.enumerated()), id: \.element.id) { index, cluster in
                        Button {
                            destination = .project(cluster.id)
                        } label: {
                            collectionRow(name: cluster.title, items: cluster.sources)
                        }
                        .buttonStyle(DepthPressStyle())
                        .riseIn(index: index)
                        .accessibilityLabel(cluster.title)
                    }
                }
                if let feature = topics.first {
                    Button {
                        destination = .topic(feature.name)
                    } label: {
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("נוצר אוטומטית")
                                    .font(.caption.weight(.heavy))
                                    .foregroundStyle(.white.opacity(0.85))
                                Text(feature.name)
                                    .font(.title3.weight(.heavy))
                                    .foregroundStyle(.white)
                                Text("\(feature.items.count) צילומים")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            Spacer(minLength: 8)
                            Image(V3Icon.topic(feature.name))
                                .resizable()
                                .scaledToFit()
                                .frame(width: 72, height: 72)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(
                            LinearGradient(colors: [Color(red: 1, green: 0.36, blue: 0.55), Color(red: 1, green: 0.55, blue: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("collection.\(feature.name)")
                    .accessibilityLabel(feature.name)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(Array(topics.dropFirst().enumerated()), id: \.element.id) { index, topic in
                            Button {
                                destination = .topic(topic.name)
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(topic.name)
                                        .font(.body.weight(.heavy))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text("\(topic.items.count)")
                                        .font(.title2.weight(.heavy))
                                        .foregroundStyle(V3Icon.color(topic.name))
                                    HStack {
                                        Spacer(minLength: 0)
                                        Image(V3Icon.topic(topic.name))
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 64, height: 64)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 132, alignment: .leading)
                                .padding(12)
                                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(V3Icon.color(topic.name).opacity(0.35), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .riseIn(index: index)
                            .accessibilityIdentifier("collection.\(topic.name)")
                            .accessibilityLabel(topic.name)
                        }
                    }
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 124)
        }
        .scrollContentBackground(.hidden)
        .background(AuroraField().ignoresSafeArea())
        .navigationDestination(item: $destination) { dest in
            collectionDestination(dest)
        }
        .onAppear { promote() }
        .onChange(of: focus) { _, _ in promote() }
    }

    @ViewBuilder private func collectionDestination(_ dest: CollectionDestination) -> some View {
        switch dest {
        case .topic(let name):
            TopicGallery(name: name, items: topics.first { $0.name == name }?.items ?? [], open: open)
        case .project(let id):
            if let cluster = ProjectCluster.build(from: library.active).first(where: { $0.id == id }) {
                ProjectTimelineView(cluster: cluster, open: open)
            } else {
                ContentUnavailableView("האוסף אינו זמין.", systemImage: "folder")
            }
        }
    }

    private func promote() {
        guard let name = focus else { return }
        DispatchQueue.main.async {
            destination = .topic(name)
            focus = nil
        }
    }

    private func collectionRow(name: String, items: [Capture]) -> some View {
        HStack(spacing: 14) {
            MemoryPhoto(capture: items[0], height: 64)
                .frame(width: 64)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NativeTheme.ink)
                    .lineLimit(1)
                Text("\(items.count) צילומים")
                    .font(.subheadline)
                    .foregroundStyle(NativeTheme.secondary)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.forward")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NativeTheme.secondary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            Rectangle().fill(NativeTheme.hairline).frame(height: 0.5).allowsHitTesting(false)
        }
    }
}

private struct TopicGallery: View {
    let name: String
    let items: [Capture]
    let open: (Capture) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("\(items.count) צילומים")
                    .font(.subheadline)
                    .foregroundStyle(NativeTheme.secondary)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 18) {
                    ForEach(items) { capture in
                        MemoryTile(capture: capture) { open(capture) }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollContentBackground(.hidden)
        .background(AuroraField().ignoresSafeArea())
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("topic.gallery")
    }
}

struct TodayMemoryView: View {
    @EnvironmentObject private var library: NativeLibrary
    let open: (Capture) -> Void
    @State private var note = ""

    private var forgotten: [Capture] { TodayBoard.forgotten(library.captures) }
    private var actions: [TodayAction] { TodayBoard.actions(library.captures) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ScreenTitle(text: "היום שלי")
                Text(Date.now.formatted(date: .complete, time: .omitted))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NativeTheme.secondary)
                    .padding(.bottom, 8)
                if actions.isEmpty && forgotten.isEmpty {
                    BloomEmpty(symbol: "sun.max")
                    Text("הכול רגוע בינתיים.")
                        .font(.body)
                        .foregroundStyle(NativeTheme.ink)
                        .padding(.top, 8)
                } else {
                    todayArc(count: actions.count + forgotten.count)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 4)
                    Text("לוח הזמנים")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(.white)
                        .padding(.top, 8)
                }
                ForEach(Array(actions.enumerated()), id: \.element.id) { index, row in
                    todayRow(
                        title: MemoryReading.present(row.capture).title,
                        verb: row.action.title,
                        when: row.action.dueAt ?? row.capture.taskDueAt,
                        symbol: V3Icon.topic(MemoryReading.present(row.capture).category ?? ""),
                        later: "אחר כך",
                        done: "בוצע",
                        onOpen: { open(row.capture) },
                        onLater: {
                            library.update(row.capture.id) { MemoryCorrections.setAction(&$0, id: row.action.id, status: .accepted) }
                            note = "נשמר להמשך."
                        },
                        onDone: {
                            library.update(row.capture.id) { MemoryCorrections.setAction(&$0, id: row.action.id, status: .completed) }
                            note = "בוצע."
                        },
                        onRemind: index == 0 && LiveReminder.available && !MotionGate.uiTest ? {
                            let item = TodayItem(
                                id: row.id, captureID: row.capture.id, actionID: row.action.id, kind: .task,
                                title: MemoryReading.present(row.capture).title, detail: row.action.title, dueAt: row.action.dueAt
                            )
                            do {
                                try LiveReminder.start(item, minutes: 25)
                                note = "הספירה רצה על מסך הנעילה."
                            } catch {
                                note = error.localizedDescription
                            }
                        } : nil
                    )
                    .riseIn(index: index)
                }
                ForEach(forgotten) { capture in
                    todayRow(
                        title: MemoryReading.present(capture).title,
                        verb: "לחזור אליו",
                        when: capture.taskDueAt,
                        symbol: V3Icon.topic(MemoryReading.present(capture).category ?? ""),
                        later: "אחר כך",
                        done: "בוצע",
                        onOpen: {
                            library.update(capture.id) { MemoryCorrections.noteResurfaced(&$0) }
                            if let current = library.capture(capture.id) { open(current) }
                        },
                        onLater: {
                            library.update(capture.id) { MemoryCorrections.noteResurfaced(&$0) }
                            note = "נשמר להמשך."
                        },
                        onDone: {
                            library.update(capture.id) { MemoryCorrections.noteResurfaced(&$0) }
                            note = "בוצע."
                        }
                    )
                }
                NavigationLink {
                    NativeActionsView(open: open)
                } label: {
                    HStack {
                        Text("משימות שאישרת")
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.semibold))
                    }
                    .font(.subheadline)
                    .foregroundStyle(NativeTheme.secondary)
                    .padding(.top, 16)
                }
                if !note.isEmpty {
                    Text(note).font(.footnote).foregroundStyle(NativeTheme.secondary).padding(.top, 8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 124)
        }
        .scrollContentBackground(.hidden)
        .background(AuroraField().ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .light), trigger: note)
    }

    private func todayArc(count: Int) -> some View {
        let progress = min(0.86, 0.28 + Double(count) * 0.08)
        return VStack(spacing: 6) {
            ZStack {
                Circle()
                    .trim(from: 0.12, to: 0.88)
                    .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(90))
                Circle()
                    .trim(from: 0.12, to: 0.12 + 0.76 * progress)
                    .stroke(
                        LinearGradient(colors: [Color(red: 1, green: 0.69, blue: 0.18), Color(red: 1, green: 0.37, blue: 0.78), Color(red: 0.48, green: 0.36, blue: 1), Color(red: 0.18, green: 0.55, blue: 1)], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    )
                    .rotationEffect(.degrees(90))
                    .shadow(color: Color(red: 1, green: 0.45, blue: 0.7).opacity(0.55), radius: 10)
                VStack(spacing: 2) {
                    if let next = actions.compactMap({ $0.action.dueAt ?? $0.capture.taskDueAt }).filter({ $0 > Date() }).min() {
                        Text(next.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 36, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                        Text("התזכורת הבאה")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(NativeTheme.secondary)
                    } else {
                        Text("\(count)")
                            .font(.system(size: 40, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                        Text("דברים להיום")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(NativeTheme.secondary)
                    }
                }
            }
            .frame(width: 220, height: 160)
            // Real shares of today's list, not decoration: what to act on, and what to come back to.
            let total = Double(max(actions.count + forgotten.count, 1))
            HStack(spacing: 16) {
                miniArc("\(actions.count) לעשות", Color(red: 1, green: 0.62, blue: 0.23), Double(actions.count) / total)
                miniArc("\(forgotten.count) לחזור אליהם", Color(red: 0.54, green: 0.42, blue: 1), Double(forgotten.count) / total)
            }
        }
    }

    private func miniArc(_ title: String, _ tint: Color, _ progress: Double) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().trim(from: 0.15, to: 0.85).stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(90))
                Circle().trim(from: 0.15, to: 0.15 + 0.7 * progress).stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(90))
            }
            .frame(width: 72, height: 48)
            Text(title).font(.caption2.weight(.bold)).foregroundStyle(NativeTheme.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func todayRow(
        title: String,
        verb: String,
        when: Date?,
        symbol: String,
        later: String,
        done: String,
        onOpen: @escaping () -> Void,
        onLater: @escaping () -> Void,
        onDone: @escaping () -> Void,
        onRemind: (() -> Void)? = nil
    ) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                if let when {
                    Text(when.formatted(date: .omitted, time: .shortened))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(NativeTheme.lime)
                        .frame(width: 52, alignment: .leading)
                }
                Image(symbol)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(NativeTheme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(verb)
                            .font(.caption)
                            .foregroundStyle(NativeTheme.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                Button(later, action: onLater)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(NativeTheme.secondary)
                if let onRemind {
                    Button("ספירה", action: onRemind)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .accessibilityIdentifier("today.live")
                }
                Button(action: onDone) {
                    Image(systemName: "checkmark.circle")
                        .font(.title3)
                        .foregroundStyle(NativeTheme.lime)
                }
                .accessibilityLabel(done)
            }
            .padding(.vertical, 10)
            Rectangle().fill(NativeTheme.hairline).frame(height: 0.5)
        }
    }
}

/// Suggestion chips wrap onto the next line, starting from the trailing edge in Hebrew,
/// so the first chip is never cut in half.
private struct ChipWrap: Layout {
    var spacing: CGFloat = 8
    var rtl: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 10_000
        let lines = rows(maxWidth: width, subviews: subviews)
        let height = lines.reduce(CGFloat(0)) { $0 + ($1.map { $0.1.height }.max() ?? 0) }
            + spacing * CGFloat(max(0, lines.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in rows(maxWidth: bounds.width, subviews: subviews) {
            let rowHeight = line.map { $0.1.height }.max() ?? 0
            var x = rtl ? bounds.maxX : bounds.minX
            for (index, size) in line {
                if rtl { x -= size.width }
                subviews[index].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: size.width, height: size.height)
                )
                x += rtl ? -spacing : size.width + spacing
            }
            y += rowHeight + spacing
        }
    }

    private func rows(maxWidth: CGFloat, subviews: Subviews) -> [[(Int, CGSize)]] {
        var lines: [[(Int, CGSize)]] = []
        var current: [(Int, CGSize)] = []
        var used: CGFloat = 0
        for index in subviews.indices {
            let ideal = subviews[index].sizeThatFits(.unspecified)
            let size = ideal.width > maxWidth
                ? subviews[index].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
                : ideal
            let next = current.isEmpty ? size.width : used + spacing + size.width
            if !current.isEmpty, next > maxWidth + 0.5 {
                lines.append(current)
                current = [(index, size)]
                used = size.width
            } else {
                current.append((index, size))
                used = next
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }
}

private struct PageWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 390
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
