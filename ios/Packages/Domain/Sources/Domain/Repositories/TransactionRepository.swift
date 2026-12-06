public protocol TransactionRepository: Sendable {
    /// Pass `nil` for the newest page, then each page's `nextCursor`.
    func transactions(cursor: String?) async throws -> TransactionPage
}
