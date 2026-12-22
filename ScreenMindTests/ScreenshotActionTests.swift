import XCTest
@testable import ScreenMind

final class ScreenshotActionTests: XCTestCase {
    func testDraftPrefillsDateTimeLinkAndPhone() {
        var item = Capture(id: "shot", originalName: "a.png", createdAt: Date(), title: "פגישה", text: "פגישה ב-14.11.2026 בשעה 18:30\nhttps://example.com/room\n050-123-4567", source: "test")
        item.textStatus = "ready"
        let draft = ScreenshotActions.draft(for: item)
        XCTAssertEqual(draft.title, "פגישה")
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: draft.due ?? .distantPast)
        XCTAssertEqual(parts.year, 2026)
        XCTAssertEqual(parts.month, 11)
        XCTAssertEqual(parts.day, 14)
        XCTAssertEqual(parts.hour, 18)
        XCTAssertEqual(parts.minute, 30)
        XCTAssertEqual(draft.link?.host, "example.com")
        XCTAssertEqual(draft.phone, "050-123-4567")
    }

    func testMissingContactFieldsStayEmpty() {
        let item = Capture(id: "plain", originalName: "a.png", createdAt: Date(), title: "פתק", text: "רק טקסט", source: "test")
        let draft = ScreenshotActions.draft(for: item)
        XCTAssertNil(draft.due)
        XCTAssertNil(draft.link)
        XCTAssertNil(draft.phone)
        XCTAssertEqual(draft.text, "רק טקסט")
    }
}