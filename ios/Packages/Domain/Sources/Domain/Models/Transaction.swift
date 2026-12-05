import Foundation

/// A completed movement of money into or out of one of your accounts.
public struct Transaction: Identifiable, Hashable, Sendable {
    public enum Direction: Hashable, Sendable {
        case sent
        case received
    }

    public let id: String
    /// Shown on the receipt, e.g. `"KSH-8F3A21"`.
    public let reference: String
    public let accountID: Account.ID
    public let direction: Direction
    /// Always positive; `direction` says which way it moved.
    public let amount: Money
    public let counterparty: Person
    public let note: String?
    public let date: Date

    public init(
        id: String,
        reference: String,
        accountID: Account.ID,
        direction: Direction,
        amount: Money,
        counterparty: Person,
        note: String?,
        date: Date
    ) {
        self.id = id
        self.reference = reference
        self.accountID = accountID
        self.direction = direction
        self.amount = amount
        self.counterparty = counterparty
        self.note = note
        self.date = date
    }
}

/// One page of history. `nextCursor` is `nil` on the last page.
public struct TransactionPage: Sendable {
    public let transactions: [Transaction]
    public let nextCursor: String?

    public init(transactions: [Transaction], nextCursor: String?) {
        self.transactions = transactions
        self.nextCursor = nextCursor
    }
}
