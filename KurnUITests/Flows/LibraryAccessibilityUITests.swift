import XCTest

@MainActor
final class LibraryAccessibilityUITests: XCTestCase {
    private func launchAX5(_ fixture: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += [
            "UI-Testing-Screenshots", "UI-Testing-DisableAnimations", "UI-Testing-ResetDefaults",
            "UI-Testing-AX5", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
            "-settings.meetingsSortOrder", "dateNewest", "-settings.semanticSearchEnabled", "NO",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", fixture
        ]
        app.launch()
        return app
    }

    func testFirstRecordingActionFitsAtAX5() throws {
        let app = launchAX5("UI-Testing-EmptyLibrary")
        let title = "Record your first meeting"
        let record = app.buttons[title]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["meetingCard"].firstMatch.exists)
        if !record.isHittable { app.swipeUp() }
        XCTAssertTrue(record.isHittable)
        XCTAssertTrue(app.frame.contains(record.frame), "First recording action extends beyond the screen")
        try app.performAccessibilityAudit(for: [.textClipped]) { issue in
            issue.element?.label != title
        }
    }

    func testQuickFiltersFitAtAX5() throws {
        let app = launchAX5("UI-Testing-LongLibrary")
        let titles = ["All", "Favorites", "No summary"]
        for title in titles {
            XCTAssertTrue(app.buttons[title].firstMatch.waitForExistence(timeout: 10))
        }
        let filter = app.buttons["meetings.filters.inline"]
        let sort = app.buttons["meetings.sort.inline"]
        for _ in 0..<3 where !filter.isHittable || !sort.isHittable { app.swipeUp() }
        XCTAssertTrue(filter.isHittable)
        XCTAssertTrue(sort.isHittable)
        XCTAssertTrue(app.frame.contains(filter.frame))
        XCTAssertTrue(app.frame.contains(sort.frame))
        let inlineLabels = [filter.label, sort.label, "Newest first"]
        let inlineIDs = [filter.identifier, sort.identifier]
        try app.performAccessibilityAudit(for: [.textClipped]) { issue in
            guard let element = issue.element else { return true }
            return !inlineIDs.contains(element.identifier) && !(titles + inlineLabels).contains(element.label)
        }
    }

    func testLastMeetingOpensFromItsCenterAtAX5() {
        let app = launchAX5("UI-Testing-LongLibrary")
        let cards = app.buttons.matching(identifier: "meetingCard")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))
        let last = cards.matching(NSPredicate(format: "label BEGINSWITH %@", "Planning session 24")).firstMatch
        for _ in 0..<20 {
            if last.exists && last.isHittable && app.frame.contains(last.frame) { break }
            app.swipeUp()
        }
        XCTAssertTrue(last.isHittable)
        last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["tab.recordings"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Planning session 24"].firstMatch.exists)

        let more = app.buttons["detail.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let delete = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label ==[c] %@", "detail.meeting.delete", "Delete meeting"
        )).firstMatch
        // At AX5 the native menu scrolls and only exposes nearby actions.
        let menuBottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.58))
        let menuTop = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.19))
        for _ in 0..<5 where !delete.isHittable {
            menuBottom.press(forDuration: 0.05, thenDragTo: menuTop)
        }
        XCTAssertTrue(delete.isHittable, app.debugDescription)
        delete.tap()
        let title = app.staticTexts["dialog.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(title.label.contains("Planning session 24"))

        let cancel = app.buttons["dialog.secondary"]
        let confirm = app.buttons["dialog.primary"]
        XCTAssertTrue(cancel.exists, app.debugDescription)
        XCTAssertTrue(confirm.exists, app.debugDescription)
        XCTAssertTrue(app.frame.contains(cancel.frame))
        XCTAssertTrue(app.frame.contains(confirm.frame))
        let cancelCenter = CGVector(dx: cancel.frame.midX - app.frame.minX, dy: cancel.frame.midY - app.frame.minY)
        app.coordinate(withNormalizedOffset: .zero).withOffset(cancelCenter).tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Planning session 24"].firstMatch.exists)
    }
}
