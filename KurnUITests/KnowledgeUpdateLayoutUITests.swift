import XCTest

@MainActor
final class KnowledgeUpdateLayoutUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["UI-Testing-Screenshots", "UI-Testing-DisableAnimations", "UI-Testing-KnowledgeFixture",
            "-settings.knowledgeEnabled", "YES", "-settings.semanticSearchEnabled", "NO",
            "-settings.meetingsSortOrder", "dateNewest", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func openMeetingKnowledge(_ app: XCUIApplication) {
        let card = app.buttons["meetingCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(app.buttons["tab.knowledge"].waitForExistence(timeout: 10))
        app.buttons["tab.knowledge"].tap()
    }

    func testUpdateKnowledgeKeepsTheFactsOnScreen() throws {
        let app = launch()
        openMeetingKnowledge(app)
        let update = app.buttons["knowledge.refresh"].firstMatch
        XCTAssertTrue(update.waitForExistence(timeout: 10))
        update.tap()
        var sawPlaceholder = false
        for _ in 0..<12 {
            if app.staticTexts["Loading contributions…"].exists || app.descendants(matching: .any)["knowledge.header"].firstMatch.exists == false {
                sawPlaceholder = true
            }
            Thread.sleep(forTimeInterval: 0.25)
        }
        XCTAssertFalse(sawPlaceholder, "the facts header disappeared while updating")
    }

    func testPausedUpdateExplainsTheBlockAndOpensSettings() {
        continueAfterFailure = false
        let app = launch()
        let settings = app.buttons["nav.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let knowledge = app.buttons["settings.link.knowledge"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10))
        knowledge.tap()
        let pause = app.switches["knowledge.settings.paused"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        if pause.value as? String != "1" {
            let control = pause.switches.firstMatch
            if control.exists {
                control.tap()
            } else {
                pause.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            }
        }
        let paused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: pause)
        XCTAssertEqual(XCTWaiter.wait(for: [paused], timeout: 5), .completed)
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        let done = app.navigationBars.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()

        openMeetingKnowledge(app)
        let update = app.buttons["knowledge.refresh"]
        XCTAssertTrue(update.waitForExistence(timeout: 10))
        update.tap()
        let problem = app.descendants(matching: .any)["knowledge.update.problem"].firstMatch
        XCTAssertTrue(problem.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Knowledge updates are paused. Resume them in Knowledge settings."].exists)
        XCTAssertFalse(app.buttons["knowledge.retry"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["knowledge.header"].firstMatch.exists)
        app.buttons["knowledge.update.settings"].tap()
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10))
    }
}
