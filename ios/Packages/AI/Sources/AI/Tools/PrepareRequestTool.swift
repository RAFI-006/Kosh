import Domain

extension AssistantTools {
    /// `prepareRequest`: checks a request intent and returns a draft.
    /// Nothing is sent until the user taps.
    public func prepareRequest(_ intent: PaymentIntent) async throws(AssistantToolError) -> RequestDraft {
        let person = try await person(named: intent.personName)
        guard let amount = intent.amount else { throw .missingAmount(person) }
        guard amount > .zero else { throw .invalidAmount }
        return RequestDraft(person: person, amount: amount, note: Self.clean(intent.note))
    }
}
