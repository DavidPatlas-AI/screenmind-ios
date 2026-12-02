import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct RembloomWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        ReminderLiveActivity()
    }
}

enum WidgetTheme {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.62, green: 0.86, blue: 0.80, alpha: 1)
            : UIColor(red: 0.07, green: 0.36, blue: 0.33, alpha: 1)
    })
    static let accentFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.16, green: 0.46, blue: 0.42, alpha: 1)
            : UIColor(red: 0.07, green: 0.36, blue: 0.33, alpha: 1)
    })
    static let mint = Color(red: 0.49, green: 0.85, blue: 0.76)
    static let todayURL = URL(string: "rembloom://today")!

    static func link(_ captureID: String) -> URL {
        URL(string: "rembloom://capture/" + captureID) ?? todayURL
    }
}

extension TodaySnapshot {
    static let sample = TodaySnapshot(items: [
        TodayItem(id: "sample-1", captureID: "", actionID: nil, kind: .cook, title: "עוגת שמרים של אמא", detail: "מתכון לבשל היום", dueAt: nil),
        TodayItem(id: "sample-2", captureID: "", actionID: nil, kind: .price, title: "אוזניות אלחוטיות", detail: "לבדוק מחיר · 349 ₪", dueAt: nil),
        TodayItem(id: "sample-3", captureID: "", actionID: nil, kind: .idea, title: "רעיון לאפליקציה", detail: "להמשיך את הרעיון", dueAt: nil)
    ], total: 128, updatedAt: Date())
}

// MARK: Timeline

struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: TodaySnapshot
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: Date(), snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        let stored = TodayStore.load()
        completion(TodayEntry(date: Date(), snapshot: context.isPreview && stored.items.isEmpty ? .sample : stored))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let entry = TodayEntry(date: Date(), snapshot: TodayStore.load())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(3600))))
    }
}

// MARK: Buttons

struct CompleteTodayItemIntent: AppIntent {
    static let title: LocalizedStringResource = "בוצע"

    @Parameter(title: "פריט")
    var itemID: String

    init() {}

    init(itemID: String) {
        self.itemID = itemID
    }

    func perform() async throws -> some IntentResult {
        TodayStore.resolve(itemID: itemID, outcome: .done)
        return .result()
    }
}

struct LaterTodayItemIntent: AppIntent {
    static let title: LocalizedStringResource = "אחר כך"

    @Parameter(title: "פריט")
    var itemID: String

    init() {}

    init(itemID: String) {
        self.itemID = itemID
    }

    func perform() async throws -> some IntentResult {
        TodayStore.resolve(itemID: itemID, outcome: .later)
        return .result()
    }
}

// MARK: Home and lock screen widget

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TodayStore.widgetKind, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackdrop() }
        }
        .configurationDisplayName("מה עושים היום")
        .description("מתכון לבשל, מחיר לבדוק, רעיון להמשיך. מתוך הצילומים שלך, במכשיר.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct WidgetBackdrop: View {
    var body: some View {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.07, green: 0.075, blue: 0.073, alpha: 1)
                : UIColor(red: 0.965, green: 0.957, blue: 0.937, alpha: 1)
        })
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry

    private var items: [TodayItem] { entry.snapshot.items }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: inline
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            case .systemSmall: small
            case .systemLarge: list(limit: 5)
            default: list(limit: 3)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private var inline: some View {
        Label(items.isEmpty ? "הכול רגוע היום" : "\(items.count) דברים לעשות היום", systemImage: "sun.max")
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "sun.max.fill").font(.caption)
                Text("\(items.count)").font(.title3.bold())
            }
        }
        .widgetAccentable()
        .accessibilityLabel("\(items.count) דברים לעשות היום")
        .widgetURL(WidgetTheme.todayURL)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("היום שלי").font(.caption2.weight(.semibold)).widgetAccentable()
            if let first = items.first {
                Label(first.title, systemImage: first.kind.symbol)
                    .font(.headline)
                    .lineLimit(1)
                Text(first.kind.verb + (items.count > 1 ? " · ועוד \(items.count - 1)" : ""))
                    .font(.caption)
                    .lineLimit(1)
            } else {
                Text("הכול רגוע היום").font(.headline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(items.first.map { WidgetTheme.link($0.captureID) } ?? WidgetTheme.todayURL)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "sun.max.fill").foregroundStyle(WidgetTheme.accent)
                Text("היום").font(.caption.weight(.bold)).foregroundStyle(WidgetTheme.accent)
            }
            if let first = items.first {
                Image(systemName: first.kind.symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(WidgetTheme.accent)
                Text(first.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(first.detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    actionButtons(first)
                }
            } else {
                Spacer(minLength: 0)
                Text("הכול רגוע. כשיהיה מתכון, מחיר או רעיון, הם יופיעו כאן.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(items.first.map { WidgetTheme.link($0.captureID) } ?? WidgetTheme.todayURL)
    }

    private func list(limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sun.max.fill").foregroundStyle(WidgetTheme.accent)
                Text("מה עושים היום").font(.subheadline.weight(.bold))
                Spacer(minLength: 0)
                Text("\(entry.snapshot.total) זיכרונות").font(.caption2).foregroundStyle(.secondary)
            }
            if items.isEmpty {
                Spacer(minLength: 0)
                Text("הכול רגוע. כשיהיה מתכון, מחיר או רעיון, הם יופיעו כאן.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                ForEach(Array(items.prefix(limit))) { item in
                    row(item)
                }
                Spacer(minLength: 0)
            }
        }
        .widgetURL(WidgetTheme.todayURL)
    }

    private func row(_ item: TodayItem) -> some View {
        HStack(spacing: 8) {
            Link(destination: WidgetTheme.link(item.captureID)) {
                HStack(spacing: 8) {
                    Image(systemName: item.kind.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WidgetTheme.accent)
                        .frame(width: 28, height: 28)
                        .background(WidgetTheme.accent.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(item.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            actionButtons(item)
        }
    }

    @ViewBuilder private func actionButtons(_ item: TodayItem) -> some View {
        Button(intent: LaterTodayItemIntent(itemID: item.id)) {
            Image(systemName: "clock")
                .font(.caption.weight(.semibold))
                .frame(width: 30, height: 30)
                .background(Color.primary.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("אחר כך: \(item.title)")
        Button(intent: CompleteTodayItemIntent(itemID: item.id)) {
            Image(systemName: "checkmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(WidgetTheme.accentFill, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("בוצע: \(item.title)")
    }
}

// MARK: Live Activity

struct ReminderLiveActivity: Widget {
    static func countdown(_ state: ReminderActivityAttributes.ContentState) -> Text {
        if state.done { return Text("בוצע") }
        let now = Date()
        return Text(timerInterval: now...max(state.dueAt, now.addingTimeInterval(1)), countsDown: true)
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ReminderActivityAttributes.self) { context in
            ReminderLockScreenView(context: context)
                .activityBackgroundTint(Color(red: 0.06, green: 0.16, blue: 0.14).opacity(0.88))
                .activitySystemActionForegroundColor(WidgetTheme.mint)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.attributes.symbol)
                        .font(.title2)
                        .foregroundStyle(WidgetTheme.mint)
                        .accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Self.countdown(context.state)
                        .font(.title3.monospacedDigit())
                        .frame(maxWidth: 84)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.detail).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if !context.state.done {
                            Button(intent: EndReminderIntent(itemID: context.attributes.itemID)) {
                                Label("סיימתי", systemImage: "checkmark")
                            }
                            .tint(WidgetTheme.mint)
                        }
                    }
                    .environment(\.layoutDirection, .rightToLeft)
                }
            } compactLeading: {
                Image(systemName: context.attributes.symbol)
                    .foregroundStyle(WidgetTheme.mint)
            } compactTrailing: {
                Self.countdown(context.state)
                    .font(.caption2.monospacedDigit())
                    .frame(maxWidth: 46)
            } minimal: {
                Image(systemName: "bell.fill")
                    .foregroundStyle(WidgetTheme.mint)
            }
            .widgetURL(WidgetTheme.link(context.attributes.captureID))
            .keylineTint(WidgetTheme.mint)
        }
    }
}

struct ReminderLockScreenView: View {
    let context: ActivityViewContext<ReminderActivityAttributes>

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: context.attributes.symbol)
                .font(.title2)
                .foregroundStyle(WidgetTheme.mint)
                .frame(width: 44, height: 44)
                .background(WidgetTheme.mint.opacity(0.18), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(context.state.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(context.state.detail)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                ReminderLiveActivity.countdown(context.state)
                    .font(.title3.monospacedDigit().bold())
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 96)
                if !context.state.done {
                    Button(intent: EndReminderIntent(itemID: context.attributes.itemID)) {
                        Text("סיימתי").font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(WidgetTheme.mint)
                }
            }
        }
        .padding(16)
        .environment(\.layoutDirection, .rightToLeft)
        .widgetURL(WidgetTheme.link(context.attributes.captureID))
    }
}
