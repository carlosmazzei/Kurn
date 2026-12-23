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

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["Allow", "OK", "Permitir"])
        ).firstMatch
        if allow.waitForExistence(timeout: 2) { allow.tap() }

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
}
