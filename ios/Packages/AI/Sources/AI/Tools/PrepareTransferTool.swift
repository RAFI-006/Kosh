import Foundation
import Domain

extension AssistantTools {
    /// `prepareTransfer`: checks a pay intent and returns a draft plus the
    /// account it would come from. Draft only: sending needs the user's
    /// tap and Face ID.
    public func prepareTransfer(_ intent: PaymentIntent) async throws(AssistantToolError) -> (TransferDraft, Account) {
        let payee = try await person(named: intent.personName)
        guard let amount = intent.amount else { throw .missingAmount(payee) }
        guard amount > .zero else { throw .invalidAmount }

        // First account that can cover it, Savings before Current.
        let accounts = try await accounts()
        guard let from = accounts.first(where: { $0.balance >= amount }) else {
            throw .notEnoughBalance(amount)
        }
        do {
            let draft = try TransferDraft(fromAccountID: from.id, payee: payee, amount: amount, note: Self.clean(intent.note))
            return (draft, from)
        } catch {
            throw .invalidAmount
        }
    }

    /// Notes are untrusted: one line, no more than 50 characters.
    static func clean(_ note: String?) -> String? {
        guard let note else { return nil }
        let oneLine = note.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !oneLine.isEmpty else { return nil }
        return String(oneLine.prefix(noteLimit))
    }
}
