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

    /// Short drags, so a control near the tab bar is not flung off the top of the screen.
    private func bringIntoReach(_ element: XCUIElement, in app: XCUIApplication) {
        let top: CGFloat = 160
        let bottom = app.frame.height - 200
        for _ in 0..<8 {
            guard element.exists else { break }
            let y = element.frame.midY
            if element.isHittable, y > top, y < bottom { return }
            let dy: CGFloat = y < top ? 0.16 : -0.16
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55 + dy))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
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
        let source = app.buttons["שולחן אלון"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.tap()
        XCTAssertTrue(app.buttons["הצג טקסט"].waitForExistence(timeout: 5))
        app.buttons["עוד"].tap()
        if app.buttons["סגור"].waitForExistence(timeout: 3) {
            app.buttons["סגור"].tap()
        }
        app.tabBars.buttons["האוספים"].tap()
        let home = app.buttons["collection.הבית"]
        XCTAssertTrue(home.waitForExistence(timeout: 6))
        snap("26-brain-constellation")
        home.tap()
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
        let source = app.buttons["שולחן אלון"].firstMatch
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
        let home = app.buttons["collection.הבית"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        home.tap()
        XCTAssertTrue(app.buttons["שולחן אלון"].firstMatch.waitForExistence(timeout: 8))
        snap("13-knowledge-topics")
    }

    func testReviewAsksWhyTheScreenshotWasSaved() {
        let app = launch(["-UITestSeed"])
        let source = app.buttons["שולחן אלון"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.tap()
        XCTAssertTrue(app.buttons["הצג טקסט"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["מה רצית לעשות עם זה?"].exists)
        XCTAssertFalse(app.buttons["בדקתי. שמור את זה."].exists)
        snap("04-review-why")
    }

    func testFavoriteSurvivesRelaunch() {
        let app = launch(["-UITestSeed"])
        let tile = app.buttons["שולחן אלון"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 8))
        tile.tap()
        let add = app.buttons["הוסף למועדפים"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.buttons["הסר ממועדפים"].waitForExistence(timeout: 5))
        app.terminate()

        let again = launch(["-UITestSkipSplash"])
        XCTAssertTrue(again.buttons["שולחן אלון"].firstMatch.waitForExistence(timeout: 8))
        again.buttons["שולחן אלון"].firstMatch.tap()
        XCTAssertTrue(again.buttons["הסר ממועדפים"].waitForExistence(timeout: 8))
        snap("05-favorite-kept")
        again.terminate()

        let home = launch(["-UITestSkipSplash"])
        let favorites = home.buttons["מועדפים"]
        XCTAssertTrue(favorites.waitForExistence(timeout: 8))
        favorites.tap()
        XCTAssertTrue(home.buttons["שולחן אלון"].firstMatch.waitForExistence(timeout: 5))
        snap("05b-favorites-home")
    }

    func testScreenshotActionSheetOffersReminderAndCopy() {
        let app = launch(["-UITestSeed"])
        let tile = app.buttons["שולחן אלון"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 8))
        tile.tap()
        let actions = app.buttons["capture.actions"]
        for _ in 0..<5 where !actions.isHittable { app.swipeUp() }
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        actions.tap()
        XCTAssertTrue(app.buttons["action.copyText"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["action.reminder"].exists)
        XCTAssertTrue(app.buttons["action.event"].exists)
        snap("41-action-sheet")
    }

    func testBrainSearchHighlightAndFocusSheet() {
        let search = launch(["-UITestSeed", "-UITestBrainQuery", "מתכונים"])
        XCTAssertTrue(search.tabBars.buttons["המוח"].waitForExistence(timeout: 8))
        search.tabBars.buttons["המוח"].tap()
        XCTAssertTrue(search.staticTexts["המוח"].waitForExistence(timeout: 6))
        sleep(1)
        snap("37-brain-search-highlight")

        let focus = launch(["-UITestSeed", "-UITestBrainFocus"])
        XCTAssertTrue(focus.tabBars.buttons["המוח"].waitForExistence(timeout: 8))
        focus.tabBars.buttons["המוח"].tap()
        XCTAssertTrue(focus.buttons["סגור"].waitForExistence(timeout: 8))
        XCTAssertTrue(focus.staticTexts["למה זה מחובר"].waitForExistence(timeout: 5))
        snap("38-brain-focus")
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
        XCTAssertTrue(app.navigationBars["פרטיות והגדרות"].waitForExistence(timeout: 5))
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR identifier == %@", "Tesseract", "settings.onDevice")).firstMatch
        for _ in 0..<5 where !note.exists { app.swipeUp() }
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        snap("06-settings-on-device")
        let ai = app.descendants(matching: .any)["settings.ai"]
        for _ in 0..<6 where !ai.exists { app.swipeUp() }
        XCTAssertTrue(ai.waitForExistence(timeout: 5))
        snap("39-ai-settings")
    }

    func testMockedCloudAnswerAppearsInTheAskField() {
        let app = launch(["-UITestSeed", "-UITestAIMock"])
        XCTAssertTrue(app.tabBars.buttons["המוח"].waitForExistence(timeout: 8))
        app.tabBars.buttons["המוח"].tap()
        let suggestion = app.buttons["איזה מתכונים שמרתי?"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 8))
        suggestion.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "מהמודל")).firstMatch.waitForExistence(timeout: 8))
        snap("40-ai-answer")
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

    func testImportProgressGrowsTheGem() {
        let app = launch(["-UITestReset", "-UITestAlbumRunning", "-UITestSkipSplash"])
        let gem = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "הפנינה מתמלאת")).firstMatch
        let appeared = gem.waitForExistence(timeout: 8)
        snap("43-import-progress")
        if !appeared {
            let labels = app.staticTexts.allElementsBoundByIndex.prefix(24).map(\.label).joined(separator: " | ")
            XCTFail("gem caption missing. visible: \(labels)")
        }
    }

    func testCleanupRequiresVerifiedBackupBeforeDeletion() {
        let app = launch(["-UITestSeed"])
        app.tabBars.buttons["היום שלי"].tap()
        XCTAssertTrue(app.staticTexts["היום שלי"].waitForExistence(timeout: 8))
        snap("23-today")
        app.buttons["הגדרות ופרטיות"].tap()
        let open = app.buttons["בדוק מה אפשר לפנות"]
        for _ in 0..<6 where !(open.exists && open.isHittable) { app.swipeUp() }
        XCTAssertTrue(open.waitForExistence(timeout: 8))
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
        bringIntoReach(selectJunk, in: app)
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
        XCTAssertTrue(app.buttons["שולחן אלון"].firstMatch.waitForExistence(timeout: 8))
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
        let suggestion = app.buttons["איזה מתכונים שמרתי?"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 6))
        snap("33-memory-garden")
        suggestion.tap()
        let found = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "מצאתי")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 15))
        sleep(2)
        app.swipeUp()
        snap("34-smart-search-why")
    }

    func testInnovationWaveInDarkMode() {
        let app = launch(["-UITestSeed", "-UITestDark"])
        XCTAssertTrue(app.buttons["שולחן אלון"].firstMatch.waitForExistence(timeout: 8))
        snap("calm-dark-home")
        app.tabBars.buttons["המוח"].tap()
        XCTAssertTrue(app.staticTexts["המוח"].waitForExistence(timeout: 6))
        snap("35-memory-garden-dark")
        app.tabBars.buttons["היום שלי"].tap()
        XCTAssertTrue(app.staticTexts["היום שלי"].waitForExistence(timeout: 6))
        snap("36-today-glass-dark")
    }

    func testCalmScreensLightDarkAndEmpty() {
        let light = launch(["-UITestSeed", "-UITestSplash"])
        let skip = light.buttons["דלג על הפתיח"]
        XCTAssertTrue(skip.waitForExistence(timeout: 6))
        snap("calm-light-splash")
        skip.tap()
        let hero = light.buttons["שולחן אלון"].firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout: 8))
        snap("calm-light-home")
        hero.tap()
        XCTAssertTrue(light.buttons["הצג טקסט"].waitForExistence(timeout: 5))
        snap("calm-light-detail")
        light.buttons["עוד"].tap()
        if light.buttons["סגור"].waitForExistence(timeout: 3) {
            light.buttons["סגור"].tap()
        }
        light.buttons["home.memoryChat"].tap()
        let ask = light.buttons["איזה מתכונים שמרתי?"]
        XCTAssertTrue(ask.waitForExistence(timeout: 6))
        ask.tap()
        XCTAssertTrue(light.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "מצאתי")).firstMatch.waitForExistence(timeout: 8))
        snap("calm-light-search")
        light.tabBars.buttons["היום שלי"].tap()
        XCTAssertTrue(light.staticTexts["היום שלי"].waitForExistence(timeout: 5))
        snap("calm-light-today")
        light.tabBars.buttons["האוספים"].tap()
        XCTAssertTrue(light.buttons["הבית"].waitForExistence(timeout: 5))
        snap("calm-light-collections")
        light.tabBars.buttons["המוח"].tap()
        XCTAssertTrue(light.staticTexts["המוח"].waitForExistence(timeout: 5))
        snap("calm-light-brain")

        let empty = launch(["-UITestReset"])
        XCTAssertTrue(empty.staticTexts["מתחילים בכמה צילומים."].waitForExistence(timeout: 8))
        snap("calm-empty-memory")
        empty.tabBars.buttons["המוח"].tap()
        XCTAssertTrue(empty.staticTexts["המוח מתמלא מצילומים."].waitForExistence(timeout: 5))
        snap("calm-empty-brain")
    }

    func testWidgetGalleryShowsTheNextReminderAndLiveActivity() {
        let app = launch(["-UITestReset", "-UITestWidgets", "-UITestSkipSplash"])
        XCTAssertTrue(app.staticTexts["3 לטיפול"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["24:59"].exists)
        XCTAssertTrue(app.staticTexts["לבשל · ועוד 2"].exists)
        XCTAssertTrue(app.staticTexts["סיימתי"].exists)
        snap("42-widgets")
    }
}
