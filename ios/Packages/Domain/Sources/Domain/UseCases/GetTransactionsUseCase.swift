public struct GetTransactionsUseCase: Sendable {
    private let repository: any TransactionRepository

    public init(repository: any TransactionRepository) {
        self.repository = repository
    }

    public func execute(cursor: String? = nil) async throws -> TransactionPage {
        try await repository.transactions(cursor: cursor)
    }
}
