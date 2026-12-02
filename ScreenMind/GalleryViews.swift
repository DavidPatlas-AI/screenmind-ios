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
            VStack(alignment: .leading, spacing: 22) {
                if library.captures.isEmpty {
                    empty
                        .padding(.horizontal, 20)
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        search
                    }
                    .padding(.horizontal, 20)
                    if !chips.isEmpty { chipRow }
                    if let insight = MemoryInsights.make(from: library.captures) {
                        insightLine(insight)
                            .padding(.horizontal, 20)
                    }
                    if visible.isEmpty {
                        ContentUnavailableView("אין צילומים בנושא הזה.", systemImage: "photo")
                            .padding(.horizontal, 20)
                    } else {
                        masonry
                    }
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
            .padding(.bottom, 96)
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
                chip("הכל", count: library.active.count, glyph: nil, selected: filter == nil) { filter = nil; keyword = nil }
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
            .foregroundStyle(selected ? Color.white : NativeTheme.ink)
            .background {
                if selected {
                    Capsule().fill(NativeTheme.brand)
                } else {
                    Capsule().fill(NativeTheme.surface)
                }
            }
            .overlay(Capsule().strokeBorder(selected ? Color.clear : NativeTheme.hairline, lineWidth: 1))
            .shadow(color: selected ? NativeTheme.violet.opacity(0.65) : .clear, radius: 10, y: 2)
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

    private struct AskTurn: Identifiable {
        let id = UUID()
        let question: String
        let answer: MemoryAnswer
        var smart: SmartSearchResult?
        var searching: Bool
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center, spacing: 12) {
                    ScreenTitle(text: "המוח")
                    MemoryOrb(
                        energy: question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.15 : min(1, CGFloat(question.count) / 36),
                        pulse: turns.count + (turns.contains(where: \.searching) ? 1 : 0)
                    )
                }
                if library.active.isEmpty {
                    BloomEmpty(symbol: "sparkles")
                    Text("המוח מתמלא מצילומים.")
                        .font(.body)
                        .foregroundStyle(NativeTheme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("שאלה אחת, והתשובה מתוך הצילומים.")
                        .font(.body)
                        .foregroundStyle(NativeTheme.secondary)
                    ChipWrap(rtl: layoutDirection == .rightToLeft) {
                        ForEach(MemoryAsk.suggestions(for: library.captures), id: \.self) { suggestion in
                            Button { ask(suggestion) } label: {
                                Text(suggestion)
                                    .font(.subheadline)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 6)
                            }
                            .buttonStyle(.bordered)
                            .tint(NativeTheme.accent)
                        }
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
                                    SmartResultRow(capture: capture, hit: hit) { open(capture) }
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
                                note = "אפשר לבנות מזה רשימה בהמשך, כאן באפליקציה."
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
                            .background(NativeTheme.brand, in: Circle())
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
            let result = await SmartSearchEngine.shared.search(text, captures: snapshot)
            guard let index = turns.firstIndex(where: { $0.id == id }) else { return }
            turns[index].smart = result
            turns[index].searching = false
        }
    }

    private func sentence(for turn: AskTurn) -> String {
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
            resultCard(photo: 72, trailing: MatchRing(percent: 72, tint: NativeTheme.category(card.category)))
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
                    MatchRing(percent: matchPercent, tint: tint)
                }
            }
            .buttonStyle(DepthPressStyle())
            .accessibilityLabel(card.title)
            if !hit.reasons.isEmpty {
                DisclosureGroup("למה זה נמצא") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(hit.reasons.prefix(3))) { reason in
                            Text(reason.text)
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
        .padding(12)
        .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(NativeTheme.hairline, lineWidth: 1))
    }

    /// Search scores are small additive weights, not a 0–100. Map them onto a ring that still reads as a match.
    private var matchPercent: Int {
        Int(min(96, max(38, 40 + hit.score * 6)).rounded())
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
                if !topics.isEmpty {
                    ForEach(Array(topics.enumerated()), id: \.element.id) { index, topic in
                        Button {
                            destination = .topic(topic.name)
                        } label: {
                            collectionRow(name: topic.name, items: topic.items)
                        }
                        .buttonStyle(DepthPressStyle())
                        .riseIn(index: index)
                        .accessibilityIdentifier("collection.\(topic.name)")
                        .accessibilityLabel(topic.name)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 96)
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
                    .padding(.bottom, 12)
                if actions.isEmpty && forgotten.isEmpty {
                    BloomEmpty(symbol: "sun.max")
                    Text("הכול רגוע בינתיים.")
                        .font(.body)
                        .foregroundStyle(NativeTheme.ink)
                        .padding(.top, 8)
                }
                ForEach(Array(actions.enumerated()), id: \.element.id) { index, row in
                    todayRow(
                        title: MemoryReading.present(row.capture).title,
                        verb: row.action.title,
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
                        }
                    )
                    .riseIn(index: index)
                }
                ForEach(forgotten) { capture in
                    todayRow(
                        title: MemoryReading.present(capture).title,
                        verb: "לחזור אליו",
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
            .padding(.bottom, 96)
        }
        .scrollContentBackground(.hidden)
        .background(AuroraField().ignoresSafeArea())
        .sensoryFeedback(.impact(weight: .light), trigger: note)
    }

    private func todayRow(
        title: String,
        verb: String,
        later: String,
        done: String,
        onOpen: @escaping () -> Void,
        onLater: @escaping () -> Void,
        onDone: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(NativeTheme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(verb)
                            .font(.subheadline)
                            .foregroundStyle(NativeTheme.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                Button(later, action: onLater)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(NativeTheme.secondary)
                Button(done, action: onDone)
                    .buttonStyle(.borderedProminent)
                    .tint(NativeTheme.accentFill)
                    .controlSize(.small)
            }
            .padding(.vertical, 12)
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
