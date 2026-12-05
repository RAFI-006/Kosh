import Foundation
import Domain

/// `GET /transactions` item, and the `POST /transfers` response.
struct TransactionDTO: Decodable {
    let id: String
    let reference: String
    let accountId: String
    /// `"sent"` or `"received"`.
    let direction: String
    let amountPaise: Int64
    let counterparty: PersonDTO
    let note: String?
    /// ISO 8601; the decoder uses `.iso8601`.
    let createdAt: Date
}

/// `GET /transactions?cursor=` response.
struct TransactionPageDTO: Decodable {
    let items: [TransactionDTO]
    let nextCursor: String?
}

extension TransactionDTO {
    func toDomain() throws -> Transaction {
        Transaction(
            id: id,
            reference: reference,
            accountID: accountId,
            direction: try mapDirection(),
            amount: Money(paise: amountPaise),
            counterparty: counterparty.toDomain(),
            note: note,
            date: createdAt
        )
    }

    private func mapDirection() throws -> Transaction.Direction {
        switch direction {
        case "sent": .sent
        case "received": .received
        default: throw MappingError(field: "direction", value: direction)
        }
    }
}

extension TransactionPageDTO {
    func toDomain() throws -> TransactionPage {
        TransactionPage(transactions: try items.map { try $0.toDomain() }, nextCursor: nextCursor)
    }
}
