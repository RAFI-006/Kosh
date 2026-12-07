import Foundation
import Domain

public struct PayeeRepositoryImpl: PayeeRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func payees() async throws -> [Person] {
        try await client.send(.payees, as: [PersonDTO].self).map { $0.toDomain() }
    }

    /// Refusals (4xx), like "already a payee", become `TransferError.rejected`.
    public func add(_ payee: NewPayee) async throws -> Person {
        try await mappingRefusals {
            try await client.send(.addPayee(NewPayeeBodyDTO(payee)), as: PersonDTO.self).toDomain()
        }
    }
}
