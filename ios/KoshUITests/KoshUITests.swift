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

    @MainActor
    func testPayAgainOpensPersonThenPayForThem() throws {
        let app = launchMockApp()

        let payAmit = app.buttons["Pay Amit Shah"]
        XCTAssertTrue(payAmit.waitForExistence(timeout: 5))
        payAmit.tap()

        XCTAssertTrue(app.navigationBars["Amit Shah"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Dinner"].waitForExistence(timeout: 5))
        app.buttons["personPay"].tap()

        // Straight to the amount step, Amit already chosen.
        XCTAssertTrue(app.navigationBars["Amount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["@amit"].exists)
    }

    @MainActor
    func testPayAnIncomingRequest() throws {
        let app = launchMockApp()
        let requestButton = app.buttons["Request"]
        XCTAssertTrue(requestButton.waitForExistence(timeout: 5))
        requestButton.tap()

        XCTAssertTrue(app.staticTexts["Waiting for you"].waitForExistence(timeout: 5))
        app.buttons["Pay Priya Nair"].tap()

        let confirm = app.buttons["Confirm with Face ID"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Paid"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        // Nothing left to answer.
        XCTAssertTrue(app.staticTexts["Earlier"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Waiting for you"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testAskSomeoneForMoney() throws {
        let app = launchMockApp()
        let requestButton = app.buttons["Request"]
        XCTAssertTrue(requestButton.waitForExistence(timeout: 5))
        requestButton.tap()

        let ask = app.buttons["Request money"]
        XCTAssertTrue(ask.waitForExistence(timeout: 5))
        ask.tap()

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("amit")
        let amit = app.buttons["Amit Shah"]
        XCTAssertTrue(amit.waitForExistence(timeout: 5))
        amit.tap()

        let amount = app.textFields["amountField"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.typeText("300")
        app.buttons["Send request"].tap()

        XCTAssertTrue(app.staticTexts["Request sent"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["You asked"].waitForExistence(timeout: 5))
    }
}
