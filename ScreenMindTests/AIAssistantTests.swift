import XCTest
@testable import ScreenMind

final class AIAssistantTests: XCTestCase {
    private var suite: UserDefaults!
    private var secrets: MemorySecretStore!
    private var previousDefaults: UserDefaults!
    private var previousStore: AISecretStore!
    private var previousTransport: AITransport!

    override func setUp() {
        super.setUp()
        suite = UserDefaults(suiteName: "ai-\(UUID().uuidString)")
        secrets = MemorySecretStore()
        previousDefaults = AIPreferences.defaults
        previousStore = AISecrets.store
        previousTransport = CloudMemory.transport
        AIPreferences.defaults = suite
        AIPreferences.provider = .off
        AISecrets.store = secrets
        CloudMemory.resetCache()
    }

    override func tearDown() {
        AIPreferences.defaults = previousDefaults
        AISecrets.store = previousStore
        CloudMemory.transport = previousTransport
        CloudMemory.resetCache()
        super.tearDown()
    }

    private func capture(_ id: String, title: String, text: String) -> Capture {
        var item = Capture(id: id, originalName: "shot.png", createdAt: Date(), title: title, text: text, source: "test")
        item.textStatus = "ready"
        return item
    }

    private func grokPayload(_ content: String) -> Data {
        let object: [String: Any] = ["choices": [["message": ["content": content]]]]
        return try! JSONSerialization.data(withJSONObject: object)
    }

    func testOffProviderNeverCallsTheNetworkAndOmitsTheKeyFromDefaults() async {
        let script = ScriptedAITransport(payload: grokPayload("{\"sentence\":\"מצאתי\",\"ids\":[]}"))
        CloudMemory.transport = script
        try? secrets.save("super-secret-key", account: AISecrets.account(.grok))
        let captures = [capture("a", title: "עוגה", text: "מתכון שוקולד")]
        let answer = await CloudMemory.answer(question: "איזה מתכונים שמרתי?", captures: captures)
        XCTAssertFalse(answer.usedCloud)
        XCTAssertTrue(script.calls.isEmpty)
        XCTAssertFalse((suite.dictionaryRepresentation().values).contains { "\($0)".contains("super-secret-key") })
    }

    func testGrokSendsOnlyMatchedTextAndCachesTheAnswer() async {
        AIPreferences.provider = .grok
        try? secrets.save("super-secret-key", account: AISecrets.account(.grok))
        let script = ScriptedAITransport(payload: grokPayload("{\"sentence\":\"מצאתי מתכון אחד.\",\"ids\":[\"cake\",\"secret\"]}"))
        CloudMemory.transport = script
        let captures = [
            capture("cake", title: "עוגת שוקולד", text: "מתכון שוקולד וקמח"),
            capture("other", title: "חשבון", text: "UNIQUE-SECRET-TEXT קבלה")
        ]
        let first = await CloudMemory.answer(question: "איזה מתכונים שמרתי?", captures: captures)
        XCTAssertTrue(first.usedCloud)
        XCTAssertEqual(first.sentence, "מצאתי מתכון אחד.")
        XCTAssertEqual(first.ids, ["cake"])
        XCTAssertEqual(script.calls.count, 1)
        XCTAssertEqual(script.calls[0].url.host, "api.x.ai")
        let body = String(data: script.calls[0].body, encoding: .utf8) ?? ""
        XCTAssertFalse(body.contains("super-secret-key"))
        XCTAssertFalse(body.contains("UNIQUE-SECRET-TEXT"))
        XCTAssertTrue(body.contains("מתכון שוקולד"))
        let second = await CloudMemory.answer(question: "איזה מתכונים שמרתי?", captures: captures)
        XCTAssertEqual(second, first)
        XCTAssertEqual(script.calls.count, 1)
    }

    func testGeminiAndOfflineFallback() async {
        AIPreferences.provider = .gemini
        try? secrets.save("gemini-secret", account: AISecrets.account(.gemini))
        let readingJSON = "{\"whySaved\":\"לזכור מחיר\",\"intent\":\"remember\",\"entities\":[{\"kind\":\"product\",\"value\":\"Sony WH-1000XM5\"},{\"kind\":\"phone\",\"value\":\"050\"},{\"kind\":\"nope\",\"value\":\"x\"}],\"insight\":\"אוזניות\"}"
        let envelope: [String: Any] = ["candidates": [["content": ["parts": [["text": readingJSON]]]]]]
        let script = ScriptedAITransport(payload: try! JSONSerialization.data(withJSONObject: envelope))
        CloudMemory.transport = script
        let reading = await CloudMemory.reading(title: "אוזניות", text: "Sony WH-1000XM5")
        XCTAssertEqual(reading?.whySaved, "לזכור מחיר")
        XCTAssertEqual(reading?.entities.map(\.kind), ["product", "phone"])
        XCTAssertEqual(script.calls[0].url.host, "generativelanguage.googleapis.com")
        let body = String(data: script.calls[0].body, encoding: .utf8) ?? ""
        XCTAssertFalse(body.contains("gemini-secret"))

        script.error = URLError(.notConnectedToInternet)
        CloudMemory.resetCache()
        let fallback = await CloudMemory.answer(question: "מה שמרתי לאחרונה?", captures: [capture("a", title: "פתק", text: "שלום")])
        XCTAssertFalse(fallback.usedCloud)
        XCTAssertFalse(fallback.sentence.isEmpty)
    }

    func testCachedCloudInsightBecomesADismissibleCard() {
        var item = capture("c", title: "אוזניות", text: "Sony WH-1000XM5")
        item.aiAnalysis = AIAnalysis(
            sourceDigest: item.aiSourceDigest, title: "אוזניות", summary: "סיכום", topic: "shopping",
            suggestedTask: "", language: "he", whySaved: "להשוות מחיר", cloudInsight: "כדאי להשוות את Sony"
        )
        let cards = NeuralGraph.insights(from: [item], model: NeuralGraph.build(from: [item]))
        XCTAssertEqual(cards.first?.id, "cloud")
        XCTAssertEqual(cards.first?.title, "כדאי להשוות את Sony")
        XCTAssertEqual(cards.first?.secondary, "אחר כך")
    }

    func testReadingDropsLinksThatAreNotInTheScreenshotText() {
        // Seen on a real screenshot: a link card showed "Motionsites-AI/claude-skill" and the model returned a misspelled URL.
        let raw = #"{"whySaved":"skill","intent":"remember","entities":[{"kind":"link","value":"https://github.com/Motonsites-AI/claude-skill"},{"kind":"link","value":"https://github.com"},{"kind":"product","value":"claude-skill"}],"insight":"try it"}"#
        let source = "Motionsites-AI/claude-skill\nFree Claude skill\ngithub.com"
        let reading = CloudMemory.parseReading(raw, source: source)
        XCTAssertEqual(reading?.entities.map(\.value), ["https://github.com", "claude-skill"])
    }

    func testLinkSeenAsWrittenStaysARegularLink() {
        // Screenshot 96: the address bar shows the full repository address.
        let raw = #"{"whySaved":"skill","intent":"remember","entities":[{"kind":"link","value":"https://github.com/NiazMorshed2007/reanimate"}],"insight":"try it"}"#
        let reading = CloudMemory.parseReading(raw, source: "github.com/NiazMorshed2007/reanimate\nReanimate")
        XCTAssertEqual(reading?.entities, [CloudEntity(kind: "link", value: "https://github.com/NiazMorshed2007/reanimate", needsReview: false)])
    }

    func testAssembledLinkFromScreenshot61IsKeptForReview() {
        // Screenshot 61: the card shows "Motionsites-AI/claude-skill" and, on another line, "github.com".
        // Gemini Flash-Lite returned the full address, spelled right but put together from both lines.
        let raw = #"{"whySaved":"skill","intent":"remember","entities":[{"kind":"link","value":"https://github.com/Motionsites-AI/claude-skill"}],"insight":"try it"}"#
        let source = "Motionsites-AI/claude-skill\nFree Claude skill\nמאת github.com"
        let reading = CloudMemory.parseReading(raw, source: source)
        XCTAssertEqual(reading?.entities, [CloudEntity(kind: "link", value: "https://github.com/Motionsites-AI/claude-skill", needsReview: true)])
    }

    func testLinkThatIsNotInTheScreenshotIsDropped() {
        let raw = #"{"whySaved":"skill","intent":"remember","entities":[{"kind":"link","value":"https://example.com/invented"},{"kind":"link","value":"https://github.com/Motonsites-AI/claude-skill"}],"insight":"try it"}"#
        let reading = CloudMemory.parseReading(raw, source: "Motionsites-AI/claude-skill\ngithub.com")
        XCTAssertEqual(reading?.entities, [])
    }

    func testCloudLinksAreSavedWithTheirReviewMark() async {
        AIPreferences.provider = .gemini
        try? secrets.save("gemini-secret", account: AISecrets.account(.gemini))
        let readingJSON = #"{"whySaved":"skill","intent":"remember","entities":[{"kind":"link","value":"github.com/Motionsites-AI/claude-skill"},{"kind":"link","value":"motionsites.ai"}],"insight":"try it"}"#
        let envelope: [String: Any] = ["candidates": [["content": ["parts": [["text": readingJSON]]]]]]
        CloudMemory.transport = ScriptedAITransport(payload: try! JSONSerialization.data(withJSONObject: envelope))
        let item = capture("m", title: "Motionsites", text: "Motionsites-AI/claude-skill\nmotionsites.ai\ngithub.com")
        let analysis = await CloudLibrary.analyses(for: [item])["m"]
        XCTAssertEqual(analysis?.cloudLinks, [
            SavedLink(value: "github.com/Motionsites-AI/claude-skill", needsReview: true),
            SavedLink(value: "motionsites.ai", needsReview: false)
        ])
    }

    func testOnlyVerifiedLinksBecomeOpenableURLs() {
        XCTAssertEqual(CaptureDetail.openableURL("github.com/a/b")?.absoluteString, "https://github.com/a/b")
        XCTAssertEqual(CaptureDetail.openableURL("http://x.org")?.absoluteString, "http://x.org")
        XCTAssertNil(CaptureDetail.openableURL("claude-skill"))
    }

    func testLinkCheckIgnoresSchemeCaseAndTrailingSlash() {
        XCTAssertTrue(CloudMemory.linkAppears("HTTPS://Example.com/a/", in: "see example.com/a for details"))
        XCTAssertFalse(CloudMemory.linkAppears("https://example.com/b", in: "see example.com/a"))
        XCTAssertFalse(CloudMemory.linkAppears("   ", in: "anything"))
    }

    func testVisionAsksForHebrewRussianAndEnglishWhenSupported() {
        XCTAssertEqual(TextRecognition.visionLanguages(supported: ["en-US", "ru-RU", "he-IL", "fr-FR"]), ["he-IL", "ru-RU", "en-US"])
        XCTAssertEqual(TextRecognition.visionLanguages(supported: ["en-US", "fr-FR"]), ["en-US"])
        XCTAssertEqual(TextRecognition.visionLanguages(supported: ["fr-FR"]), ["fr-FR"])
        XCTAssertEqual(TextRecognition.visionLanguages(supported: []), [])
    }

    func testTesseractUsesOnlyBundledLanguageFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["heb", "eng"] { FileManager.default.createFile(atPath: dir.appendingPathComponent(name + ".traineddata").path, contents: Data()) }
        XCTAssertEqual(TextRecognition.tesseractLanguages(in: dir.path), "heb+eng")
        FileManager.default.createFile(atPath: dir.appendingPathComponent("rus.traineddata").path, contents: Data())
        XCTAssertEqual(TextRecognition.tesseractLanguages(in: dir.path), "heb+rus+eng")
    }
}
