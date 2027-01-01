//
//  SettingsFlowUITests.swift
//  KurnUITests
//
//  Settings drill-down flows: Providers (the on-device default with no API key
//  configured), Transcription (choosing an engine that needs a model download
//  must ask first and leave the selection untouched when declined), Storage
//  and Health & Recovery (a clean seeded store reports nothing to recover).
//
//  The transcription flow is the one that exercises a resilience rule rather
//  than navigation: `ModelDownloadController.selectTranscriptionEngine` never
//  starts a download without consent, so cancelling the dialog is the "switch
//  engine without download" path — the engine stays on Apple Speech and no
//  network is touched.
//

import XCTest

final class SettingsFlowUITests: FlowUITestCase {

    // MARK: - Diagnostics

    /// The log is read off the main thread: the row answers the tap at once, then the share sheet opens.
    func testExportingLogsOpensTheShareSheet() {
        openSupportScreen("settings.link.diagnostics")
        let export = app.buttons["settings.diagnostics.export"]
        XCTAssertTrue(scrollUntilExists(export))
        export.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].firstMatch.waitForExistence(timeout: 30))
    }

    // MARK: - Privacy & Cloud

    func testPrivacyCloudRendersEditableToggles() {
        openSettingsScreen("settings.link.providers")
        let addButton = app.buttons["settings.providers.add"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10))
        addButton.tap()

        let nameField = app.textFields["settings.providers.add.name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("Test Cloud")
        let saveButton = app.buttons["settings.providers.add.save"]
        XCTAssertTrue(saveButton.waitForExistence(timeout: 5))
        saveButton.tap()
        XCTAssertTrue(anyElement("settings.providers.form").waitForExistence(timeout: 5))
        goBack(to: "Settings")

        let privacyRow = app.buttons["settings.link.privacyCloud"]
        XCTAssertTrue(scrollUntilExists(privacyRow))
        scrollIntoSafeArea(privacyRow)
        XCTAssertTrue(tapUntilCovered(privacyRow))

        XCTAssertTrue(anyElement("settings.privacy_cloud.form").waitForExistence(timeout: 10))
        let onRequest = app.switches["privacy.cloud.onRequest"]
        let automatic = app.switches["privacy.cloud.automatic"]
        let audio = app.switches["privacy.cloud.audio"]
        XCTAssertTrue(onRequest.waitForExistence(timeout: 5))
        XCTAssertTrue(audio.waitForExistence(timeout: 5))
        XCTAssertEqual(onRequest.value as? String, "1")
        XCTAssertEqual(automatic.value as? String, "0")
        XCTAssertEqual(audio.value as? String, "0")

        // Grant both automatic text and audio upload permissions.
        automatic.switches.firstMatch.tap()
        XCTAssertTrue(waitUntil(automatic, "value == '1'"))
        audio.switches.firstMatch.tap()
        XCTAssertTrue(waitUntil(audio, "value == '1'"))

        // Turning off the Automatic toggle alone explains audio is unchanged;
        // cancelling keeps both on, confirming turns off only automatic text.
        automatic.switches.firstMatch.tap()
        let dialogTitle = app.staticTexts["dialog.title"]
        XCTAssertTrue(dialogTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(dialogTitle.label, "Stop automatic text sending?")
        let textOnlyMessage = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Audio upload for cloud transcription is not changed")
        ).firstMatch
        XCTAssertTrue(textOnlyMessage.waitForExistence(timeout: 5))
        app.buttons["dialog.secondary"].tap()
        XCTAssertTrue(dialogTitle.waitForNonExistence(timeout: 5))
        XCTAssertEqual(automatic.value as? String, "1")
        XCTAssertEqual(audio.value as? String, "1")

        automatic.switches.firstMatch.tap()
        XCTAssertTrue(dialogTitle.waitForExistence(timeout: 5))
        app.buttons["dialog.primary"].tap()
        XCTAssertTrue(dialogTitle.waitForNonExistence(timeout: 5))
        XCTAssertEqual(automatic.value as? String, "0")
        XCTAssertEqual(audio.value as? String, "1")
        XCTAssertEqual(onRequest.value as? String, "1")

        // Re-enable automatic text and confirm the bulk "Stop automatic sending"
        // action revokes both automatic text and audio upload.
        automatic.switches.firstMatch.tap()
        XCTAssertTrue(waitUntil(automatic, "value == '1'"))
        let bulkRevoke = app.buttons["privacy.cloud.revoke"]
        XCTAssertTrue(bulkRevoke.waitForExistence(timeout: 5))
        bulkRevoke.tap()
        XCTAssertTrue(dialogTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(dialogTitle.label, "Stop automatic sending?")
        let bulkMessage = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Cloud and live transcription")
        ).firstMatch
        XCTAssertTrue(bulkMessage.waitForExistence(timeout: 5))
        app.buttons["dialog.primary"].tap()
        XCTAssertTrue(dialogTitle.waitForNonExistence(timeout: 5))
        XCTAssertEqual(automatic.value as? String, "0")
        XCTAssertEqual(audio.value as? String, "0")
        XCTAssertEqual(onRequest.value as? String, "1")

        XCTAssertTrue(scrollUntilExists(app.switches["privacy.cloud.requireAuth"]))
        XCTAssertTrue(scrollUntilExists(app.switches["privacy.cloud.hideLiveActivityTitle"]))
        XCTAssertTrue(scrollUntilExists(app.switches["privacy.cloud.templatesSync"]))
        XCTAssertTrue(scrollUntilExists(app.switches["privacy.cloud.diagnosticReports"]))
    }

    // MARK: - Providers

    func testProvidersListsBuiltInProvidersAndAddAction() {
        openSettingsScreen("settings.link.providers")

        XCTAssertTrue(anyElement("settings.providers.form").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["settings.providers.row.apple-on-device"].exists)
        XCTAssertTrue(app.buttons["settings.providers.row.openAI"].exists)
        XCTAssertTrue(app.buttons["settings.providers.add"].exists)
    }

    func testOpeningAProviderPushesItsEditor() {
        openSettingsScreen("settings.link.providers")

        let row = app.buttons["settings.providers.row.openAI"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()

        XCTAssertTrue(anyElement("settings.providers.editor").waitForExistence(timeout: 5))
        goBack(to: "AI Providers")
        XCTAssertTrue(anyElement("settings.providers.form").waitForExistence(timeout: 5))
    }

    // MARK: - Transcription

    func testLocalProfileShowsItsFirstDownloadInSimple() {
        app.terminate()
        app.launchArguments += ["UI-Testing-PresetDownloads", "UI-Testing-HoldFirstPresetDownload",
                                "-settings.defaultLanguage", "portuguese"]
        app.launch()
        openSettingsScreen("settings.link.transcription")
        let simple = app.buttons["Simple"]
        XCTAssertTrue(simple.waitForExistence(timeout: 5))
        simple.tap()
        let profile = app.buttons["settings.preset.bestOnDevice"]
        XCTAssertTrue(scrollUntilExists(profile))
        scrollIntoSafeArea(profile)
        let consent = app.buttons["dialog.primary"]
        XCTAssertTrue(tap(profile, until: consent))
        consent.tap()

        let cancel = app.buttons["settings.model_download.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(cancel.isHittable)
        XCTAssertTrue(simple.isSelected)
        XCTAssertTrue(app.staticTexts["settings.preset.preparing"].label.contains("Best on device"))
        let progress = anyElement("operation.outcome.running")
        XCTAssertTrue(waitUntil(progress, "label CONTAINS '50%'"))
        XCTAssertFalse(profile.isSelected)

        XCTAssertTrue(tap(cancel, until: app.staticTexts["Download cancelled"]))
        XCTAssertTrue(app.staticTexts["settings.preset.preparing"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(simple.isSelected)
    }

    func testCancellingASecondPresetDownloadKeepsThePreviousPreset() {
        app.terminate()
        app.launchArguments += ["UI-Testing-PresetDownloads", "-settings.defaultLanguage", "portuguese"]
        app.launch()
        openSettingsScreen("settings.link.transcription")

        let simple = app.buttons["Simple"]
        XCTAssertTrue(simple.waitForExistence(timeout: 5))
        simple.tap()
        let basic = app.buttons["settings.preset.basic"]
        XCTAssertTrue(scrollUntilExists(basic))
        scrollIntoSafeArea(basic)
        basic.tap()
        XCTAssertTrue(basic.wait(for: \.isSelected, toEqual: true, timeout: 5))

        let onDevice = app.buttons["settings.preset.bestOnDevice"]
        for _ in 0..<5 where !onDevice.isHittable { app.swipeDown() }
        XCTAssertTrue(onDevice.isHittable)
        let consent = app.buttons["dialog.primary"]
        XCTAssertTrue(tap(onDevice, until: consent))
        XCTAssertTrue(app.staticTexts["dialog.message"].label.contains("Nemotron Unified"))
        consent.tap()
        let nextConsent = app.staticTexts["dialog.message"]
        XCTAssertTrue(waitUntil(nextConsent, "label CONTAINS 'Nemotron 3'", timeout: 10))
        consent.tap()

        let cancel = app.buttons["settings.model_download.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(anyElement("operation.outcome.running").exists)
        XCTAssertTrue(simple.isSelected)
        XCTAssertTrue(app.staticTexts["settings.preset.preparing"].exists)
        XCTAssertTrue(tap(cancel, until: app.staticTexts["Download cancelled"]))
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))

        XCTAssertTrue(scrollUntilExists(basic))
        XCTAssertTrue(basic.isSelected)
        XCTAssertFalse(onDevice.isSelected)
    }

    /// A fresh install runs the Basic preset, so the screen opens in Simple.
    /// Adds a term from the Simple mode, sees a clash explained, and deletes the term.
    func testGlossaryTermCanBeAddedAndDeleted() {
        openSettingsScreen("settings.link.transcription")
        let link = app.buttons["settings.transcription.glossary"]
        XCTAssertTrue(scrollUntilExists(link))
        scrollIntoSafeArea(link)
        let add = app.buttons["glossary.add"]
        XCTAssertTrue(tap(link, until: add))

        let term = app.textFields["glossary.term"]
        XCTAssertTrue(tap(add, until: term))
        let save = app.buttons["glossary.save"]
        XCTAssertFalse(save.isEnabled, "An empty term must not be saved")
        term.tap()
        term.typeText("Kurn")
        save.tap()
        let row = app.buttons["glossary.row.Kurn"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))

        XCTAssertTrue(tap(add, until: term))
        term.tap()
        term.typeText("kurn")
        XCTAssertTrue(anyElement("glossary.conflict").waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled, "A repeated term must not be saved")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(term.waitForNonExistence(timeout: 5))

        let delete = app.buttons["glossary.delete"]
        XCTAssertTrue(tap(row, until: delete))
        XCTAssertTrue(tap(delete, until: app.buttons["dialog.primary"]))
        app.buttons["dialog.primary"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
    }

    private func openAdvancedTranscription() {
        openSettingsScreen("settings.link.transcription")
        let advanced = app.buttons["Advanced"]
        XCTAssertTrue(advanced.waitForExistence(timeout: 10))
        advanced.tap()
    }

    func testDecliningAModelDownloadKeepsTheCurrentEngine() {
        openAdvancedTranscription()

        let picker = anyElement("settings.transcription.engine")
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        let before = pickerValue(picker)
        XCTAssertTrue(before.contains("Apple Speech"), "Fresh install should default to Apple Speech, got \(before)")

        picker.tap()
        // Menu-picker options carry no identifiers of their own; the en
        // `transcription.fluid_parakeet` string is the only stable handle.
        let parakeet = app.buttons["FluidAudio (on-device)"]
        XCTAssertTrue(parakeet.waitForExistence(timeout: 5))
        parakeet.tap()

        let dialogTitle = app.staticTexts["dialog.title"]
        XCTAssertTrue(dialogTitle.waitForExistence(timeout: 5), "Consent dialog must precede any download")
        app.buttons["dialog.secondary"].tap()
        XCTAssertTrue(dialogTitle.waitForNonExistence(timeout: 5))

        XCTAssertEqual(pickerValue(picker), before)
    }

    func testDecliningNemotronDiarizationKeepsPyannoteDefaults() throws {
        openAdvancedTranscription()

        let picker = anyElement("settings.fluid_audio.diarization_model")
        XCTAssertTrue(scrollUntilExists(picker), "The default FluidAudio diarization model picker is missing")
        // The model picker row is recycled out of the list hierarchy when it
        // scrolls past the top edge, so anchor on the speaker-count stepper at
        // the bottom of the same section (always on screen once "Who spoke"
        // is reached) and walk the picker back down into the safe area.
        let speakers = app.steppers.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Number of Speakers")
        ).firstMatch
        XCTAssertTrue(scrollUntilExists(speakers), "The diarization speaker-count control is missing")
        for _ in 0..<8 where !picker.isHittable { app.swipeDown() }
        XCTAssertTrue(picker.isHittable, "The diarization model picker is not reachable")
        let before = pickerValue(picker)
        XCTAssertTrue(before.contains("Pyannote"), "Fresh install should default to Pyannote, got \(before)")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])

        let nemotron = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Nemotron 3")).firstMatch
        XCTAssertTrue(tap(picker, until: nemotron), "The Nemotron 3 diarization option is missing")
        XCTAssertTrue(nemotron.isEnabled)
        nemotron.tap()
        cancelModelConsent(named: "Nemotron 3")

        XCTAssertEqual(pickerValue(picker), before)
        XCTAssertTrue(picker.isEnabled)
        let batch = anyElement("settings.fluid_audio.segmentation_batch")
        XCTAssertTrue(scrollGentlyUntilExists(batch), "Cancelling must preserve Pyannote's segmentation controls")
        let batchValue = pickerValue(batch)
        XCTAssertTrue(batchValue.contains("32"), "The preserved batch default should be 32, got \(batchValue)")
        XCTAssertTrue(batch.isEnabled)

        let speakerCount = app.steppers.matching(NSPredicate(format: "label BEGINSWITH %@", "Number of Speakers")).firstMatch
        XCTAssertTrue(scrollUntilExists(speakerCount), "Cancelling must preserve Pyannote's pinned speaker-count control")
        let speakerValue = "\(speakerCount.label) \(pickerValue(speakerCount))"
        XCTAssertTrue(speakerValue.contains("Auto"), "The pinned speaker-count default should remain Auto, got \(speakerValue)")
        XCTAssertTrue(speakerCount.isEnabled)
    }

    func testDecliningUnifiedLiveModelKeepsAutomaticAndPreviewOff() throws {
        openAdvancedTranscription()
        let live = app.buttons["settings.transcription.live"]
        XCTAssertTrue(live.waitForExistence(timeout: 5))
        XCTAssertTrue(live.label.contains("Off"), "The row should say live transcription is off, got \(live.label)")

        let preview = app.switches["Live Transcription"]
        XCTAssertTrue(tap(live, until: preview))
        XCTAssertEqual(preview.value as? String, "0", "Fresh install should leave live transcription off")

        let picker = anyElement("settings.fluid_audio.live_model")
        XCTAssertTrue(scrollUntilExists(picker), "The live preview model picker is missing")
        scrollIntoSafeArea(picker)
        let before = pickerValue(picker)
        XCTAssertTrue(before.contains("Automatic"), "Fresh install should default to Automatic, got \(before)")
        XCTAssertTrue(before.contains("Parakeet EOU / Nemotron Multilingual"))

        let unified = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Nemotron Unified 0.6B")).firstMatch
        XCTAssertTrue(tap(picker, until: unified), "The Nemotron Unified live-preview option is missing")
        XCTAssertTrue(unified.isEnabled)
        unified.tap()
        cancelModelConsent(named: "Nemotron Unified 0.6B")

        XCTAssertEqual(pickerValue(picker), before)
        XCTAssertTrue(picker.isEnabled)
        XCTAssertEqual(preview.value as? String, "0", "Cancelling model consent must not enable live preview")
        XCTAssertTrue(preview.isEnabled)
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])

        let back = app.navigationBars["Live Transcription"].buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        back.tap()
        XCTAssertTrue(live.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.buttons["Advanced"].isSelected, "Coming back must keep the chosen mode")
    }

    func testCloudLivePermissionCoversTheScreenAndCancelKeepsTheModel() {
        app.terminate()
        app.launchArguments.append("UI-Testing-AskReview")
        app.launch()
        openAdvancedTranscription()
        let preview = app.switches["Live Transcription"]
        XCTAssertTrue(tap(app.buttons["settings.transcription.live"], until: preview))
        let picker = anyElement("settings.fluid_audio.live_model")
        XCTAssertTrue(scrollUntilExists(picker))
        let before = pickerValue(picker)
        let cloud = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Scribe")).firstMatch
        XCTAssertTrue(tap(picker, until: cloud), "The cloud model is missing with a saved key")
        cloud.tap()

        let title = app.staticTexts["dialog.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        // Attached to the picker's row, the dialog was cut to it: only its buttons could be seen.
        XCTAssertTrue(title.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(app.staticTexts["dialog.message"].isHittable)
        XCTAssertFalse(preview.isHittable, "The dialog must cover the whole screen")
        app.buttons["dialog.secondary"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertEqual(pickerValue(picker), before)
    }

    // MARK: - Storage / Health & Recovery

    func testStorageScreenRenders() {
        openSettingsScreen("settings.link.storage")
        XCTAssertTrue(anyElement("settings.storage.form").waitForExistence(timeout: 10))
    }

    func testHealthRecoveryRendersAllClearOrRecentFailures() {
        openSupportScreen("settings.link.health")

        XCTAssertTrue(anyElement("health.list").waitForExistence(timeout: 10))

        // The seeded store has nothing to recover, but the reliability event
        // log is real on-disk state shared by every suite in this simulator
        // (`ModelStoreRecoveryUITests` deliberately records boot failures),
        // so either the all-clear row or the recent-failures section is the
        // correct rendering — never an empty list.
        // Identifiers set on a `Label` or `NavigationLink` inside a `List`
        // row are not always surfaced by XCUITest, so the visible en strings
        // are accepted as the second handle.
        // The events link sits below up to 100 per-event rows, so the first
        // failure row is the reliable handle (its log line starts with
        // "<operation>: failed").
        let allClear = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier IN %@ OR label IN %@",
                ["health.all_clear", "health.needs_attention"],
                ["Nothing needs attention", "Needs attention"]
            )
        ).firstMatch
        let failures = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier IN %@ OR label CONTAINS %@ OR label == %@",
                ["health.recent_failure", "health.view_all_events"], ": failed ", "View All Reliability Events"
            )
        ).firstMatch
        if allClear.waitForExistence(timeout: 5) { return }
        XCTAssertTrue(scrollUntilExists(failures), "Health & Recovery rendered neither all-clear nor recent failures")
    }

    private func cancelModelConsent(named modelName: String) {
        let title = app.staticTexts["dialog.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Consent must precede any model download")
        XCTAssertEqual(title.label, "One-Time Model Download")
        let message = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Download \(modelName) (")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5), "Generic consent must name \(modelName)")
        XCTAssertTrue(message.label.contains("approximately"), "Consent must disclose the approximate download size")
        let cancel = app.buttons["dialog.secondary"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertEqual(cancel.label, "Cancel")
        cancel.tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
    }
}
