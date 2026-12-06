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
}
