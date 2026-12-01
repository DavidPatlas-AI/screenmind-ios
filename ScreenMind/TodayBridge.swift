import ActivityKit
import Foundation
import UserNotifications
import WidgetKit

/// Picks what the widget should offer today: a recipe to cook, a price to check,
/// a task that is due, an idea to continue, something forgotten.
enum TodayPlanner {
    static let limit = 6
    private static let rest: TimeInterval = 20 * 3600

    static func item(capture: Capture, action: SuggestedAction) -> TodayItem {
        let card = MemoryReading.present(capture)
        switch action.kind {
        case .cookThis:
            return TodayItem(id: capture.id + ":" + action.id, captureID: capture.id, actionID: action.id,
                             kind: .cook, title: card.title, detail: "מתכון לבשל היום", dueAt: nil)
        case .rememberPrice:
            var detail = "לבדוק מחיר"
            if let price = action.payload["price"] {
                switch action.payload["currency"] {
                case "USD": detail += " · $" + price
                case "EUR": detail += " · €" + price
                default: detail += " · " + price + " ₪"
                }
            }
            return TodayItem(id: capture.id + ":" + action.id, captureID: capture.id, actionID: action.id,
                             kind: .price, title: card.title, detail: detail, dueAt: nil)
        default:
            return TodayItem(id: capture.id + ":" + action.id, captureID: capture.id, actionID: action.id,
                             kind: .task, title: card.title, detail: action.title, dueAt: action.dueAt)
        }
    }

    static func items(from captures: [Capture], now: Date = Date()) -> [TodayItem] {
        var result: [TodayItem] = []
        var used: Set<String> = []
        func push(_ item: TodayItem) {
            guard result.count < limit, !used.contains(item.captureID) else { return }
            used.insert(item.captureID)
            result.append(item)
        }
        let active = captures.filter { !$0.isArchived }
        func rested(_ capture: Capture) -> Bool {
            capture.lastResurfacedAt.map { now.timeIntervalSince($0) > rest } ?? true
        }

        for row in TodayBoard.actions(active) {
            push(item(capture: row.capture, action: row.action))
        }

        let tasks = active
            .filter { $0.hasTask && $0.taskCompletedAt == nil && rested($0) }
            .sorted { ($0.taskDueAt ?? .distantFuture) < ($1.taskDueAt ?? .distantFuture) }
        for capture in tasks.prefix(2) {
            let title = capture.taskTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            push(TodayItem(id: capture.id + ":task", captureID: capture.id, actionID: nil, kind: .task,
                           title: title.isEmpty ? MemoryReading.present(capture).title : title,
                           detail: dueLabel(capture.taskDueAt, now: now), dueAt: capture.taskDueAt))
        }

        let ideas = active.filter { capture in
            guard rested(capture) else { return false }
            let intent = MemoryReading.present(capture).understanding.effectiveIntent
            return intent == .projectIdea || capture.intent == .inspiration
        }
        .sorted { $0.sourceDate > $1.sourceDate }
        for capture in ideas.prefix(2) {
            push(TodayItem(id: capture.id + ":idea", captureID: capture.id, actionID: nil, kind: .idea,
                           title: MemoryReading.present(capture).title, detail: "להמשיך את הרעיון", dueAt: nil))
        }

        for capture in TodayBoard.forgotten(active, now: now).prefix(2) {
            let days = Int(now.timeIntervalSince(capture.sourceDate) / 86_400)
            push(TodayItem(id: capture.id + ":resurface", captureID: capture.id, actionID: nil, kind: .resurface,
                           title: MemoryReading.present(capture).title, detail: "נשמר לפני \(days) ימים", dueAt: nil))
        }
        return result
    }

    static func dueLabel(_ due: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let due else { return "משימה פתוחה" }
        if due < now, !calendar.isDate(due, inSameDayAs: now) { return "באיחור" }
        if calendar.isDate(due, inSameDayAs: now) { return "להיום" }
        return "עד " + MemoryText.hebrewDate(due)
    }
}

/// Keeps the widget's snapshot in step with the library, and applies the taps
/// people made on the widget while the app was closed.
@MainActor enum TodayBridge {
    private static var pending: Task<Void, Never>?

    static func schedule(_ library: NativeLibrary) {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            sync(library)
        }
    }

    static func sync(_ library: NativeLibrary) {
        applyResolutions(library)
        let items = TodayPlanner.items(from: library.captures)
        let total = library.active.count
        let current = TodayStore.load()
        guard current.items != items || current.total != total else { return }
        TodayStore.save(TodaySnapshot(items: items, total: total, updatedAt: Date()))
        WidgetCenter.shared.reloadTimelines(ofKind: TodayStore.widgetKind)
    }

    static func applyResolutions(_ library: NativeLibrary) {
        let list = TodayStore.resolutions()
        guard !list.isEmpty else { return }
        TodayStore.clearResolutions()
        for resolution in list where library.capture(resolution.captureID) != nil {
            library.update(resolution.captureID) { capture in
                switch (resolution.outcome, resolution.actionID) {
                case (.done, let action?):
                    MemoryCorrections.setAction(&capture, id: action, status: .completed, at: resolution.at)
                case (.later, let action?):
                    MemoryCorrections.setAction(&capture, id: action, status: .accepted, at: resolution.at)
                case (.done, nil) where resolution.kind == .task:
                    capture.taskCompletedAt = resolution.at
                default:
                    MemoryCorrections.noteResurfaced(&capture, at: resolution.at)
                }
            }
        }
    }
}

/// Live Activities for an active reminder. The personal build ships without the
/// widget extension, so it has nowhere to draw one and the button stays hidden.
@MainActor enum LiveReminder {
    static var available: Bool {
        #if SCREENMIND_PERSONAL
        return false
        #else
        return ActivityAuthorizationInfo().areActivitiesEnabled
        #endif
    }

    static func isRunning(itemID: String) -> Bool {
        Activity<ReminderActivityAttributes>.activities.contains { activity in
            activity.attributes.itemID == itemID && activity.activityState == .active
        }
    }

    static func start(_ item: TodayItem, minutes: Int) throws {
        let due = Date().addingTimeInterval(TimeInterval(max(minutes, 1) * 60))
        let attributes = ReminderActivityAttributes(captureID: item.captureID, itemID: item.id, symbol: item.kind.symbol)
        let state = ReminderActivityAttributes.ContentState(title: item.title, detail: item.kind.verb, dueAt: due, done: false)
        _ = try Activity.request(
            attributes: attributes,
            content: ActivityContent(state: state, staleDate: due.addingTimeInterval(3600)),
            pushType: nil
        )
        let identifier = "rembloom.live." + item.id
        Task {
            let center = UNUserNotificationCenter.current()
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let content = UNMutableNotificationContent()
            content.title = item.kind.verb
            content.body = item.title
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(60, due.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }

    static func end(itemID: String) async {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rembloom.live." + itemID])
        for activity in Activity<ReminderActivityAttributes>.activities where activity.attributes.itemID == itemID {
            var state = activity.content.state
            state.done = true
            state.detail = "בוצע"
            await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .immediate)
        }
    }
}
