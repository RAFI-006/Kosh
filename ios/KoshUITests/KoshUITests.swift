import XCTest

final class KoshUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchMockApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockMode", "-uiTesting"]
        app.launch()
        return app
    }

    @MainActor
    func testLaunchInMockMode() throws {
        let app = launchMockApp()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testHomeShowsAccountsAndOpensTransactions() throws {
        let app = launchMockApp()

        XCTAssertTrue(app.staticTexts["Savings"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Recent"].exists)

        app.buttons["See all"].tap()
        XCTAssertTrue(app.navigationBars["Transactions"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPayAmitFromSearchToReceipt() throws {
        let app = launchMockApp()
        app.tabBars.buttons["Pay"].tap()

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("amit")
        let amit = app.buttons["Amit Shah"]
        XCTAssertTrue(amit.waitForExistence(timeout: 5))
        amit.tap()

        let amount = app.textFields["amountField"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.typeText("250")
        app.buttons["Review payment"].tap()

        XCTAssertTrue(app.navigationBars["Review"].waitForExistence(timeout: 5))
        app.buttons["Confirm with Face ID"].tap()

        XCTAssertTrue(app.staticTexts["Money sent"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["to Amit Shah"].exists)
        app.buttons["Done"].tap()

        // Back on Home, with the new payment at the top of Recent.
        XCTAssertTrue(app.staticTexts["Recent"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Sent 250 rupees to Amit Shah'")).firstMatch.waitForExistence(timeout: 5))
    }
}
