import XCTest

@MainActor
final class RecordingFlowUITests: XCTestCase {
    func testPauseAndResumeFromMiniBarThenPlaySavedAudio() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += [
            "UI-Testing-Screenshots", "UI-Testing-EmptyLibrary",
            "UI-Testing-DisableAnimations", "UI-Testing-ResetDefaults",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()

        let firstRecording = app.buttons["Record your first meeting"]
        XCTAssertTrue(firstRecording.waitForExistence(timeout: 10))
        firstRecording.tap()

        allowMicrophoneIfPrompted()

        let minimize = app.buttons["recorder.minimize"]
        XCTAssertTrue(minimize.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        app.buttons["recorder.discard"].tap()
        let discardTitle = app.staticTexts["dialog.title"]
        XCTAssertTrue(discardTitle.waitForExistence(timeout: 5))
        XCTAssertTrue(discardTitle.label.hasPrefix("Discard the recording for"))
        XCTAssertTrue(app.staticTexts["dialog.message"].label.contains("Stop recording to save them"))
        let keepRecording = app.buttons["dialog.secondary"]
        XCTAssertEqual(keepRecording.label, "Keep recording")
        keepRecording.tap()
        XCTAssertTrue(discardTitle.waitForNonExistence(timeout: 5))
        minimize.tap()
        let pause = app.buttons["recorder.mini.pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        pause.tap()
        XCTAssertTrue(pause.wait(for: \.label, toEqual: "Resume", timeout: 5))
        pause.tap()
        XCTAssertTrue(pause.wait(for: \.label, toEqual: "Pause", timeout: 5))
        app.buttons["recorder.mini.stop"].tap()

        XCTAssertTrue(app.buttons["tab.recordings"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["detail.recording_saved"].firstMatch.waitForExistence(timeout: 5))
        let play = app.buttons["Play recording"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "Play recording").count, 1)
        play.tap()
        XCTAssertTrue(app.buttons["Pause recording"].waitForExistence(timeout: 3))
    }

    func testLastLibraryRowCanOpenWhileTheMiniBarIsActiveAtAX5() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += [
            "UI-Testing-Screenshots", "UI-Testing-LongLibrary", "UI-Testing-AX5",
            "UI-Testing-DisableAnimations", "UI-Testing-ResetDefaults",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
            "-settings.meetingsSortOrder", "dateNewest", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()

        let record = app.buttons["meetings.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.tap()
        allowMicrophoneIfPrompted()
        let minimize = app.buttons["recorder.minimize"]
        XCTAssertTrue(minimize.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        minimize.tap()

        let stop = app.buttons["recorder.mini.stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        // The whole row has to clear the mini bar. The bar is taller than its buttons, and its edge takes a tap
        // without doing anything, so a row whose middle is only just above Stop may not open.
        let last = app.buttons.matching(identifier: "meetingCard")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Planning session 24")).firstMatch
        for _ in 0..<20 {
            if last.exists && last.isHittable && last.frame.maxY < stop.frame.minY { break }
            app.swipeUp()
        }
        XCTAssertTrue(last.isHittable)
        let positions = "row \(last.frame), stop \(stop.frame)"
        XCTAssertLessThan(last.frame.maxY, stop.frame.minY, positions)
        last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["tab.recordings"].waitForExistence(timeout: 5), "The tap opened no meeting: \(positions)")
        XCTAssertTrue(app.staticTexts["Planning session 24"].firstMatch.exists)
        XCTAssertTrue(stop.isHittable)
        stop.tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 10))
    }

    func testAllowingTheMicrophoneInSettingsStartsTheRecordingOnReturn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += [
            "UI-Testing-Screenshots", "UI-Testing-EmptyLibrary", "UI-Testing-MicrophoneDenied",
            "UI-Testing-DisableAnimations", "UI-Testing-ResetDefaults",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()

        let firstRecording = app.buttons["Record your first meeting"]
        XCTAssertTrue(firstRecording.waitForExistence(timeout: 10))
        firstRecording.tap()
        let retry = app.buttons["recorder.permission.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Open Settings"].isHittable)

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackgroundSuspended, timeout: 10)
            || app.state == .runningBackground)
        app.activate()
        allowMicrophoneIfPrompted()

        let minimize = app.buttons["recorder.minimize"]
        XCTAssertTrue(minimize.wait(for: \.isEnabled, toEqual: true, timeout: 15))
        XCTAssertFalse(retry.exists)
        XCTAssertTrue(app.staticTexts["recorder.status"].label.hasPrefix("Recording"))
        app.buttons["recorder.stop"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.recording_saved"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(identifier: "Play recording").count, 1)
    }

    func testRecorderKeepsItsControlsInReachAtAX5() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += [
            "UI-Testing-Screenshots", "UI-Testing-LongLibrary", "UI-Testing-AX5",
            "UI-Testing-DisableAnimations", "UI-Testing-ResetDefaults",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        app.launch()
        let record = app.buttons["meetings.record"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.tap()
        allowMicrophoneIfPrompted()
        XCTAssertTrue(app.buttons["recorder.minimize"].wait(for: \.isEnabled, toEqual: true, timeout: 15))

        let stop = app.buttons["recorder.stop"]
        let window = app.windows.firstMatch.frame
        for control in [stop, app.buttons["Pause"], app.buttons["Choose Microphone"]] {
            XCTAssertTrue(control.isHittable, control.label)
            XCTAssertTrue(window.contains(control.frame), "\(control.label) \(control.frame)")
        }
        let status = app.staticTexts["recorder.status"]
        XCTAssertTrue(status.exists)
        XCTAssertLessThanOrEqual(status.frame.maxX, window.maxX)

        let title = app.textFields["recorder.title"]
        XCTAssertTrue(title.isHittable)
        title.tap()
        title.typeText("Kickoff\n")
        XCTAssertEqual(title.value as? String, "Kickoff")
        XCTAssertTrue(stop.wait(for: \.isHittable, toEqual: true, timeout: 5))
        stop.tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: 10))
    }

    private func allowMicrophoneIfPrompted() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["Allow", "OK", "Permitir"])
        ).firstMatch
        if allow.waitForExistence(timeout: 2) { allow.tap() }
    }
}
