import Foundation
import Domain

public struct AccountRepositoryImpl: AccountRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func accounts() async throws -> [Account] {
        try await client.send(.accounts, as: [AccountDTO].self).map { try $0.toDomain() }
    }
}
