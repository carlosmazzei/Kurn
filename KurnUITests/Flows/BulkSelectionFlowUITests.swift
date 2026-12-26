//
//  BulkSelectionFlowUITests.swift
//  KurnUITests
//
//  The meetings list's selection mode against the seeded in-memory store:
//  picking meetings updates the title count, Export opens the bulk export
//  sheet with one file per meeting or a single file, and Delete asks first —
//  cancelling keeps everything, confirming removes exactly the picked
//  meetings and leaves selection mode. The rules behind each step are unit
//  tested in `MeetingListSelectionTests` and `MeetingBulkExportTests`; this
//  covers what only the real screens can: that the toolbar, the cards and the
//  sheet are wired to them.
//

import XCTest

final class BulkSelectionFlowUITests: FlowUITestCase {

    private var cards: XCUIElementQuery { app.buttons.matching(identifier: "meetingCard") }

    /// Enters selection mode from the list-options menu and waits for its chrome.
    private func beginSelecting() {
        let actions = app.buttons["meetings.actions"]
        let select = menuItem(identifier: "meetings.select", label: "Select")
        XCTAssertTrue(actions.waitForExistence(timeout: 10))
        XCTAssertTrue(tap(actions, until: select), "List options menu did not open")
        XCTAssertTrue(tap(select, until: app.buttons["meetings.selection.done"]), "Selection mode did not start")
    }

    /// The navigation title in selection mode ("Selected: N", en).
    private func selectedTitle(_ count: Int) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Selected: \(count)"))
            .firstMatch
    }

    /// Picks the first `count` visible meetings, returning their card labels.
    @discardableResult
    private func pickFirst(_ count: Int) -> [String] {
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(cards.count, count, "Seed has fewer meetings than the flow needs")
        var labels: [String] = []
        for index in 0..<count {
            let card = cards.element(boundBy: index)
            labels.append(card.label)
            card.tap()
            XCTAssertTrue(selectedTitle(index + 1).waitForExistence(timeout: 5), "Pick \(index + 1) not counted")
        }
        return labels
    }

    func testPickingMeetingsOpensBulkExportWithOneFileEachOrOneFile() {
        beginSelecting()

        let export = app.buttons["meetings.selection.export"]
        XCTAssertTrue(selectedTitle(0).waitForExistence(timeout: 5))
        XCTAssertFalse(export.isEnabled, "Export must wait for a pick")

        pickFirst(2)
        XCTAssertTrue(export.isEnabled)

        let prepare = app.buttons["bulk_export.prepare"]
        let share = app.buttons["bulk_export.share_button"]
        XCTAssertTrue(tap(export, until: prepare, timeout: 10), "Bulk export sheet did not open")
        XCTAssertTrue(prepare.isEnabled, "Seeded meetings have summaries and transcripts to export")
        XCTAssertTrue(prepare.label.hasSuffix("(2)"), "One file per meeting by default, got \(prepare.label)")
        XCTAssertFalse(share.exists)

        // Segmented-picker segments carry no identifiers of their own;
        // `bulk_export.grouping.single` is the en string.
        let singleFile = app.buttons["Single file"]
        XCTAssertTrue(singleFile.waitForExistence(timeout: 5))
        // The share bar is laid over the form; a segment under it takes no
        // tap. The sheet opens at its large height so it should already be
        // clear — swipe only if a small screen still covers it.
        let barTop = app.buttons["bulk_export.format_picker"]
        for _ in 0..<3 where singleFile.frame.maxY > barTop.frame.minY - 8 {
            app.swipeUp()
        }
        XCTAssertLessThan(singleFile.frame.maxY, barTop.frame.minY, "Grouping segment is still under the share bar")
        singleFile.tap()
        XCTAssertTrue(waitUntil(prepare, "label ENDSWITH '(1)'"), "Single file should prepare one file, got \(prepare.label)")
        XCTAssertTrue(tap(prepare, until: share))
        XCTAssertTrue(share.label.hasSuffix("(1)"))
        let ready = app.staticTexts["operation.outcome.succeeded"]
        XCTAssertTrue(ready.waitForExistence(timeout: 5))
        XCTAssertEqual(ready.label, "Files ready: 1")

        let systemShare = app.otherElements["ActivityListView"].firstMatch
        XCTAssertTrue(tap(share, until: systemShare, timeout: 10), "iOS sharing did not open")
        // Its content is out of the test's reach on iOS 27; the picture is for review.
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "bulk-export-ios-share-sheet"
        picture.lifetime = .keepAlways
        add(picture)
        XCTAssertTrue(dismissSystemShareSheet(systemShare), "iOS sharing did not close")
        XCTAssertTrue(ready.waitForExistence(timeout: 5), "Closing iOS sharing keeps the prepared files")
        XCTAssertTrue(share.isEnabled)

        let changeOptions = app.buttons["bulk_export.change_options"]
        XCTAssertTrue(tap(changeOptions, until: prepare))
        XCTAssertFalse(share.exists, "Changing options discards the old preparation")

        app.buttons["bulk_export.cancel"].tap()
        XCTAssertTrue(prepare.waitForNonExistence(timeout: 5), "Bulk export sheet did not dismiss")

        // Cancelling the export keeps the selection; Done leaves selection mode.
        XCTAssertTrue(selectedTitle(2).exists)
        XCTAssertTrue(tap(app.buttons["meetings.selection.done"], until: app.buttons["meetings.actions"]))
    }

    func testBulkDeleteAsksFirstAndRemovesOnlyThePickedMeetings() {
        beginSelecting()
        let picked = pickFirst(2)

        let delete = app.buttons["meetings.selection.delete"]
        let dialogTitle = app.staticTexts["dialog.title"]
        XCTAssertTrue(tap(delete, until: dialogTitle), "Bulk delete must confirm first")
        XCTAssertEqual(dialogTitle.label, "Delete selected meetings (2)?")
        XCTAssertEqual(app.buttons["dialog.primary"].label, "Delete 2")
        XCTAssertTrue(app.staticTexts["dialog.message"].label.contains("permanently deleted"))
        app.buttons["dialog.secondary"].tap()
        XCTAssertTrue(dialogTitle.waitForNonExistence(timeout: 5))
        XCTAssertTrue(selectedTitle(2).exists, "Cancelling the delete must keep the selection")
        for label in picked {
            XCTAssertTrue(cards.matching(NSPredicate(format: "label == %@", label)).firstMatch.exists)
        }

        XCTAssertTrue(tap(delete, until: dialogTitle))
        app.buttons["dialog.primary"].tap()

        // A confirmed delete leaves selection mode and the picked cards.
        XCTAssertTrue(app.buttons["meetings.actions"].waitForExistence(timeout: 10), "Selection mode did not end")
        for label in picked {
            let card = cards.matching(NSPredicate(format: "label == %@", label)).firstMatch
            XCTAssertTrue(card.waitForNonExistence(timeout: 5), "Deleted meeting is still listed")
        }
        XCTAssertTrue(cards.firstMatch.exists, "Meetings that were not picked must stay")
    }
}
