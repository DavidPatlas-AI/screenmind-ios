import XCTest
@testable import ScreenMind

final class NeuralGraphTests: XCTestCase {
    private func capture(_ id: String, title: String, text: String, collection: String = "כללי", archived: Bool = false) -> Capture {
        var item = Capture(id: id, originalName: "shot.png", createdAt: Date(), title: title, text: text, source: "test")
        item.collection = collection
        item.isArchived = archived
        item.textStatus = "ready"
        return item
    }

    func testEmptyAndArchivedLibrariesMakeNoNodes() {
        XCTAssertTrue(NeuralGraph.build(from: []).nodes.isEmpty)
        XCTAssertTrue(NeuralGraph.build(from: []).links.isEmpty)
        let hidden = capture("archived", title: "Sony WH-1000XM5", text: "מוצר Sony WH-1000XM5", archived: true)
        XCTAssertTrue(NeuralGraph.build(from: [hidden]).nodes.isEmpty)
    }

    func testAppNamesAreNotProducts() {
        let text = "Instagram WhatsApp Monday Settings Screenshot 2026-12-01 Apple Pay Total 749"
        XCTAssertNil(NeuralProduct.mention(in: text))
        let model = NeuralGraph.build(from: [capture("apps", title: "צילום", text: text)])
        XCTAssertTrue(model.nodes.filter { $0.kind == .product }.isEmpty)
    }

    func testSonyMentionIsOneProductSharedByTwoCaptures() {
        let first = capture("a", title: "אוזניות", text: "מוצר Sony WH-1000XM5", collection: "אוזניות")
        let second = capture("b", title: "השוואה", text: "מוצר Sony WH-1000XM5", collection: "אוזניות")
        let model = NeuralGraph.build(from: [first, second])
        let products = model.nodes.filter { $0.kind == .product }
        XCTAssertEqual(products.count, 1)
        XCTAssertEqual(products.first?.count, 2)
        XCTAssertEqual(products.first?.title, "Sony WH-1000XM5")
        XCTAssertTrue(model.links.contains { $0.reason.contains("שניהם מזכירים Sony WH-1000XM5") })
    }

    func testOneCaptureDoesNotCreateDuplicateProductNodes() {
        let item = capture("one", title: "אוזניות", text: "מוצר Sony WH-1000XM5\nסה\"כ ₪749")
        let model = NeuralGraph.build(from: [item])
        XCTAssertEqual(model.nodes.filter { $0.kind == .product }.count, 1)
        XCTAssertFalse(model.links.contains { $0.from == $0.to })
    }

    func testDuplicateCaptureIDsDoNotCrash() {
        let first = capture("same", title: "אחד", text: "מוצר Sony WH-1000XM5")
        let second = capture("same", title: "שניים", text: "מוצר Sony WH-1000XM5")
        let model = NeuralGraph.build(from: [first, second])
        XCTAssertLessThanOrEqual(model.nodes.count, 12)
        XCTAssertLessThanOrEqual(model.links.count, 18)
    }

    func testGraphIsDeterministicAndLinksStayInsideTheKeptNodes() {
        let items = (0..<6).map { index in
            capture("id-\(index)", title: "פריט \(index)", text: index.isMultiple(of: 2) ? "מוצר Sony WH-1000XM5" : "מתכון\nקמח")
        }
        let first = NeuralGraph.build(from: items)
        let second = NeuralGraph.build(from: items)
        XCTAssertEqual(first, second)
        let ids = Set(first.nodes.map(\.id))
        XCTAssertLessThanOrEqual(first.nodes.count, 12)
        XCTAssertLessThanOrEqual(first.links.count, 18)
        XCTAssertTrue(first.links.allSatisfy { ids.contains($0.from) && ids.contains($0.to) })
    }

    func testEveryInsightCanBeDismissedAndTheListAndOpenActionsDoTheirJob() {
        let recipe = capture("recipe", title: "עוגת שוקולד", text: "מתכון\nקמח\nשוקולד")
        let receipt = capture("receipt", title: "קבלה", text: "קבלה\nסה\"כ ₪40")
        let cards = NeuralGraph.insights(from: [recipe, receipt], model: NeuralGraph.build(from: [recipe, receipt]))
        XCTAssertFalse(cards.isEmpty)
        XCTAssertTrue(cards.allSatisfy { $0.secondary == "אחר כך" })
        let titles = Set(cards.map(\.id))
        XCTAssertEqual(titles.count, cards.count)
        let recipes = cards.first { $0.id == "recipes" }
        XCTAssertEqual(recipes?.primary, "צור רשימה")
        XCTAssertEqual(recipes?.title, "יש לך מתכון אחד עם שוקולד")
        if case .list(let list) = InsightActions.effect(for: recipes!, captures: [recipe, receipt]) {
            XCTAssertEqual(list.title, "רשימת קניות")
            XCTAssertTrue(list.lines.contains("קמח"))
        } else {
            XCTFail("צור רשימה did not build a list")
        }
        let receipts = cards.first { $0.id == "receipts" }
        XCTAssertEqual(receipts?.primary, "פתח")
        XCTAssertEqual(InsightActions.effect(for: receipts!, captures: [recipe, receipt]), .open("receipt"))
    }

    func testInsightDismissalAndShoppingListSurviveANewStore() {
        let suite = UserDefaults(suiteName: "neural-graph-\(UUID().uuidString)")!
        let previousInsights = InsightDismissal.defaults
        let previousLists = ShoppingListStore.defaults
        InsightDismissal.defaults = suite
        ShoppingListStore.defaults = suite
        defer {
            InsightDismissal.defaults = previousInsights
            ShoppingListStore.defaults = previousLists
        }
        InsightDismissal.hide("recipes")
        XCTAssertTrue(InsightDismissal.load().contains("recipes"))
        let list = SavedShoppingList(id: "shopping", title: "רשימת קניות", lines: ["קמח"])
        ShoppingListStore.save(list)
        XCTAssertEqual(ShoppingListStore.load(), list)
    }

    func testDoubleTapResetsAndANearbyTapFocuses() {
        let points = [
            NeuralHitPoint(id: "cat:מתכונים", point: CGPoint(x: 40, y: 40)),
            NeuralHitPoint(id: "cat:קבלות", point: CGPoint(x: 200, y: 40))
        ]
        XCTAssertEqual(NeuralTap.resolve(points: points, location: CGPoint(x: 48, y: 44), radius: 44, tapCount: 1), .focus("cat:מתכונים"))
        XCTAssertEqual(NeuralTap.resolve(points: points, location: CGPoint(x: 48, y: 44), radius: 44, tapCount: 2), .reset)
        XCTAssertEqual(NeuralTap.resolve(points: points, location: CGPoint(x: 120, y: 160), radius: 44, tapCount: 1), .ignore)
    }
}
