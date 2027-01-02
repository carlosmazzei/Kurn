//
//  FlowUITestCase.swift
//  KurnUITests
//
//  Shared launch + navigation for the flow suites in this folder. Every flow
//  launches with "UI-Testing-Screenshots": an in-memory store seeded by
//  `ScreenshotSeedData`, no lock screen, no microphone — the same seam the
//  accessibility audit uses, so a flow never depends on real recordings,
//  downloaded models or a configured cloud provider. Flows only touch elements
//  through `accessibilityIdentifier`s; the few places that still match text
//  (menu-picker options) are called out at the site, and the language is
//  pinned to English so those stay valid on a simulator set to any other.
//
//  Stability rules every flow follows (CLAUDE.md, "Accessibility"):
//  - never sleep; wait for a condition (`waitForExistence`, `waitUntil`);
//  - a tap that starts a transition is checked by what it should produce,
//    and repeated once if it was dropped (`tapUntilCovered`, `tap(_:until:)`);
//  - UIKit animations are off (`UITestLaunchOptions.disableAnimations`);
//  - every launch starts from the same in-memory seed, and anything a flow
//    creates carries a per-launch suffix, so no test depends on another.
//

import XCTest

@MainActor
class FlowUITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += [
            "UI-Testing-Screenshots",
            "UI-Testing-DisableAnimations",
            "UI-Testing-ResetDefaults",
            "UI-Testing-HoldConfirmations",
            "UI-Testing-DefaultDynamicType",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US"
        ]
        app.launch()
    }

    /// Opens the Settings hub from the Meetings list.
    func openSettings() {
        let settings = app.buttons["nav.settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
    }

    /// Pushes one Settings destination by its hub-row identifier.
    func openSettingsScreen(_ identifier: String, until destinationIdentifier: String? = nil) {
        openSettings()
        // The hub is a lazy `Form`: a row below the fold is not in the
        // hierarchy at all until scrolled to, so wait for the hub itself, then
        // swipe until the row materializes.
        XCTAssertTrue(app.buttons["settings.link.providers"].waitForExistence(timeout: 10), "Settings hub missing")
        let row = app.buttons[identifier]
        for _ in 0..<6 where !row.exists {
            app.swipeUp()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Settings row \(identifier) missing")
        scrollIntoSafeArea(row)
        if let destinationIdentifier {
            XCTAssertTrue(tap(row, until: app.buttons[destinationIdentifier]), "Settings row \(identifier) did not open its screen")
        } else {
            XCTAssertTrue(tapUntilCovered(row), "Settings row \(identifier) did not open its screen")
        }
    }

    /// Opens a screen of Settings → Support by its row identifier.
    func openSupportScreen(_ identifier: String) {
        openSettingsScreen("settings.link.support", until: identifier)
        XCTAssertTrue(tapUntilCovered(app.buttons[identifier]), "Support row \(identifier) did not open its screen")
    }

    /// Waits up to `timeout` for `predicate` to hold for `element`.
    @discardableResult
    func waitUntil(_ element: XCUIElement, _ predicate: String, timeout: TimeInterval = 5) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: element)
        if XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed { return true }
        // On a slow runner the only check can outlast the wait, so the state it
        // was waiting for is read once more before giving up.
        return element.exists && NSPredicate(format: predicate).evaluate(with: element)
    }

    /// Waits until `element` can be tapped. While a sheet is being presented, its rows can be in the hierarchy before they
    /// have a place on screen, and asking XCTest whether such a row is hittable fails the test instead of answering "no".
    /// So its frame is checked first, and hittability only once it is on screen.
    func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if element.exists {
                let frame = element.frame
                if !frame.isEmpty, app.frame.contains(CGPoint(x: frame.midX, y: frame.midY)), element.isHittable { return true }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        } while Date() < deadline
        return false
    }

    /// Taps an element that pushes or presents a screen, and confirms the new
    /// screen covered it. A tap that lands while the previous transition is
    /// still settling is dropped without an error, so the tap is repeated once
    /// when the element is still hittable afterwards.
    @discardableResult
    func tapUntilCovered(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        for _ in 0..<2 {
            element.tap()
            if waitUntil(element, "hittable == false", timeout: timeout) { return true }
            // On a slow runner one check can outlast the wait, and the element may
            // have left the hierarchy since: it is covered, not to be tapped again.
            guard element.exists, element.isHittable else { return true }
        }
        return false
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

    /// Rows at the bottom of the Settings hub sit under the home indicator /
    /// sheet edge, where a tap lands but does nothing. Nudge the list until
    /// the row is comfortably inside the window.
    func scrollIntoSafeArea(_ element: XCUIElement, maxSwipes: Int = 4) {
        let limit = app.frame.maxY - 120
        for _ in 0..<maxSwipes where !element.isHittable || element.frame.maxY > limit {
            let position = element.frame.maxY
            app.swipeUp()
            // The end of the list: the last row never gets above the limit, and it can be tapped where it is.
            if element.isHittable, abs(element.frame.maxY - position) < 1 { return }
        }
    }

    /// Opens the first seeded meeting and waits for its detail tabs.
    func openFirstMeeting() {
        let card = app.buttons["meetingCard"].firstMatch
        let detailTab = app.buttons["tab.recordings"]
        XCTAssertTrue(card.waitForExistence(timeout: 10))

        for _ in 0..<2 {
            card.tap()
            if detailTab.waitForExistence(timeout: 10) { return }
        }

        XCTFail("Meeting detail did not open")
    }

    /// Any element carrying the identifier, regardless of the element type
    /// SwiftUI maps a container (List, Form, VStack) to.
    func anyElement(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    /// Taps the back button that returns to the screen titled `title`. A
    /// `NavigationStack` keeps the parent bar in the hierarchy, so the first
    /// navigation-bar button is not reliably the visible back button; the
    /// back button's label is the previous screen's title.
    func goBack(to title: String) {
        let predicate = NSPredicate(format: "label == %@ AND identifier != %@", title, "nav.settings")
        let topBar = app.navigationBars.allElementsBoundByIndex.last
        let scoped = topBar?.buttons.matching(predicate).firstMatch
        let back = (scoped?.exists == true) ? scoped! : app.navigationBars.buttons.matching(predicate).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Back button to \(title) missing")
        back.tap()
    }

    /// An item of an open SwiftUI `Menu`. Menu items do not always surface the
    /// identifier set on them (iOS 27 drops it), so match either the
    /// identifier or the start of the pinned English label.
    func menuItem(identifier: String, label: String) -> XCUIElement {
        app.buttons.matching(
            NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", identifier, label)
        ).firstMatch
    }

    /// Closes iOS's own share sheet. iOS 27 draws its content in another
    /// process, so its close button is not in the app's element tree; there the
    /// sheet is dragged down like a person would, from its large height to the
    /// medium one first if it opened that tall.
    @discardableResult
    func dismissSystemShareSheet(_ sheet: XCUIElement) -> Bool {
        let close = app.buttons["header.closeButton"].firstMatch
        if close.exists {
            close.tap()
            return sheet.waitForNonExistence(timeout: 5)
        }
        for _ in 0..<3 where sheet.exists {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98))
            start.press(forDuration: 0.1, thenDragTo: end)
            if sheet.waitForNonExistence(timeout: 5) { return true }
        }
        return !sheet.exists
    }

    /// Swipe-action buttons do not always expose the identifier set on them,
    /// so match either the identifier or the visible label.
    func swipeActionButton(identifier: String, label: String) -> XCUIElement {
        let predicate = NSPredicate(format: "identifier == %@ OR label == %@", identifier, label)
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    /// Swipes the cell that contains `row` (falling back to the row itself)
    /// until the swipe action appears; a swipe on a partially covered row
    /// can be swallowed, so retry once.
    func revealSwipeAction(on row: XCUIElement, identifier: String, label: String) -> XCUIElement {
        let action = swipeActionButton(identifier: identifier, label: label)
        let cell = app.cells.containing(NSPredicate(format: "identifier == %@", row.identifier)).firstMatch
        for _ in 0..<2 where !action.exists {
            (cell.exists ? cell : row).swipeLeft()
            _ = action.waitForExistence(timeout: 3)
        }
        return action
    }

    /// Scrolls the visible list until `element` exists. `List` rows are
    /// lazily created, so a row below the fold is absent from the hierarchy
    /// until it scrolls into view.
    @discardableResult
    func scrollUntilExists(_ element: XCUIElement, maxSwipes: Int = 6) -> Bool {
        for _ in 0..<maxSwipes {
            if element.waitForExistence(timeout: 2) { return true }
            app.swipeUp()
        }
        return element.waitForExistence(timeout: 2)
    }

    /// Like `scrollUntilExists`, a third of a screen at a time: a whole swipe
    /// can carry a row of a short list past the top, where it is recycled.
    @discardableResult
    func scrollGentlyUntilExists(_ element: XCUIElement, maxDrags: Int = 10) -> Bool {
        for _ in 0..<maxDrags {
            if element.waitForExistence(timeout: 1) { return true }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.8))
            start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.5)))
        }
        return element.waitForExistence(timeout: 2)
    }

    /// The visible text of a menu-style `Picker`: SwiftUI exposes the selected
    /// option as a child static text, not as the picker element's own value.
    func pickerValue(_ picker: XCUIElement) -> String {
        if let value = picker.value as? String, !value.isEmpty { return value }
        let texts = picker.descendants(matching: .staticText).allElementsBoundByIndex.map(\.label)
        let joined = texts.joined(separator: " ")
        return joined.isEmpty ? picker.label : joined
    }

    /// Dumps the element tree into the test log so a CI failure can be
    /// diagnosed without a local simulator.
    override func record(_ issue: XCTIssue) {
        // `NSLog` truncates long messages, so emit the tree a few lines at a time.
        let lines = app.debugDescription.split(separator: "\n", omittingEmptySubsequences: false)
        for chunk in stride(from: 0, to: lines.count, by: 8) {
            let slice = lines[chunk..<min(chunk + 8, lines.count)].joined(separator: "\n")
            NSLog("[FlowUITest] hierarchy %d:\n%@", chunk, slice)
        }
        super.record(issue)
    }
}
