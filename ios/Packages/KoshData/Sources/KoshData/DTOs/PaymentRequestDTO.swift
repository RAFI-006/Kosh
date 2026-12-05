import Foundation
import Domain

/// A payment request from `/requests` endpoints.
struct PaymentRequestDTO: Decodable {
    let id: String
    /// `"incoming"` or `"outgoing"`.
    let direction: String
    let counterparty: PersonDTO
    let amountPaise: Int64
    let note: String?
    /// `"pending"`, `"paid"` or `"declined"`.
    let status: String
    let createdAt: Date
}

extension PaymentRequestDTO {
    func toDomain() throws -> PaymentRequest {
        PaymentRequest(
            id: id,
            direction: try mapDirection(),
            counterparty: counterparty.toDomain(),
            amount: Money(paise: amountPaise),
            note: note,
            status: try mapStatus(),
            date: createdAt
        )
    }

    private func mapDirection() throws -> PaymentRequest.Direction {
        switch direction {
        case "incoming": .incoming
        case "outgoing": .outgoing
        default: throw MappingError(field: "direction", value: direction)
        }
    }

    private func mapStatus() throws -> PaymentRequest.Status {
        switch status {
        case "pending": .pending
        case "paid": .paid
        case "declined": .declined
        default: throw MappingError(field: "status", value: status)
        }
    }
}
