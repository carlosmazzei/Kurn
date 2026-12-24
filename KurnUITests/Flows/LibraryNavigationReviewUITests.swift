import XCTest

@MainActor
final class LibraryNavigationReviewUITests: XCTestCase {
    func testCurrentDestinationsReturnToTheLibrary() {
        measureReturnPaths(experiment: false)
    }

    func testNamedLibraryExitReturnsToTheSameContext() {
        measureReturnPaths(experiment: true)
    }

    func testFindKnowledgeControlsAndAdvancedTranscription() {
        let app = launch()
        app.buttons["nav.settings"].tap()
        let knowledge = app.buttons["settings.link.knowledge"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10))
        let hubSwipes = reveal(knowledge, in: app)
        knowledge.tap()

        let start = app.switches["knowledge.settings.enabled"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        recordScreenshot(app, "knowledge-settings-start")
        let scope = app.buttons["knowledge.settings.scope"]
        let scopeSwipes = reveal(scope, in: app)
        scope.tap()
        let done = app.buttons["knowledge.settings.scopeDone"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))

        reveal(start, in: app, swipingUp: false)
        let export = app.switches["knowledge.settings.export"]
        let exportSwipes = reveal(export, in: app)
        recordScreenshot(app, "knowledge-settings-export")
        reveal(start, in: app, swipingUp: false)
        let delete = app.buttons["knowledge.settings.delete"]
        let deleteSwipes = reveal(delete, in: app)
        delete.tap()
        let cancel = app.buttons["dialog.secondary"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        recordScreenshot(app, "knowledge-settings-delete-warning")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        print("UI-REVIEW settings knowledge_hub_swipes=\(hubSwipes) scope_swipes=\(scopeSwipes) export_swipes=\(exportSwipes) delete_swipes=\(deleteSwipes)")

        app.navigationBars["Knowledge"].buttons.firstMatch.tap()
        let transcription = app.buttons["settings.link.transcription"]
        XCTAssertTrue(transcription.waitForExistence(timeout: 5))
        let transcriptionSwipes = reveal(transcription, in: app)
        transcription.tap()
        let simple = app.buttons["Simple"]
        XCTAssertTrue(simple.waitForExistence(timeout: 5))
        simple.tap()
        app.buttons["Advanced"].tap()
        let engine = app.descendants(matching: .any)["settings.transcription.engine"].firstMatch
        let engineSwipes = reveal(engine, in: app)
        recordScreenshot(app, "transcription-advanced-engine")
        print("UI-REVIEW settings transcription_hub_swipes=\(transcriptionSwipes) advanced_engine_swipes=\(engineSwipes)")
    }

    private func measureReturnPaths(experiment: Bool) {
        let app = launch(experiment: experiment)
        let search = app.searchFields["Search meetings"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("Planning session\n")
        let anchor = app.buttons.matching(identifier: "meetingCard")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Planning session 14")).firstMatch
        let scrolls = reveal(anchor, in: app)
        let variant = experiment ? "named-exit" : "current"
        recordScreenshot(app, "\(variant)-library-query")
        let destinations = [
            ("knowledge", app.buttons["knowledge.actions"]),
            ("ask", app.navigationBars["Ask"]),
            ("documents", app.buttons["documents.new"])
        ]
        for (destination, arrival) in destinations {
            let entry = app.buttons["root.destination.\(destination)"]
            XCTAssertTrue(entry.waitForExistence(timeout: 5))
            XCTAssertTrue(entry.isHittable)
            entry.tap()
            XCTAssertTrue(arrival.waitForExistence(timeout: 10))
            recordScreenshot(app, "\(variant)-\(destination)")

            let exit: XCUIElement
            if experiment {
                exit = app.buttons["root.return_to_library"]
            } else if destination == "documents" {
                exit = app.navigationBars["Documents"].buttons.firstMatch
            } else {
                exit = app.buttons["Done"].firstMatch
            }
            XCTAssertTrue(exit.waitForExistence(timeout: 5))
            XCTAssertTrue(exit.isHittable)
            let exitLabel = exit.label
            exit.tap()
            XCTAssertTrue(arrival.waitForNonExistence(timeout: 5))
            XCTAssertTrue(entry.waitForExistence(timeout: 5))

            let queryPreserved = (search.value as? String) == "Planning session"
            let rowVisible = anchor.exists && anchor.isHittable
            print("UI-REVIEW navigation variant=\(variant) destination=\(destination) exit=\(exitLabel) query_preserved=\(queryPreserved) row_visible=\(rowVisible) initial_swipes=\(scrolls)")
            XCTAssertTrue(queryPreserved, "Returning should retain the library query")
            if experiment { XCTAssertTrue(rowVisible, "The named exit should keep the prior row reachable") }
            if !rowVisible { reveal(anchor, in: app) }
        }
    }

    @discardableResult
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipingUp: Bool = true) -> Int {
        var swipes = 0
        while !element.isHittable && swipes < 12 {
            if swipingUp { app.swipeUp() } else { app.swipeDown() }
            swipes += 1
        }
        XCTAssertTrue(element.isHittable, "Could not reach \(element)")
        return swipes
    }

    private func launch(experiment: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += [
            "UI-Testing-Screenshots", "UI-Testing-DisableAnimations", "UI-Testing-ResetDefaults",
            "UI-Testing-DefaultDynamicType", "UI-Testing-KnowledgeFixture", "UI-Testing-LongLibrary",
            "-settings.knowledgeEnabled", "YES", "-settings.semanticSearchEnabled", "NO",
            "-settings.meetingsSortOrder", "dateNewest", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"
        ]
        if experiment { app.launchArguments.append("UI-Testing-LibraryReturnExperiment") }
        app.launch()
        return app
    }

    private func recordScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
