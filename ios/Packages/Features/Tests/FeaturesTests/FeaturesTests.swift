import Foundation
import Testing
import Domain
import Core
import AI
@testable import Features

// MARK: - Fakes

private struct FakeError: Error {}

private actor FakeAccounts: AccountRepository {
    var result: Result<[Account], Error>
    init(_ result: Result<[Account], Error>) { self.result = result }
    func set(_ result: Result<[Account], Error>) { self.result = result }
    func accounts() async throws -> [Account] { try result.get() }
}

/// Serves `all` in pages of `pageSize`, or fails while `failing` is set.
private actor FakeTransactions: TransactionRepository {
    var all: [Transaction]
    let pageSize: Int
    var failing = false
    private(set) var requestedCursors: [String?] = []

    init(_ all: [Transaction], pageSize: Int = 3) {
        self.all = all
        self.pageSize = pageSize
    }

    func setFailing(_ value: Bool) { failing = value }
    func prepend(_ transaction: Transaction) { all.insert(transaction, at: 0) }

    func transactions(cursor: String?) async throws -> TransactionPage {
        requestedCursors.append(cursor)
        if failing { throw FakeError() }
        let start = cursor.flatMap(Int.init) ?? 0
        let end = min(start + pageSize, all.count)
        return TransactionPage(transactions: Array(all[start..<end]), nextCursor: end < all.count ? String(end) : nil)
    }
}

private let amit = Person(id: "p2", name: "Amit Shah", handle: "amit")
private let priya = Person(id: "p3", name: "Priya Nair", handle: "priya")
private let rahul = Person(id: "p4", name: "Rahul Verma", handle: "rahul")

/// 6 Dec 2026, 18:00 in Kolkata.
private let now = Date(timeIntervalSince1970: 1_796_560_200)
private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    return calendar
}()

private func transaction(
    _ id: String, _ direction: Transaction.Direction, _ paise: Int64, _ person: Person,
    note: String? = nil, hoursAgo: Double
) -> Transaction {
    Transaction(
        id: id, reference: "KSH-\(id)", accountID: "a1", direction: direction,
        amount: Money(paise: paise), counterparty: person, note: note,
        date: now.addingTimeInterval(-hoursAgo * 3600)
    )
}

private let savings = Account(id: "a1", name: "Savings", kind: .savings, lastFour: "4821", balance: Money(paise: 12_550_000))

/// Newest first, across three days.
private let history = [
    transaction("t1", .sent, 50_000, amit, note: "Dinner", hoursAgo: 1),
    transaction("t2", .received, 120_000, priya, note: "Concert tickets", hoursAgo: 3),
    transaction("t3", .sent, 35_000, rahul, hoursAgo: 20),
    transaction("t4", .sent, 18_000, amit, note: "Coffee", hoursAgo: 26),
    transaction("t5", .received, 45_000, amit, note: "Movie", hoursAgo: 50),
    transaction("t6", .sent, 95_000, priya, note: "Groceries", hoursAgo: 52),
    transaction("t7", .sent, 12_000, rahul, note: "Snacks", hoursAgo: 60),
]

// MARK: - Home

@MainActor
struct HomeViewModelTests {
    private func makeViewModel(
        accounts: FakeAccounts = FakeAccounts(.success([savings])),
        transactions: FakeTransactions = FakeTransactions(history, pageSize: 10)
    ) -> HomeViewModel {
        HomeViewModel(
            getAccounts: GetAccountsUseCase(repository: accounts),
            getTransactions: GetTransactionsUseCase(repository: transactions),
            now: { now },
            calendar: calendar
        )
    }

    @Test func loadsAccountsRecentAndPayAgain() async {
        let viewModel = makeViewModel()
        #expect(viewModel.isFirstLoad)

        await viewModel.load()

        #expect(!viewModel.isFirstLoad)
        #expect(viewModel.accounts == [savings])
        #expect(viewModel.recentTransactions.map(\.id) == ["t1", "t2", "t3", "t4", "t5"])
        #expect(viewModel.payAgain == [amit, priya, rahul])
        #expect(viewModel.errorMessage == nil)
    }

    @Test func failedRefreshKeepsLastGoodData() async {
        let accounts = FakeAccounts(.success([savings]))
        let viewModel = makeViewModel(accounts: accounts)
        await viewModel.load()

        await accounts.set(.failure(FakeError()))
        await viewModel.load()

        #expect(viewModel.accounts == [savings])
        #expect(viewModel.errorMessage != nil)

        await accounts.set(.success([savings]))
        await viewModel.load()
        #expect(viewModel.errorMessage == nil)
    }

    @Test func firstLoadFailureEndsLoading() async {
        let viewModel = makeViewModel(accounts: FakeAccounts(.failure(FakeError())))
        await viewModel.load()
        #expect(!viewModel.isFirstLoad)
        #expect(viewModel.accounts.isEmpty)
        #expect(viewModel.errorMessage != nil)
    }

    @Test func payAgainStopsAtLimit() {
        let people = history.recentPeople(limit: 2)
        #expect(people == [amit, priya])
    }

    @Test func greetsByTimeOfDay() {
        #expect(makeViewModel().greeting == "Good evening")
    }

    @Test func subtitleHasNoteAndDay() {
        #expect(makeViewModel().subtitle(for: history[0]).hasPrefix("Dinner · Today, "))
        #expect(makeViewModel().subtitle(for: history[2]).hasPrefix("Sent · Yesterday, "))
    }
}

// MARK: - Transactions

@MainActor
struct TransactionsViewModelTests {
    private func makeViewModel(_ repository: FakeTransactions) -> TransactionsViewModel {
        TransactionsViewModel(
            getTransactions: GetTransactionsUseCase(repository: repository),
            now: { now },
            calendar: calendar
        )
    }

    @Test func loadsPagesUntilTheEnd() async {
        let repository = FakeTransactions(history)
        let viewModel = makeViewModel(repository)

        await viewModel.refresh()
        #expect(viewModel.transactions.count == 3)
        #expect(viewModel.hasMore)

        await viewModel.loadMore()
        await viewModel.loadMore()
        #expect(viewModel.transactions.map(\.id) == history.map(\.id))
        #expect(!viewModel.hasMore)

        // Nothing left: no more requests.
        await viewModel.loadMore()
        #expect(await repository.requestedCursors == [nil, "3", "6"])
    }

    @Test func groupsByDay() async {
        let viewModel = makeViewModel(FakeTransactions(history, pageSize: 10))
        await viewModel.refresh()

        let sections = viewModel.sections
        #expect(sections.map(\.title).prefix(2) == ["Today", "Yesterday"])
        #expect(sections.map { $0.transactions.map(\.id) } == [["t1", "t2"], ["t3", "t4"], ["t5", "t6", "t7"]])
    }

    @Test func filtersByDirection() async {
        let viewModel = makeViewModel(FakeTransactions(history, pageSize: 10))
        await viewModel.refresh()

        viewModel.filter = .moneyIn
        #expect(viewModel.sections.flatMap(\.transactions).map(\.id) == ["t2", "t5"])

        viewModel.filter = .moneyOut
        #expect(viewModel.sections.flatMap(\.transactions).allSatisfy { $0.direction == .sent })
    }

    @Test(arguments: [
        ("amit", ["t1", "t4", "t5"]),
        ("@PRIYA", ["t2", "t6"]),
        ("snack", ["t7"]),
        ("  ", ["t1", "t2", "t3", "t4", "t5", "t6", "t7"]),
        ("nobody", []),
    ])
    func searchesNameHandleAndNote(query: String, expected: [String]) async {
        let viewModel = makeViewModel(FakeTransactions(history, pageSize: 10))
        await viewModel.refresh()
        viewModel.searchText = query
        #expect(viewModel.sections.flatMap(\.transactions).map(\.id) == expected)
    }

    @Test func pageShiftedByNewPaymentHasNoDuplicates() async {
        let repository = FakeTransactions(history)
        let viewModel = makeViewModel(repository)
        await viewModel.refresh()

        // A new payment pushes t3 onto page two.
        await repository.prepend(transaction("t0", .sent, 10_000, amit, hoursAgo: 0))
        await viewModel.loadMore()

        let ids = viewModel.transactions.map(\.id)
        #expect(ids == ["t1", "t2", "t3", "t4", "t5"])
    }

    @Test func loadMoreFailureShowsErrorAndRetries() async {
        let repository = FakeTransactions(history)
        let viewModel = makeViewModel(repository)
        await viewModel.refresh()

        await repository.setFailing(true)
        await viewModel.loadMore()
        #expect(viewModel.errorMessage != nil)
        #expect(viewModel.transactions.count == 3)
        #expect(!viewModel.isLoadingMore)

        await repository.setFailing(false)
        await viewModel.loadMore()
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.transactions.count == 6)
    }
}

// MARK: - Dates

struct KoshDateTextTests {
    @Test func relativeDays() {
        #expect(KoshDateText.day(now, now: now, calendar: calendar) == "Today")
        #expect(KoshDateText.day(now.addingTimeInterval(-86_400), now: now, calendar: calendar) == "Yesterday")
        let older = KoshDateText.day(now.addingTimeInterval(-3 * 86_400), now: now, calendar: calendar)
        #expect(older.contains("3"))
        #expect(!older.contains("2026"))
        let lastYear = KoshDateText.day(now.addingTimeInterval(-400 * 86_400), now: now, calendar: calendar)
        #expect(lastYear.contains("2025"))
    }
}

// MARK: - Pay

private struct FakePeople: PersonRepository {
    func search(query: String) async throws -> [Person] {
        [amit, priya, rahul].filter { $0.name.lowercased().contains(query.lowercased()) || ($0.handle?.contains(query) ?? false) }
    }
    func activity(with personID: Person.ID) async throws -> [PersonActivity] { [] }
}

/// Starts with Rahul and Amit (out of order, the use case sorts) and
/// answers `add` with `addOutcome`.
private actor FakePayees: PayeeRepository {
    enum Outcome { case success, rejected(String), networkDown, failsToLoad }
    var outcome: Outcome = .success
    private(set) var added: [NewPayee] = []

    init(_ outcome: Outcome = .success) { self.outcome = outcome }

    func payees() async throws -> [Person] {
        if case .failsToLoad = outcome { throw URLError(.notConnectedToInternet) }
        return [rahul, amit]
    }

    func add(_ payee: NewPayee) async throws -> Person {
        added.append(payee)
        switch outcome {
        case .success, .failsToLoad:
            return Person(id: "p9", name: payee.name, account: PayeeAccount(lastFour: String(payee.accountNumber.suffix(4)), ifsc: payee.ifsc))
        case .rejected(let message): throw TransferError.rejected(message: message)
        case .networkDown: throw URLError(.notConnectedToInternet)
        }
    }
}

/// Records every draft sent and answers with `outcome`.
private actor FakeTransfers: TransferRepository {
    enum Outcome { case success, insufficientFunds, rejected(String), networkDown }
    var outcome: Outcome = .success
    private(set) var sent: [TransferDraft] = []

    func set(_ outcome: Outcome) { self.outcome = outcome }

    func send(_ draft: TransferDraft) async throws -> Transaction {
        sent.append(draft)
        switch outcome {
        case .success:
            return Transaction(
                id: "new", reference: "KSH-NEW001", accountID: draft.fromAccountID, direction: .sent,
                amount: draft.amount, counterparty: draft.payee, note: draft.note, date: now
            )
        case .insufficientFunds: throw TransferError.insufficientFunds
        case .rejected(let message): throw TransferError.rejected(message: message)
        case .networkDown: throw URLError(.notConnectedToInternet)
        }
    }
}

private actor FakeAuthenticator: UserAuthenticator {
    var result: AuthenticationResult
    private(set) var reasons: [String] = []
    init(_ result: AuthenticationResult) { self.result = result }
    func set(_ result: AuthenticationResult) { self.result = result }
    func authenticate(reason: String) async -> AuthenticationResult {
        reasons.append(reason)
        return result
    }
}

private let current = Account(id: "a2", name: "Current", kind: .current, lastFour: "7390", balance: Money(paise: 4_200_000))

@MainActor
struct PayViewModelTests {
    private let transfers = FakeTransfers()

    private func makeViewModel(auth: FakeAuthenticator = FakeAuthenticator(.approved), payees: FakePayees = FakePayees()) async -> PayViewModel {
        let viewModel = PayViewModel(
            findPerson: FindPersonUseCase(repository: FakePeople()),
            getPayees: GetPayeesUseCase(repository: payees),
            addPayee: AddPayeeUseCase(repository: payees),
            getAccounts: GetAccountsUseCase(repository: FakeAccounts(.success([savings, current]))),
            sendMoney: SendMoneyUseCase(repository: transfers),
            authenticator: auth
        )
        await viewModel.load()
        return viewModel
    }

    /// Picks Amit, types an amount and goes to review.
    private func readyToConfirm(_ viewModel: PayViewModel, amount: String = "500") {
        viewModel.select(amit)
        viewModel.amountText = amount
        viewModel.note = "  Dinner  "
        viewModel.review()
    }

    @Test func loadsAccountsAndPayeesAToZ() async {
        let viewModel = await makeViewModel()
        #expect(viewModel.fromAccountID == "a1")
        #expect(viewModel.payees == [amit, rahul])
        #expect(viewModel.payeesError == nil)
    }

    @Test func saysWhenPayeesDidntLoad() async {
        let viewModel = await makeViewModel(payees: FakePayees(.failsToLoad))
        #expect(viewModel.payees.isEmpty)
        #expect(viewModel.payeesError != nil)
    }

    @Test func addedPayeeJoinsTheListInOrder() async {
        let viewModel = await makeViewModel()
        let sana = Person(id: "p9", name: "Sana Khan", account: PayeeAccount(lastFour: "5566", ifsc: "UTIB0000123"))
        viewModel.added(sana)
        #expect(viewModel.payees == [amit, rahul, sana])
    }

    @Test func searchesAndIgnoresBlankQueries() async {
        let viewModel = await makeViewModel()
        viewModel.query = "pri"
        await viewModel.search()
        #expect(viewModel.results == [priya])
        #expect(viewModel.searchedQuery == "pri")

        viewModel.query = " @ "
        #expect(viewModel.isQueryEmpty)
        await viewModel.search()
        #expect(viewModel.results.isEmpty)
    }

    @Test func amountRules() async {
        let viewModel = await makeViewModel()
        viewModel.select(amit)
        #expect(viewModel.path == [.amount])
        #expect(viewModel.amountError == nil)
        #expect(!viewModel.canReview)

        viewModel.amountText = "12.345"
        #expect(viewModel.amountError == "Enter an amount like 250 or 250.50.")
        viewModel.amountText = "0"
        #expect(viewModel.amountError == "Enter an amount more than ₹ 0.")
        viewModel.amountText = "42000.01"
        viewModel.fromAccountID = "a2"
        #expect(viewModel.amountError == "Not enough balance in this account.")
        viewModel.fromAccountID = "a1"
        #expect(viewModel.amountError == nil)
        #expect(viewModel.canReview)
    }

    @Test func noteIsCappedAndTrimmed() async {
        let viewModel = await makeViewModel()
        viewModel.note = String(repeating: "x", count: 80)
        #expect(viewModel.note.count == PayViewModel.noteLimit)

        readyToConfirm(viewModel)
        #expect(viewModel.draft?.note == "Dinner")
        #expect(viewModel.draft?.amount == Money(paise: 50_000))
        #expect(viewModel.path == [.amount, .review])
    }

    @Test func confirmsWithFaceIDThenSends() async {
        let auth = FakeAuthenticator(.approved)
        let viewModel = await makeViewModel(auth: auth)
        readyToConfirm(viewModel)

        await viewModel.confirmAndSend()

        #expect(await auth.reasons == ["Send ₹ 500.00 to Amit Shah"])
        #expect(await transfers.sent.count == 1)
        #expect(viewModel.receipt?.reference == "KSH-NEW001")
        #expect(viewModel.sendState == .idle)
        #expect(viewModel.sendError == nil)
    }

    @Test func cancelledFaceIDSendsNothingAndSaysNothing() async {
        let viewModel = await makeViewModel(auth: FakeAuthenticator(.cancelled))
        readyToConfirm(viewModel)

        await viewModel.confirmAndSend()

        #expect(await transfers.sent.isEmpty)
        #expect(viewModel.receipt == nil)
        #expect(viewModel.sendError == nil)
    }

    @Test func failedFaceIDSendsNothing() async {
        let viewModel = await makeViewModel(auth: FakeAuthenticator(.failed(message: "Set up Face ID.")))
        readyToConfirm(viewModel)

        await viewModel.confirmAndSend()

        #expect(await transfers.sent.isEmpty)
        #expect(viewModel.sendError == "Set up Face ID.")
    }

    @Test func refusedPaymentsSayNothingWasDeducted() async {
        let viewModel = await makeViewModel()
        readyToConfirm(viewModel)

        await transfers.set(.insufficientFunds)
        await viewModel.confirmAndSend()
        #expect(viewModel.sendError == "Not enough balance in this account. Nothing was deducted.")

        await transfers.set(.rejected("Daily limit reached."))
        await viewModel.confirmAndSend()
        #expect(viewModel.sendError == "Daily limit reached. Nothing was deducted.")
        #expect(viewModel.receipt == nil)
    }

    @Test func retryAfterNetworkFailureReusesTheDraft() async throws {
        let viewModel = await makeViewModel()
        readyToConfirm(viewModel)

        await transfers.set(.networkDown)
        await viewModel.confirmAndSend()
        #expect(viewModel.sendError?.contains("won't be charged twice") == true)

        // Back to the amount screen and forward again with nothing changed.
        viewModel.path = [.amount]
        viewModel.review()
        await transfers.set(.success)
        await viewModel.confirmAndSend()

        let sent = await transfers.sent
        #expect(sent.count == 2)
        #expect(sent[0].id == sent[1].id)
        #expect(viewModel.receipt != nil)
    }

    @Test func changedAmountIsANewPayment() async {
        let viewModel = await makeViewModel()
        readyToConfirm(viewModel)
        let first = viewModel.draft?.id

        viewModel.amountText = "600"
        viewModel.review()

        #expect(viewModel.draft?.id != first)
    }

    @Test func resetStartsOver() async {
        let viewModel = await makeViewModel()
        readyToConfirm(viewModel)
        await viewModel.confirmAndSend()

        viewModel.reset()

        #expect(viewModel.path.isEmpty)
        #expect(viewModel.receipt == nil)
        #expect(viewModel.payee == nil)
        #expect(viewModel.amountText.isEmpty)
        #expect(viewModel.draft == nil)
    }
}

// MARK: - Add payee

@MainActor
struct AddPayeeViewModelTests {
    private func makeViewModel(_ payees: FakePayees = FakePayees(), auth: FakeAuthenticator = FakeAuthenticator(.approved)) -> AddPayeeViewModel {
        AddPayeeViewModel(addPayee: AddPayeeUseCase(repository: payees), authenticator: auth)
    }

    private func fill(_ viewModel: AddPayeeViewModel) {
        viewModel.name = "Sana Khan"
        viewModel.accountNumber = "1122 3344 5566"
        viewModel.confirmAccountNumber = "112233445566"
        viewModel.ifsc = "utib0000123"
    }

    @Test func fieldsKeepOnlyWhatFits() {
        let viewModel = makeViewModel()
        viewModel.accountNumber = "12-34 ab 5678901234567890"
        #expect(viewModel.accountNumber == "123456789012345678")
        viewModel.ifsc = "hdfc 0001234xyz"
        #expect(viewModel.ifsc == "HDFC0001234")
    }

    @Test func errorsShowOnlyAfterSave() async {
        let payees = FakePayees()
        let auth = FakeAuthenticator(.approved)
        let viewModel = makeViewModel(payees, auth: auth)
        #expect(viewModel.nameError == nil)

        let added = await viewModel.save()

        #expect(added == nil)
        #expect(viewModel.nameError == PayeeError.nameInvalid.message)
        #expect(viewModel.accountNumberError == PayeeError.accountNumberInvalid.message)
        #expect(viewModel.ifscError == PayeeError.ifscInvalid.message)
        #expect(await auth.reasons.isEmpty, "no Face ID for a form with errors")
        #expect(await payees.added.isEmpty)
    }

    @Test func mismatchedAccountNumbersAreCaught() async {
        let viewModel = makeViewModel()
        fill(viewModel)
        viewModel.confirmAccountNumber = "112233445567"
        #expect(await viewModel.save() == nil)
        #expect(viewModel.confirmError == PayeeError.accountNumbersDontMatch.message)
    }

    @Test func faceIDThenAdds() async {
        let payees = FakePayees()
        let auth = FakeAuthenticator(.approved)
        let viewModel = makeViewModel(payees, auth: auth)
        fill(viewModel)

        let added = await viewModel.save()

        #expect(await auth.reasons == ["Add Sana Khan as a payee"])
        #expect(added?.account == PayeeAccount(lastFour: "5566", ifsc: "UTIB0000123"))
        #expect(await payees.added.first?.accountNumber == "112233445566")
        #expect(viewModel.saveError == nil)
        #expect(!viewModel.isSaving)
    }

    @Test func cancelledFaceIDAddsNothing() async {
        let payees = FakePayees()
        let viewModel = makeViewModel(payees, auth: FakeAuthenticator(.cancelled))
        fill(viewModel)
        #expect(await viewModel.save() == nil)
        #expect(await payees.added.isEmpty)
        #expect(viewModel.saveError == nil)
    }

    @Test func refusalsAreShown() async {
        let viewModel = makeViewModel(FakePayees(.rejected("Sana Khan is already one of your payees.")))
        fill(viewModel)
        #expect(await viewModel.save() == nil)
        #expect(viewModel.saveError == "Sana Khan is already one of your payees.")

        let offline = makeViewModel(FakePayees(.networkDown))
        fill(offline)
        #expect(await offline.save() == nil)
        #expect(offline.saveError == "We couldn't add the payee. Check your connection and try again.")
    }
}

// MARK: - Requests

/// In-memory requests that really change status when paid or declined.
private actor FakeRequests: PaymentRequestRepository {
    var stored: [PaymentRequest]
    var failPay: Error?
    private(set) var paid: [PaymentRequest.ID] = []
    private(set) var created: [(Person.ID, Money, String?)] = []

    init(_ stored: [PaymentRequest]) { self.stored = stored }
    func setFailPay(_ error: Error?) { failPay = error }

    func requests() async throws -> [PaymentRequest] { stored }

    func create(from personID: Person.ID, amount: Money, note: String?) async throws -> PaymentRequest {
        created.append((personID, amount, note))
        let person = [amit, priya, rahul].first { $0.id == personID }!
        let request = PaymentRequest(id: "new", direction: .outgoing, counterparty: person, amount: amount,
                                     note: note, status: .pending, date: now)
        stored.insert(request, at: 0)
        return request
    }

    func pay(_ requestID: PaymentRequest.ID) async throws -> Transaction {
        if let failPay { throw failPay }
        paid.append(requestID)
        let index = stored.firstIndex { $0.id == requestID }!
        let request = stored[index]
        stored[index] = request.with(status: .paid)
        return Transaction(id: "tp", reference: "KSH-REQ001", accountID: "a1", direction: .sent, amount: request.amount,
                           counterparty: request.counterparty, note: request.note, date: now)
    }

    func decline(_ requestID: PaymentRequest.ID) async throws -> PaymentRequest {
        let index = stored.firstIndex { $0.id == requestID }!
        stored[index] = stored[index].with(status: .declined)
        return stored[index]
    }
}

private extension PaymentRequest {
    func with(status: Status) -> PaymentRequest {
        PaymentRequest(id: id, direction: direction, counterparty: counterparty, amount: amount,
                       note: note, status: status, date: date)
    }
}

private func request(_ id: String, _ direction: PaymentRequest.Direction, _ status: PaymentRequest.Status,
                     _ person: Person, hoursAgo: Double) -> PaymentRequest {
    PaymentRequest(id: id, direction: direction, counterparty: person, amount: Money(paise: 80_000),
                   note: "Movie tickets", status: status, date: now.addingTimeInterval(-hoursAgo * 3600))
}

private let seededRequests = [
    request("r1", .incoming, .pending, priya, hoursAgo: 3),
    request("r2", .outgoing, .pending, rahul, hoursAgo: 10),
    request("r3", .incoming, .paid, amit, hoursAgo: 60),
    request("r4", .incoming, .declined, rahul, hoursAgo: 200),
]

private func services(
    _ requests: FakeRequests,
    auth: any UserAuthenticator = FakeAuthenticator(.approved)
) -> RequestServices {
    RequestServices(
        getRequests: GetPaymentRequestsUseCase(repository: requests),
        requestMoney: RequestMoneyUseCase(repository: requests),
        payRequest: PayRequestUseCase(repository: requests),
        declineRequest: DeclineRequestUseCase(repository: requests),
        getAccounts: GetAccountsUseCase(repository: FakeAccounts(.success([savings]))),
        findPerson: FindPersonUseCase(repository: FakePeople()),
        authenticator: auth
    )
}

@MainActor
struct RequestsViewModelTests {
    @Test func splitsIntoToPayWaitingAndSettled() async {
        let viewModel = RequestsViewModel(services: services(FakeRequests(seededRequests)))
        await viewModel.load()

        #expect(viewModel.toPay.map(\.id) == ["r1"])
        #expect(viewModel.waiting.map(\.id) == ["r2"])
        #expect(viewModel.settled.map(\.id) == ["r3", "r4"])
    }

    @Test func declineMovesItToSettled() async {
        let viewModel = RequestsViewModel(services: services(FakeRequests(seededRequests)))
        await viewModel.load()

        await viewModel.decline(viewModel.toPay[0])

        #expect(viewModel.toPay.isEmpty)
        #expect(viewModel.settled.first { $0.id == "r1" }?.status == .declined)
        #expect(viewModel.errorMessage == nil)
    }
}

@MainActor
struct PayRequestViewModelTests {
    @Test func paysAfterFaceIDFromTheFirstAccount() async {
        let repository = FakeRequests(seededRequests)
        let auth = FakeAuthenticator(.approved)
        let viewModel = PayRequestViewModel(request: seededRequests[0], services: services(repository, auth: auth))
        await viewModel.load()
        #expect(viewModel.fromAccount == savings)

        await viewModel.confirmAndPay()

        #expect(await auth.reasons == ["Pay ₹ 800.00 to Priya Nair"])
        #expect(await repository.paid == ["r1"])
        #expect(viewModel.paid?.reference == "KSH-REQ001")
    }

    @Test func noFaceIDNoPayment() async {
        let repository = FakeRequests(seededRequests)
        let viewModel = PayRequestViewModel(request: seededRequests[0], services: services(repository, auth: FakeAuthenticator(.cancelled)))

        await viewModel.confirmAndPay()

        #expect(await repository.paid.isEmpty)
        #expect(viewModel.paid == nil)
        #expect(viewModel.errorMessage == nil)
    }

    @Test func notEnoughBalanceSaysSo() async {
        let repository = FakeRequests(seededRequests)
        await repository.setFailPay(TransferError.insufficientFunds)
        let viewModel = PayRequestViewModel(request: seededRequests[0], services: services(repository))

        await viewModel.confirmAndPay()

        #expect(viewModel.errorMessage == "Not enough balance in this account. Nothing was deducted.")
        #expect(viewModel.state == .idle)
    }
}

@MainActor
struct RequestFormViewModelTests {
    @Test func pickPersonThenSend() async throws {
        let repository = FakeRequests([])
        let viewModel = RequestFormViewModel(person: nil, services: services(repository))
        #expect(!viewModel.canSend)

        viewModel.query = "rah"
        await viewModel.search()
        viewModel.choose(try #require(viewModel.results.first))
        viewModel.amountText = "1200"
        viewModel.note = " Cab share "
        #expect(viewModel.canSend)

        await viewModel.send()

        #expect(viewModel.created?.counterparty == rahul)
        let created = await repository.created
        #expect(created.count == 1)
        #expect(created[0].1 == Money(paise: 120_000))
        #expect(created[0].2 == "Cab share")
    }

    @Test func fixedPersonCannotChange() {
        let viewModel = RequestFormViewModel(person: amit, services: services(FakeRequests([])))
        viewModel.changePerson()
        #expect(viewModel.person == amit)
    }

    @Test func badAmountBlocksSending() {
        let viewModel = RequestFormViewModel(person: amit, services: services(FakeRequests([])))
        viewModel.amountText = "0"
        #expect(viewModel.amountError != nil)
        #expect(!viewModel.canSend)
    }
}

// MARK: - Person

private actor FakeActivity: PersonRepository {
    let items: [PersonActivity]
    init(_ items: [PersonActivity]) { self.items = items }
    func search(query: String) async throws -> [Person] { [] }
    func activity(with personID: Person.ID) async throws -> [PersonActivity] { items }
}

@MainActor
struct PersonViewModelTests {
    private func makeViewModel() -> PersonViewModel {
        // Newest first, the way the backend sends it.
        let items: [PersonActivity] = [
            .transaction(history[0]),                                           // sent 500, today
            .request(request("r9", .outgoing, .pending, amit, hoursAgo: 2)),     // today
            .transaction(history[3]),                                           // sent 180, yesterday
            .transaction(history[4]),                                           // received 450, 2 days ago
        ]
        return PersonViewModel(
            person: amit,
            getActivity: GetPersonActivityUseCase(repository: FakeActivity(items)),
            services: services(FakeRequests([])),
            now: { now },
            calendar: calendar
        )
    }

    @Test func oldestFirstGroupedByDay() async {
        let viewModel = makeViewModel()
        await viewModel.load()

        let sections = viewModel.sections
        #expect(sections.count == 3)
        #expect(sections.last?.title == "Today")
        #expect(sections.last?.items.map(\.id) == ["request-r9", "transaction-t1"])
        #expect(sections[1].title == "Yesterday")
    }

    @Test func netCountsOnlyMoneyThatMoved() async {
        let viewModel = makeViewModel()
        await viewModel.load()
        // +450 received, −500 and −180 sent; the request doesn't count.
        #expect(viewModel.netPaise == 45_000 - 50_000 - 18_000)
    }
}

// MARK: - QR

@MainActor
struct QRViewModelTests {
    private func makeViewModel() -> QRViewModel {
        QRViewModel(me: MockSignInService.rafi, findPerson: FindPersonUseCase(repository: FakePeople()))
    }

    @Test func scannedCodeFindsThePerson() async {
        let viewModel = makeViewModel()
        let person = await viewModel.person(for: "kosh://pay?handle=priya")
        #expect(person == priya)
        #expect(viewModel.message == nil)
    }

    @Test func myCodeIsMyHandle() {
        #expect(makeViewModel().myCode == PayCode(handle: "rafi"))
    }

    @Test(arguments: [
        ("https://evil.example/pay", "That isn't a Kosh code."),
        ("kosh://pay?handle=rafi", "That's your own code."),
        ("kosh://pay?handle=ghost", "@ghost isn't one of your payees."),
    ])
    func explainsCodesItCantUse(text: String, start: String) async {
        let viewModel = makeViewModel()
        #expect(await viewModel.person(for: text) == nil)
        #expect(viewModel.message?.hasPrefix(start) == true)
    }

    @Test func codeMustMatchHandleNotJustName() async {
        // "amit" is in no one's handle except Amit's; "shah" matches his name only.
        let viewModel = makeViewModel()
        #expect(await viewModel.person(for: "kosh://pay?handle=shah") == nil)
    }
}

// MARK: - Assistant

@MainActor
struct AssistantViewModelTests {
    private let transfers = FakeTransfers()
    private let requests = FakeRequests([])

    private func makeViewModel(auth: FakeAuthenticator = FakeAuthenticator(.approved)) -> AssistantViewModel {
        let people = FakePeople()
        let tools = AssistantTools(
            getAccounts: GetAccountsUseCase(repository: FakeAccounts(.success([savings, current]))),
            getTransactions: GetTransactionsUseCase(repository: FakeTransactions(history)),
            findPerson: FindPersonUseCase(repository: people),
            getPersonActivity: GetPersonActivityUseCase(repository: people),
            getRequests: GetPaymentRequestsUseCase(repository: requests),
            getPayees: GetPayeesUseCase(repository: FakePayees()),
            now: { now },
            calendar: calendar
        )
        return AssistantViewModel(
            model: MockModelService(),
            tools: tools,
            sendMoney: SendMoneyUseCase(repository: transfers),
            requestMoney: RequestMoneyUseCase(repository: requests),
            authenticator: auth
        )
    }

    private func lastReply(_ viewModel: AssistantViewModel) -> AssistantReply? {
        guard case .assistant(let reply) = viewModel.messages.last?.content else { return nil }
        return reply
    }

    private func transferDraft(_ viewModel: AssistantViewModel) -> TransferDraft? {
        guard case .transferDraft(let draft, _) = lastReply(viewModel)?.cards.first else { return nil }
        return draft
    }

    @Test func sendingAddsQuestionAndAnswer() async {
        let viewModel = makeViewModel()
        viewModel.input = "  What's my balance?  "
        #expect(viewModel.canSend)

        await viewModel.send()

        #expect(viewModel.input.isEmpty)
        #expect(viewModel.messages.count == 2)
        #expect(viewModel.messages.first?.content == .user("What's my balance?"))
        #expect(lastReply(viewModel)?.cards == [.accounts([savings, current])])
        #expect(!viewModel.isThinking)
    }

    /// The payees card, then what tapping a payee sends: it asks how much
    /// instead of making a draft.
    @Test func payeesCardThenTappingOneAsksHowMuch() async {
        let viewModel = makeViewModel()
        await viewModel.ask("Show my payees")
        #expect(lastReply(viewModel)?.cards == [.payees([amit, rahul])])

        await viewModel.ask("Pay \(amit.name)")
        #expect(lastReply(viewModel)?.text == AssistantToolError.missingAmount(amit).message)
        #expect(lastReply(viewModel)?.cards.isEmpty == true)
    }

    @Test func blankInputSendsNothing() async {
        let viewModel = makeViewModel()
        viewModel.input = "   "
        await viewModel.send()
        #expect(viewModel.messages.isEmpty)
    }

    @Test func draftNeedsFaceIDBeforeMoneyMoves() async throws {
        let auth = FakeAuthenticator(.approved)
        let viewModel = makeViewModel(auth: auth)
        await viewModel.ask("Send Amit 500 for dinner")
        let draft = try #require(transferDraft(viewModel))
        #expect(viewModel.state(of: draft) == .ready)
        #expect(await transfers.sent.isEmpty)

        await viewModel.confirm(draft)

        #expect(await auth.reasons == ["Send ₹ 500.00 to Amit Shah"])
        #expect(await transfers.sent == [draft])
        guard case .sent(let transaction) = viewModel.state(of: draft) else {
            Issue.record("Expected sent, got \(viewModel.state(of: draft))")
            return
        }
        #expect(transaction.reference == "KSH-NEW001")

        // A second tap does nothing.
        await viewModel.confirm(draft)
        #expect(await transfers.sent.count == 1)
    }

    @Test func cancelledFaceIDSendsNothing() async throws {
        let viewModel = makeViewModel(auth: FakeAuthenticator(.cancelled))
        await viewModel.ask("Pay Priya 300")
        let draft = try #require(transferDraft(viewModel))

        await viewModel.confirm(draft)

        #expect(viewModel.state(of: draft) == .ready)
        #expect(await transfers.sent.isEmpty)
    }

    @Test func retryAfterNetworkFailureReusesTheDraft() async throws {
        await transfers.set(.networkDown)
        let viewModel = makeViewModel()
        await viewModel.ask("Send Amit 500")
        let draft = try #require(transferDraft(viewModel))

        await viewModel.confirm(draft)
        guard case .failed = viewModel.state(of: draft) else {
            Issue.record("Expected failed, got \(viewModel.state(of: draft))")
            return
        }

        await transfers.set(.success)
        await viewModel.confirm(draft)
        let sentIDs = await transfers.sent.map(\.id)
        #expect(sentIDs == [draft.id, draft.id])
    }

    @Test func cancelledDraftCantBeConfirmed() async throws {
        let viewModel = makeViewModel()
        await viewModel.ask("Send Amit 500")
        let draft = try #require(transferDraft(viewModel))

        viewModel.cancel(draft)
        await viewModel.confirm(draft)

        #expect(viewModel.state(of: draft) == .cancelled)
        #expect(await transfers.sent.isEmpty)
    }

    @Test func requestDraftSendsOnTap() async throws {
        let viewModel = makeViewModel()
        await viewModel.ask("Request 1,200 from Rahul for movie tickets")
        guard case .requestDraft(let draft) = lastReply(viewModel)?.cards.first else {
            Issue.record("Expected a request draft")
            return
        }
        #expect(await requests.created.isEmpty)

        await viewModel.send(draft)

        let created = await requests.created
        #expect(created.count == 1)
        #expect(created.first?.0 == rahul.id)
        #expect(created.first?.1 == Money(paise: 120_000))
        guard case .sent = viewModel.state(of: draft) else {
            Issue.record("Expected sent")
            return
        }
    }
}

// MARK: - Insights

@MainActor
struct InsightsViewModelTests {
    /// December up to `now`, the same days of November, later November, and October.
    private let month = [
        transaction("d1", .sent, 50_000, amit, hoursAgo: 2),
        transaction("d2", .sent, 80_000, priya, hoursAgo: 30),
        transaction("d3", .received, 300_000, rahul, hoursAgo: 40),
        transaction("d4", .sent, 20_000, amit, hoursAgo: 100),
        transaction("n2", .sent, 500_000, rahul, hoursAgo: 24 * 20),  // 16 Nov
        transaction("n1", .sent, 100_000, priya, hoursAgo: 24 * 33),  // 3 Nov
        transaction("o1", .sent, 10_000, amit, hoursAgo: 24 * 45),    // 22 Oct
    ]

    private func makeViewModel(_ transactions: FakeTransactions) -> InsightsViewModel {
        let people = FakePeople()
        let tools = AssistantTools(
            getAccounts: GetAccountsUseCase(repository: FakeAccounts(.success([savings]))),
            getTransactions: GetTransactionsUseCase(repository: transactions),
            findPerson: FindPersonUseCase(repository: people),
            getPersonActivity: GetPersonActivityUseCase(repository: people),
            getRequests: GetPaymentRequestsUseCase(repository: FakeRequests([])),
            getPayees: GetPayeesUseCase(repository: FakePayees()),
            now: { now },
            calendar: calendar
        )
        return InsightsViewModel(tools: tools, now: { now }, calendar: calendar)
    }

    @Test func thisMonthAgainstTheSameDaysLastMonth() async throws {
        let viewModel = makeViewModel(FakeTransactions(month))
        await viewModel.load()
        let insight = try #require(viewModel.insight)

        #expect(insight.summary.periodTitle == "December")
        #expect(insight.summary.totalSent == Money(paise: 150_000))
        #expect(insight.summary.totalReceived == Money(paise: 300_000))
        #expect(insight.summary.transactionCount == 4)
        // Only 1–6 Nov counts, not the ₹5,000 on 16 Nov.
        #expect(insight.previous.totalSent == Money(paise: 100_000))
        #expect(insight.sentChangePercent == 50)
        #expect(insight.paidPeople.map(\.person) == [priya, amit])
        #expect(insight.notes == [
            "Most went to Priya Nair: ₹800, 53% of what you sent.",
            "You sent 50% more than this time last month (₹1,000).",
            "Biggest payment: ₹800 to Priya.",
            "You received ₹1,500 more than you sent.",
        ])
    }

    @Test func lastMonthAgainstTheWholeMonthBefore() async throws {
        let viewModel = makeViewModel(FakeTransactions(month))
        viewModel.month = .previous
        await viewModel.load()
        let insight = try #require(viewModel.insight)

        #expect(insight.summary.periodTitle == "November")
        #expect(insight.comparisonTitle == "October")
        #expect(insight.summary.totalSent == Money(paise: 600_000))
        #expect(insight.previous.totalSent == Money(paise: 10_000))
        #expect(insight.biggestPayment?.id == "n2")
    }

    @Test func quietMonthHasNoNotes() async throws {
        let viewModel = makeViewModel(FakeTransactions([]))
        await viewModel.load()
        let insight = try #require(viewModel.insight)
        #expect(insight.summary.transactionCount == 0)
        #expect(insight.sentChangePercent == nil)
        #expect(insight.notes.isEmpty)
    }

    @Test func failureShowsMessageAndKeepsLastGoodData() async {
        let transactions = FakeTransactions(month)
        let viewModel = makeViewModel(transactions)
        await viewModel.load()

        await transactions.setFailing(true)
        await viewModel.load()

        #expect(viewModel.errorMessage != nil)
        #expect(viewModel.insight?.summary.transactionCount == 4)
    }
}
