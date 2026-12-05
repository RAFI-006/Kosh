import Foundation

/// A checked, ready-to-confirm payment. Built by the Pay screen or the
/// assistant's `prepareTransfer` tool; only `SendMoneyUseCase` sends it.
public struct TransferDraft: Identifiable, Hashable, Sendable {
    /// Also the `Idempotency-Key`, so retrying the same draft never pays twice.
    public let id: UUID
    public let fromAccountID: Account.ID
    public let payee: Person
    public let amount: Money
    public let note: String?

    /// Throws `DomainError.amountNotPositive` for zero or negative amounts.
    /// Balance and limits are checked by the backend, which owns the money.
    public init(
        id: UUID = UUID(),
        fromAccountID: Account.ID,
        payee: Person,
        amount: Money,
        note: String?
    ) throws(DomainError) {
        guard amount > .zero else { throw .amountNotPositive }
        self.id = id
        self.fromAccountID = fromAccountID
        self.payee = payee
        self.amount = amount
        self.note = note.cleanedNote
    }
}

extension Optional<String> {
    /// Trims whitespace and turns an empty note into `nil`.
    var cleanedNote: String? {
        guard let trimmed = self?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else { return nil }
        return trimmed
    }
}
