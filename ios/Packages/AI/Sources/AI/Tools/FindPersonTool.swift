import Domain

extension AssistantTools {
    /// `findPerson`: turns "Amit" or "@amit" into exactly one person, or says why not.
    public func person(named rawName: String) async throws(AssistantToolError) -> Person {
        let name = rawName.trimmingCharacters(in: .whitespaces)
        let found: [Person]
        do { found = try await findPerson.execute(query: name) } catch { throw .unavailable }

        let query = name.lowercased().trimmingPrefix("@")
        if found.count == 1 { return found[0] }
        // Several matches: an exact handle or first name wins.
        let exact = found.filter { $0.handle == String(query) || $0.firstName.lowercased() == query || $0.name.lowercased() == query }
        if exact.count == 1 { return exact[0] }
        if found.isEmpty { throw .personNotFound(name) }
        throw .ambiguousPerson(name, found)
    }
}
