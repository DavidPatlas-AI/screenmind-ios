import ActivityKit
import AppIntents
import Foundation

/// What the home and lock screen widget shows: a few things worth doing today.
/// The app writes it into the App Group; the widget only reads it and records taps.
struct TodayItem: Codable, Hashable, Identifiable, Sendable {
    enum Kind: String, Codable, Hashable, Sendable {
        case cook, price, idea, task, resurface

        var symbol: String {
            switch self {
            case .cook: return "fork.knife"
            case .price: return "tag"
            case .idea: return "lightbulb"
            case .task: return "checklist"
            case .resurface: return "clock.arrow.circlepath"
            }
        }

        var verb: String {
            switch self {
            case .cook: return "לבשל"
            case .price: return "לבדוק מחיר"
            case .idea: return "להמשיך רעיון"
            case .task: return "לעשות"
            case .resurface: return "לחזור לזה"
            }
        }
    }

    var id: String
    var captureID: String
    var actionID: String?
    var kind: Kind
    var title: String
    var detail: String
    var dueAt: Date?
}

struct TodayResolution: Codable, Hashable, Sendable {
    enum Outcome: String, Codable, Hashable, Sendable { case done, later }
    var itemID: String
    var captureID: String
    var actionID: String?
    var kind: TodayItem.Kind
    var outcome: Outcome
    var at: Date
}

struct TodaySnapshot: Codable, Hashable, Sendable {
    var items: [TodayItem]
    var total: Int
    var updatedAt: Date

    static let empty = TodaySnapshot(items: [], total: 0, updatedAt: Date(timeIntervalSince1970: 0))
}

enum TodayStore {
    static let widgetKind = "RembloomToday"
    private static let snapshotName = "today-widget.json"
    private static let resolutionsName = "today-resolutions.json"

    /// The App Group folder. The unsigned simulator and the personal build have no
    /// App Group, so the app falls back to its own folder there (no widget ships with them).
    static func directory() -> URL? {
        if let shared = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Vault.groupID) {
            return shared
        }
        #if DEBUG || SCREENMIND_PERSONAL
        if !Vault.runsInsideAppExtension {
            return try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        }
        #endif
        return nil
    }

    static func load() -> TodaySnapshot {
        guard let url = directory()?.appendingPathComponent(snapshotName),
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(TodaySnapshot.self, from: data) else { return .empty }
        return snapshot
    }

    @discardableResult static func save(_ snapshot: TodaySnapshot) -> Bool {
        guard let url = directory()?.appendingPathComponent(snapshotName),
              let data = try? JSONEncoder().encode(snapshot) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    static func resolutions() -> [TodayResolution] {
        guard let url = directory()?.appendingPathComponent(resolutionsName),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([TodayResolution].self, from: data) else { return [] }
        return list
    }

    static func clearResolutions() {
        guard let url = directory()?.appendingPathComponent(resolutionsName) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Called from a widget or Live Activity button. Hides the item at once and leaves a
    /// note the app applies to the library the next time it opens.
    static func resolve(itemID: String, outcome: TodayResolution.Outcome, now: Date = Date()) {
        var snapshot = load()
        guard let item = snapshot.items.first(where: { $0.id == itemID }) else { return }
        snapshot.items.removeAll { $0.id == itemID }
        snapshot.updatedAt = now
        save(snapshot)
        record(TodayResolution(itemID: item.id, captureID: item.captureID, actionID: item.actionID,
                               kind: item.kind, outcome: outcome, at: now))
    }

    static func resolve(captureID: String, outcome: TodayResolution.Outcome, now: Date = Date()) {
        let snapshot = load()
        if let item = snapshot.items.first(where: { $0.captureID == captureID }) {
            resolve(itemID: item.id, outcome: outcome, now: now)
        }
    }

    private static func record(_ resolution: TodayResolution) {
        guard let url = directory()?.appendingPathComponent(resolutionsName) else { return }
        var list = resolutions()
        list.removeAll { $0.itemID == resolution.itemID }
        list.append(resolution)
        if list.count > 200 { list.removeFirst(list.count - 200) }
        if let data = try? JSONEncoder().encode(list) { try? data.write(to: url, options: .atomic) }
    }
}

/// A reminder the user started from "היום שלי". It counts down on the lock screen
/// and in the Dynamic Island.
struct ReminderActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var detail: String
        var dueAt: Date
        var done: Bool
    }

    var captureID: String
    var itemID: String
    var symbol: String
}

/// "סיימתי" on the Live Activity. Runs in the app process, ends the activity, and
/// marks the matching widget item as done.
struct EndReminderIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "סיימתי"

    @Parameter(title: "תזכורת")
    var itemID: String

    init() {}

    init(itemID: String) {
        self.itemID = itemID
    }

    func perform() async throws -> some IntentResult {
        for activity in Activity<ReminderActivityAttributes>.activities where activity.attributes.itemID == itemID {
            var state = activity.content.state
            state.done = true
            state.detail = "בוצע"
            await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(4)))
        }
        TodayStore.resolve(itemID: itemID, outcome: .done)
        return .result()
    }
}
