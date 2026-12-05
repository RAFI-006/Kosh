import Foundation

/// One item in the chat-style history with a person.
public enum PersonActivity: Identifiable, Hashable, Sendable {
    case transaction(Transaction)
    case request(PaymentRequest)

    public var id: String {
        switch self {
        case .transaction(let transaction): "transaction-\(transaction.id)"
        case .request(let request): "request-\(request.id)"
        }
    }

    public var date: Date {
        switch self {
        case .transaction(let transaction): transaction.date
        case .request(let request): request.date
        }
    }
}
