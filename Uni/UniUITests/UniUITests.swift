//
//  UniUITests.swift
//  UniUITests
//
//  Created by Anlon Zhu on 9/11/26.
//

import XCTest

final class UniUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testExample() throws {
        // UI tests must launch the application that they test.
        let app = XCUIApplication()
        app.launch()

        // Use XCTAssert and related functions to verify your tests produce the correct results.
        // XCUIAutomation Documentation
        // https://developer.apple.com/documentation/xcuiautomation
    }

    /// Run on a fresh, signed-out simulator configured for local services only.
    @MainActor
    func testEmailSignInEntryAndCancelPreserveProviders() throws {
        let app = XCUIApplication()
        app.launch()
        let emailButton = app.buttons["email-sign-in"]
        XCTAssertTrue(emailButton.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Sign in with Apple"].exists)
        XCTAssertTrue(app.buttons["Sign in with Google"].exists)
        emailButton.tap()
        XCTAssertTrue(app.textFields["email-sign-in-email"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["email-sign-in-password"].exists)
        XCTAssertFalse(app.buttons["email-sign-in-submit"].isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(emailButton.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Sign in with Apple"].isEnabled)
        XCTAssertTrue(app.buttons["Sign in with Google"].isEnabled)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
