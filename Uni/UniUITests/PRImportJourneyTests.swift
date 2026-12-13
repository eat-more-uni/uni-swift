import XCTest

/// Run only with the test-only Uni PR Verification scheme and fixture config.
final class PRImportJourneyTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(ProcessInfo.processInfo.environment["UNI_PR_JOURNEY_TESTS"] == "1",
                          "Opt in with the Uni PR Verification scheme; never use real data")
    }

    @MainActor
    private func launch(_ mode: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--pr-import-fixture", mode]
        app.launch()
        XCTAssertTrue(app.staticTexts["pr-fixture-state"].waitForExistence(timeout: 15),
                      "Fixture build/configuration missing; do not run against a real backend")
        XCTAssertTrue(app.buttons["library-new-recipe"].waitForExistence(timeout: 10))
        let initial = state(app)
        XCTAssertTrue(initial.hasPrefix("library;imports=0;library="))
        let encodedLibrary = initial.components(separatedBy: ";library=").last ?? ""
        let data = Data(base64Encoded: encodedLibrary) ?? Data()
        let recipes = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
        XCTAssertEqual(recipes?.count, 1)
        XCTAssertEqual(recipes?.first?["title"] as? String, "Seeded soup")
        XCTAssertEqual(recipes?.first?["status"] as? String, "published")
        return app
    }

    @MainActor
    private func state(_ app: XCUIApplication) -> String {
        let probe = app.staticTexts["pr-fixture-state"]
        XCTAssertTrue(probe.waitForExistence(timeout: 10))
        return probe.value as? String ?? "missing fixture state"
    }

    @MainActor
    private func openRoute(_ app: XCUIApplication) {
        app.buttons["library-new-recipe"].tap()
        let newRecipe = app.buttons["panel-action-New recipe"]
        XCTAssertTrue(newRecipe.waitForExistence(timeout: 5))
        newRecipe.tap()
        XCTAssertTrue(app.textFields["import-url"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields.matching(identifier: "import-url").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "import-paste").count, 1)
    }

    @MainActor
    private func startImport(_ app: XCUIApplication) {
        let field = app.textFields["import-url"]
        field.tap()
        field.typeText("https://fixture.invalid/recipe")
        XCTAssertEqual(app.buttons.matching(identifier: "import-start").count, 1)
        app.buttons["import-start"].tap()
    }

    @MainActor
    func testEnterDismissReopenHasOneImportRoute() {
        let app = launch("success")
        let initial = state(app)
        openRoute(app)
        app.textFields["import-url"].swipeUp()
        XCTAssertTrue(app.textFields["import-url"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["library-new-recipe"].waitForExistence(timeout: 5))
        openRoute(app)
        XCTAssertEqual(app.textFields["import-url"].value as? String, "Link")
        app.textFields["import-url"].swipeUp()
        XCTAssertTrue(app.textFields["import-url"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(state(app), initial)
    }

    @MainActor
    func testCancelImportLeavesSeededLibraryUnchanged() {
        let app = launch("cancel")
        let initial = state(app)
        openRoute(app)
        startImport(app)
        let close = app.buttons["import-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        let importingProbe = app.staticTexts["pr-fixture-state"]
        expectation(for: NSPredicate(format: "value CONTAINS %@", "imports=1;"), evaluatedWith: importingProbe)
        waitForExpectations(timeout: 10)
        close.tap()
        let expected = initial.replacingOccurrences(of: "imports=0;", with: "imports=1;")
        let probe = app.staticTexts["pr-fixture-state"]
        expectation(for: NSPredicate(format: "value == %@", expected), evaluatedWith: probe)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(app.buttons["recipe-publish"].exists)
        XCTAssertFalse(app.textFields["recipe-title"].exists)
        XCTAssertTrue(app.buttons["library-new-recipe"].exists)
        attachScreenshot(app, name: "cancel-library-unchanged")
    }

    @MainActor
    func testSuccessOpensExactlyOneEditableUnpublishedDraft() {
        let app = launch("success")
        let initial = state(app)
        openRoute(app)
        startImport(app)
        let title = app.textFields["recipe-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertEqual(app.textFields.matching(identifier: "recipe-title").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "recipe-publish").count, 1)
        XCTAssertEqual(title.value as? String, "Fixture noodles")
        let expected = initial
            .replacingOccurrences(of: "library;", with: "draft;")
            .replacingOccurrences(of: "imports=0;", with: "imports=1;")
        XCTAssertEqual(state(app), expected, "One import, draft status, unchanged seeded library")
        title.tap()
        title.typeText(" edited")
        XCTAssertEqual(title.value as? String, "Fixture noodles edited")
        XCTAssertEqual(state(app), expected, "Editing must not save or publish")
        attachScreenshot(app, name: "single-editable-unpublished-draft")
        // Never tap Publish or Save. Any accidental write crashes the fixture app.
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
