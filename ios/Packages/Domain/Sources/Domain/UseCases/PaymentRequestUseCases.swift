/// Every request you sent or received, newest first.
public struct GetPaymentRequestsUseCase: Sendable {
    private let repository: any PaymentRequestRepository

    public init(repository: any PaymentRequestRepository) {
        self.repository = repository
    }

    public func execute() async throws -> [PaymentRequest] {
        try await repository.requests().sorted { $0.date > $1.date }
    }
}

/// Pays a request someone sent you. Money moves, so call it only after
/// the user has reviewed it and confirmed with Face ID.
/// Refusals throw `TransferError`, like `SendMoneyUseCase`.
public struct PayRequestUseCase: Sendable {
    private let repository: any PaymentRequestRepository

    public init(repository: any PaymentRequestRepository) {
        self.repository = repository
    }

    public func execute(_ request: PaymentRequest) async throws -> Transaction {
        guard request.direction == .incoming, request.status == .pending else {
            throw TransferError.rejected(message: "This request can't be paid.")
        }
        return try await repository.pay(request.id)
    }
}

/// Says no to a request someone sent you. No money moves.
public struct DeclineRequestUseCase: Sendable {
    private let repository: any PaymentRequestRepository

    public init(repository: any PaymentRequestRepository) {
        self.repository = repository
    }

    public func execute(_ request: PaymentRequest) async throws -> PaymentRequest {
        guard request.direction == .incoming, request.status == .pending else {
            throw TransferError.rejected(message: "This request can't be declined.")
        }
        return try await repository.decline(request.id)
    }
}
