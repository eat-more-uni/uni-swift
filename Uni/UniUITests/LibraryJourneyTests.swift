#if DEBUG && targetEnvironment(simulator)
import CoreGraphics
import XCTest

@MainActor
final class LibraryJourneyTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testReadRecipeFromIngredientSearch() {
        let app = launchLibrary()
        tap(app.buttons["Search Kitchen"])
        let search = app.textFields["kitchen-search-query"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.typeText("unfindable")
        XCTAssertTrue(app.staticTexts["No matching recipes"].waitForExistence(timeout: 30))
        tap(app.buttons["Clear search"])
        search.typeText("carrots")
        XCTAssertTrue(app.staticTexts["Ingredient · Carrots"].waitForExistence(timeout: 30))
        tap(soupSearchResult(app))
        XCTAssertTrue(app.staticTexts["Carrots"].waitForExistence(timeout: 30))
        tap(app.buttons["Instructions"])
        XCTAssertTrue(labelContaining("Chop the carrots.", in: app).waitForExistence(timeout: 30))
        attachScreenshot(app, "recipe-instructions")
    }

    func testFilterByTagAndRestoreLibrary() {
        let app = launchLibrary()
        let soup = recipe("Seeded soup", in: app)
        let toast = recipe("Seeded toast", in: app)
        XCTAssertTrue(toast.waitForExistence(timeout: 30))
        tap(app.buttons["Weeknight"])
        XCTAssertTrue(toast.waitForNonExistence(timeout: 30))
        XCTAssertTrue(soup.exists)
        attachScreenshot(app, "weeknight-filter")
        tap(app.buttons["All"])
        XCTAssertTrue(toast.waitForExistence(timeout: 30))
        XCTAssertTrue(soup.waitForExistence(timeout: 30))
    }

    func testCancelThenConfirmRecipeDeletion() {
        let app = launchLibrary()
        openSoup(app)
        openDeleteConfirmation(app)
        tap(app.buttons["Cancel"])
        XCTAssertTrue(app.staticTexts["Delete Seeded soup?"].waitForNonExistence(timeout: 30))
        tap(app.buttons["Back"])
        XCTAssertTrue(recipe("Seeded soup", in: app).waitForExistence(timeout: 30))
        XCTAssertTrue(recipe("Seeded toast", in: app).exists)
        openSoup(app)
        openDeleteConfirmation(app)
        tap(app.buttons["Delete"])
        XCTAssertTrue(app.buttons["library-new-recipe"].waitForExistence(timeout: 30))
        XCTAssertTrue(recipe("Seeded soup", in: app).waitForNonExistence(timeout: 30))
        XCTAssertTrue(recipe("Seeded toast", in: app).exists)
        attachScreenshot(app, "recipe-deleted")
    }

    func testAdvanceAndFinishCookMode() {
        let app = launchLibrary()
        openSoup(app)
        tap(app.buttons["recipe-cook"])
        let progress = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Step")).firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 30))
        XCTAssertEqual(progress.value as? String, "1 of 2")
        app.swipeUp()
        let finalStep = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND value == %@", "Step", "2 of 2")).firstMatch
        XCTAssertTrue(finalStep.waitForExistence(timeout: 30))
        tap(app.buttons["cook-finish"])
        XCTAssertTrue(app.staticTexts["Completed!"].waitForExistence(timeout: 30))
        attachScreenshot(app, "cook-completed")
    }

    func testFileAndUnfileRecipe() {
        let app = launchLibrary()
        openSoup(app)
        setFolderMembership(app, assigned: true)
        tap(app.buttons["Back"])
        openFolder(app)
        XCTAssertTrue(recipe("Seeded soup", in: app).waitForExistence(timeout: 30))
        attachScreenshot(app, "recipe-in-folder")
        tap(app.buttons["Back"])
        openSoup(app)
        setFolderMembership(app, assigned: false)
        tap(app.buttons["Back"])
        openFolder(app)
        XCTAssertTrue(app.staticTexts["Empty folder"].waitForExistence(timeout: 30))
        tap(app.buttons["Back"])
        XCTAssertTrue(recipe("Seeded soup", in: app).waitForExistence(timeout: 30))
    }

    func testSaveReopenAndPublishEditedDraft() {
        let app = launchLibrary()
        showDrafts(app)
        openDraft(app)
        let title = app.textFields["recipe-title"]
        append(" edited", to: title)
        XCTAssertEqual(title.value as? String, "Fixture draft edited")
        title.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 30))
        tap(app.buttons["Ingredients"])
        let ingredient = app.textFields["recipe-ingredient-00000000-0000-0000-0000-000000000051"]
        tap(ingredient)
        ingredient.typeText(" chopped ")
        let editedIngredient = trimmedValue(of: ingredient)
        XCTAssertTrue(["Carrots chopped", "chopped Carrots"].contains(editedIngredient))
        tap(app.buttons["recipe-close"])
        tap(app.buttons["Save draft"])
        XCTAssertTrue(title.waitForNonExistence(timeout: 30))
        openDraft(app)
        XCTAssertEqual(title.value as? String, "Fixture draft edited")
        tap(app.buttons["Ingredients"])
        XCTAssertTrue(ingredient.waitForExistence(timeout: 30))
        XCTAssertEqual(trimmedValue(of: ingredient), editedIngredient)
        tap(app.buttons["recipe-publish"])
        XCTAssertTrue(title.waitForNonExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["No drafts"].waitForExistence(timeout: 30))
        tap(app.buttons["Close drafts"])
        tap(app.buttons["Search Kitchen"])
        let query = app.textFields["kitchen-search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 30))
        query.typeText("Fixture draft edited")
        XCTAssertTrue(app.staticTexts["1 recipe"].waitForExistence(timeout: 30))
        tap(app.buttons["kitchen-search-result-00000000-0000-0000-0000-000000000005"])
        XCTAssertTrue(labelContaining(editedIngredient, in: app).waitForExistence(timeout: 30))
        attachScreenshot(app, "published-draft")
    }

    func testCancelThenDeleteDraftWithoutChangingPublishedRecipes() {
        let app = launchLibrary()
        showDrafts(app)
        let delete = app.buttons["Delete Fixture draft"]
        let confirmation = app.alerts["Delete Fixture draft?"]
        tap(delete)
        tap(confirmation.buttons["Cancel"])
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 30))
        tap(delete)
        tap(confirmation.buttons["Delete Draft"])
        XCTAssertTrue(app.staticTexts["No drafts"].waitForExistence(timeout: 30))
        attachScreenshot(app, "draft-deleted")
        tap(app.buttons["Close drafts"])
        XCTAssertTrue(recipe("Seeded soup", in: app).waitForExistence(timeout: 30))
        XCTAssertTrue(recipe("Seeded toast", in: app).exists)
    }

    func testSaveAddedAndRemovedDraftTags() {
        let app = launchLibrary()
        showDrafts(app)
        openDraft(app)
        let input = app.textFields["recipe-tag-input"]
        let original = app.buttons["Remove tag Weeknight"]
        let added = app.buttons["Remove tag Tested"]
        let cover = app.scrollViews["recipe-cover-page"]
        scroll(cover, to: original)
        tap(original)
        tap(input)
        input.typeText("Tested\n")
        XCTAssertTrue(added.waitForExistence(timeout: 30))
        tap(app.buttons["recipe-close"])
        tap(app.buttons["Save draft"])
        XCTAssertTrue(input.waitForNonExistence(timeout: 30))
        openDraft(app)
        scroll(cover, to: input)
        let savedTags = cover.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Remove tag "))
        XCTAssertEqual(savedTags.allElementsBoundByIndex.map(\.label), ["Remove tag Tested"])
        attachScreenshot(app, "draft-tags-saved")
    }

    func testLateDraftPageFailsThenLoadsOnRetry() {
        let app = launchLibrary(lateDrafts: true)
        showDrafts(app)
        XCTAssertTrue(app.descendants(matching: .any)["draft-recipe-00000000-0000-0000-0000-000000000005"].firstMatch
            .waitForExistence(timeout: 10))
        let retry = app.buttons["kitchen-page-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertFalse(app.descendants(matching: .any)["draft-recipe-00000000-0000-0000-0000-000000000006"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["No drafts"].exists)
        attachScreenshot(app, "late-drafts-failed")
        tap(retry)
        XCTAssertTrue(app.descendants(matching: .any)["draft-recipe-00000000-0000-0000-0000-000000000006"].firstMatch
            .waitForExistence(timeout: 10))
        XCTAssertTrue(retry.waitForNonExistence(timeout: 5))
        attachScreenshot(app, "late-drafts-loaded")
    }

    func testLateRecipeFiledThenFolderPageFailsAndRetries() {
        let app = launchLibrary(lateRecipe: true)
        XCTAssertFalse(recipe("Late soup", in: app).exists)
        openSoup(app)
        setFolderMembership(app, assigned: true)
        tap(app.buttons["Back"])
        openRecipe(app, title: "Late soup", id: "00000000-0000-0000-0000-000000000007")
        setFolderMembership(app, assigned: true)
        tap(app.buttons["Back"])
        openFolder(app)
        XCTAssertTrue(app.staticTexts["2 recipes"].waitForExistence(timeout: 10))
        XCTAssertTrue(recipe("Seeded soup", in: app).waitForExistence(timeout: 10))
        let retry = app.buttons["kitchen-page-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertFalse(recipe("Late soup", in: app).exists)
        XCTAssertFalse(app.staticTexts["Empty folder"].exists)
        attachScreenshot(app, "late-folder-failed")
        tap(retry)
        XCTAssertTrue(recipe("Late soup", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(retry.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["2 recipes"].exists)
        attachScreenshot(app, "late-folder-loaded")
    }

    private func openRecipe(_ app: XCUIApplication, title: String, id: String) {
        tap(app.buttons["Search Kitchen"])
        let query = app.textFields["kitchen-search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.typeText(title)
        tap(app.buttons["kitchen-search-result-\(id)"])
        XCTAssertTrue(app.buttons["recipe-cook"].waitForExistence(timeout: 10))
    }

    private func scroll(_ view: XCUIElement, to element: XCUIElement) {
        XCTAssertTrue(view.waitForExistence(timeout: 30))
        for _ in 0..<4 where !element.isHittable { view.swipeUp() }
        XCTAssertTrue(element.isHittable, "Not visible after scrolling: \(element)")
    }

    private func append(_ suffix: String, to element: XCUIElement) {
        tap(element)
        element.typeText(suffix)
    }

    private func trimmedValue(of element: XCUIElement) -> String {
        (element.value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func showDrafts(_ app: XCUIApplication) {
        tap(app.buttons["library-new-recipe"])
        tap(app.descendants(matching: .any)["library-drafts"].firstMatch)
    }

    private func openDraft(_ app: XCUIApplication) {
        tap(app.descendants(matching: .any)["draft-recipe-00000000-0000-0000-0000-000000000005"].firstMatch)
        XCTAssertTrue(app.textFields["recipe-title"].waitForExistence(timeout: 30))
    }

    private func setFolderMembership(_ app: XCUIApplication, assigned: Bool) {
        tap(app.buttons["recipe-save"])
        let heading = app.staticTexts["Save to folders"]
        XCTAssertTrue(heading.waitForExistence(timeout: 30))
        let folder = app.buttons["folder-membership-Fixture favorites"]
        XCTAssertEqual(folder.isSelected, !assigned)
        tap(folder)
        XCTAssertTrue(folder.wait(for: \.isSelected, toEqual: assigned, timeout: 30))
        let start = heading.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.94)))
        XCTAssertTrue(heading.waitForNonExistence(timeout: 30))
    }

    private func openFolder(_ app: XCUIApplication) {
        let folder = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Fixture favorites,")).firstMatch
        tap(folder)
    }

    private func launchLibrary(lateDrafts: Bool = false, lateRecipe: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--pr-import-fixture", "library"]
            + (lateDrafts ? ["--late-drafts"] : []) + (lateRecipe ? ["--late-recipe"] : [])
        app.launch()
        XCTAssertTrue(recipe("Seeded soup", in: app).waitForExistence(timeout: 30))
        return app
    }

    private func labelContaining(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func recipe(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    private func openSoup(_ app: XCUIApplication) {
        tap(app.buttons["Search Kitchen"])
        let query = app.textFields["kitchen-search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 30))
        query.typeText("Seeded soup")
        XCTAssertTrue(app.staticTexts["Title match"].waitForExistence(timeout: 30))
        tap(soupSearchResult(app))
        XCTAssertTrue(app.buttons["recipe-cook"].waitForExistence(timeout: 30))
    }

    private func soupSearchResult(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["kitchen-search-result-00000000-0000-0000-0000-000000000001"]
    }

    private func openDeleteConfirmation(_ app: XCUIApplication) {
        tap(app.buttons["Recipe options"])
        tap(app.buttons["panel-action-Delete recipe"])
        XCTAssertTrue(app.staticTexts["Delete Seeded soup?"].waitForExistence(timeout: 30))
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 30),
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
