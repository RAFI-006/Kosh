import Domain

/// Runs `body` and turns a 4xx answer into a `TransferError`: the backend
/// refused, and nothing moved. Other errors pass through unchanged, because
/// then the outcome is unknown.
func mappingRefusals<T>(_ body: () async throws -> T) async throws -> T {
    do {
        return try await body()
    } catch APIError.server(let status, let code, let message) where (400..<500).contains(status) {
        throw code == "insufficient_funds" ? TransferError.insufficientFunds : TransferError.rejected(message: message)
    }
}
