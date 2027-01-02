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

        // A menu picker; its options are buttons titled with the format's en name.
        let picker = app.buttons["share.format_picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        let obsidian = app.buttons["Obsidian"]
        XCTAssertTrue(tap(picker, until: obsidian))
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

    /// Reading mode says what it changes while it is on, and keeps the transcript on screen.
    func testReadingModeTurnsOnAndOff() {
        openFirstMeeting()
        app.buttons["tab.transcript"].tap()
        let mode = app.buttons["detail.transcript.reading_mode"]
        let note = app.staticTexts["detail.transcript.reading_note"]
        XCTAssertTrue(mode.waitForExistence(timeout: 10))
        if mode.isSelected { mode.tap() }
        XCTAssertFalse(note.exists)

        XCTAssertTrue(tap(mode, until: note))
        XCTAssertTrue(mode.isSelected)
        XCTAssertTrue(app.buttons["detail.transcript.text"].firstMatch.exists)

        mode.tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 5))
    }

    /// Touch and hold a line, tap the misheard word, write it right, and see the line corrected.
    func testAddingAWordToTheGlossaryCorrectsTheTranscript() {
        openFirstMeeting()
        app.buttons["tab.transcript"].tap()
        let line = app.buttons.matching(identifier: "detail.transcript.text")
            .matching(NSPredicate(format: "label CONTAINS 'roadmap'")).firstMatch
        XCTAssertTrue(scrollUntilExists(line))
        scrollIntoSafeArea(line)
        line.press(forDuration: 1.2)
        // A menu item is matched by its text: UIKit draws the menu and can drop the identifier.
        let add = app.buttons["Add to Glossary"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        // "Let's start with the Q3 roadmap."
        let word = app.buttons["glossary.shortcut.word.5"]
        XCTAssertTrue(tap(add, until: word))

        let save = app.buttons["glossary.shortcut.save"]
        XCTAssertFalse(save.isEnabled, "Nothing is chosen yet")
        word.tap()
        XCTAssertEqual(app.textFields["glossary.shortcut.forms"].value as? String, "roadmap")
        let spelling = app.textFields["glossary.shortcut.spelling"]
        XCTAssertTrue(scrollUntilExists(spelling))
        spelling.tap()
        spelling.typeText("Roadmapa")
        XCTAssertTrue(waitUntil(save, "enabled == true"))
        save.tap()

        let corrected = app.buttons.matching(identifier: "detail.transcript.text")
            .matching(NSPredicate(format: "label CONTAINS 'Roadmapa'")).firstMatch
        XCTAssertTrue(corrected.waitForExistence(timeout: 10))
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

    func testAskSourcesStayReachableWhileTypingAndKeepDraft() {
        launchAskReview()
        let input = anyElement("chat.input")
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("Review the plan")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        let sources = app.buttons["chat.sources.open"]
        XCTAssertTrue(sources.isHittable)
        XCTAssertGreaterThanOrEqual(sources.frame.height, 44)
        let done = app.buttons["chat.sources.done"]
        XCTAssertTrue(tap(sources, until: done))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "Review the plan")
    }

    func testSavedConversationReopensWithSourcesAndCanSaveItsDocument() {
        launchAskReview()
        let history = app.buttons["chat.history.open"]
        let session = app.buttons.containing(.staticText, identifier: "Saved planning conversation").firstMatch
        XCTAssertTrue(tap(history, until: session))
        XCTAssertTrue(tap(session, until: app.staticTexts["Here are the planning notes."]))
        let sources = app.buttons["chat.sources.open"]
        XCTAssertTrue(waitUntil(sources, "value CONTAINS '1 meeting'"))

        let activity = app.buttons["chat.activity.summary"].firstMatch
        let details = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@", "chat.activity.technical", "Details"
        )).firstMatch
        XCTAssertTrue(scrollUntilExists(activity))
        XCTAssertFalse(details.exists)
        XCTAssertTrue(tap(activity, until: details))
        details.tap()
        XCTAssertTrue(app.staticTexts["Origin not recorded"].waitForExistence(timeout: 5))

        // The document card itself opens the preview.
        let preview = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "chat.artifact.", "Planning notes"
        )).firstMatch
        revealChatAction(preview)
        let done = app.buttons["chat.artifact.preview.done"]
        XCTAssertTrue(tap(preview, until: done))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))

        let save = app.buttons["Save as document"].firstMatch
        revealChatAction(save)
        let saved = app.buttons["chat.artifact.open_saved"]
        XCTAssertTrue(tap(save, until: saved))
        revealChatAction(saved)
        XCTAssertTrue(tap(saved, until: app.navigationBars["Planning notes"]))
    }

    private func revealChatAction(_ action: XCUIElement) {
        let input = anyElement("chat.input")
        let top = app.navigationBars["Ask"].frame.maxY
        let bottom = input.frame.minY - 18
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let centerX = input.frame.midX - app.frame.minX
        let start = origin.withOffset(CGVector(dx: centerX, dy: bottom - app.frame.minY - 12))
        let end = origin.withOffset(CGVector(dx: centerX, dy: top - app.frame.minY + 28))
        for _ in 0..<5 where !action.isHittable || action.frame.maxY > bottom {
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(action.isHittable)
        XCTAssertLessThanOrEqual(action.frame.maxY, bottom)
    }

    private func launchAskReview() {
        app.terminate()
        app.launchArguments += ["UI-Testing-AskReview", "-settings.aiProvider", "anthropic",
                                "-settings.semanticSearchEnabled", "YES"]
        app.launch()
        let ask = app.buttons["root.destination.ask"]
        XCTAssertTrue(ask.waitForExistence(timeout: 10))
        ask.tap()
    }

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

    func testDocumentsOffersProviderSetupAtBlockedCreation() {
        let documents = app.buttons["root.destination.documents"]
        let setup = app.buttons["chat.artifact.provider.settings"]
        XCTAssertTrue(tap(documents, until: setup))
        XCTAssertTrue(tap(setup, until: anyElement("settings.providers.form")))
    }
}
