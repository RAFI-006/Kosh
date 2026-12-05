import Foundation

/// A request for money, either one you sent or one someone sent you.
public struct PaymentRequest: Identifiable, Hashable, Sendable {
    public enum Direction: Hashable, Sendable {
        /// Someone is asking you to pay.
        case incoming
        /// You asked someone to pay you.
        case outgoing
    }

    public enum Status: Hashable, Sendable {
        case pending
        case paid
        case declined
    }

    public let id: String
    public let direction: Direction
    public let counterparty: Person
    public let amount: Money
    public let note: String?
    public let status: Status
    public let date: Date

    public init(
        id: String,
        direction: Direction,
        counterparty: Person,
        amount: Money,
        note: String?,
        status: Status,
        date: Date
    ) {
        self.id = id
        self.direction = direction
        self.counterparty = counterparty
        self.amount = amount
        self.note = note
        self.status = status
        self.date = date
    }
}
