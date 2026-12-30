#if DEBUG && targetEnvironment(simulator)
import XCTest

final class SocialMembershipJourneyTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(_ scenario: String, inviteURL: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--social-fixture", scenario] + (inviteURL.map { ["--social-fixture-invite", $0] } ?? [])
        app.launch()
        if inviteURL == nil {
            waitForHittable(app.buttons["library-new-recipe"])
            assertSeededKitchen(app)
        }
        return app
    }

    @MainActor
    private func waitForHittable(_ element: XCUIElement) {
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 30))
    }

    @MainActor
    private func assertSeededKitchen(_ app: XCUIApplication) {
        let soup = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Seeded soup")).firstMatch
        XCTAssertTrue(soup.waitForExistence(timeout: 30), "The Kitchen recipe should still be listed")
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
        XCTAssertTrue(element.waitForExistence(timeout: 30), "\(element) should appear")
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
        XCTAssertTrue(app.buttons["social-enrollment-accept"].waitForExistence(timeout: 30))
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
        XCTAssertTrue(app.staticTexts["From Example Kitchen"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["2 leeks"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["original-post"].exists)
        XCTAssertTrue(app.buttons["import-it-yourself"].exists)
        XCTAssertFalse(app.buttons["Save"].exists)
        XCTAssertFalse(app.buttons["Make a copy"].exists)
        XCTAssertFalse(app.buttons["Post a Meal"].exists)
        attachScreenshot(app, name: "social-tagged-import")
    }

    @MainActor
    func testHiddenRecipeMealsShowLabelsWithoutLinks() {
        let app = launch("hidden-recipe")
        tap(app.buttons["Feed"])
        XCTAssertTrue(app.staticTexts["Recipe unavailable"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Disclosed stew"].exists)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Recipe unavailable")).count, 0)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Disclosed stew")).count, 0)
        attachScreenshot(app, name: "social-hidden-recipe")
    }

    @MainActor
    func testHandleCollisionReturnsToHandleThenSucceeds() {
        let app = launch("new")
        openJoin(app)
        fill(app, name: "Collision Cook", handle: "taken_cook")
        reachRules(app)
        tap(app.buttons["social-enrollment-accept"])
        XCTAssertTrue(app.staticTexts["social-handle-error"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["social-profile-entry"].exists)
        let handle = app.textFields["social-handle"]
        tap(handle)
        handle.typeText("2")
        XCTAssertFalse(app.staticTexts["social-handle-error"].exists, "Editing the handle clears the collision")
        reachRules(app)
        tap(app.buttons["social-enrollment-accept"])
        XCTAssertTrue(app.buttons["social-profile-entry"].waitForExistence(timeout: 30))
        attachScreenshot(app, name: "social-collision-recovered")
    }

    @MainActor
    func testFailedSaveKeepsDraftAndRecovers() {
        let app = launch("new")
        openJoin(app)
        fill(app, name: "Flaky Cook")
        reachRules(app)
        tap(app.buttons["social-enrollment-accept"])
        XCTAssertTrue(app.staticTexts["social-enrollment-error"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["social-profile-entry"].exists)
        tap(app.buttons["social-enrollment-accept"])
        XCTAssertTrue(app.buttons["social-profile-entry"].waitForExistence(timeout: 30))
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
        XCTAssertTrue(app.buttons["social-join-entry"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["social-profile-entry"].exists, "Declining must not enroll")
        tap(app.buttons["social-join-entry"])
        XCTAssertTrue(app.buttons["social-photo-next"].waitForExistence(timeout: 30), "The draft resumes where it stopped")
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
        XCTAssertTrue(app.buttons["social-enrollment-accept"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.textFields["social-display-name"].exists, "A returning cook keeps their identity")
        tap(app.buttons["social-enrollment-accept"])
        XCTAssertTrue(app.buttons["social-profile-entry"].waitForExistence(timeout: 30))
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
        XCTAssertTrue(app.staticTexts["social-defaults-result"].waitForExistence(timeout: 30))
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

        XCTAssertTrue(socialProfile.waitForNonExistence(timeout: 30))
        XCTAssertFalse(app.buttons["social-join-entry"].exists)
        openKitchen(app)
        attachScreenshot(app, name: "social-invalid-session-kitchen")
    }

    @MainActor
    private func search(_ app: XCUIApplication, _ handle: String) {
        let field = app.textFields["social-handle-field"]
        tap(field)
        field.typeText(handle + "\n")
    }

    @MainActor
    func testFriendsInviteLinkCanBeCreated() {
        let app = launch("member")
        openProfile(app)
        tap(app.buttons["social-profile-entry"])
        tap(app.buttons["social-friends-entry"])
        tap(app.buttons["social-invite-create"])
        XCTAssertTrue(app.buttons["social-invite-share"].waitForExistence(timeout: 10))
        attachScreenshot(app, name: "social-invite-created")
    }

    @MainActor
    func testOpenedInviteIsAcceptedAsAPendingRequest() {
        let app = launch("member", inviteURL: "uni://invite/fixture-invite-token")
        XCTAssertTrue(app.staticTexts["social-invite-title"].waitForExistence(timeout: 10))
        attachScreenshot(app, name: "social-invite-preview")
        tap(app.buttons["social-invite-accept"])
        XCTAssertTrue(app.staticTexts["social-invite-requested"].waitForExistence(timeout: 10))
        tap(app.buttons["social-invite-done"])
        XCTAssertTrue(app.staticTexts["social-invite-requested"].waitForNonExistence(timeout: 10))
    }

    @MainActor
    func testNotNowDismissesAnInviteWithoutRequesting() {
        let app = launch("member", inviteURL: "uni://invite/fixture-invite-token")
        tap(app.buttons["social-invite-cancel"])
        XCTAssertTrue(app.staticTexts["social-invite-title"].waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["social-invite-requested"].exists)
    }

    @MainActor
    func testFriendsSearchAcceptDeclineRemoveAndBadge() {
        let app = launch("member")
        openProfile(app)
        tap(app.buttons["social-profile-entry"])
        let badge = app.staticTexts["social-requests-badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 30))
        tap(app.buttons["social-friends-entry"])
        XCTAssertTrue(app.staticTexts["Requests 2"].waitForExistence(timeout: 30))

        search(app, "no_such_cook")
        XCTAssertTrue(app.staticTexts["social-relationship-message"].waitForExistence(timeout: 30))

        search(app, "crossed_cook")
        let crossed = app.otherElements["social-peer-crossed_cook"]
        XCTAssertTrue(crossed.waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["social-accept"].firstMatch.exists)
        XCTAssertFalse(crossed.staticTexts["social-friends-state"].exists)

        tap(app.buttons["social-accept"].firstMatch)
        XCTAssertTrue(app.staticTexts["Requests 1"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["Friends 2"].waitForExistence(timeout: 30))

        tap(app.buttons["social-decline"].firstMatch)
        XCTAssertTrue(app.staticTexts["Requests 0"].waitForExistence(timeout: 30))

        tap(app.buttons["social-remove"].firstMatch)
        tap(app.buttons["Remove friend"])
        XCTAssertTrue(app.staticTexts["Friends 1"].waitForExistence(timeout: 30))
        attachScreenshot(app, name: "social-friends-requests")
    }

    @MainActor
    func testProfileSegmentsListFixtureRecipesAndRemoveFromMenu() {
        let app = launch("member")
        openProfile(app)
        tap(app.buttons["social-profile-entry"])
        tap(app.buttons["social-friends-entry"])
        tap(app.buttons["Friend Cook"].firstMatch)
        XCTAssertTrue(app.buttons["social-cook-menu"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["social-remove"].exists)
        tap(app.buttons["social-cook-meals"])
        XCTAssertTrue(
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Fixture Tomato Pasta"))
                .firstMatch.waitForExistence(timeout: 30))
        attachScreenshot(app, name: "social-cook-meals")
        tap(app.buttons["Back"].firstMatch)
        tap(app.buttons["Recipes"])
        XCTAssertTrue(app.staticTexts["Recipes 1"].waitForExistence(timeout: 30), "Fixture recipes loader lists the published recipe")
        XCTAssertTrue(app.buttons["Fixture Tomato Pasta"].exists)
        attachScreenshot(app, name: "social-cook-recipes")
        app.buttons["social-cook-menu"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        tap(app.buttons["social-menu-remove"])
        tap(app.buttons["Remove friend"])
        XCTAssertTrue(app.buttons["social-add"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["social-cook-menu"].exists)
    }

    @MainActor
    func testPrivateCookShowsNoRecipesAndNoFriendMenu() {
        let app = launch("member")
        openProfile(app)
        tap(app.buttons["social-profile-entry"])
        tap(app.buttons["social-friends-entry"])
        search(app, "private_cook")
        tap(app.buttons["Private Cook"].firstMatch)
        XCTAssertFalse(app.buttons["social-cook-menu"].exists)
        tap(app.buttons["Recipes"])
        XCTAssertTrue(app.staticTexts["Recipes 0"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.staticTexts["social-recipes-empty"].exists)
        attachScreenshot(app, name: "social-cook-private-empty")
    }

    @MainActor
    func testBlockedCookShowsNoActionsAndNoLists() {
        let app = launch("member")
        openProfile(app)
        tap(app.buttons["social-profile-entry"])
        tap(app.buttons["social-friends-entry"])
        search(app, "blocked_cook")
        let row = app.otherElements["social-peer-blocked_cook"]
        XCTAssertTrue(row.waitForExistence(timeout: 30))
        for id in ["social-add", "social-accept", "social-decline", "social-cancel", "social-remove"] {
            XCTAssertFalse(row.buttons[id].exists, id)
        }
        tap(app.buttons["Blocked Cook"].firstMatch)
        XCTAssertTrue(app.staticTexts["social-cook-unavailable"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["social-add"].exists)
        XCTAssertFalse(app.buttons["social-remove"].exists)
        XCTAssertFalse(app.buttons["social-cook-menu"].exists)
        XCTAssertFalse(app.buttons["Meals"].exists)
        XCTAssertFalse(app.buttons["Recipes"].exists)
        XCTAssertFalse(app.buttons["social-cook-meals"].exists)
        XCTAssertFalse(app.staticTexts["social-recipes-count"].exists)
        attachScreenshot(app, name: "social-cook-blocked")
    }

    @MainActor
    func testOwnProfileUsesSameSegments() {
        let app = launch("member")
        openProfile(app)
        tap(app.buttons["social-profile-entry"])
        XCTAssertTrue(app.buttons["Recipes"].waitForExistence(timeout: 30))
        tap(app.buttons["Recipes"])
        XCTAssertTrue(app.staticTexts["Recipes 0"].waitForExistence(timeout: 30))
        attachScreenshot(app, name: "social-own-segments")
    }

    @MainActor
    func testNoPendingBadgeAfterLastRequestHandled() {
        let app = launch("member")
        openProfile(app)
        tap(app.buttons["social-profile-entry"])
        XCTAssertTrue(app.staticTexts["social-requests-badge"].waitForExistence(timeout: 30))
        tap(app.buttons["social-friends-entry"])
        tap(app.buttons["social-accept"].firstMatch)
        tap(app.buttons["social-decline"].firstMatch)
        XCTAssertTrue(app.staticTexts["Requests 0"].waitForExistence(timeout: 30))
        tap(app.buttons["Back"])
        XCTAssertFalse(app.staticTexts["social-requests-badge"].waitForExistence(timeout: 30))
        attachScreenshot(app, name: "social-no-badge")
    }
}
#endif
