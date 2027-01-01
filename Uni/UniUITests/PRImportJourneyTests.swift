#if DEBUG && targetEnvironment(simulator)
import CoreGraphics
import Foundation
import XCTest

/// Part of the fast suite (`Uni Tests` scheme and plan). The app launches with
/// a seeded library and a stubbed network (see `PRImportFixture`); the tests only
/// drive real controls and assert what a person can see.
final class PRImportJourneyTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ mode: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--pr-import-fixture", mode]
        app.launch()
        waitForHittable(app.buttons["library-new-recipe"])
        assertSeededLibrary(app)
        return app
    }

    @MainActor
    private func assertSeededLibrary(_ app: XCUIApplication) {
        let soup = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Seeded soup")).firstMatch
        XCTAssertTrue(soup.waitForExistence(timeout: 30), "The seeded recipe should be listed")
        XCTAssertFalse(app.textFields["recipe-title"].exists)
    }

    @MainActor
    private func openRoute(_ app: XCUIApplication) {
        let add = app.buttons["library-new-recipe"]
        waitForHittable(add)
        add.tap()
        XCTAssertTrue(app.staticTexts["New"].waitForExistence(timeout: 30),
                      "The + button should present the New panel")
        let newRecipe = app.buttons["panel-action-New recipe"]
        XCTAssertTrue(newRecipe.waitForExistence(timeout: 30),
                      "The New panel should expose its New recipe button")
        waitForHittable(newRecipe)
        newRecipe.tap()
        XCTAssertTrue(app.textFields["import-url"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.textFields.matching(identifier: "import-url").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "import-paste").count, 1)
        XCTAssertFalse(app.buttons["import-start"].exists, "The link must start empty")
    }

    @MainActor
    private func waitForHittable(_ element: XCUIElement) {
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 30))
    }

    @MainActor
    private func startImport(_ app: XCUIApplication) {
        let field = app.textFields["import-url"]
        waitForHittable(field)
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30), "Tapping the link should raise the keyboard")
        field.typeText("https://fixture.invalid/recipe")
        XCTAssertEqual(field.value as? String, "https://fixture.invalid/recipe", "Typed link should be in the field")
        // The Go key submits the link, as it does for a person.
        field.typeText("\n")
    }

    @MainActor
    func testEnterDismissReopenHasOneImportRoute() {
        let app = launch("success")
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
        XCTAssertTrue(link.waitForNonExistence(timeout: 30))
        assertSeededLibrary(app)
        openRoute(app)
    }

    @MainActor
    func testCancelImportLeavesSeededLibraryUnchanged() {
        let app = launch("cancel")
        openRoute(app)
        startImport(app)
        XCTAssertTrue(app.otherElements.matching(NSPredicate(format: "label BEGINSWITH %@", "Reading the recipe")).firstMatch.waitForExistence(timeout: 30),
                      "The import should be visibly in flight")
        let close = app.buttons["import-close"]
        waitForHittable(close)
        close.tap()

        XCTAssertTrue(app.otherElements.matching(NSPredicate(format: "label BEGINSWITH %@", "Reading the recipe")).firstMatch.waitForNonExistence(timeout: 30))
        XCTAssertFalse(app.buttons["recipe-publish"].exists)
        XCTAssertFalse(app.textFields["recipe-title"].exists)
        waitForHittable(app.buttons["library-new-recipe"])
        assertSeededLibrary(app)
        attachScreenshot(app, name: "cancel-library-unchanged")
    }

    @MainActor
    func testSuccessOpensExactlyOneEditableUnpublishedDraft() {
        let app = launch("success")
        openRoute(app)
        startImport(app)
        let title = app.textFields["recipe-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertEqual(app.textFields.matching(identifier: "recipe-title").count, 1)
        XCTAssertEqual(title.value as? String, "Fixture noodles")
        // An imported draft offers Publish; the test never taps it.
        XCTAssertEqual(app.buttons.matching(identifier: "recipe-publish").count, 1)
        waitForHittable(title)
        title.tap()
        title.typeText(" edited")
        XCTAssertTrue((title.value as? String)?.contains("edited") == true)
        attachScreenshot(app, name: "single-editable-unpublished-draft")
    }

    @MainActor
    func testNoRecipeFailureOpensTextEntry() {
        let app = launch("no-recipe")
        openRoute(app)
        startImport(app)
        XCTAssertTrue(app.staticTexts["No recipe found"].waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.staticTexts["No recipe was found in this post. Use Import text to paste the recipe."].exists)
        XCTAssertFalse(app.buttons["Retry"].exists)
        let importText = app.buttons["Import text"]
        waitForHittable(importText)
        attachScreenshot(app, name: "no-recipe-failure")
        importText.tap()
        let entry = app.textViews["import-text"]
        waitForHittable(entry)
        XCTAssertFalse(app.staticTexts["No recipe found"].exists)
        XCTAssertFalse(app.textFields["import-url"].exists)
        attachScreenshot(app, name: "no-recipe-text-entry")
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
