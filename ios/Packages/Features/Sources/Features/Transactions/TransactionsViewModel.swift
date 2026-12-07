import Foundation
import Observation
import Domain

/// Full history: loads pages as you scroll, filters by direction,
/// searches by name, handle or note, and groups by day.
///
/// Filter and search apply to the pages loaded so far; the list keeps
/// loading pages while its end is on screen, so results fill in.
@MainActor
@Observable
final class TransactionsViewModel {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case moneyIn = "In"
        case moneyOut = "Out"

        var id: Self { self }
    }

    struct DaySection: Identifiable, Equatable {
        /// Start of the day.
        let id: Date
        let title: String
        let transactions: [Transaction]
    }

    var filter: Filter = .all
    var searchText = ""

    private(set) var transactions: [Transaction] = []
    private(set) var isFirstLoad = true
    private(set) var isLoadingMore = false
    private(set) var errorMessage: String?
    private var nextCursor: String?
    /// Bumped on every refresh, so a page that arrives after a refresh is dropped.
    private var generation = 0

    private let getTransactions: GetTransactionsUseCase
    private let now: () -> Date
    private let calendar: Calendar

    init(
        getTransactions: GetTransactionsUseCase,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.getTransactions = getTransactions
        self.now = now
        self.calendar = calendar
    }

    var hasMore: Bool { nextCursor != nil }

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Filtered, searched and grouped by day, newest first.
    var sections: [DaySection] {
        let query = searchText.trimmingCharacters(in: .whitespaces).lowercased()
        let visible = transactions.filter { transaction in
            switch filter {
            case .all: break
            case .moneyIn: guard transaction.direction == .received else { return false }
            case .moneyOut: guard transaction.direction == .sent else { return false }
            }
            guard !query.isEmpty else { return true }
            return transaction.counterparty.name.lowercased().contains(query)
                || (transaction.counterparty.handle?.lowercased().contains(query.trimmingPrefix("@")) ?? false)
                || (transaction.note?.lowercased().contains(query) ?? false)
        }

        // History arrives newest first, so days come out in order.
        var sections: [DaySection] = []
        let today = now()
        for transaction in visible {
            let day = calendar.startOfDay(for: transaction.date)
            if let last = sections.last, last.id == day {
                sections[sections.count - 1] = DaySection(
                    id: day, title: last.title, transactions: last.transactions + [transaction]
                )
            } else {
                sections.append(DaySection(
                    id: day,
                    title: KoshDateText.day(day, now: today, calendar: calendar),
                    transactions: [transaction]
                ))
            }
        }
        return sections
    }

    func subtitle(for transaction: Transaction) -> String {
        "\(transaction.summary) · \(KoshDateText.time(transaction.date, calendar: calendar))"
    }

    /// First page. Also what pull-to-refresh calls: starts over from the newest.
    func refresh() async {
        generation += 1
        let current = generation
        do {
            let page = try await getTransactions.execute(cursor: nil)
            guard current == generation else { return }
            transactions = page.transactions
            nextCursor = page.nextCursor
            errorMessage = nil
        } catch {
            // Leaving the screen cancels the load; that isn't an error to show.
            guard current == generation, !Task.isCancelled else { return }
            errorMessage = "We couldn't load your transactions. Check your connection and try again."
        }
        isFirstLoad = false
        isLoadingMore = false
    }

    /// Next page, if there is one and none is already loading.
    func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore, !isFirstLoad else { return }
        isLoadingMore = true
        let current = generation
        do {
            let page = try await getTransactions.execute(cursor: cursor)
            guard current == generation else { return }
            // A payment made meanwhile can shift pages; skip anything already shown.
            let known = Set(transactions.map(\.id))
            transactions += page.transactions.filter { !known.contains($0.id) }
            nextCursor = page.nextCursor
            errorMessage = nil
        } catch {
            // Scrolled away mid-load: say nothing, the next appearance retries.
            if current == generation, !Task.isCancelled {
                errorMessage = "We couldn't load older transactions. Try again."
            }
        }
        if current == generation { isLoadingMore = false }
    }
}
