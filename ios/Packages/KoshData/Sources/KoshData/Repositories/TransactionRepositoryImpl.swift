import Foundation
import Domain

public struct TransactionRepositoryImpl: TransactionRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func transactions(cursor: String?) async throws -> TransactionPage {
        try await client.send(.transactions(cursor: cursor), as: TransactionPageDTO.self).toDomain()
    }
}
