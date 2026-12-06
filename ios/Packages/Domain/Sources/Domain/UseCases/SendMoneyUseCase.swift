/// The only way money leaves the app. Call it after the user has confirmed
/// with Face ID; the draft was already checked when it was built.
public struct SendMoneyUseCase: Sendable {
    private let repository: any TransferRepository

    public init(repository: any TransferRepository) {
        self.repository = repository
    }

    public func execute(_ draft: TransferDraft) async throws -> Transaction {
        try await repository.send(draft)
    }
}
