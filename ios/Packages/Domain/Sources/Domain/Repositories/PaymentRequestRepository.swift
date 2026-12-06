public protocol PaymentRequestRepository: Sendable {
    func requests() async throws -> [PaymentRequest]
    func create(from personID: Person.ID, amount: Money, note: String?) async throws -> PaymentRequest
    /// Pays an incoming request and returns the resulting transaction.
    func pay(_ requestID: PaymentRequest.ID) async throws -> Transaction
    func decline(_ requestID: PaymentRequest.ID) async throws -> PaymentRequest
}
