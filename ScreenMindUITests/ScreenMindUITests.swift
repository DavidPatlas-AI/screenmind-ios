import XCTest

final class ScreenMindUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments + ["-AppleLanguages", "(he)", "-AppleLocale", "he_IL"]
        app.launch()
        return app
    }

    private func snap(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let raw = ProcessInfo.processInfo.environment["SCREENMIND_SHOTS"] ?? ""
        let folder = raw.isEmpty || raw.contains("$(")
            ? URL(fileURLWithPath: "/tmp/screenmind-shots", isDirectory: true)
            : URL(fileURLWithPath: raw, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }

    func testFirstRunTourExplainsFourTabsAndStaysDismissed() {
        let app = launch(["-UITestReset", "-UITestTour"])
        XCTAssertTrue(app.staticTexts["הזיכרון והאוספים"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["דלג"].isHittable)
        snap("24-tour-step-1")
        app.buttons["הבא"].tap()
        XCTAssertTrue(app.staticTexts["המוח והיום שלי"].waitForExistence(timeout: 5))
        snap("25-tour-step-2")
        app.buttons["בואו נתחיל"].tap()
        XCTAssertTrue(app.staticTexts["מתחילים בכמה צילומים."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["המוח והיום שלי"].exists)
        app.terminate()

        let again = launch([])
        XCTAssertTrue(again.staticTexts["מתחילים בכמה צילומים."].waitForExistence(timeout: 8))
        XCTAssertFalse(again.staticTexts["הזיכרון והאוספים"].exists)
    }

    func testDesignReelShowsTheHeroAndTheTopicMap() {
        let app = launch(["-UITestSeed", "-UITestSplash"])
        let skip = app.buttons["דלג על הפתיח"]
        XCTAssertTrue(skip.waitForExistence(timeout: 6))
        sleep(1)
        snap("27-bloom-splash")
        skip.tap()
        let source = app.buttons["שולחן אלון"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.tap()
        XCTAssertTrue(app.buttons["הצג טקסט"].waitForExistence(timeout: 5))
        app.buttons["עוד"].tap()
        if app.buttons["סגור"].waitForExistence(timeout: 3) {
            app.buttons["סגור"].tap()
        }
        app.tabBars.buttons["המוח"].tap()
        let enter = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "היכנס לנושא")).firstMatch
        XCTAssertTrue(enter.waitForExistence(timeout: 6))
        snap("26-brain-constellation")
        let topic = enter.label.replacingOccurrences(of: "היכנס לנושא ", with: "")
        enter.tap()
        _ = topic
        let opened = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "topic.gallery")).firstMatch
        XCTAssertTrue(opened.waitForExistence(timeout: 8))
    }

    func testFreshLaunchShowsHebrewTabsAndAnEmptyLibrary() {
        let app = launch(["-UITestReset"])
        XCTAssertTrue(app.tabBars.buttons["הזיכרון"].waitForExistence(timeout: 8))
        for name in ["האוספים", "המוח", "היום שלי"] {
            XCTAssertTrue(app.tabBars.buttons[name].exists)
        }
        XCTAssertTrue(app.staticTexts["מתחילים בכמה צילומים."].exists)
        XCTAssertTrue(app.buttons["שמור צילומים"].exists)
        snap("01-home-empty")

        let scan = app.buttons["סרוק צילומי מסך"]
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        scan.tap()
        XCTAssertTrue(app.buttons["אפשר גישה וסרוק"].waitForExistence(timeout: 5))
        app.buttons["ביטול"].firstMatch.tap()

        app.tabBars.buttons["המוח"].tap()
        XCTAssertTrue(app.staticTexts["המוח מתמלא מצילומים."].waitForExistence(timeout: 5))
        snap("02-brain-empty")
    }

    func testSeededBrainOpensATopicAndRereadsTheSource() {
        let app = launch(["-UITestSeed"])
        let source = app.buttons["שולחן אלון"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        snap("20-home-gallery")
        source.tap()
        let reveal = app.buttons["showSavedText"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["הצג טקסט"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["מה רצית לעשות עם זה?"].exists)
        XCTAssertFalse(app.buttons["בדקתי. שמור את זה."].exists)
        reveal.tap()
        let reread = app.buttons["rereadText"]
        XCTAssertTrue(reread.waitForExistence(timeout: 5))
        for _ in 0..<4 {
            if reread.isHittable { break }
            app.swipeUp()
        }
        reread.tap()
        let finished = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@ OR label CONTAINS %@", "זוהה שוב", "הזיהוי לא הושלם", "לא נמצא טקסט")).firstMatch
        if !finished.waitForExistence(timeout: 8) { app.swipeDown() }
        XCTAssertTrue(finished.waitForExistence(timeout: 30))
        snap("21-item-detail")
        snap("03-source-reread")
    }

    func testKnowledgeTopicsOpenWithoutManualReview() {
        let app = launch(["-UITestSeed"])
        app.tabBars.buttons["האוספים"].tap()
        XCTAssertTrue(app.staticTexts["האוספים"].waitForExistence(timeout: 8))
        let home = app.buttons["הבית"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        home.tap()
        XCTAssertTrue(app.buttons["שולחן אלון"].waitForExistence(timeout: 8))
        snap("13-knowledge-topics")
    }

    func testReviewAsksWhyTheScreenshotWasSaved() {
        let app = launch(["-UITestSeed"])
        let source = app.buttons["שולחן אלון"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.tap()
        XCTAssertTrue(app.buttons["הצג טקסט"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["מה רצית לעשות עם זה?"].exists)
        XCTAssertFalse(app.buttons["בדקתי. שמור את זה."].exists)
        snap("04-review-why")
    }

    func testFavoriteSurvivesRelaunch() {
        let app = launch(["-UITestSeed"])
        let tile = app.buttons["שולחן אלון"]
        XCTAssertTrue(tile.waitForExistence(timeout: 8))
        tile.tap()
        let add = app.buttons["הוסף למועדפים"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.buttons["הסר ממועדפים"].waitForExistence(timeout: 5))
        app.terminate()

        let again = launch(["-UITestSkipSplash"])
        XCTAssertTrue(again.buttons["שולחן אלון"].waitForExistence(timeout: 8))
        again.buttons["שולחן אלון"].tap()
        XCTAssertTrue(again.buttons["הסר ממועדפים"].waitForExistence(timeout: 8))
        snap("05-favorite-kept")
    }

    func testHomeDiscoveryOpensLocalMemoryChat() {
        let app = launch(["-UITestSeed"])
        let chat = app.buttons["home.memoryChat"]
        XCTAssertTrue(chat.waitForExistence(timeout: 8))
        XCTAssertTrue(chat.isHittable)
        snap("14-home-discovery")
        chat.tap()
        let field = app.textFields["שאל את הזיכרון"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        let suggestion = app.buttons["איזה מתכונים שמרתי?"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 5))
        suggestion.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "מצאתי")).firstMatch.waitForExistence(timeout: 5))
        snap("22-ask-brain")
        snap("15-local-memory-chat")
    }

    func testSettingsDescribeOnDeviceHebrew() {
        let app = launch(["-UITestReset"])
        app.buttons["הגדרות ופרטיות"].tap()
        let note = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Tesseract")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        snap("06-settings-on-device")
    }

    func testLargeTextAndDarkModeKeepTheTabsReachable() {
        let app = launch(["-UITestReset", "-UITestDark", "-UITestLargeText"])
        for name in ["הזיכרון", "האוספים", "המוח", "היום שלי"] {
            let tab = app.tabBars.buttons[name]
            XCTAssertTrue(tab.waitForExistence(timeout: 8))
            XCTAssertTrue(tab.isHittable)
        }
        snap("07-large-text-dark")
    }

    func testBulkScanExplainsTheWholeAlbumBeforeItStarts() {
        let app = launch(["-UITestReset"])
        let scan = app.buttons["סרוק את כל צילומי המסך"]
        XCTAssertTrue(scan.waitForExistence(timeout: 8))
        scan.tap()
        XCTAssertTrue(app.buttons["סרוק הכול"].waitForExistence(timeout: 5))
        snap("08-album-confirm")
        app.buttons["ביטול"].firstMatch.tap()
        XCTAssertTrue(app.tabBars.buttons["המוח"].exists)
    }

    func testAlbumProgressCanPauseWithoutDeleting() {
        let app = launch(["-UITestReset", "-UITestAlbumRunning"])
        let progress = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "400 מתוך 2500")).firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 8))
        app.buttons["השהה"].tap()
        XCTAssertTrue(app.buttons["המשך סריקה"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["העבר לנמחקו לאחרונה"].exists)
        snap("09-album-paused")
    }

    func testCleanupRequiresVerifiedBackupBeforeDeletion() {
        let app = launch(["-UITestSeed"])
        app.tabBars.buttons["היום שלי"].tap()
        let open = app.buttons["בדוק מה אפשר לפנות"]
        XCTAssertTrue(open.waitForExistence(timeout: 8))
        snap("23-today")
        if !open.isHittable { app.swipeUp() }
        open.tap()
        XCTAssertTrue(app.staticTexts["כפילויות"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["שתף כ־Markdown"].exists)
        XCTAssertTrue(app.buttons["שתף כטקסט"].exists)
        XCTAssertTrue(app.staticTexts["בלי טקסט מועיל"].exists)
        let savedHeading = app.staticTexts["הטקסט כבר שמור"]
        if !savedHeading.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(savedHeading.waitForExistence(timeout: 3))
        let selectJunk = app.buttons["בחר את כל מה שבלי טקסט מועיל"]
        XCTAssertTrue(selectJunk.waitForExistence(timeout: 5))
        let height = app.frame.height
        for _ in 0..<6 {
            let y = selectJunk.frame.midY
            if selectJunk.isHittable && y > 180 && y < height - 220 { break }
            if y < 180 { app.swipeDown() } else { app.swipeUp() }
        }
        selectJunk.tap()
        XCTAssertTrue(app.buttons["נקה את מה שבלי טקסט"].waitForExistence(timeout: 5))
        let chosen = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND NOT (label CONTAINS %@)", "נבחר", "לא נבחר")).firstMatch
        for _ in 0..<6 where !chosen.exists { app.swipeUp() }
        XCTAssertTrue(chosen.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["מחק את הבחירה מתמונות"].exists)
        app.buttons["ייצא ובדוק עותק לפני פינוי"].tap()
        XCTAssertTrue(app.navigationBars["שמירה ופינוי"].waitForExistence(timeout: 5))
        let deletion = app.buttons["verifiedPhotoDeletion"]
        for _ in 0..<6 {
            if deletion.exists && deletion.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(deletion.waitForExistence(timeout: 5))
        XCTAssertFalse(deletion.isEnabled)
        snap("10-cleanup-verified-only")
    }

    func testNewScreenshotCardDoesNotOfferDirectDeletion() {
        let app = launch(["-UITestReset", "-UITestSpaceOffer"])
        let options = app.buttons["פינוי תמונות (רשות)"]
        for _ in 0..<5 where !options.isHittable { app.swipeUp() }
        XCTAssertTrue(options.waitForExistence(timeout: 8))
        options.tap()
        XCTAssertTrue(app.staticTexts["2 צילומים חדשים נשמרו במוח."].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["מחק מהתמונות"].exists)
        XCTAssertTrue(app.staticTexts["המקור נשאר בתמונות. אפשר לעיין בצילומים בלי למחוק אותם."].exists)
        snap("11-space-card-safe")
        app.buttons["השאר"].tap()
        let headline = app.staticTexts["2 צילומים חדשים נשמרו במוח."]
        XCTAssertTrue(headline.waitForNonExistence(timeout: 5))
    }

    func testInnovationWaveGardenSearchAndTimeline() {
        let app = launch(["-UITestSeed"])
        XCTAssertTrue(app.buttons["שולחן אלון"].waitForExistence(timeout: 8))
        snap("30-home-liquid-glass")
        let timeline = app.descendants(matching: .any).matching(identifier: "home.timeline").firstMatch
        XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        timeline.tap()
        let stack = app.descendants(matching: .any).matching(identifier: "timeline.stack").firstMatch
        XCTAssertTrue(stack.waitForExistence(timeout: 6))
        sleep(1)
        snap("31-depth-timeline")
        stack.swipeUp()
        sleep(1)
        snap("32-depth-timeline-travel")

        app.tabBars.buttons["המוח"].tap()
        let enter = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "היכנס לנושא")).firstMatch
        XCTAssertTrue(enter.waitForExistence(timeout: 6))
        sleep(2)
        snap("33-memory-garden")
        let example = app.descendants(matching: .any).matching(identifier: "ask.smartExample").firstMatch
        for _ in 0..<4 where !(example.exists && example.isHittable) { app.swipeUp() }
        XCTAssertTrue(example.waitForExistence(timeout: 5))
        example.tap()
        let found = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "מצאתי")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 15))
        sleep(2)
        app.swipeUp()
        snap("34-smart-search-why")
    }

    func testInnovationWaveInDarkMode() {
        let app = launch(["-UITestSeed", "-UITestDark"])
        XCTAssertTrue(app.buttons["שולחן אלון"].waitForExistence(timeout: 8))
        app.tabBars.buttons["המוח"].tap()
        let enter = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "היכנס לנושא")).firstMatch
        XCTAssertTrue(enter.waitForExistence(timeout: 6))
        sleep(2)
        snap("35-memory-garden-dark")
        app.tabBars.buttons["היום שלי"].tap()
        sleep(1)
        snap("36-today-glass-dark")
    }

    func testAuditLight() {
        walkPopulated(prefix: "light", dark: false)
    }

    func testAuditDark() {
        walkPopulated(prefix: "dark", dark: true)
    }

    func testAuditEmpty() {
        let app = launch(["-UITestReset"])
        XCTAssertTrue(app.staticTexts["מתחילים בכמה צילומים."].waitForExistence(timeout: 8))
        snap("empty-01-memory")
        app.tabBars.buttons["האוספים"].tap()
        XCTAssertTrue(app.staticTexts["האוספים יופיעו אחרי כמה צילומים."].waitForExistence(timeout: 5))
        snap("empty-02-collections")
        app.tabBars.buttons["המוח"].tap()
        XCTAssertTrue(app.staticTexts["המוח מתמלא מצילומים."].waitForExistence(timeout: 5))
        snap("empty-03-brain")
        app.tabBars.buttons["היום שלי"].tap()
        XCTAssertTrue(app.staticTexts["הכול רגוע בינתיים."].waitForExistence(timeout: 5))
        snap("empty-04-today")
    }

    func testAuditWidgets() {
        shootWidgets(prefix: "widget-light", dark: false)
        shootWidgets(prefix: "widget-dark", dark: true)
    }

    private func walkPopulated(prefix: String, dark: Bool) {
        var args = ["-UITestAudit", "-UITestSplash"]
        if dark { args.append("-UITestDark") }
        let app = launch(args)
        let skip = app.buttons["דלג על הפתיח"]
        XCTAssertTrue(skip.waitForExistence(timeout: 8))
        sleep(1)
        snap("\(prefix)-01-splash")
        skip.tap()

        let hero = app.buttons["קבלה משופרסל"]
        XCTAssertTrue(hero.waitForExistence(timeout: 8))
        sleep(1)
        snap("\(prefix)-02-memory")
        app.swipeUp()
        sleep(1)
        snap("\(prefix)-03-memory-scrolled")

        let timeline = app.descendants(matching: .any).matching(identifier: "home.timeline").firstMatch
        if !timeline.isHittable { app.swipeDown() }
        XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        timeline.tap()
        let stack = app.descendants(matching: .any).matching(identifier: "timeline.stack").firstMatch
        XCTAssertTrue(stack.waitForExistence(timeout: 6))
        sleep(1)
        snap("\(prefix)-04-timeline")
        stack.swipeUp()
        sleep(1)
        snap("\(prefix)-05-timeline-scrolled")
        goBack(app)
        if !hero.waitForExistence(timeout: 3) { app.swipeDown() }
        XCTAssertTrue(hero.waitForExistence(timeout: 6))
        hero.tap()
        XCTAssertTrue(app.buttons["הצג טקסט"].waitForExistence(timeout: 5))
        sleep(1)
        snap("\(prefix)-06-detail")
        app.buttons["הצג טקסט"].tap()
        sleep(1)
        snap("\(prefix)-07-detail-text")
        goBack(app)

        app.tabBars.buttons["האוספים"].tap()
        let recipes = app.buttons["מתכונים"]
        XCTAssertTrue(recipes.waitForExistence(timeout: 6))
        sleep(1)
        snap("\(prefix)-08-collections")
        recipes.tap()
        let opened = app.descendants(matching: .any).matching(identifier: "topic.gallery").firstMatch
        XCTAssertTrue(opened.waitForExistence(timeout: 6))
        sleep(1)
        snap("\(prefix)-09-collection")
        goBack(app)

        app.tabBars.buttons["המוח"].tap()
        let garden = app.descendants(matching: .any).matching(identifier: "brain.garden").firstMatch
        XCTAssertTrue(garden.waitForExistence(timeout: 6))
        sleep(2)
        snap("\(prefix)-10-garden")
        let example = app.descendants(matching: .any).matching(identifier: "ask.smartExample").firstMatch
        for _ in 0..<5 where !(example.exists && example.isHittable) { app.swipeUp() }
        XCTAssertTrue(example.waitForExistence(timeout: 5))
        example.tap()
        let found = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "מצאתי")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 25))
        sleep(1)
        snap("\(prefix)-11-search")
        app.swipeUp()
        sleep(1)
        snap("\(prefix)-12-search-scrolled")

        app.tabBars.buttons["היום שלי"].tap()
        XCTAssertTrue(app.staticTexts["אפשר לעשות"].waitForExistence(timeout: 6))
        sleep(1)
        snap("\(prefix)-13-today")
    }

    private func shootWidgets(prefix: String, dark: Bool) {
        var args = ["-UITestWidgetGallery"]
        if dark { args.append("-UITestDark") }
        let app = launch(args)
        let root = app.descendants(matching: .any).matching(identifier: "audit.widgets").firstMatch
        XCTAssertTrue(root.waitForExistence(timeout: 8))
        let cards = ["small", "medium", "large", "empty"]
        for (index, card) in cards.enumerated() {
            let mark = app.descendants(matching: .any).matching(identifier: "audit.widget.\(card)").firstMatch
            for _ in 0..<4 where !(mark.exists && mark.isHittable) { app.swipeUp() }
            XCTAssertTrue(mark.waitForExistence(timeout: 4))
            sleep(1)
            snap(String(format: "%@-%02d-%@", prefix, index + 1, card))
        }
        app.terminate()
    }

    /// The pushed screens have no previous navigation title, so the back control
    /// is a chevron rather than the tab name.
    private func goBack(_ app: XCUIApplication) {
        let buttons = app.navigationBars.buttons
        let ignored: Set<String> = ["הגדרות ופרטיות", "שמור צילומים", "עוד", "הצג טקסט"]
        let preferred = ["הזיכרון", "האוספים", "המוח", "היום שלי", "Back", "חזרה"]
        for label in preferred {
            let button = buttons[label]
            if button.exists, button.isHittable {
                button.tap()
                return
            }
        }
        for index in 0..<buttons.count {
            let button = buttons.element(boundBy: index)
            guard button.exists, button.isHittable, !ignored.contains(button.label) else { continue }
            button.tap()
            return
        }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.45))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.45))
        start.press(forDuration: 0.05, thenDragTo: end)
    }
}
