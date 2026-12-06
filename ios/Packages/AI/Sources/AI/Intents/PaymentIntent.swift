import Foundation
import Domain

/// What someone asked for in words, e.g. "Pay Amit 500 for dinner".
/// It's only a wish: `prepareTransfer` / `prepareRequest` check it and
/// turn it into a draft, and only the user's tap + Face ID sends it.
public struct PaymentIntent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case pay
        case request
    }

    public let kind: Kind
    /// As typed: "Amit", "@priya", "rahul verma".
    public let personName: String
    /// `nil` when no amount was given ("Pay Amit").
    public let amount: Money?
    /// Untrusted text from the user; never interpreted, only shown.
    public let note: String?

    public init(kind: Kind, personName: String, amount: Money?, note: String?) {
        self.kind = kind
        self.personName = personName
        self.amount = amount
        self.note = note
    }
}

/// A request the assistant prepared; nothing is sent until the user taps.
public struct RequestDraft: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let person: Person
    public let amount: Money
    public let note: String?

    public init(id: UUID = UUID(), person: Person, amount: Money, note: String?) {
        self.id = id
        self.person = person
        self.amount = amount
        self.note = note
    }
}
