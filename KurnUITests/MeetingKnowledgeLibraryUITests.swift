import XCTest

/// The whole-library reader UI tests: list, search, and exploring an entity in the scoped reader (K8.5).
extension MeetingKnowledgeUITests {
    func testWholeLibraryListsEntitiesAndOpensAPageFromTheSourcePicker() throws {
        continueAfterFailure = false
        let app = launch()
        let knowledge = app.buttons["root.destination.knowledge"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10))
        knowledge.tap()
        let choose = app.buttons["knowledge.chooseSources"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        choose.tap()
        let whole = app.buttons["knowledge.library.open"]
        XCTAssertTrue(whole.waitForExistence(timeout: 10))
        whole.tap()
        let entity = app.buttons["knowledge.library.entity"].firstMatch
        XCTAssertTrue(entity.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["knowledge.library.summary"].exists)
        capture(app, named: "knowledge-whole-library")
        entity.tap()
        XCTAssertTrue(app.staticTexts["knowledge.browser.claim"].firstMatch.waitForExistence(timeout: 10))
        // A library page offers no route that needs a chosen set of meetings.
        XCTAssertFalse(app.buttons["knowledge.browser.timeline"].exists)
        XCTAssertFalse(app.buttons["knowledge.browser.graph"].exists)
    }

    /// K8.5: the library list narrows to what the search names — prefix tokens over names and aliases —
    /// and says when nothing matches.
    func testWholeLibrarySearchNarrowsTheListToWhatMatches() throws {
        continueAfterFailure = false
        let app = launch(graph: true)
        let knowledge = app.buttons["root.destination.knowledge"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10))
        knowledge.tap()
        let choose = app.buttons["knowledge.chooseSources"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        choose.tap()
        let whole = app.buttons["knowledge.library.open"]
        XCTAssertTrue(whole.waitForExistence(timeout: 10))
        whole.tap()
        let rows = app.buttons.matching(identifier: "knowledge.library.entity")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 15))
        XCTAssertTrue(rows.matching(
            NSPredicate(format: "label CONTAINS 'Example portal'")).firstMatch.exists)
        XCTAssertTrue(rows.matching(
            NSPredicate(format: "label CONTAINS 'Example platform team'")).firstMatch.exists)
        let search = app.searchFields.matching(
            NSPredicate(format: "placeholderValue == 'Search pages and facts'")).firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("porta")
        XCTAssertTrue(app.staticTexts["knowledge.library.summary"].waitForExistence(timeout: 5))
        XCTAssertTrue(rows.matching(
            NSPredicate(format: "label CONTAINS 'Example portal'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(rows.matching(
            NSPredicate(format: "label CONTAINS 'Example platform team'")).firstMatch.exists)
        search.typeText("zz")
        XCTAssertTrue(app.descendants(matching: .any)["knowledge.library.search_empty"].waitForExistence(timeout: 5))
        capture(app, named: "knowledge-whole-library-search")
    }

    /// K8.5: a library page opens the scoped reader on the meetings it was said in,
    /// where the entity's relations, timeline and evidence work as usual.
    func testLibraryPageExploresItsEntityInTheScopedReader() throws {
        continueAfterFailure = false
        let app = launch(graph: true)
        let knowledge = app.buttons["root.destination.knowledge"]
        XCTAssertTrue(knowledge.waitForExistence(timeout: 10))
        knowledge.tap()
        let choose = app.buttons["knowledge.chooseSources"]
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        choose.tap()
        let whole = app.buttons["knowledge.library.open"]
        XCTAssertTrue(whole.waitForExistence(timeout: 10))
        whole.tap()
        let entity = app.buttons["knowledge.library.entity"].firstMatch
        XCTAssertTrue(entity.waitForExistence(timeout: 15))
        entity.tap()
        let explore = app.buttons["knowledge.library.explore"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        explore.tap()
        // The sheet shares the hierarchy with the library page behind it; the reader copy is the hittable one.
        let matches = app.buttons.matching(identifier: "knowledge.entity.actions")
        XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 15))
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait])
        let graph = app.buttons["knowledge.browser.graph"].firstMatch
        XCTAssertTrue(graph.waitForExistence(timeout: 10))
        graph.tap()
        XCTAssertTrue(app.buttons.matching(identifier: "knowledge.graph.node").firstMatch.waitForExistence(timeout: 10))
        capture(app, named: "knowledge-library-explore")
    }

}
