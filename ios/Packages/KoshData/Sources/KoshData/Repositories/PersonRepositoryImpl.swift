import Foundation
import Domain

public struct PersonRepositoryImpl: PersonRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func search(query: String) async throws -> [Person] {
        try await client.send(.people(query: query), as: [PersonDTO].self).map { $0.toDomain() }
    }

    public func activity(with personID: Person.ID) async throws -> [PersonActivity] {
        try await client.send(.personActivity(personID), as: [PersonActivityDTO].self).map { try $0.toDomain() }
    }
}
