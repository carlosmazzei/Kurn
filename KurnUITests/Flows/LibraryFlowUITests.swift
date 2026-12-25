//
//  LibraryFlowUITests.swift
//  KurnUITests
//
//  Tag and Folder CRUD through the real screens against the seeded in-memory
//  store: create → row appears; swipe delete → the shared `kurnDialog`
//  confirmation → row gone. Names carry a per-launch suffix so a flow never
//  collides with the seeded "Roadmap"/"Product" entries or with itself when
//  the flake-rate lane repeats the run.
//

import XCTest

final class LibraryFlowUITests: FlowUITestCase {

    func testActiveFilterCanBeSavedAndClearedFromTheFiltersSheet() {
        let actions = app.buttons["meetings.actions"]
        let menuFilters = menuItem(identifier: "meetings.filters", label: "Filters")
        let withSummary = app.buttons["With summary"]
        let show = app.buttons["filter.apply"]
        let showSidebar = app.buttons["meetings.library.show_sidebar"]
        let inbox = app.buttons["library.bucket.inbox"]
        XCTAssertTrue(actions.waitForExistence(timeout: 10))
        if showSidebar.exists {
            showSidebar.tap()
            XCTAssertTrue(waitUntil(inbox, "hittable == true"))
        }
        XCTAssertTrue(tap(actions, until: menuFilters))
        XCTAssertTrue(tap(menuFilters, until: show))
        XCTAssertTrue(scrollUntilExists(withSummary))
        scrollIntoSafeArea(withSummary)
        withSummary.tap()
        show.tap()

        // The menu button's label carries the number of active rules.
        XCTAssertTrue(waitUntil(actions, "label ENDSWITH '(1)'"), "Got \(actions.label)")
        let noSummary = app.buttons["No summary"]
        noSummary.tap()
        XCTAssertTrue(app.staticTexts["No meetings match"].waitForExistence(timeout: 5))

        XCTAssertTrue(tap(actions, until: menuFilters))
        XCTAssertTrue(tap(menuFilters, until: show))
        let save = app.buttons["Save as Smart Folder"]
        XCTAssertTrue(scrollUntilExists(save))
        scrollIntoSafeArea(save)
        let name = app.textFields["smart_folder.save.name"]
        XCTAssertTrue(tap(save, until: name))
        name.tap()
        name.typeText("With decisions")
        app.buttons["smart_folder.save.confirm"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["meetings.filters.saved"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(noSummary.isSelected, "Saving the structured rules keeps the current quick filter")

        XCTAssertTrue(tap(actions, until: menuFilters))
        XCTAssertTrue(tap(menuFilters, until: show))
        let clear = app.buttons["Clear all filters"]
        XCTAssertTrue(scrollUntilExists(clear))
        scrollIntoSafeArea(clear)
        clear.tap()
        show.tap()
        XCTAssertTrue(waitUntil(actions, "label == 'List options'"), "Got \(actions.label)")
        app.buttons["All"].tap()
        XCTAssertTrue(app.buttons["meetingCard"].firstMatch.waitForExistence(timeout: 5))

        let library = app.buttons["meetings.library"]
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "With decisions")).firstMatch
        // On regular width the sidebar is already open.
        if library.exists { library.tap() }
        XCTAssertTrue(scrollUntilExists(saved))
        XCTAssertTrue(saved.isHittable)

        // Saving rules that were not applied yet applies them to the list.
        if library.exists { app.buttons["Done"].firstMatch.tap() }
        XCTAssertTrue(tap(actions, until: menuFilters))
        XCTAssertTrue(tap(menuFilters, until: show))
        XCTAssertTrue(scrollUntilExists(withSummary))
        scrollIntoSafeArea(withSummary)
        withSummary.tap()
        XCTAssertTrue(scrollUntilExists(save))
        scrollIntoSafeArea(save)
        XCTAssertTrue(tap(save, until: name))
        name.tap()
        name.typeText("Applied on save")
        app.buttons["smart_folder.save.confirm"].tap()
        XCTAssertTrue(waitUntil(actions, "label ENDSWITH '(1)'"), "Got \(actions.label)")
    }

    func testSearchAndDurationSortReturnToTheSameInboxRow() {
        app.terminate()
        app.launchArguments += [
            "UI-Testing-LongLibrary", "-settings.semanticSearchEnabled", "NO"
        ]
        app.launch()

        let library = app.buttons["meetings.library"]
        let inbox = app.buttons["library.bucket.inbox"]
        let showSidebar = app.buttons["meetings.library.show_sidebar"]
        XCTAssertTrue(app.buttons["meetingCard"].firstMatch.waitForExistence(timeout: 10))
        if library.exists {
            library.tap()
        } else if !inbox.isHittable, showSidebar.exists {
            showSidebar.tap()
        }
        XCTAssertTrue(waitUntil(inbox, "hittable == true"))
        inbox.tap()

        // Sort first: while the search field is active the system hides the list options menu.
        let actions = app.buttons["meetings.actions"]
        let sort = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sort")).firstMatch
        let longest = app.buttons["Longest first"]
        XCTAssertTrue(tap(actions, until: sort))
        XCTAssertTrue(tap(sort, until: longest))
        longest.tap()

        let search = app.searchFields["Search meetings"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("no-such-meeting-402\n")
        let clearSearch = app.buttons["meetings.search.clear"]
        XCTAssertTrue(clearSearch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Record your first meeting"].exists)
        XCTAssertTrue(tap(clearSearch, until: app.buttons["meetingCard"].firstMatch))
        XCTAssertTrue(clearSearch.waitForNonExistence(timeout: 5))

        search.tap()
        search.typeText("Planning session\n")

        let row = app.buttons.matching(identifier: "meetingCard")
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Planning session 14")).firstMatch
        for _ in 0..<12 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable)
        let detail = app.buttons["tab.recordings"]
        XCTAssertTrue(tap(row, until: detail))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(detail.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.isHittable, "The row should stay reachable when returning from detail")
        XCTAssertEqual(search.value as? String, "Planning session")
        if library.exists {
            XCTAssertTrue(library.label.contains("Inbox"))
        } else {
            XCTAssertTrue(inbox.isSelected)
            let sidebar = app.buttons.matching(NSPredicate(
                format: "identifier CONTAINS[c] %@ OR label CONTAINS[c] %@ OR label CONTAINS[c] %@",
                "sidebar", "sidebar", "barra lateral"
            )).firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 5), app.debugDescription)
            sidebar.tap()
            XCTAssertTrue(waitUntil(inbox, "hittable == false"))
            XCTAssertTrue(row.isHittable)
            XCTAssertEqual(search.value as? String, "Planning session")
            XCTAssertTrue(showSidebar.waitForExistence(timeout: 5), app.debugDescription)
            showSidebar.tap()
            XCTAssertTrue(waitUntil(inbox, "hittable == true"))
            XCTAssertTrue(inbox.isSelected)
            XCTAssertTrue(row.isHittable)
        }
    }

    // MARK: - Tags

    func testCreateAndDeleteATag() {
        openSettingsScreen("settings.link.tags", until: "settings.tags.manage")

        let manage = app.buttons["settings.tags.manage"]
        XCTAssertTrue(manage.waitForExistence(timeout: 10))
        let name = "UITest-\(UUID().uuidString.prefix(6))"
        let field = app.textFields["tags.new_name"]
        XCTAssertTrue(tap(manage, until: field, timeout: 10))
        field.tap()
        field.typeText(name)

        XCTAssertTrue(app.buttons["tags.add"].isEnabled)
        // Submitting from the keyboard creates the tag *and* dismisses the
        // keyboard, which otherwise covers the rows below the fold.
        field.typeText("\n")
        _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)

        let row = anyElement("tags.row.\(name)")
        XCTAssertTrue(scrollUntilExists(row), "Created tag row did not appear")
        scrollIntoSafeArea(row)

        let delete = revealSwipeAction(
            on: row, identifier: "tags.row.delete", label: "Delete Tag"
        )
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()

        XCTAssertTrue(app.staticTexts["dialog.title"].waitForExistence(timeout: 5))
        app.buttons["dialog.primary"].tap()

        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "Deleted tag row is still listed")
    }

    func testAddIsDisabledForABlankTagName() {
        openSettingsScreen("settings.link.tags", until: "settings.tags.manage")

        let add = app.buttons["tags.add"]
        XCTAssertTrue(tap(app.buttons["settings.tags.manage"], until: add, timeout: 10))
        XCTAssertFalse(add.isEnabled)
    }

    // MARK: - Folders

    func testCreateAndDeleteAFolder() {
        let library = app.buttons["meetings.library"]
        XCTAssertTrue(library.waitForExistence(timeout: 10))
        library.tap()

        let newFolder = app.buttons["folders.new"]
        XCTAssertTrue(newFolder.waitForExistence(timeout: 10))
        newFolder.tap()

        let name = "UIFolder-\(UUID().uuidString.prefix(6))"
        let field = app.textFields["folder.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let save = app.buttons["folder.save"]
        XCTAssertFalse(save.isEnabled, "Save must stay disabled until a name is typed")

        field.tap()
        field.typeText(name)
        XCTAssertTrue(save.isEnabled)
        save.tap()

        XCTAssertTrue(anyElement("folder.name").waitForNonExistence(timeout: 5), "Folder form did not dismiss")

        // New folders sort last by creation date, below the seeded ones.
        let row = app.buttons["folders.row.\(name)"]
        XCTAssertTrue(scrollUntilExists(row), "Created folder row did not appear")

        row.swipeLeft()
        let delete = swipeActionButton(identifier: "folders.row.delete", label: "Delete")
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()

        XCTAssertTrue(app.staticTexts["dialog.title"].waitForExistence(timeout: 5))
        app.buttons["dialog.primary"].tap()

        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "Deleted folder row is still listed")
    }

    func testSeededFoldersAreListed() {
        app.buttons["meetings.library"].tap()
        XCTAssertTrue(app.buttons["folders.row.Product"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["folders.row.Design"].exists)
    }
}
