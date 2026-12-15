#if DEBUG && targetEnvironment(simulator)
import CoreGraphics
import Foundation
import XCTest

/// Selected by the shared Uni PR Verification test plan.
final class PRImportJourneyTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ mode: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--pr-import-fixture", mode]
        app.launch()
        XCTAssertTrue(app.buttons["library-new-recipe"].waitForExistence(timeout: 10))
        let initial = state(app, surface: "library")
        XCTAssertTrue(initial.hasPrefix("library;imports=0;cancelled=0;library="))
        let encodedLibrary = initial.components(separatedBy: ";library=").last ?? ""
        let data = Data(base64Encoded: encodedLibrary) ?? Data()
        let recipes = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
        XCTAssertEqual(recipes?.count, 1)
        XCTAssertEqual(recipes?.first?["title"] as? String, "Seeded soup")
        XCTAssertEqual(recipes?.first?["status"] as? String, "published")
        return app
    }

    @MainActor
    private func state(_ app: XCUIApplication, surface: String) -> String {
        let probe = app.staticTexts["pr-fixture-\(surface)"]
        XCTAssertTrue(probe.waitForExistence(timeout: 10), "Expected the synthetic \(surface) state")
        return probe.value as? String ?? "missing fixture state"
    }

    @MainActor
    private func openRoute(_ app: XCUIApplication) {
        let add = app.buttons["library-new-recipe"]
        waitForHittable(add)
        add.tap()
        let newRecipe = app.buttons["panel-action-New recipe"]
        waitForHittable(newRecipe)
        newRecipe.tap()
        XCTAssertTrue(app.textFields["import-url"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields.matching(identifier: "import-url").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "import-paste").count, 1)
        XCTAssertFalse(app.buttons["import-start"].exists, "The link must start empty")
    }

    @MainActor
    private func waitForHittable(_ element: XCUIElement) {
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 10))
    }

    @MainActor
    private func startImport(_ app: XCUIApplication) {
        let field = app.textFields["import-url"]
        waitForHittable(field)
        field.tap()
        field.typeText("https://fixture.invalid/recipe")
        XCTAssertEqual(app.buttons.matching(identifier: "import-start").count, 1)
        app.buttons["import-start"].tap()
    }

    @MainActor
    func testEnterDismissReopenHasOneImportRoute() {
        let app = launch("success")
        let initial = state(app, surface: "library")
        openRoute(app)
        let link = app.textFields["import-url"]
        waitForHittable(link)
        // The New panel is a bottom sheet. Pull its header down, clear of the
        // navigation content, instead of swiping up inside the text field.
        let header = app.staticTexts["New"]
        waitForHittable(header)
        let start = header.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.94))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(link.waitForNonExistence(timeout: 5))
        XCTAssertEqual(state(app, surface: "library"), initial)
        openRoute(app)
    }

    @MainActor
    func testCancelImportLeavesSeededLibraryUnchanged() {
        let app = launch("cancel")
        let initial = state(app, surface: "library")
        openRoute(app)
        startImport(app)
        let importing = app.staticTexts["pr-fixture-import"]
        expectation(for: NSPredicate(format: "value CONTAINS %@", "imports=1;cancelled=0;"),
                    evaluatedWith: importing)
        waitForExpectations(timeout: 10)
        let close = app.buttons["import-close"]
        waitForHittable(close)
        close.tap()

        let expected = initial.replacingOccurrences(of: "imports=0;cancelled=0;", with: "imports=1;cancelled=1;")
        expectation(for: NSPredicate(format: "value == %@", expected),
                    evaluatedWith: app.staticTexts["pr-fixture-library"])
        waitForExpectations(timeout: 10)
        XCTAssertTrue(importing.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["recipe-publish"].exists)
        XCTAssertFalse(app.textFields["recipe-title"].exists)
        waitForHittable(app.buttons["library-new-recipe"])
        attachScreenshot(app, name: "cancel-library-unchanged")
    }

    @MainActor
    func testSuccessOpensExactlyOneEditableUnpublishedDraft() {
        let app = launch("success")
        let initial = state(app, surface: "library")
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
        XCTAssertEqual(state(app, surface: "editor"), expected, "One import, draft status, unchanged library")
        waitForHittable(title)
        title.tap()
        title.typeText(" edited")
        XCTAssertTrue((title.value as? String)?.contains("edited") == true)
        XCTAssertEqual(state(app, surface: "editor"), expected, "Editing must not save or publish")
        attachScreenshot(app, name: "single-editable-unpublished-draft")
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
