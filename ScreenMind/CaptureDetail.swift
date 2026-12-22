import SwiftUI

struct CaptureDetail: View {
    @EnvironmentObject private var library: NativeLibrary
    @Environment(\.dismiss) private var dismiss
    let id: String
    var hero: Namespace.ID? = nil
    var onApproved: (() -> Void)? = nil
    var onArchived: (() -> Void)? = nil
    var onAsk: ((String) -> Void)? = nil
    @State private var original = false
    @State private var showText = false
    @State private var showActions = false
    @State private var browsingID: String?
    @State private var pageWidth: CGFloat = 390
    private var shownID: String { browsingID ?? id }
    private var capture: Capture? { library.capture(shownID) }

    var body: some View {
        Group {
            if let capture {
                let card = MemoryReading.present(capture)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Button { original = true } label: {
                            Group {
                                if let image = library.image(capture) ?? library.thumbnail(capture) {
                                    Image(uiImage: image).resizable().scaledToFill()
                                } else {
                                    Rectangle().fill(NativeTheme.canvas)
                                        .overlay { Image(systemName: "photo").foregroundStyle(NativeTheme.accent) }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 420)
                            .clipped()
                            .overlay(alignment: .top) {
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.486, green: 0.227, blue: 0.929).opacity(0.85),
                                        Color(red: 0.055, green: 0.647, blue: 0.643).opacity(0.45),
                                        Color(red: 0.925, green: 0.227, blue: 0.549).opacity(0.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .frame(height: 160)
                                .allowsHitTesting(false)
                            }
                            .modifier(HeroMatch(namespace: hero, id: shownID))
                            .accessibilityLabel("הצילום")
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 0) {
                                Text(card.title)
                                    .font(.title2.bold())
                                    .foregroundStyle(NativeTheme.title)
                                    .lineLimit(3)
                                Spacer(minLength: 0)
                            }
                            if let fact = fact(card) {
                                Text(fact)
                                    .font(.body)
                                    .foregroundStyle(NativeTheme.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            cloudLinks(capture)
                            suggestedActions(capture, card: card)
                            Button("פעולות מהצילום") { showActions = true }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("capture.actions")
                            Button { showText.toggle() } label: {
                                HStack {
                                    Text("הצג טקסט").font(.body.weight(.semibold)).foregroundStyle(NativeTheme.ink)
                                    Spacer()
                                    Image(systemName: showText ? "chevron.up" : "chevron.down")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(NativeTheme.secondary)
                                        .accessibilityHidden(true)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("showSavedText")
                            if showText {
                                VStack(alignment: .leading, spacing: 10) {
                                    if !capture.text.isEmpty {
                                        Text(capture.text)
                                            .font(.body).foregroundStyle(NativeTheme.secondary).textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    Text(recognitionNote(capture)).font(.caption).foregroundStyle(NativeTheme.secondary)
                                    Button("זהה טקסט מחדש") { Task { await library.rerecognize(shownID) } }
                                        .disabled(library.busy)
                                        .accessibilityIdentifier("rereadText")
                                    if library.busy && !library.progress.isEmpty {
                                        HStack(spacing: 8) { ProgressView(); Text(library.progress).font(.subheadline) }
                                    }
                                }
                            }
                            Button {
                                onAsk?(card.title)
                            } label: {
                                Text("שאל על הצילום הזה")
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(AuroraProminentButtonStyle())
                            if onApproved != nil {
                                Button("הבא") {
                                    library.update(shownID) { if $0.reviewedAt == nil { $0.reviewedAt = Date() } }
                                    onApproved?()
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }
                        .padding(20)
                        relatedRow(capture)
                    }
                    .frame(width: max(pageWidth, 1), alignment: .leading)
                }
                .scrollContentBackground(.hidden)
                .background(AuroraField().ignoresSafeArea())
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: DetailWidthKey.self, value: proxy.size.width)
                    }
                }
                .onPreferenceChange(DetailWidthKey.self) { if $0 > 1 { pageWidth = $0 } }
                .sheet(isPresented: $showActions) {
                    ScreenshotActionSheet(draft: ScreenshotActions.draft(for: capture))
                }
                .navigationTitle("")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            library.update(shownID) { $0.isFavorite.toggle() }
                        } label: {
                            Label {
                                Text(capture.isFavorite ? "הסר ממועדפים" : "הוסף למועדפים")
                            } icon: {
                                // The navigation bar flattens its icons and drops grayscale and opacity,
                                // so the two states use two different images: an outline when off,
                                // the full-color 3D star when on.
                                if capture.isFavorite {
                                    BloomGlyph(name: "IconFavorite", side: 22)
                                } else {
                                    Image(systemName: "star")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(NativeTheme.secondary)
                                }
                            }
                        }
                        .sensoryFeedback(.impact(weight: .light), trigger: capture.isFavorite)
                    }
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Button(capture.isArchived ? "החזר לספרייה" : "העבר לארכיון") {
                                if library.update(shownID, change: { $0.isArchived.toggle() }) { onArchived?() }
                            }
                            Menu("נושא") {
                                ForEach(ContentKind.allCases, id: \.self) { kind in
                                    Button(kind.categoryLabel) { library.update(capture.id) { MemoryCorrections.setContent(&$0, kind) } }
                                }
                                Button("בלי נושא") { library.update(capture.id) { MemoryCorrections.setContent(&$0, nil) } }
                            }
                            Menu("כוונה") {
                                ForEach(IntentKind.allCases, id: \.self) { kind in
                                    Button(kind.suggestionLabel) { library.update(capture.id) { MemoryCorrections.setIntent(&$0, kind) } }
                                }
                                Button("לא זה") { library.update(capture.id) { MemoryCorrections.setIntent(&$0, nil) } }
                            }
                            Button("סגור") { dismiss() }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("עוד")
                    }
                }
                .fullScreenCover(isPresented: $original) { OriginalPreview(capture: capture) }
            } else {
                ContentUnavailableView("המקור אינו זמין.", systemImage: "photo")
            }
        }
    }

    /// A link seen as written opens in Safari. A link the model assembled is plain text marked "לבדיקה".
    @ViewBuilder private func cloudLinks(_ capture: Capture) -> some View {
        if let links = capture.currentAIAnalysis?.cloudLinks, !links.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(links, id: \.self) { link in
                    if !link.needsReview, let url = CaptureDetail.openableURL(link.value) {
                        Link(link.value, destination: url)
                            .font(.subheadline)
                            .lineLimit(1)
                            .accessibilityIdentifier("capture.link")
                    } else {
                        HStack(spacing: 8) {
                            Text("לבדיקה")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Capsule().fill(NativeTheme.canvas))
                                .foregroundStyle(NativeTheme.secondary)
                            Text(link.value)
                                .font(.subheadline)
                                .foregroundStyle(NativeTheme.secondary)
                                .lineLimit(1)
                                .textSelection(.enabled)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("capture.linkToReview")
                    }
                }
            }
        }
    }

    static func openableURL(_ value: String) -> URL? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: full), let host = url.host, host.contains(".") else { return nil }
        return url
    }

    private func fact(_ card: MemoryCard) -> String? {
        if !card.summary.isEmpty { return card.summary }
        let bits = [card.category, card.meta.isEmpty ? nil : card.meta].compactMap { $0 }
        let line = bits.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }

    @ViewBuilder private func suggestedActions(_ capture: Capture, card: MemoryCard) -> some View {
        let open = card.understanding.openActions
        if !open.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(open) { action in
                    HStack(spacing: 10) {
                        Text(action.title)
                            .font(.body)
                            .foregroundStyle(NativeTheme.ink)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("אחר כך") {
                            library.update(capture.id) { MemoryCorrections.setAction(&$0, id: action.id, status: .accepted) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button("בוצע") {
                            library.update(capture.id) { MemoryCorrections.setAction(&$0, id: action.id, status: .completed) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(NativeTheme.accentFill)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    @ViewBuilder private func relatedRow(_ capture: Capture) -> some View {
        let keys = Set(MemoryReading.collectionKeys(capture))
        let related = library.active.filter { other in
            other.id != capture.id && !keys.isEmpty && !Set(MemoryReading.collectionKeys(other)).isDisjoint(with: keys)
        }.sorted { $0.sourceDate > $1.sourceDate }
        if !related.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("קשורים")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NativeTheme.secondary)
                    .padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(related.prefix(8))) { item in
                            MemoryTile(capture: item) { browsingID = item.id; showText = false }
                                .frame(width: 168)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    private func recognitionNote(_ capture: Capture) -> String {
        switch capture.textStatus {
        case "pending": return "מזהים את הטקסט במכשיר… המקור כבר שמור."
        case "failed": return "הזיהוי לא הושלם. המקור שמור, ואפשר לזהות מחדש."
        case "noText": return "לא נמצא טקסט בתמונה."
        case "complete": return "הטקסט זוהה במכשיר."
        case "reread": return "הטקסט זוהה שוב במכשיר."
        default: return "המקור נשמר."
        }
    }
}

private struct DetailWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 390
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct OriginalPreview: View {
    @EnvironmentObject private var library: NativeLibrary
    @Environment(\.dismiss) private var dismiss
    let capture: Capture
    var body: some View {
        NavigationStack {
            Group {
                if let image = library.image(capture) {
                    ZoomableImage(image: image).accessibilityLabel("המקור: " + capture.title)
                        .onAppear { library.update(capture.id) { $0.viewedAt = Date() } }
                } else {
                    ContentUnavailableView("לא ניתן לפתוח את המקור.", systemImage: "exclamationmark.triangle")
                }
            }.background(Color(uiColor: .systemBackground)).navigationTitle("המקור השמור")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarLeading) { Button("סיום") { dismiss() } } }
        }
    }
}
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    func makeUIView(context: Context) -> ImageScrollView { ImageScrollView(image: image) }
    func updateUIView(_ uiView: ImageScrollView, context: Context) {}
}
final class ImageScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView: UIImageView
    private var lastBounds = CGSize.zero
    init(image: UIImage) {
        imageView = UIImageView(image: image)
        super.init(frame: .zero)
        delegate = self; minimumZoomScale = 1; maximumZoomScale = 5
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastBounds && bounds.width > 0 && bounds.height > 0 {
            lastBounds = bounds.size
            setZoomScale(1, animated: false)
            imageView.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
        }
    }
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
}
