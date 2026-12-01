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
    @State private var browsingID: String?
    private var shownID: String { browsingID ?? id }
    private var capture: Capture? { library.capture(shownID) }

    var body: some View {
        Group {
            if let capture {
                let card = MemoryReading.present(capture)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Button { original = true } label: {
                            Group {
                                if let image = library.image(capture) ?? library.thumbnail(capture) {
                                    Image(uiImage: image).resizable().scaledToFill()
                                } else {
                                    RoundedRectangle(cornerRadius: 24).fill(NativeTheme.mint)
                                        .overlay { Image(systemName: "photo").foregroundStyle(NativeTheme.accent) }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 280)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .modifier(ParallaxTilt())
                            .modifier(HeroMatch(namespace: hero, id: shownID))
                            .depthCard(radius: 24)
                            .accessibilityLabel("הצילום")
                        }
                        .buttonStyle(.plain)
                        Text(card.title).font(.title.bold()).foregroundStyle(NativeTheme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !card.summary.isEmpty {
                            Text(card.summary).font(.body).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        HStack(spacing: 8) {
                            contentMenu(capture, card: card)
                            Text(card.meta).font(.subheadline).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        intentMenu(capture, card: card)
                        relatedRow(capture)
                        Button { showText.toggle() } label: {
                            HStack {
                                Text("הצג טקסט").font(.headline).foregroundStyle(NativeTheme.ink)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .rotationEffect(.degrees(showText ? 180 : 0))
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("showSavedText")
                        if showText {
                            VStack(alignment: .leading, spacing: 10) {
                                if !capture.text.isEmpty {
                                    Text(capture.text)
                                        .font(.body).foregroundStyle(.secondary).textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                Text(recognitionNote(capture)).font(.caption).foregroundStyle(.secondary)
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
                            Label("שאל על הצילום הזה", systemImage: "plus")
                                .frame(maxWidth: .infinity, minHeight: 52)
                        }
                        .buttonStyle(.borderedProminent)
                        if onApproved != nil {
                            Button("הבא") {
                                library.update(shownID) { if $0.reviewedAt == nil { $0.reviewedAt = Date() } }
                                onApproved?()
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    .padding(20)
                }
                .background(NativeTheme.canvas)
                .navigationTitle("הזיכרון")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            library.update(shownID) { $0.isFavorite.toggle() }
                        } label: {
                            Label {
                                Text(capture.isFavorite ? "הסר ממועדפים" : "הוסף למועדפים")
                            } icon: {
                                BloomGlyph(name: "IconFavorite", side: 22).opacity(capture.isFavorite ? 1 : 0.45)
                            }
                        }
                        .sensoryFeedback(.impact(weight: .light), trigger: capture.isFavorite)
                    }
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            Button(capture.isArchived ? "החזר לספרייה" : "העבר לארכיון") {
                                if library.update(shownID, change: { $0.isArchived.toggle() }) { onArchived?() }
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

    @ViewBuilder private func contentMenu(_ capture: Capture, card: MemoryCard) -> some View {
        let shown = card.understanding.shownContent
        let manual = capture.hasManualCollection ? capture.collection : nil
        if shown != nil || manual != nil {
            Menu {
                ForEach(ContentKind.allCases, id: \.self) { kind in
                    Button(kind.categoryLabel) { library.update(capture.id) { MemoryCorrections.setContent(&$0, kind) } }
                }
                Button("בלי נושא") { library.update(capture.id) { MemoryCorrections.setContent(&$0, nil) } }
            } label: {
                HStack(spacing: 4) {
                    BloomCategoryMark(label: shown?.categoryLabel ?? manual ?? "", side: 16)
                    Text(shown?.categoryLabel ?? manual ?? "")
                        .font(.caption.weight(.bold))
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(NativeTheme.mint, in: Capsule())
                .foregroundStyle(NativeTheme.accent)
            }
        }
    }

    @ViewBuilder private func intentMenu(_ capture: Capture, card: MemoryCard) -> some View {
        if let suggestion = card.understanding.suggestedIntent {
            intentChoices(capture, title: "אולי " + suggestion.kind.suggestionLabel)
        } else if let chosen = card.understanding.intentOverride {
            intentChoices(capture, title: "סימנת: " + chosen.suggestionLabel)
        }
    }

    private func intentChoices(_ capture: Capture, title: String) -> some View {
        Menu {
            ForEach(IntentKind.allCases, id: \.self) { kind in
                Button(kind.suggestionLabel) { library.update(capture.id) { MemoryCorrections.setIntent(&$0, kind) } }
            }
            Button("לא זה") { library.update(capture.id) { MemoryCorrections.setIntent(&$0, nil) } }
        } label: {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(NativeTheme.accent)
        }
    }

    @ViewBuilder private func relatedRow(_ capture: Capture) -> some View {
        let keys = Set(MemoryReading.collectionKeys(capture))
        let related = library.active.filter { other in
            other.id != capture.id && !keys.isEmpty && !Set(MemoryReading.collectionKeys(other)).isDisjoint(with: keys)
        }.sorted { $0.sourceDate > $1.sourceDate }
        if !related.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("קשורים").font(.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Array(related.prefix(8))) { item in
                            MemoryTile(capture: item) { browsingID = item.id; showText = false }
                                .frame(width: 140)
                        }
                    }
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
