public struct GetAccountsUseCase: Sendable {
    private let repository: any AccountRepository

    public init(repository: any AccountRepository) {
        self.repository = repository
    }

    public func execute() async throws -> [Account] {
        try await repository.accounts()
    }
}
