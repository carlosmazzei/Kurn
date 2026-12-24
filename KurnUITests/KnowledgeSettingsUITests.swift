import XCTest

@MainActor
final class KnowledgeSettingsUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["UI-Testing-Screenshots", "UI-Testing-DisableAnimations", "UI-Testing-KnowledgeFixture",
            "-settings.knowledgeEnabled", "YES", "-settings.semanticSearchEnabled", "NO",
            "-settings.meetingsSortOrder", "dateNewest", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    func testKnowledgeSettingsPreviewHasExplicitLocalCostAndNoImplicitBackfill() throws {
        continueAfterFailure = false
        let app = launch()
        let settings = app.buttons["nav.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10)); settings.tap()
        let knowledge = app.buttons["settings.link.knowledge"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10)); knowledge.tap()
        let pause = app.switches["knowledge.settings.paused"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        capture(app, named: "knowledge-settings-controls")
        XCTAssertTrue(flip(pause, to: "1"))
        XCTAssertTrue(flip(pause, to: "0"))
        openOlderMeetings(app)
        let choose = app.buttons["knowledge.settings.choose"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        choose.tap()
        let source = app.buttons["knowledge.sourceMeeting"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 10)); source.tap()
        app.buttons["knowledge.sources.done"].tap()
        let preview = app.buttons["knowledge.settings.preview"]
        for _ in 0..<4 where !preview.isHittable { app.swipeUp() }
        preview.tap()
        let plan = app.staticTexts["knowledge.settings.plan"]
        for _ in 0..<6 where !plan.exists { app.swipeUp() }
        XCTAssertTrue(plan.waitForExistence(timeout: 10))
        let cost = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Estimated provider fees: $0.00")).firstMatch
        for _ in 0..<5 where !cost.isHittable { app.swipeUp() }
        XCTAssertTrue(cost.exists)
        let start = app.buttons["knowledge.settings.start"]
        for _ in 0..<4 where !start.isHittable { app.swipeUp() }
        XCTAssertTrue(start.isHittable)
        XCTAssertEqual(start.label, "Start compilation")
        capture(app, named: "knowledge-settings-backfill-preview")
    }

    func testKnowledgeSettingsShowsTheAutomaticLinksToggleAndItsFooter() throws {
        continueAfterFailure = false
        let app = launch()
        let settings = app.buttons["nav.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10)); settings.tap()
        let knowledge = app.buttons["settings.link.knowledge"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10)); knowledge.tap()
        let toggle = app.switches["knowledge.settings.auto_links"]
        for _ in 0..<10 where !toggle.exists { app.swipeUp() }
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        // Automatic links default on (K7.6 owner decision, 2026-12-13).
        XCTAssertTrue(flip(toggle, to: "0"))
        XCTAssertTrue(flip(toggle, to: "1"))
        let footer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@",
            "Every automatic link is listed in Review")).firstMatch
        for _ in 0..<6 where !footer.exists { app.swipeUp() }
        XCTAssertTrue(footer.exists)
        capture(app, named: "knowledge-settings-automatic-links")
    }

    func testKnowledgeSettingsShowsTheWholeLibraryStatusAndUpdatesItsPages() throws {
        continueAfterFailure = false
        let app = launch()
        let settings = app.buttons["nav.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10)); settings.tap()
        let knowledge = app.buttons["settings.link.knowledge"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10)); knowledge.tap()
        let status = app.staticTexts["knowledge.settings.library.status"]
        for _ in 0..<8 where !status.exists { app.swipeUp() }
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        let update = app.buttons["knowledge.settings.library.update"]
        for _ in 0..<4 where !update.isHittable { app.swipeUp() }
        update.tap()
        // After an update nothing waits and the pages of the seeded knowledge are stored.
        let current = NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "up to date", "page")
        let done = expectation(for: current, evaluatedWith: status)
        wait(for: [done], timeout: 15)
    }

    func testKnowledgeSettingsLeavesOutTheLibraryStatusWhileKnowledgeIsOff() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["UI-Testing-Screenshots", "UI-Testing-DisableAnimations",
            "-settings.knowledgeEnabled", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let settings = app.buttons["nav.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10)); settings.tap()
        let knowledge = app.buttons["settings.link.knowledge"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10)); knowledge.tap()
        let update = app.buttons["knowledge.settings.library.update"]
        for _ in 0..<8 where !update.exists { app.swipeUp() }
        XCTAssertTrue(update.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["knowledge.settings.library.status"].exists)
    }

    func testKnowledgeSettingsExclusionsRemoveSourcesFromTheKnowledgePicker() throws {
        continueAfterFailure = false
        let app = launch()
        XCTAssertTrue(app.buttons["nav.settings"].waitForExistence(timeout: 10)); app.buttons["nav.settings"].tap()
        let knowledge = app.buttons["settings.link.knowledge"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10)); knowledge.tap()
        let scope = app.buttons["knowledge.settings.scope"]
        XCTAssertTrue(scope.waitForExistence(timeout: 10)); scope.tap()
        let all = app.switches["knowledge.settings.all"]
        XCTAssertTrue(all.waitForExistence(timeout: 10))
        XCTAssertTrue(flip(all, to: "0"))
        capture(app, named: "knowledge-settings-explicit-empty-scope")
        app.buttons["knowledge.settings.scopeDone"].tap()
        openOlderMeetings(app)
        let choose = app.buttons["knowledge.settings.choose"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        choose.tap()
        XCTAssertTrue(app.buttons["knowledge.sources.done"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "knowledge.sourceMeeting").count, 0)
    }

    /// "Process older meetings" is its own screen, reached from the Knowledge settings.
    private func openOlderMeetings(_ app: XCUIApplication) {
        let link = app.buttons["knowledge.settings.older"]
        for _ in 0..<4 where !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
    }

    /// A Form toggle's element spans its whole row, and a tap at the row's centre lands
    /// on the label, which does not flip it. Tap the switch's own control at the trailing
    /// edge and wait for the value to settle instead of reading it immediately.
    private func flip(_ toggle: XCUIElement, to value: String) -> Bool {
        if (toggle.value as? String) != value {
            let control = toggle.switches.firstMatch
            if control.exists { control.tap() } else {
                toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            }
        }
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: toggle)
        return XCTWaiter().wait(for: [settled], timeout: 5) == .completed
    }

    private func capture(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
