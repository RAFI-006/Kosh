import Foundation
import Domain

public struct PaymentRequestRepositoryImpl: PaymentRequestRepository {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func requests() async throws -> [PaymentRequest] {
        try await client.send(.requests, as: [PaymentRequestDTO].self).map { try $0.toDomain() }
    }

    // Refusals (4xx) become `TransferError`, so screens can say what went wrong.

    public func create(from personID: Person.ID, amount: Money, note: String?) async throws -> PaymentRequest {
        let body = PaymentRequestBodyDTO(personId: personID, amountPaise: amount.paise, note: note)
        return try await mappingRefusals {
            try await client.send(.createRequest(body), as: PaymentRequestDTO.self).toDomain()
        }
    }

    public func pay(_ requestID: PaymentRequest.ID) async throws -> Transaction {
        try await mappingRefusals {
            try await client.send(.payRequest(requestID), as: TransactionDTO.self).toDomain()
        }
    }

    public func decline(_ requestID: PaymentRequest.ID) async throws -> PaymentRequest {
        try await mappingRefusals {
            try await client.send(.declineRequest(requestID), as: PaymentRequestDTO.self).toDomain()
        }
    }
}
