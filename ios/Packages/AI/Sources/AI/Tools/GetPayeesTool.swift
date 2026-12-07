import Domain

extension AssistantTools {
    /// `getPayees`: the people you can pay, A to Z, with masked account
    /// numbers. Read only.
    public func payees() async throws(AssistantToolError) -> [Person] {
        do { return try await getPayees.execute() } catch { throw .unavailable }
    }
}
