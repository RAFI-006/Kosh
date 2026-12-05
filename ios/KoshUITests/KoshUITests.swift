import XCTest

final class KoshUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchInMockMode() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-mockMode"]
        app.launch()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }
}
