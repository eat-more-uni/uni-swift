#if DEBUG && targetEnvironment(simulator)
import XCTest

final class SocialMembershipJourneyTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ scenario: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--social-fixture", scenario]
        app.launch()
        waitForHittable(app.buttons["library-new-recipe"])
        assertSeededKitchen(app)
        return app
    }

    @MainActor
    private func waitForHittable(_ element: XCUIElement) {
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 10))
    }

    @MainActor
    private func assertSeededKitchen(_ app: XCUIApplication) {
        let soup = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Seeded soup")).firstMatch
        XCTAssertTrue(soup.waitForExistence(timeout: 10), "The Kitchen recipe should still be listed")
    }

    @MainActor
    private func openProfile(_ app: XCUIApplication) {
        let profile = app.buttons["Profile"]
        waitForHittable(profile)
        profile.tap()
    }

    @MainActor
    private func openKitchen(_ app: XCUIApplication) {
        let kitchen = app.buttons["Kitchen"]
        waitForHittable(kitchen)
        kitchen.tap()
        assertSeededKitchen(app)
    }

    @MainActor
    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) should appear")
        waitForHittable(element)
        element.tap()
    }

    @MainActor
    private func openJoin(_ app: XCUIApplication) {
        openProfile(app)
        XCTAssertFalse(app.buttons["social-profile-entry"].exists)
        tap(app.buttons["social-join-entry"])
    }

    @MainActor
    private func fill(_ app: XCUIApplication, name: String, handle: String? = nil) {
        let nameField = app.textFields["social-display-name"]
        tap(nameField)
        nameField.typeText(name)
        if let handle {
            let handleField = app.textFields["social-handle"]
            tap(handleField)
            handleField.typeText(handle)
        }
    }

    @MainActor
    private func reachRules(_ app: XCUIApplication) {
        tap(app.buttons["social-identity-next"])
        tap(app.buttons["social-photo-next"])
        XCTAssertTrue(app.buttons["social-enrollment-accept"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func summary(of element: XCUIElement) -> String {
        "\(element.label) \(element.value ?? "")"
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testNewCookSkipsPhotoJoinsAndStartsPublic() {
        let app = launch("new")
        openJoin(app)
        fill(app, name: "Fixture Cook")
        reachRules(app)
        XCTAssertTrue(app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Joining doesn’t share anything")
        ).firstMatch.exists, "The agreement should say joining publishes nothing")
        XCTAssertTrue(app.buttons["Community Rules"].exists)
        XCTAssertTrue(app.buttons["Terms of Use"].exists)
        tap(app.buttons["social-enrollment-accept"])
        tap(app.buttons["social-profile-entry"])
        tap(app.buttons["social-settings"])
        XCTAssertTrue(summary(of: app.buttons["social-recipe-default"]).contains("Public"))
        XCTAssertTrue(summary(of: app.buttons["social-meal-default"]).contains("Public"))
        attachScreenshot(app, name: "social-first-enrollment-defaults")
        openKitchen(app)
    }

    @MainActor
    func testTaggedImportShowsCreditAndOffersNoCopy() {
        let app = launch("tagged-import")
        tap(app.buttons["Feed"])
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Tagged import soup")).firstMatch)
        XCTAssertTrue(app.staticTexts["From Example Kitchen"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["2 leeks"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["original-post"].exists)
        XCTAssertTrue(app.buttons["import-it-yourself"].exists)
        XCTAssertFalse(app.buttons["Save"].exists)
        XCTAssertFalse(app.buttons["Make a copy"].exists)
        XCTAssertFalse(app.buttons["Post a Meal"].exists)
        attachScreenshot(app, name: "social-tagged-import")
    }

    @MainActor
    func testHandleCollisionReturnsToHandleThenSucceeds() {
        let app = launch("new")
        openJoin(app)
        fill(app, name: "Collision Cook", handle: "taken_cook")
        reachRules(app)
        tap(app.buttons["social-enrollment-accept"])
        XCTAssertTrue(app.staticTexts["social-handle-error"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["social-profile-entry"].exists)
        let handle = app.textFields["social-handle"]
        tap(handle)
        handle.typeText("2")
        XCTAssertFalse(app.staticTexts["social-handle-error"].exists, "Editing the handle clears the collision")
        reachRules(app)
        tap(app.buttons["social-enrollment-accept"])
        XCTAssertTrue(app.buttons["social-profile-entry"].waitForExistence(timeout: 10))
        attachScreenshot(app, name: "social-collision-recovered")
    }

    @MainActor
    func testFailedSaveKeepsDraftAndRecovers() {
        let app = launch("new")
        openJoin(app)
        fill(app, name: "Flaky Cook")
        reachRules(app)
        tap(app.buttons["social-enrollment-accept"])
        XCTAssertTrue(app.staticTexts["social-enrollment-error"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["social-profile-entry"].exists)
        tap(app.buttons["social-enrollment-accept"])
        XCTAssertTrue(app.buttons["social-profile-entry"].waitForExistence(timeout: 10))
        openKitchen(app)
        attachScreenshot(app, name: "social-save-recovered-kitchen")
    }

    @MainActor
    func testDecliningRulesJoinsNothingAndResumesTheDraftOnce() {
        let app = launch("new")
        openJoin(app)
        fill(app, name: "Resume Cook")
        tap(app.buttons["social-identity-next"])
        tap(app.buttons["social-enrollment-later"])
        XCTAssertTrue(app.buttons["social-join-entry"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["social-profile-entry"].exists, "Declining must not enroll")
        tap(app.buttons["social-join-entry"])
        XCTAssertTrue(app.buttons["social-photo-next"].waitForExistence(timeout: 5), "The draft resumes where it stopped")
        XCTAssertFalse(app.textFields["social-display-name"].exists)
        tap(app.buttons["social-photo-next"])
        tap(app.buttons["social-enrollment-later"])
        XCTAssertFalse(app.buttons["social-profile-entry"].exists)
        openKitchen(app)
        attachScreenshot(app, name: "social-declined-kitchen")
    }

    @MainActor
    func testReturningCookOnlyReviewsRules() {
        let app = launch("returning")
        openJoin(app)
        XCTAssertTrue(app.buttons["social-enrollment-accept"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["social-display-name"].exists, "A returning cook keeps their identity")
        tap(app.buttons["social-enrollment-accept"])
        XCTAssertTrue(app.buttons["social-profile-entry"].waitForExistence(timeout: 10))
        openKitchen(app)
        attachScreenshot(app, name: "social-returning-member")
    }

    @MainActor
    func testMemberChangesAudienceDefaults() {
        let app = launch("member")
        openProfile(app)
        XCTAssertFalse(app.buttons["social-join-entry"].exists, "A member isn't asked to join again")
        tap(app.buttons["social-profile-entry"])
        tap(app.buttons["social-settings"])
        tap(app.buttons["social-recipe-default"])
        tap(app.buttons["Private"])
        tap(app.buttons["social-meal-default"])
        tap(app.buttons["Friends"])
        tap(app.buttons["social-defaults-save"])
        XCTAssertTrue(app.staticTexts["social-defaults-result"].waitForExistence(timeout: 10))
        XCTAssertTrue(summary(of: app.buttons["social-recipe-default"]).contains("Private"))
        XCTAssertTrue(summary(of: app.buttons["social-meal-default"]).contains("Friends"))
        attachScreenshot(app, name: "social-edited-defaults")
    }

    @MainActor
    func testInvalidSessionClearsSocialProfileButKeepsKitchen() {
        let app = launch("expiring-member")
        openProfile(app)
        let socialProfile = app.buttons["social-profile-entry"]
        waitForHittable(socialProfile)

        XCUIDevice.shared.press(.home)
        app.activate()

        XCTAssertTrue(socialProfile.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["social-join-entry"].exists)
        openKitchen(app)
        attachScreenshot(app, name: "social-invalid-session-kitchen")
    }
}
#endif
