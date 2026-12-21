#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class LibraryJourneyTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testReadRecipeFromIngredientSearch() {
        let app = launchLibrary()
        tap(app.buttons["Search Kitchen"])
        let search = app.textFields["Search your kitchen"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.typeText("unfindable")
        XCTAssertTrue(app.staticTexts["No matching recipes"].waitForExistence(timeout: 5))
        tap(app.buttons["Clear search"])
        search.typeText("carrots")
        XCTAssertTrue(app.staticTexts["Ingredient · Carrots"].waitForExistence(timeout: 5))
        tap(app.buttons.containing(.staticText, identifier: "Seeded soup").firstMatch)
        XCTAssertTrue(app.staticTexts["Carrots"].waitForExistence(timeout: 10))
        tap(app.buttons["Instructions"])
        XCTAssertTrue(app.staticTexts["Chop the carrots."].waitForExistence(timeout: 10))
        attachScreenshot(app, "recipe-instructions")
    }

    func testFilterByTagAndRestoreLibrary() {
        let app = launchLibrary()
        let soup = recipe("Seeded soup", in: app)
        let toast = recipe("Seeded toast", in: app)
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        tap(app.buttons["Weeknight"])
        XCTAssertTrue(toast.waitForNonExistence(timeout: 5))
        XCTAssertTrue(soup.exists)
        attachScreenshot(app, "weeknight-filter")
        tap(app.buttons["All"])
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
    }

    func testCancelThenConfirmRecipeDeletion() {
        let app = launchLibrary()
        openSoup(app)
        openDeleteConfirmation(app)
        tap(app.buttons["Cancel"])
        XCTAssertTrue(app.buttons["recipe-cook"].waitForExistence(timeout: 5))
        openDeleteConfirmation(app)
        tap(app.buttons["Delete"])
        XCTAssertTrue(app.buttons["library-new-recipe"].waitForExistence(timeout: 10))
        XCTAssertTrue(recipe("Seeded soup", in: app).waitForNonExistence(timeout: 5))
        XCTAssertTrue(recipe("Seeded toast", in: app).exists)
        attachScreenshot(app, "recipe-deleted")
    }

    func testAdvanceAndFinishCookMode() {
        let app = launchLibrary()
        openSoup(app)
        tap(app.buttons["recipe-cook"])
        let first = app.staticTexts["Chop the carrots."]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.swipeLeft()
        tap(app.buttons["cook-finish"])
        XCTAssertTrue(app.staticTexts["Completed!"].waitForExistence(timeout: 10))
        attachScreenshot(app, "cook-completed")
    }

    private func launchLibrary() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--pr-import-fixture", "library"]
        app.launch()
        XCTAssertTrue(recipe("Seeded soup", in: app).waitForExistence(timeout: 10))
        return app
    }

    private func recipe(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    private func openSoup(_ app: XCUIApplication) {
        tap(recipe("Seeded soup", in: app))
        XCTAssertTrue(app.buttons["recipe-cook"].waitForExistence(timeout: 10))
    }

    private func openDeleteConfirmation(_ app: XCUIApplication) {
        tap(app.buttons["Recipe options"])
        tap(app.buttons["panel-action-Delete recipe"])
        XCTAssertTrue(app.staticTexts["Delete Seeded soup?"].waitForExistence(timeout: 5))
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 10),
                      "Not hittable: \(element)", file: file, line: line)
        element.tap()
    }

    private func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
#endif
