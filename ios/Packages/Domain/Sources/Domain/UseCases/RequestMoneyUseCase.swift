public struct RequestMoneyUseCase: Sendable {
    private let repository: any PaymentRequestRepository

    public init(repository: any PaymentRequestRepository) {
        self.repository = repository
    }

    public func execute(from person: Person, amount: Money, note: String?) async throws -> PaymentRequest {
        guard amount > .zero else { throw DomainError.amountNotPositive }
        return try await repository.create(from: person.id, amount: amount, note: note.cleanedNote)
    }
}
