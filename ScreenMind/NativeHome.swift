import SwiftUI
import PhotosUI
struct NativeHome: View {
    @EnvironmentObject private var library: NativeLibrary
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @State private var picker: [PhotosPickerItem] = []
    @State private var selected: Capture?
    @State private var review = false
    @State private var reviewIDs: [String]?
    @State private var reviewAfterImport = false
    @State private var cleanup: CaptureSelection?
    @State private var settings = false
    private enum ScanPrompt { case short, album }
    @State private var scanPrompt: ScanPrompt?
    @State private var galleryFilter: String?
    @State private var galleryKeyword: String?
    @State private var askDraft = ""
    @State private var askNonce = 0
    @State private var brainTopic: String?
    @State private var widgetGallery = false
    @Namespace private var hero
    var body: some View {
        TabView(selection: $tab) {
            tabPage(tag: 0) { gallery.toolbar { toolbar } }
                .tabItem { Label("הזיכרון", image: tab == 0 ? "V3TabMemoryOn" : "V3TabMemory") }.tag(0)
            tabPage(tag: 1) {
                CollectionsGalleryView(open: { selected = $0 }, focus: $brainTopic).toolbar { toolbar }
            }.tabItem { Label("האוספים", image: tab == 1 ? "V3TabCollectionsOn" : "V3TabCollections") }.tag(1)
            tabPage(tag: 2) {
                AskMemoryView(
                    open: { selected = $0 },
                    draft: askDraft,
                    nonce: askNonce,
                    onOpenTopic: { name in
                        brainTopic = name
                        tab = 1
                    }
                ).toolbar { toolbar }
            }.tabItem { Label("המוח", image: tab == 2 ? "V3TabBrainOn" : "V3TabBrain") }.tag(2)
            tabPage(tag: 3) {
                TodayMemoryView(open: { selected = $0 }).toolbar { toolbar }
            }.tabItem { Label("היום שלי", image: tab == 3 ? "V3TabTodayOn" : "V3TabToday") }.tag(3)
        }
        .tint(NativeTheme.lime)
        .onAppear {
            GlassTabBar.install()
            if UITestLaunch.widgetGallery { widgetGallery = true }
        }
        .sensoryFeedback(.selection, trigger: tab)
        .overlay { FirstRunTour() }
        .overlay { BloomSplash() }
        .privacySensitive()
        .overlay {
            if scenePhase != .active {
                ZStack {
                    Color(uiColor: .systemBackground).ignoresSafeArea()
                    VStack(spacing: 12) {
                        Image(systemName: "lock.shield").font(.largeTitle)
                        Text("ScreenMind").font(.headline)
                    }.foregroundStyle(.secondary)
                }.accessibilityHidden(true)
            }
        }
        .modifier(InnovationHooks(selected: $selected, tab: $tab))
        .onChange(of: picker) { _, items in
            guard !items.isEmpty else { return }
            Task { await library.importPicker(items); picker = [] }
        }
        .sheet(item: $selected) { capture in
            NavigationStack {
                CaptureDetail(id: capture.id, onAsk: { question in
                    askDraft = question
                    askNonce += 1
                    selected = nil
                    tab = 2
                })
            }
            .glassSheet()
        }
        .sheet(isPresented: $review) { NavigationStack { NativeReviewView(requestedIDs: reviewIDs) } }
        .sheet(item: $cleanup) { selection in CleanupView(ids: selection.ids) }
        .sheet(isPresented: $settings) {
            NativeSettingsView(
                open: { capture in settings = false; selected = capture },
                cleanupSelection: { cleanup = CaptureSelection(ids: $0) },
                onScan: { scanPrompt = .short },
                onScanAll: { scanPrompt = .album }
            )
        }
        .onChange(of: library.albumScan.finishedToken) { _, token in
            if token > 0 { tab = 0 }
        }
        .sheet(item: $library.report, onDismiss: {
            if reviewAfterImport { reviewAfterImport = false; review = true }
        }) { report in
            NavigationStack {
                VStack(spacing: 22) {
                    Image(systemName: report.saved > 0 ? "checkmark.seal" : "tray")
                        .font(.system(size: 52, weight: .light)).foregroundStyle(NativeTheme.accent).accessibilityHidden(true)
                    Text(report.saved > 0 ? "המקורות נשמרו." : "הסריקה הסתיימה.").font(.title2.bold())
                    Text("\(report.saved) צילומים חדשים · \(report.duplicates) כבר היו בארכיון")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if report.failures > 0 { Text("\(report.failures) קבצים לא נקלטו. אפשר לבחור אותם ולנסות שוב.").foregroundStyle(.orange) }
                    Text("הצילומים זמינים בספרייה ובנושאים האוטומטיים. אין צורך לאשר כל צילום. שום צילום לא נמחק מהתמונות.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if !report.reviewIDs.isEmpty {
                        Button("סקירה ידנית (רשות)") {
                            reviewIDs = report.reviewIDs
                            reviewAfterImport = true
                            library.report = nil
                        }.buttonStyle(.bordered).controlSize(.large)
                    }
                    Button("סיום") { library.report = nil }.buttonStyle(.borderedProminent).controlSize(.large)
                }.padding(28).navigationTitle("נשמר, לא נמחק").navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
            .glassSheet()
        }
        .alert("לא הצלחנו להשלים את הפעולה", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
            Button("הבנתי", role: .cancel) { library.error = nil }
        } message: { Text(library.error ?? "") }
        .sheet(isPresented: Binding(get: { library.reviewSpaceCaptures }, set: { library.reviewSpaceCaptures = $0 })) {
            NavigationStack {
                List(library.captures.filter { library.spaceOffer?.captureIDs.contains($0.id) == true }) { capture in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(capture.title)
                        Text(capture.text).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .navigationTitle("צילומים חדשים")
                .toolbar { ToolbarItem(placement: .topBarLeading) { Button("סיום") { library.reviewSpaceCaptures = false } } }
            }
        }
        .confirmationDialog(
            scanPrompt == .album ? "לסרוק את כל האלבום?" : "סריקה רק של הצילומים שתאפשר",
            isPresented: Binding(get: { scanPrompt != nil }, set: { if !$0 { scanPrompt = nil } }),
            titleVisibility: .visible
        ) {
            if scanPrompt == .album {
                Button("סרוק הכול") { Task { await library.scanAllScreenshots() } }
            } else {
                Button("אפשר גישה וסרוק") { Task { await library.scanScreenshots() } }
            }
            Button("ביטול") { scanPrompt = nil }
        } message: {
            Text(scanPrompt == .album
                 ? "כל צילומי המסך שהגישה מאפשרת. הסריקה רצה בסבבים קטנים, ואפשר להשהות. סגירה באמצע ממשיכה בפתיחה הבאה. הטקסט נשמר במכשיר עם עותק מוקטן. שום צילום לא נמחק בשלב הזה."
                 : "אפשר לאשר גישה מוגבלת. בסבב נשמרים עד 20 צילומים חדשים מתוך 100 האחרונים הנגישים. מקור מ־iCloud עשוי לדרוש הורדה. לא תתבצע מחיקה.")
        }
        .fullScreenCover(isPresented: $widgetGallery) {
            WidgetGalleryPreview()
        }
    }

    /// The bars sit on each screen inside the stack, so a push keeps them and the
    /// content can scroll clear. On the `TabView` they would cover the tab bar.
    private func tabPage<Content: View>(tag: Int, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            // No bottom padding on the frame: that cut every screen off in a hard line
            // above the tab bar. The screens pad their own scroll content instead,
            // so rows scroll under the floating bar and the last one still clears it.
            content()
                .screenMindBars()
                .contentMargins(.bottom, 16, for: .scrollContent)
                .overlay(alignment: .top) {
                    // Content fades out under the + and settings buttons instead of
                    // sliding beneath them as a readable card.
                    LinearGradient(colors: [NativeTheme.canvas.opacity(0.92), NativeTheme.canvas.opacity(0)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 64)
                        .ignoresSafeArea(edges: .top)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .background(AuroraField().ignoresSafeArea())
        }
        // Clear at the top, dark glass once content scrolls under it, so the + and
        // settings buttons never sit on top of a card.
        .toolbarBackground(.automatic, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .modifier(TabSettle(active: tab == tag))
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            PhotosPicker(selection: $picker, maxSelectionCount: 20, matching: .images, preferredItemEncoding: .current) {
                Label { Text("שמור צילומים") } icon: { BloomGlyph(name: "IconAdd", side: 22) }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }.disabled(library.busy || library.albumScan.status == .running)
        }
        ToolbarItem(placement: .topBarLeading) {
            Button { settings = true } label: {
                Label { Text("הגדרות ופרטיות") } icon: { BloomGlyph(name: "IconSettings", side: 22) }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
    }
    private var gallery: some View {
        MemoryGallery(
            filter: $galleryFilter,
            keyword: $galleryKeyword,
            hero: hero,
            onSearch: { tab = 2 },
            onAsk: { question in
                askDraft = question
                askNonce += 1
                tab = 2
            },
            onScan: { scanPrompt = .short },
            onScanAll: { scanPrompt = .album }
        )
    }

}
struct CaptureTile: View {
    @EnvironmentObject private var library: NativeLibrary
    let capture: Capture
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let image = library.thumbnail(capture) { Image(uiImage: image).resizable().scaledToFill() }
                        else { Rectangle().fill(Color.secondary.opacity(0.12)).overlay { Image(systemName: "photo").foregroundStyle(.secondary) } }
                    }.frame(height: 165).clipped()
                    if selected {
                        Image(systemName: "checkmark.circle.fill").font(.title2).symbolRenderingMode(.palette)
                            .foregroundStyle(.white, NativeTheme.accent).padding(10)
                    }
                }
                VStack(alignment: .leading, spacing: 9) {
                    Text(capture.displayTitle).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        Text(capture.effectiveCollection).lineLimit(1)
                        Spacer(minLength: 3)
                        if capture.isFavorite { Image(systemName: "star.fill").foregroundStyle(.orange) }
                    }.font(.caption).foregroundStyle(.secondary)
                }.padding(13)
            }.background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 18)).clipShape(RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityLabel(capture.displayTitle)
            .accessibilityValue(selected ? "נבחר" : capture.effectiveCollection)
    }
}

extension View {
    /// Bars live on the screen itself, inside the navigation stack. That keeps them
    /// after a push, lets lists scroll clear, and leaves a bottom toolbar above the scan bar.
    func screenMindBars() -> some View {
        safeAreaInset(edge: .bottom, spacing: 8) { ScanProgressBar() }
    }
}

struct SpaceOfferBar: View {
    @EnvironmentObject private var library: NativeLibrary
    var body: some View {
        if let offer = library.spaceOffer {
            VStack(alignment: .leading, spacing: 8) {
                Text(offer.headline).font(.headline)
                Text(offer.needsAccess ? offer.question : "המקור נשאר בתמונות. אפשר לעיין בצילומים בלי למחוק אותם.").font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    if offer.needsAccess {
                        Button("אפשר גישה") { Task { await library.allowScreenshotAccess() } }
                    } else {
                        Button("בדוק") { library.reviewSpaceCaptures = true }.disabled(offer.captureIDs.isEmpty)
                    }
                    Button("השאר") { library.declineSpaceOffer() }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(NativeTheme.surface)
            .accessibilityElement(children: .contain)
        }
    }
}

struct ScanProgressBar: View {
    @EnvironmentObject private var library: NativeLibrary
    var body: some View {
        Group {
            if library.albumScan.status == .running {
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: library.albumScan.fraction)
                    Text(library.albumScan.progressLine).font(.subheadline).lineLimit(2)
                        .accessibilityLabel(library.albumScan.progressLine)
                    if library.albumScan.pausing { Text("מסיים את הצילום הנוכחי…").font(.caption).foregroundStyle(.secondary) }
                    HStack {
                        Button("השהה") { library.pauseAlbumScan() }.disabled(library.albumScan.pausing)
                        Button("בטל", role: .destructive) { library.cancelAlbumScan() }.disabled(library.albumScan.pausing)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .modifier(ScanShimmer())
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)
            } else if library.busy && !library.progress.isEmpty {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(library.progress).font(.subheadline).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(NativeTheme.surface, in: Capsule())
                .padding(.horizontal, 16)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(library.progress)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: library.busy)
        .animation(.snappy, value: library.progress)
        .animation(.snappy, value: library.albumScan.status)
    }
}

/// Two steps, once. Skip or finish writes the same flag, so a later launch stays on the gallery.
struct FirstRunTour: View {
    @AppStorage(FirstRunTourStore.key) private var seen = false
    @State private var step = 0

    var body: some View {
        if !seen {
            ZStack {
                Color.black.opacity(0.38).ignoresSafeArea()
                VStack(alignment: .leading, spacing: 14) {
                    Text(step == 0 ? "1 מתוך 2" : "2 מתוך 2")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NativeTheme.accent)
                    Text(step == 0 ? "הזיכרון והאוספים" : "המוח והיום שלי")
                        .font(.title2.bold())
                        .foregroundStyle(NativeTheme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(step == 0
                         ? "הזיכרון הוא הגלריה: כל צילום עם כותרת. האוספים מסדרים לפי נושא, בלי לתייק."
                         : "המוח עונה ממה ששמרת, כאן במכשיר. היום שלי מציע פעולה, ואפשר לדלג.")
                        .font(.body)
                        .foregroundStyle(NativeTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        Button("דלג") { seen = true }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("firstRun.skip")
                        Spacer(minLength: 0)
                        if step == 0 {
                            Button("הבא") { step = 1 }
                                .buttonStyle(.borderedProminent)
                                .accessibilityIdentifier("firstRun.next")
                        } else {
                            Button("בואו נתחיל") { seen = true }
                                .buttonStyle(.borderedProminent)
                                .accessibilityIdentifier("firstRun.done")
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(22)
                .background(NativeTheme.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .depthCard(radius: 28)
                .padding(.horizontal, 24)
                .sensoryFeedback(.selection, trigger: step)
            }
        }
    }
}

/// The tab bar sheen, widget sync and deep links, kept out of `NativeHome.body`
/// so the type checker does not time out on one long modifier chain.
struct InnovationHooks: ViewModifier {
    @EnvironmentObject private var library: NativeLibrary
    @Environment(\.scenePhase) private var scenePhase
    @Binding var selected: Capture?
    @Binding var tab: Int

    func body(content: Content) -> some View {
        content
            .task { TodayBridge.schedule(library) }
            .onChange(of: library.captures) { _, _ in TodayBridge.schedule(library) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { TodayBridge.schedule(library) }
            }
            .onOpenURL { url in openLink(url) }
    }

    /// Links from the widget and the Live Activity: rembloom://capture/<id>, rembloom://today.
    private func openLink(_ url: URL) {
        guard url.scheme == "rembloom" else { return }
        switch url.host {
        case "capture":
            if let capture = library.capture(url.lastPathComponent) { selected = capture } else { tab = 3 }
        case "today":
            tab = 3
        default:
            break
        }
    }
}
