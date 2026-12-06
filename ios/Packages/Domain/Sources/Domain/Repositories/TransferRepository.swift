public protocol TransferRepository: Sendable {
    /// Sends the money and returns the completed transaction for the receipt.
    func send(_ draft: TransferDraft) async throws -> Transaction
}
