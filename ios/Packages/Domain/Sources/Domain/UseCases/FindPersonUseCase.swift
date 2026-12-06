import Foundation

public struct FindPersonUseCase: Sendable {
    private let repository: any PersonRepository

    public init(repository: any PersonRepository) {
        self.repository = repository
    }

    /// Trims the query and drops a leading `@`. A blank query returns no one
    /// without calling the network.
    public func execute(query: String) async throws -> [Person] {
        var cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("@") { cleaned.removeFirst() }
        guard !cleaned.isEmpty else { return [] }
        return try await repository.search(query: cleaned)
    }
}
