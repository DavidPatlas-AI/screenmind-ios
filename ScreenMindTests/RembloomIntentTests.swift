import XCTest
@testable import ScreenMind

final class RembloomIntentTests: XCTestCase {
    func testAskNamesTheMatchingCapture() {
        let recipe = Capture(id: "a", originalName: "a.png", createdAt: Date(), title: "עוגת שוקולד", text: "מתכון לעוגת שוקולד", source: "test")
        let other = Capture(id: "b", originalName: "b.png", createdAt: Date(), title: "קבלה", text: "קבלה מהמלון", source: "test")
        let spoken = RembloomShortcuts.ask("מה יש לי עם שוקולד?", captures: [recipe, other])
        XCTAssertTrue(spoken.contains("עוגת שוקולד"))
        XCTAssertFalse(spoken.contains("קבלה"))
    }

    func testEmptyQuestionDoesNotInventAnAnswer() {
        let spoken = RembloomShortcuts.ask("   ", captures: [])
        XCTAssertEqual(spoken, "כתוב שאלה על הצילומים.")
    }

    func testDueTodayIncludesATaskDueTodayAndStaysQuietOtherwise() {
        var due = Capture(id: "due", originalName: "a.png", createdAt: Date(), title: "פגישה", text: "פגישה", source: "test")
        due.taskTitle = "לצלצל לדני"
        due.taskDueAt = Date()
        var later = Capture(id: "later", originalName: "b.png", createdAt: Date(), title: "אחר כך", text: "אחר כך", source: "test")
        later.taskTitle = "שבוע הבא"
        later.taskDueAt = Date().addingTimeInterval(8 * 24 * 60 * 60)
        let spoken = RembloomShortcuts.dueToday(captures: [due, later])
        XCTAssertTrue(spoken.contains("לצלצל לדני"))
        XCTAssertFalse(spoken.contains("שבוע הבא"))
        XCTAssertEqual(RembloomShortcuts.dueToday(captures: []), "הכול רגוע בינתיים.")
    }

    func testSharedURLBecomesAVaultImageAndRejectsOtherSchemes() throws {
        XCTAssertNil(ShareIntake.accepted(URL(string: "file:///tmp/a")!))
        XCTAssertNil(ShareIntake.webURL(in: "תתקשר מחר"))
        let url = try XCTUnwrap(ShareIntake.webURL(in: "ראו https://example.com/room היום"))
        XCTAssertEqual(url.host, "example.com")
        let png = try XCTUnwrap(ShareIntake.cardPNG(for: url))
        try Vault.validateSourceImage(png)
        XCTAssertEqual(ShareIntake.title(for: url), "example.com")
        let again = try XCTUnwrap(ShareIntake.cardPNG(for: url))
        XCTAssertEqual(png, again)
    }
}
