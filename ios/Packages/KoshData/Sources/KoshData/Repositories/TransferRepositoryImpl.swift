import Foundation
import Domain

public struct TransferRepositoryImpl: TransferRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    /// The draft's `id` is the `Idempotency-Key`: sending the same draft
    /// twice (say, a retry after a timeout) pays once.
    ///
    /// A 4xx answer becomes a `TransferError`: the payment was refused and
    /// nothing moved. Other errors are passed on unchanged, because then the
    /// outcome is unknown and the caller should retry the same draft.
    public func send(_ draft: TransferDraft) async throws -> Transaction {
        let endpoint = try Endpoint.transfer(TransferBodyDTO(draft), idempotencyKey: draft.id)
        do {
            return try await client.send(endpoint, as: TransactionDTO.self).toDomain()
        } catch APIError.server(let status, let code, let message) where (400..<500).contains(status) {
            throw code == "insufficient_funds" ? TransferError.insufficientFunds : TransferError.rejected(message: message)
        }
    }
}
