//
//  ShareAndChatFlowUITests.swift
//  KurnUITests
//
//  Share sheet up to the Obsidian format choice (stopping short of the system
//  activity sheet, which is not this app's UI), and the Ask/Chat entry point
//  with no provider configured — a seeded launch has no API key and no
//  semantic index, so the chat must land on its empty state and keep the
//  composer disabled rather than attempt a network call.
//

import XCTest

final class ShareAndChatFlowUITests: FlowUITestCase {

    // MARK: - Share

    func testShareSheetSwitchesToObsidianFormat() {
        openFirstMeeting()
        openShareSheet()

        let explanation = app.staticTexts["share.format_explanation"]
        XCTAssertTrue(scrollUntilExists(explanation), "Format explanation footer missing")
        let standardExplanation = explanation.label

        // The format is now a row of chips in the "Format" section; each chip
        // is a button titled with the format's en name.
        XCTAssertTrue(anyElement("share.format_picker").waitForExistence(timeout: 10))
        let obsidian = app.buttons["Obsidian"]
        XCTAssertTrue(obsidian.waitForExistence(timeout: 5))
        obsidian.tap()

        let switched = NSPredicate { _, _ in explanation.label != standardExplanation }
        let expectation = XCTNSPredicateExpectation(predicate: switched, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 5), .completed)
        XCTAssertTrue(explanation.label.localizedCaseInsensitiveContains("frontmatter"))

        XCTAssertTrue(app.buttons["share.share_button"].isEnabled, "Seeded meeting has transcripts to share")
        app.buttons["share.cancel"].tap()
        XCTAssertTrue(explanation.waitForNonExistence(timeout: 5))
    }

    func testShareSheetPreselectsTranscribedRecordings() {
        openFirstMeeting()
        openShareSheet()

        let share = app.buttons["share.share_button"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        XCTAssertTrue(share.isEnabled)
        XCTAssertTrue(app.buttons["share.copy_all"].isEnabled)
    }

    func testSharingFromSummaryStartsWithOnlyThatSummary() {
        openFirstMeeting()
        app.buttons["tab.summary"].tap()
        XCTAssertTrue(scrollUntilExists(app.staticTexts["Yesterday"]))
        let summaryShare = app.buttons["detail.summary.share"]
        let share = app.buttons["share.share_button"]
        XCTAssertTrue(scrollUntilExists(summaryShare))
        XCTAssertTrue(tap(summaryShare, until: share, timeout: 10))
        XCTAssertEqual(share.label, "Share (1)")
        XCTAssertTrue(app.buttons["share.copy_all"].isEnabled)
    }

    func testTranscriptTimestampOpensAudioWithAnAdjustablePosition() {
        openFirstMeeting()
        app.buttons["tab.transcript"].tap()
        let timestamp = app.buttons["detail.transcript.timestamp"].firstMatch
        XCTAssertTrue(scrollUntilExists(timestamp))
        let audio = app.buttons["detail.transcript.open_audio"]
        XCTAssertTrue(tap(timestamp, until: audio, timeout: 10))
        audio.tap()

        let position = app.sliders["detail.player.position"]
        XCTAssertTrue(scrollUntilExists(position))
        scrollIntoSafeArea(position)
        XCTAssertTrue(position.isHittable)
        position.adjust(toNormalizedSliderPosition: 0.6)
        let close = app.buttons["detail.player.close"]
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(position.waitForNonExistence(timeout: 5))
    }

    func testAudioRowAndLastPlayerControlAreReachableAtAX5() {
        app.terminate()
        app.launchArguments += ["UI-Testing-AX5", "-UIPreferredContentSizeCategoryName",
                                "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        openFirstMeeting()
        app.buttons["tab.recordings"].tap()

        let play = app.buttons["detail.recording.play"].firstMatch
        XCTAssertTrue(scrollUntilExists(play))
        scrollIntoSafeArea(play)
        XCTAssertTrue(play.isHittable)
        XCTAssertGreaterThanOrEqual(play.frame.width, 44)
        XCTAssertGreaterThanOrEqual(play.frame.height, 44)
        play.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let lastControl = app.buttons["detail.player.voice"]
        XCTAssertTrue(scrollUntilExists(lastControl))
        scrollIntoSafeArea(lastControl)
        XCTAssertTrue(lastControl.isHittable)
        XCTAssertTrue(app.frame.contains(lastControl.frame))
    }

    private func openShareSheet() {
        let more = app.buttons["detail.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        let share = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@", "detail.share", "Share"
        )).firstMatch
        XCTAssertTrue(tap(more, until: share))
        share.tap()
    }

    // MARK: - Chat

    func testAskWithoutACloudProviderShowsTheNoticeAndDisablesTheComposer() {
        let ask = app.buttons["root.destination.ask"]
        XCTAssertTrue(ask.waitForExistence(timeout: 10))
        ask.tap()

        let notice = anyElement("chat.artifact.provider.notice")
        let disabledState = anyElement("chat.disabled_state")
        let rendered = NSPredicate { _, _ in notice.exists || disabledState.exists }
        let expectation = XCTNSPredicateExpectation(predicate: rendered, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 10), .completed)

        // Without an agent-capable provider the composer is not rendered at
        // all — not merely disabled.
        let send = app.buttons["chat.send"]
        XCTAssertFalse(send.waitForExistence(timeout: 3), "Composer must be absent without a cloud provider")
        let input = anyElement("chat.input")
        XCTAssertFalse(input.exists, "Composer input must be absent without a cloud provider")
    }
}
