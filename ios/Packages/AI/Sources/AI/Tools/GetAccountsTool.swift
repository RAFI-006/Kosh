import Domain

extension AssistantTools {
    /// `getAccounts`: your accounts and balances. Read only.
    public func accounts() async throws(AssistantToolError) -> [Account] {
        do { return try await getAccounts.execute() } catch { throw .unavailable }
    }
}

