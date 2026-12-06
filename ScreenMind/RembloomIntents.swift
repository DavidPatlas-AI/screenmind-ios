import AppIntents
import Foundation

/// Answers and actions Siri can run inside the main app. There is no Intents extension.
enum RembloomShortcuts {
    static func ask(_ question: String, captures: [Capture]) -> String {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "כתוב שאלה על הצילומים." }
        let answer = MemoryAsk.answer(question: trimmed, captures: captures)
        let titles = captures.filter { answer.ids.contains($0.id) }.prefix(3).map(\.title)
        let spoken = titles.isEmpty ? answer.sentence : answer.sentence + " " + titles.joined(separator: ", ")
        return String(spoken.prefix(240))
    }

    static func dueToday(captures: [Capture], now: Date = Date(), calendar: Calendar = .current) -> String {
        var lines = TodayBoard.actions(captures).map(\.action.title)
        for capture in captures where !capture.isArchived {
            guard let due = capture.taskDueAt, calendar.isDate(due, inSameDayAs: now) else { continue }
            let title = (capture.taskTitle ?? capture.title).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !lines.contains(title) else { continue }
            lines.append(title)
        }
        guard !lines.isEmpty else { return "הכול רגוע בינתיים." }
        return "היום: " + lines.prefix(4).joined(separator: " · ")
    }

    /// The newest screenshot PhotoKit already sorted to the front.
    static func newestIdentifier(_ identifiers: [String]) -> String? {
        identifiers.first
    }

    @MainActor static func saveLastScreenshot() async -> String {
        let status = await PhotoService.permission()
        guard status == .authorized || status == .limited else {
            return "צריך לאשר גישה לתמונות כדי לשמור את הצילום האחרון."
        }
        guard let asset = (try? PhotoService.screenshots(limit: 1))?.first else {
            return "אין צילום מסך חדש לשמור."
        }
        do {
            let vault = try Vault()
            let (bytes, name) = try await PhotoService.original(asset)
            _ = try vault.save(
                data: bytes, name: name, photoIdentifier: asset.localIdentifier,
                source: "shortcut", photoCreationDate: asset.creationDate
            )
            return "הצילום האחרון נשמר ב־Rembloom."
        } catch {
            return error.localizedDescription
        }
    }
}

struct AskRembloomIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Rembloom"
    static let description = IntentDescription("שואל את הזיכרון על הצילומים שנשמרו במכשיר.")
    static let openAppWhenRun = false

    @Parameter(title: "שאלה")
    var question: String

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let captures = (try? Vault().all()) ?? []
        return .result(dialog: IntentDialog(stringLiteral: RembloomShortcuts.ask(question, captures: captures)))
    }
}

struct SaveLastScreenshotIntent: AppIntent {
    static let title: LocalizedStringResource = "Save last screenshot"
    static let description = IntentDescription("שומר את צילום המסך האחרון לתוך Rembloom.")
    static let openAppWhenRun = true

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = await RembloomShortcuts.saveLastScreenshot()
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct DueTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "What's due today"
    static let description = IntentDescription("מה מחכה היום מתוך הצילומים שנשמרו.")
    static let openAppWhenRun = false

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let captures = (try? Vault().all()) ?? []
        return .result(dialog: IntentDialog(stringLiteral: RembloomShortcuts.dueToday(captures: captures)))
    }
}

struct RembloomAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskRembloomIntent(),
            phrases: [
                "Ask \(.applicationName) \(\.$question)",
                "שאל את \(.applicationName) \(\.$question)"
            ],
            shortTitle: "Ask Rembloom",
            systemImageName: "brain.head.profile"
        )
        AppShortcut(
            intent: SaveLastScreenshotIntent(),
            phrases: [
                "Save last screenshot with \(.applicationName)",
                "שמור צילום מסך ב־\(.applicationName)"
            ],
            shortTitle: "Save last screenshot",
            systemImageName: "photo"
        )
        AppShortcut(
            intent: DueTodayIntent(),
            phrases: [
                "What's due today in \(.applicationName)",
                "מה לעשות היום ב־\(.applicationName)"
            ],
            shortTitle: "What's due today",
            systemImageName: "checklist"
        )
    }
}
