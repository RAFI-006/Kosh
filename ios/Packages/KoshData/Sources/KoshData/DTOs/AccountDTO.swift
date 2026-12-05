import Domain

/// `GET /accounts` item.
struct AccountDTO: Decodable {
    let id: String
    let name: String
    /// `"savings"` or `"current"`.
    let kind: String
    let lastFour: String
    let balancePaise: Int64
}

extension AccountDTO {
    func toDomain() throws -> Account {
        Account(
            id: id,
            name: name,
            kind: try mapKind(),
            lastFour: lastFour,
            balance: Money(paise: balancePaise)
        )
    }

    private func mapKind() throws -> Account.Kind {
        switch kind {
        case "savings": .savings
        case "current": .current
        default: throw MappingError(field: "kind", value: kind)
        }
    }
}
