import SwiftUI

struct MemoryGallery: View {
    @EnvironmentObject private var library: NativeLibrary
    @Binding var filter: String?
    @Binding var keyword: String?
    @State private var showCleanupOptions = false
    @State private var openedID: String?
    @State private var opens = 0
    var hero: Namespace.ID
    let onSearch: () -> Void
    let onAsk: (String) -> Void
    let onScan: () -> Void
    let onScanAll: () -> Void

    private var visible: [Capture] {
        library.active.filter { capture in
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
            VStack(alignment: .leading, spacing: 16) {
                if library.captures.isEmpty {
                    empty
                } else {
                    header
                    search
                    if !chips.isEmpty { chipRow }
                    if let insight = MemoryInsights.make(from: library.captures) {
                        insightCard(insight)
                    }
                    if visible.isEmpty {
                        ContentUnavailableView("אין צילומים בנושא הזה.", systemImage: "photo.on.rectangle.angled")
                    } else {
                        Text("אחרונים").font(.title3.bold()).foregroundStyle(NativeTheme.ink)
                        MemoryPoster(capture: visible[0], hero: hero) { openCapture(visible[0].id) }
                            .riseIn(index: 0)
                        if visible.count > 1 {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                                ForEach(Array(visible.dropFirst().enumerated()), id: \.element.id) { index, capture in
                                    MemoryTile(capture: capture) { openCapture(capture.id) }
                                        .riseIn(index: index + 1)
                                }
                            }
                        }
                    }
                }
                if continueScan { continueButton }
                if library.spaceOffer != nil {
                    DisclosureGroup("פינוי תמונות (רשות)", isExpanded: $showCleanupOptions) {
                        Text("לפני מחיקת צילום חשוב, שמור עותק מלא מחוץ לאפליקציה. סריקת אלבום שומרת תמונה מוקטנת.")
                            .font(.caption).foregroundStyle(.secondary)
                        SpaceOfferBar()
                    }
                    .padding(16)
                    .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(20)
        }
        .background(NativeTheme.canvas)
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
        withAnimation(.spring(response: 0.46, dampingFraction: 0.84)) { openedID = id }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            CountLine(value: library.active.count, suffix: "צילומים")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(NativeTheme.accent)
            ScreenTitle(text: "הזיכרון")
        }
        .padding(.top, 4)
    }

    private var search: some View {
        Button(action: onSearch) {
            HStack(spacing: 10) {
                BloomGlyph(name: "IconSearch", side: 20)
                Text("חפש או שאל את הזיכרון").foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .depthCard(radius: 16)
        }
        .buttonStyle(DepthPressStyle())
        .accessibilityIdentifier("home.memoryChat")
        .accessibilityLabel("חפש או שאל את הזיכרון")
    }

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("הכל", selected: filter == nil) { filter = nil; keyword = nil }
                ForEach(chips) { item in
                    chip(item.count > 1 ? "\(item.count) \(item.name)" : item.name, selected: filter == item.name) {
                        filter = item.name
                        keyword = nil
                    }
                    .accessibilityLabel(item.name)
                }
            }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? Color.white : NativeTheme.ink)
                .background(selected ? NativeTheme.accent : NativeTheme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func insightCard(_ insight: MemoryInsight) -> some View {
        Button {
            filter = insight.category
            keyword = insight.keyword
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text("המוח הבחין").font(.caption.weight(.semibold)).foregroundStyle(NativeTheme.accent)
                InsightLine(message: insight.message)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NativeTheme.ink)
                    .multilineTextAlignment(.leading)
                Text("הצג אותם").font(.subheadline.weight(.semibold)).foregroundStyle(NativeTheme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .background(NativeTheme.mint.opacity(0.72), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .depthCard(radius: 22)
        }
        .buttonStyle(DepthPressStyle())
        .accessibilityLabel(insight.message)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            BloomEmpty(symbol: "photo.on.rectangle.angled")
            ContentUnavailableView {
                Label("מתחילים בכמה צילומים.", systemImage: "photo.on.rectangle.angled")
            }             description: {
                Text("בחר צילומים בכפתור + או סרוק את האלבום. כל צילום מקבל כותרת ונושא במכשיר, בלי לבחור כוונה ובלי לשמור ידנית.")
            }
            if library.albumScan.status == .idle || library.albumScan.status == .finished {
                Button(action: onScanAll) {
                    Label("סרוק את כל צילומי המסך", systemImage: "photo.stack")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                Button(action: onScan) {
                    Label { Text("סרוק צילומי מסך") } icon: { BloomGlyph(name: "IconScan", side: 18) }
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
        .buttonStyle(.borderedProminent)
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
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    MemoryPhoto(capture: capture, height: 230)
                        .modifier(ParallaxTilt())
                    LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 6) {
                        if let pill = pillText {
                            HStack(spacing: 4) {
                                BloomCategoryMark(label: pill, side: 16)
                                Text(pill).font(.caption.weight(.bold))
                            }
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(.white.opacity(0.92), in: Capsule()).foregroundStyle(NativeTheme.ink)
                        }
                        Text(card.title).font(.title2.bold()).foregroundStyle(.white).lineLimit(2)
                        if !card.meta.isEmpty, !card.title.contains(card.meta) {
                            Text(card.meta).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.92))
                        }
                    }
                    .padding(16)
                }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .depthCard(radius: 24)
            .modifier(HeroMatch(namespace: hero, id: capture.id))
        }
        .buttonStyle(DepthPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title)
        .accessibilityAddTraits(.isButton)
    }

    private var pillText: String? { card.category ?? (capture.hasManualCollection ? capture.collection : nil) }
}

struct MemoryTile: View {
    @EnvironmentObject private var library: NativeLibrary
    let capture: Capture
    let action: () -> Void
    private var card: MemoryCard { MemoryReading.present(capture) }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                MemoryPhoto(capture: capture, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                Text(card.title).font(.subheadline.weight(.semibold)).foregroundStyle(NativeTheme.ink)
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                Text(card.meta).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let pill = card.category ?? (capture.hasManualCollection ? capture.collection : nil) {
                    HStack(spacing: 4) {
                        BloomCategoryMark(label: pill, side: 14)
                        Text(pill).font(.caption2.weight(.bold)).lineLimit(1)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(NativeTheme.mint, in: Capsule()).foregroundStyle(NativeTheme.accent)
                }
            }
            .padding(10)
            .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .depthCard(radius: 20)
        }
        .buttonStyle(DepthPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title)
        .accessibilityAddTraits(.isButton)
    }
}

struct MemoryPhoto: View {
    @EnvironmentObject private var library: NativeLibrary
    let capture: Capture
    var height: CGFloat
    var body: some View {
        Group {
            if let image = library.thumbnail(capture) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(NativeTheme.mint)
                    .overlay { Image(systemName: "photo").font(.title2).foregroundStyle(NativeTheme.accent) }
            }
        }
        .frame(maxWidth: .infinity).frame(height: height).clipped()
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

    private struct AskTurn: Identifiable {
        let id = UUID()
        let question: String
        let answer: MemoryAnswer
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenTitle(text: "המוח")
                if library.active.isEmpty {
                    BloomEmpty(symbol: "sparkles")
                    ContentUnavailableView {
                        Label("המוח מתמלא מצילומים.", systemImage: "sparkles")
                    } description: {
                        Text("אחרי הסריקה אפשר לשאול על מה שנשמר. החיפוש נשאר במכשיר.")
                    }
                } else {
                    TopicConstellation(topics: TopicStars.make(from: library.captures), onSelect: onOpenTopic)
                    ChipWrap(rtl: layoutDirection == .rightToLeft) {
                        ForEach(MemoryAsk.suggestions(for: library.captures), id: \.self) { suggestion in
                            Button { ask(suggestion) } label: {
                                Text(suggestion).lineLimit(2).multilineTextAlignment(.center)
                            }
                            .buttonStyle(.bordered)
                            .tint(NativeTheme.accent)
                        }
                    }
                    .padding(.vertical, 2)
                    ForEach(turns) { turn in
                        Text(turn.question)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(NativeTheme.accent, in: RoundedRectangle(cornerRadius: 18))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(turn.answer.sentence).font(.body).foregroundStyle(NativeTheme.ink)
                        ForEach(turn.answer.ids, id: \.self) { id in
                            if let capture = library.capture(id) {
                                AskRow(capture: capture) { open(capture) }
                            }
                        }
                        if let suggestion = turn.answer.suggestion {
                            Button(suggestion) {
                                note = "אפשר לבנות מזה רשימה בהמשך, כאן באפליקציה."
                            }
                            .buttonStyle(.bordered)
                            .tint(NativeTheme.accent)
                        }
                    }
                    if !note.isEmpty {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
            .padding(.bottom, 12)
        }
        .background(NativeTheme.canvas)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 10) {
                TextField("שאל את הזיכרון…", text: $question)
                    .textFieldStyle(.plain)
                    .submitLabel(.send)
                    .onSubmit { ask(question) }
                    .accessibilityLabel("שאל את הזיכרון")
                Button { ask(question) } label: {
                    BloomGlyph(name: "IconSend", side: 28)
                }
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("שלח שאלה")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .depthCard(radius: 24)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .onAppear { consumeDraft() }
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

    private func ask(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let answer = MemoryAsk.answer(question: text, captures: library.captures)
        turns.append(AskTurn(question: text, answer: answer))
        question = ""
        note = ""
    }
}

private struct AskRow: View {
    @EnvironmentObject private var library: NativeLibrary
    let capture: Capture
    let action: () -> Void
    private var card: MemoryCard { MemoryReading.present(capture) }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                MemoryPhoto(capture: capture, height: 64)
                    .frame(width: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.title).font(.headline).foregroundStyle(NativeTheme.ink).lineLimit(2)
                    Text(card.meta).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .depthCard(radius: 18)
        }
        .buttonStyle(DepthPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title)
        .accessibilityAddTraits(.isButton)
    }
}

struct CollectionsGalleryView: View {
    @EnvironmentObject private var library: NativeLibrary
    let open: (Capture) -> Void
    @Binding var focus: String?
    @State private var route: String?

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
            VStack(alignment: .leading, spacing: 18) {
                ScreenTitle(text: "האוספים")
                Text("נושאים ופרויקטים שנבנים לבד. אין צורך לתייק.")
                    .font(.subheadline).foregroundStyle(.secondary)
                let projects = ProjectCluster.build(from: library.active)
                if !projects.isEmpty {
                    Text("פרויקטים").font(.title3.bold())
                    ForEach(Array(projects.enumerated()), id: \.element.id) { index, cluster in
                        NavigationLink {
                            ProjectTimelineView(cluster: cluster, open: open)
                        } label: {
                            collectionRow(name: cluster.title, items: cluster.sources, caption: "פרויקט")
                        }
                        .buttonStyle(DepthPressStyle())
                        .riseIn(index: index)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(cluster.title)
                        .accessibilityAddTraits(.isButton)
                    }
                }
                if topics.isEmpty && projects.isEmpty {
                    ContentUnavailableView("האוספים יופיעו אחרי כמה צילומים.", systemImage: "square.grid.2x2")
                }
                if !topics.isEmpty {
                    Text("נושאים").font(.title3.bold())
                    ForEach(Array(topics.enumerated()), id: \.element.id) { index, topic in
                        NavigationLink {
                            TopicGallery(name: topic.name, items: topic.items, open: open)
                        } label: {
                            collectionRow(name: topic.name, items: topic.items, caption: "\(topic.items.count)")
                        }
                        .buttonStyle(DepthPressStyle())
                        .riseIn(index: index)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(topic.name)
                        .accessibilityAddTraits(.isButton)
                    }
                }
            }
            .padding(20)
        }
        .background(NativeTheme.canvas)
        .background {
            NavigationLink(isActive: Binding(get: { route != nil }, set: { if !$0 { route = nil } })) {
                TopicGallery(name: route ?? "", items: topics.first { $0.name == route }?.items ?? [], open: open)
            } label: {
                EmptyView()
            }
            .accessibilityHidden(true)
        }
        .onAppear { promote() }
        .onChange(of: focus) { _, _ in promote() }
    }

    private func promote() {
        guard let name = focus else { return }
        DispatchQueue.main.async {
            route = name
            focus = nil
        }
    }

    private func collectionRow(name: String, items: [Capture], caption: String) -> some View {
        HStack(spacing: 12) {
            MemoryPhoto(capture: items[0], height: 72)
                .frame(width: 72)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    BloomCategoryMark(label: name, side: 22)
                    Text(name).font(.headline).foregroundStyle(NativeTheme.ink).lineLimit(1)
                }
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.backward").font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .depthCard(radius: 20)
    }
}

private struct TopicGallery: View {
    let name: String
    let items: [Capture]
    let open: (Capture) -> Void
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(items) { capture in
                    MemoryTile(capture: capture) { open(capture) }
                }
            }
            .padding(16)
        }
        .background(NativeTheme.canvas)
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
            VStack(alignment: .leading, spacing: 18) {
                ScreenTitle(text: "היום שלי")
                Text("הצעות בלבד. אפשר לפתוח, או להתעלם.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if !library.cleanupSummary.isEmpty {
                    NavigationLink { AlbumCleanupView() } label: {
                        Label("בדוק מה אפשר לפנות", systemImage: "square.grid.2x2")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
                if actions.isEmpty && forgotten.isEmpty {
                    ContentUnavailableView("הכול רגוע בינתיים.", systemImage: "sun.max",
                                           description: Text("כשיהיה מתכון, מחיר, או צילום ישן, הם יופיעו כאן. בלי חובה לאשר."))
                }
                if !actions.isEmpty {
                    Text("אפשר לעשות").font(.title3.bold())
                    ForEach(Array(TodayBoard.groups(from: actions).enumerated()), id: \.element.id) { index, group in
                        Group {
                            if group.actions.count > 1 && group.actions.allSatisfy({ $0.action.kind == .cookThis }) {
                                cookGroup(group)
                            } else if let row = group.actions.first {
                                actionCard(row.capture, row.action)
                            }
                        }
                        .riseIn(index: index)
                    }
                }
                if !forgotten.isEmpty {
                    Text("שכחת?").font(.title3.bold())
                    ForEach(forgotten) { capture in
                        MemoryTile(capture: capture) {
                            library.update(capture.id) { MemoryCorrections.noteResurfaced(&$0) }
                            if let current = library.capture(capture.id) { open(current) }
                        }
                    }
                }
                NavigationLink {
                    NativeActionsView(open: open)
                } label: {
                    Label("משימות שאישרת", systemImage: "checklist")
                }
                .font(.subheadline)
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
            }
            .padding(20)
        }
        .background(NativeTheme.canvas)
    }

    private func actionCard(_ capture: Capture, _ action: SuggestedAction) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                open(capture)
            } label: {
                HStack {
                    Text(action.title).font(.headline).foregroundStyle(NativeTheme.ink)
                    Spacer()
                    Text(MemoryReading.present(capture).title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            HStack {
                Button("לא עכשיו") {
                    library.update(capture.id) { MemoryCorrections.setAction(&$0, id: action.id, status: .dismissed) }
                }
                .buttonStyle(.bordered)
                Button("שמור להמשך") {
                    library.update(capture.id) { MemoryCorrections.setAction(&$0, id: action.id, status: .accepted) }
                    note = "נשמר להמשך. בלי לצאת מהאפליקציה."
                }
                .buttonStyle(.borderedProminent)
            }
            .font(.subheadline)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .depthCard(radius: 18)
    }

    private func cookGroup(_ group: TodayGroup) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(group.title).font(.headline).foregroundStyle(NativeTheme.ink)
            Text("\(group.actions.count) מתכונים").font(.subheadline).foregroundStyle(.secondary)
            ForEach(group.actions) { row in
                Button { open(row.capture) } label: {
                    Text(MemoryReading.present(row.capture).title)
                        .font(.subheadline)
                        .foregroundStyle(NativeTheme.ink)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
            HStack {
                Button("לא עכשיו") {
                    for row in group.actions {
                        library.update(row.capture.id) { MemoryCorrections.setAction(&$0, id: row.action.id, status: .dismissed) }
                    }
                }
                .buttonStyle(.bordered)
                Button("שמור להמשך") {
                    for row in group.actions {
                        library.update(row.capture.id) { MemoryCorrections.setAction(&$0, id: row.action.id, status: .accepted) }
                    }
                    note = "נשמר להמשך. בלי לצאת מהאפליקציה."
                }
                .buttonStyle(.borderedProminent)
            }
            .font(.subheadline)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .depthCard(radius: 18)
        .sensoryFeedback(.impact(weight: .light), trigger: note)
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
