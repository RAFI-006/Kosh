import Foundation
import Testing
import Domain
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
        let people = HomeViewModel.recentPeople(in: history, limit: 2)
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
