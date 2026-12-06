import Foundation
import Domain

extension AssistantTools {
    /// `searchTransactions`: history filtered by person, direction and time.
    /// Reads pages newest first and stops once it's past `interval`.
    public func transactions(
        with person: Person? = nil,
        direction: Transaction.Direction? = nil,
        in interval: DateInterval? = nil
    ) async throws(AssistantToolError) -> [Transaction] {
        var cursor: String?
        var matches: [Transaction] = []
        for _ in 0..<Self.maxPages {
            let page: TransactionPage
            do { page = try await getTransactions.execute(cursor: cursor) } catch { throw .unavailable }
            for transaction in page.transactions {
                if let person, transaction.counterparty.id != person.id { continue }
                if let direction, transaction.direction != direction { continue }
                if let interval, !interval.contains(transaction.date) { continue }
                matches.append(transaction)
            }
            let reachedStart = interval.map { start in page.transactions.last.map { $0.date < start.start } ?? true } ?? false
            guard let next = page.nextCursor, !reachedStart else { break }
            cursor = next
        }
        return matches
    }
}
