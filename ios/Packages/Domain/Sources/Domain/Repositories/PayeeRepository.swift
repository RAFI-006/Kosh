/// Your payees: the only people you can pay.
public protocol PayeeRepository: Sendable {
    func payees() async throws -> [Person]
    /// Throws `TransferError.rejected` if the bank refuses, e.g. already added.
    func add(_ payee: NewPayee) async throws -> Person
}
