public struct GetPersonActivityUseCase: Sendable {
    private let repository: any PersonRepository

    public init(repository: any PersonRepository) {
        self.repository = repository
    }

    /// Oldest first, like a chat.
    public func execute(personID: Person.ID) async throws -> [PersonActivity] {
        try await repository.activity(with: personID).sorted { $0.date < $1.date }
    }
}
