import EventKit
import SwiftUI
import UIKit

/// What a screenshot can do, filled from the on-device reading. The cloud is not required.
struct ScreenshotActionDraft: Equatable {
    var title: String
    var due: Date?
    var link: URL?
    var phone: String?
    var text: String
}

enum ScreenshotActions {
    static func draft(for capture: Capture, now: Date = Date(), calendar: Calendar = .current) -> ScreenshotActionDraft {
        let card = MemoryReading.present(capture, now: now)
        let source = capture.text + "\n" + capture.title
        let dateFact = card.understanding.facts.first { $0.kind == .date }?.raw
        let linkFact = card.understanding.facts.first { $0.kind == .link }?.raw
        let link = (linkFact.flatMap { URL(string: $0) }) ?? firstLink(in: source)
        let stored = capture.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = stored.isEmpty ? (card.title.isEmpty ? "צילום מסך" : card.title) : stored
        return ScreenshotActionDraft(
            title: title,
            due: date(from: dateFact ?? MemoryText.dateToken(in: source), time: timeToken(in: source), now: now, calendar: calendar),
            link: link,
            phone: phone(in: source),
            text: capture.text
        )
    }

    static func phone(in text: String) -> String? {
        let pattern = #"(?:\+972|0)[\d\-\s]{8,12}"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { return nil }
        let raw = String(text[range])
        let digits = raw.filter(\.isNumber)
        guard (9...15).contains(digits.count) else { return nil }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func firstLink(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue),
              let match = detector.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let url = match.url, url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }

    static func timeToken(in text: String) -> (hour: Int, minute: Int)? {
        let pattern = #"\b([01]?\d|2[0-3]):([0-5]\d)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let hourRange = Range(match.range(at: 1), in: text),
              let minuteRange = Range(match.range(at: 2), in: text),
              let hour = Int(text[hourRange]), let minute = Int(text[minuteRange]) else { return nil }
        return (hour, minute)
    }

    static func date(from raw: String?, time: (hour: Int, minute: Int)?, now: Date, calendar: Calendar) -> Date? {
        guard let raw else { return nil }
        let styles = ["dd.MM.yyyy", "dd/MM/yyyy", "yyyy-MM-dd", "d.M.yyyy", "d/M/yyyy"]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        var day: Date?
        for style in styles {
            formatter.dateFormat = style
            if let parsed = formatter.date(from: raw.trimmingCharacters(in: .whitespaces)) {
                day = parsed
                break
            }
        }
        guard var day else { return nil }
        var parts = calendar.dateComponents([.year, .month, .day], from: day)
        parts.hour = time?.hour ?? 9
        parts.minute = time?.minute ?? 0
        day = calendar.date(from: parts) ?? day
        _ = now
        return day
    }
}

enum SystemActions {
    @MainActor static func saveReminder(title: String, due: Date?) async -> String {
        await save(kind: .reminder, title: title, due: due)
    }

    @MainActor static func saveEvent(title: String, due: Date?) async -> String {
        await save(kind: .event, title: title, due: due)
    }

    private enum Kind { case reminder, event }

    @MainActor private static func save(kind: Kind, title: String, due: Date?) async -> String {
        let store = EKEventStore()
        do {
            let allowed: Bool
            switch kind {
            case .reminder: allowed = try await store.requestFullAccessToReminders()
            case .event: allowed = try await store.requestFullAccessToEvents()
            }
            guard allowed else {
                return kind == .reminder ? "צריך לאשר תזכורות בהגדרות." : "צריך לאשר את לוח השנה בהגדרות."
            }
            switch kind {
            case .reminder:
                guard let calendar = store.defaultCalendarForNewReminders() else { return "אין רשימת תזכורות ברירת מחדל." }
                let reminder = EKReminder(eventStore: store)
                reminder.title = title
                reminder.calendar = calendar
                if let due {
                    reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
                }
                try store.save(reminder, commit: true)
                return "נוצרה תזכורת."
            case .event:
                guard let calendar = store.defaultCalendarForNewEvents else { return "אין לוח שנה ברירת מחדל." }
                let event = EKEvent(eventStore: store)
                event.title = title
                event.calendar = calendar
                let start = due ?? Date().addingTimeInterval(3600)
                event.startDate = start
                event.endDate = start.addingTimeInterval(3600)
                try store.save(event, span: .thisEvent)
                return "נוצר אירוע."
            }
        } catch {
            return "השמירה נכשלה."
        }
    }
}

struct ScreenshotActionSheet: View {
    let draft: ScreenshotActionDraft
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var status = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(draft.title).font(.headline)
                    if let due = draft.due {
                        Text(due.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("צור תזכורת") {
                        Task { status = await SystemActions.saveReminder(title: draft.title, due: draft.due) }
                    }
                    .accessibilityIdentifier("action.reminder")
                    Button("צור אירוע") {
                        Task { status = await SystemActions.saveEvent(title: draft.title, due: draft.due) }
                    }
                    .accessibilityIdentifier("action.event")
                    if let link = draft.link {
                        Button("פתח קישור") { openURL(link) }
                            .accessibilityIdentifier("action.link")
                    }
                    if let phone = draft.phone {
                        Button("התקשר") {
                            let digits = phone.filter { $0.isNumber || $0 == "+" }
                            if let url = URL(string: "tel:\(digits)") { openURL(url) }
                        }
                        .accessibilityIdentifier("action.call")
                        Button("העתק מספר") {
                            UIPasteboard.general.string = phone
                            status = "המספר הועתק."
                        }
                        .accessibilityIdentifier("action.copyPhone")
                    }
                    Button("העתק טקסט") {
                        UIPasteboard.general.string = draft.text
                        status = "הטקסט הועתק."
                    }
                    .accessibilityIdentifier("action.copyText")
                }
                if !status.isEmpty {
                    Section { Text(status) }
                }
            }
            .navigationTitle("פעולות מהצילום")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") { dismiss() }
                }
            }
        }
    }
}
