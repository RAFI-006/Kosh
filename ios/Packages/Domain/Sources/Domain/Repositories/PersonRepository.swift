public protocol PersonRepository: Sendable {
    /// Matches name, phone or handle.
    func search(query: String) async throws -> [Person]
    func activity(with personID: Person.ID) async throws -> [PersonActivity]
}
