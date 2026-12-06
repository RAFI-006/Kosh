import Foundation
import Observation
import Domain

/// Loads what Home shows: accounts, the newest transactions and
/// people you paid recently. Keeps the last good data if a refresh fails.
@MainActor
@Observable
final class HomeViewModel {
    /// How many transactions the "Recent" section shows.
    static let recentCount = 5
    /// How many people the "Pay again" row shows.
    static let payAgainCount = 4

    private(set) var accounts: [Account] = []
    private(set) var recentTransactions: [Transaction] = []
    private(set) var payAgain: [Person] = []
    /// True until the first load finishes, so the screen can show placeholders.
    private(set) var isFirstLoad = true
    private(set) var errorMessage: String?

    private let getAccounts: GetAccountsUseCase
    private let getTransactions: GetTransactionsUseCase
    private let now: () -> Date
    private let calendar: Calendar

    init(
        getAccounts: GetAccountsUseCase,
        getTransactions: GetTransactionsUseCase,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.getAccounts = getAccounts
        self.getTransactions = getTransactions
        self.now = now
        self.calendar = calendar
    }

    var greeting: String {
        switch calendar.component(.hour, from: now()) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }

    /// Fetches accounts and the first page of history at the same time.
    func load() async {
        // Copied out first: the `async let` child tasks run off the main
        // actor, so they can't read `self`'s properties directly.
        let getAccounts = getAccounts
        let getTransactions = getTransactions
        do {
            // `async let` starts both requests now; `try await` waits for both,
            // like `Future.wait([...])` in Dart.
            async let accountsResult = getAccounts.execute()
            async let pageResult = getTransactions.execute()
            let (accounts, page) = try await (accountsResult, pageResult)

            self.accounts = accounts
            recentTransactions = Array(page.transactions.prefix(Self.recentCount))
            payAgain = Self.recentPeople(in: page.transactions, limit: Self.payAgainCount)
            errorMessage = nil
        } catch {
            // The screen went away mid-load (`CancellationError`, or
            // `URLError.cancelled` from the network): leave the state as it was.
            guard !Task.isCancelled else { return }
            errorMessage = "We couldn't load your accounts. Check your connection and try again."
        }
        isFirstLoad = false
    }

    func subtitle(for transaction: Transaction) -> String {
        "\(transaction.summary) · \(KoshDateText.dayAndTime(transaction.date, now: now(), calendar: calendar))"
    }

    /// Distinct people, most recent first.
    static func recentPeople(in transactions: [Transaction], limit: Int) -> [Person] {
        var seen = Set<Person.ID>()
        var people: [Person] = []
        for transaction in transactions where seen.insert(transaction.counterparty.id).inserted {
            people.append(transaction.counterparty)
            if people.count == limit { break }
        }
        return people
    }
}
