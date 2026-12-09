import XCTest

final class KoshUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Starts signed in; the lock screen unlocks itself (Face ID auto-approves under `-uiTesting`).
    @MainActor
    private func launchMockApp(_ extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockMode", "-uiTesting"] + extraArguments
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
        XCTAssertTrue(app.staticTexts["A/c •••• 7890 · HDFC0001234"].exists)
    }

    @MainActor
    func testAddPayeeThenPayThem() throws {
        let app = launchMockApp()
        app.tabBars.buttons["Pay"].tap()

        let addRow = app.buttons["addPayeeRow"]
        XCTAssertTrue(addRow.waitForExistence(timeout: 5))
        addRow.tap()

        let fields: [(String, String)] = [
            ("payeeName", "Sana Khan"),
            ("payeeAccountNumber", "112233445566"),
            ("payeeConfirmAccountNumber", "112233445566"),
            ("payeeIFSC", "utib0000123"),
        ]
        for (id, text) in fields {
            let field = app.textFields[id]
            XCTAssertTrue(field.waitForExistence(timeout: 5), id)
            field.tap()
            field.typeText(text)
        }
        app.buttons["Save payee"].tap()

        // Back on the list, the new payee is there and can be paid.
        let sana = app.buttons["Sana Khan"]
        XCTAssertTrue(sana.waitForExistence(timeout: 5))
        sana.tap()
        XCTAssertTrue(app.navigationBars["Amount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["A/c •••• 5566 · UTIB0000123"].exists)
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

    @MainActor
    func testSignInThenSignOut() throws {
        let app = launchMockApp(["-signedOut"])

        let signIn = app.buttons["Sign in"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 5))

        // Wrong password first: stays on the screen and says so.
        let username = app.textFields["username"]
        let password = app.secureTextFields["password"]
        username.tap()
        username.typeText("rafi")
        password.tap()
        password.typeText("wrong123")
        signIn.tap()
        XCTAssertTrue(app.staticTexts["Incorrect username or password."].waitForExistence(timeout: 5))

        // The password was cleared; type the right one.
        password.tap()
        password.typeText("Kosh1234")
        signIn.tap()
        XCTAssertTrue(app.navigationBars.staticTexts.matching(NSPredicate(format: "label ENDSWITH ', Rafi'")).firstMatch.waitForExistence(timeout: 5))

        app.tabBars.buttons["Settings"].tap()
        // The row is at the bottom of a lazy list: scroll until it exists.
        let signOut = app.buttons["Sign out"]
        for _ in 0..<4 where !signOut.exists { app.swipeUp() }
        signOut.tap()

        XCTAssertTrue(app.staticTexts["Sign out of Kosh?"].waitForExistence(timeout: 5))
        // Two "Sign out" buttons now: the row (covered) and the dialog's.
        let signOutButtons = app.buttons.matching(identifier: "Sign out").allElementsBoundByIndex
        try XCTUnwrap(signOutButtons.last { $0.isHittable }).tap()
        XCTAssertTrue(signIn.waitForExistence(timeout: 5))
    }

    @MainActor
    func testScanDemoCodeOpensPay() throws {
        let app = launchMockApp()
        let scan = app.buttons["Scan QR"]
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        scan.tap()

        // No camera in the Simulator: use a demo code.
        let demo = app.buttons["Demo code for @priya"]
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        demo.tap()

        XCTAssertTrue(app.navigationBars["Amount"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["A/c •••• 6789 · ICIC0004321"].exists)
    }

    @MainActor
    func testHideBalancesInSettings() throws {
        let app = launchMockApp()
        XCTAssertTrue(app.staticTexts["Savings"].waitForExistence(timeout: 5))

        app.tabBars.buttons["Settings"].tap()
        let toggle = app.switches["Hide balances"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.switches.firstMatch.tap()

        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.buttons["Show balance"].waitForExistence(timeout: 5))
    }

    /// "Send Amit 500 for dinner" → draft card → Face ID → sent, then an
    /// "Open …" button that lands on the right screen.
    @MainActor
    func testAssistantPaysAmitAfterConfirming() throws {
        let app = launchMockApp()
        app.tabBars.buttons["Assistant"].tap()

        let input = app.textFields["assistantInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("Send Amit 500 for dinner")
        app.buttons["Send message"].tap()

        XCTAssertTrue(app.staticTexts["Payment to review"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Steps: findPerson, then getAccounts, then prepareTransfer"].exists)
        app.buttons["Confirm with Face ID"].tap()

        let sent = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Sent ₹ 500.00 to Amit Shah'")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Confirm with Face ID"].exists)

        input.tap()
        input.typeText("Open requests\n")
        let open = app.buttons["Open Requests"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.tap()
        XCTAssertTrue(app.navigationBars["Requests"].waitForExistence(timeout: 5))
    }

    /// Both months load; at least one has payments in the demo data
    /// (it spans 25 days, so which one depends on today's date).
    @MainActor
    func testInsightsShowsMonthsAndLeadsToAssistant() throws {
        let app = launchMockApp()
        app.tabBars.buttons["Insights"].tap()

        let paid = app.staticTexts["Who you paid"]
        let empty = app.staticTexts["No payments yet"]
        XCTAssertTrue(paid.waitForExistence(timeout: 5) || empty.exists)
        var sawPayments = paid.exists

        app.buttons["Last month"].tap()
        XCTAssertTrue(paid.waitForExistence(timeout: 5) || empty.waitForExistence(timeout: 2))
        sawPayments = sawPayments || paid.exists
        XCTAssertTrue(sawPayments)

        if !paid.exists { app.buttons["This month"].tap() }
        let ask = app.buttons["Ask about your spending"]
        app.swipeUp()
        XCTAssertTrue(ask.waitForExistence(timeout: 5))
        ask.tap()
        XCTAssertTrue(app.textFields["assistantInput"].waitForExistence(timeout: 5))
    }
}
