import XCTest

/// The timeline's "as said by a meeting" interaction (K3), plus the tap helpers
/// shared by these tests (the same pattern as `FlowUITestCase.tap(_:until:)`).
extension MeetingKnowledgeUITests {
    /// Waits up to `timeout` for `predicate` to hold for `element`.
    @discardableResult
    func waitUntil(_ element: XCUIElement, _ predicate: String, timeout: TimeInterval = 5) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Taps `element` until `outcome` appears, retrying once if the first tap
    /// produced nothing and `element` can still be tapped.
    @discardableResult
    func tap(_ element: XCUIElement, until outcome: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        for _ in 0..<2 {
            if outcome.exists { return true }
            element.tap()
            if outcome.waitForExistence(timeout: timeout) { return true }
            guard element.exists, element.isHittable else { break }
        }
        return outcome.exists
    }

    /// K3: the timeline can be read "as said by" one meeting's day (the
    /// source-time clock); the note says what the restriction left out.
    func testTimelineCanBeReadAsSaidByAMeeting() throws {
        continueAfterFailure = false
        let app = launch(prototype: true)
        let timeline = app.buttons["knowledge.browser.timeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 15))
        timeline.tap()
        XCTAssertTrue(app.descendants(matching: .any)["knowledge.timeline.entry"].firstMatch.waitForExistence(timeout: 10))
        let asOf = app.buttons["knowledge.timeline.asOf"]
        XCTAssertTrue(asOf.waitForExistence(timeout: 5))
        let meeting = app.buttons["knowledge.timeline.asOf.meeting"].firstMatch
        let note = app.staticTexts["knowledge.timeline.asOf.note"]
        // A tap on a menu row that merely exists can land outside it once the
        // menu finishes laying out, dismissing the menu untouched: open the
        // menu until the row is hittable, tap it until the note appears, and
        // start over once if the menu closed without a selection.
        for _ in 0..<2 where !note.exists {
            XCTAssertTrue(tap(asOf, until: meeting), "The as-of menu did not open")
            XCTAssertTrue(waitUntil(meeting, "hittable == true"), "The meeting row never became tappable")
            if !meeting.exists { continue }
            meeting.tap()
            _ = note.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(note.exists, "Picking the meeting did not restrict the timeline")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
        capture(app, named: "knowledge-timeline-as-of")
    }
}
