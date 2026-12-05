import Domain

/// `GET /people/{id}/activity` item: exactly one of the two is set,
/// as told by `type` (`"transaction"` or `"request"`).
struct PersonActivityDTO: Decodable {
    let type: String
    let transaction: TransactionDTO?
    let request: PaymentRequestDTO?
}

extension PersonActivityDTO {
    func toDomain() throws -> PersonActivity {
        switch type {
        case "transaction":
            guard let transaction else { throw MappingError(field: "transaction", value: "missing") }
            return .transaction(try transaction.toDomain())
        case "request":
            guard let request else { throw MappingError(field: "request", value: "missing") }
            return .request(try request.toDomain())
        default:
            throw MappingError(field: "type", value: type)
        }
    }
}
