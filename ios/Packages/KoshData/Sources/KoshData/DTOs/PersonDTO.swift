import Domain

/// `GET /payees` and `GET /people` item, and the `counterparty` inside
/// transactions and requests.
struct PersonDTO: Codable, Equatable {
    let id: String
    let name: String
    /// Only for people on Kosh.
    let handle: String?
    let accountLastFour: String?
    let ifsc: String?

    init(id: String, name: String, handle: String?, accountLastFour: String? = nil, ifsc: String? = nil) {
        self.id = id
        self.name = name
        self.handle = handle
        self.accountLastFour = accountLastFour
        self.ifsc = ifsc
    }
}

extension PersonDTO {
    func toDomain() -> Person {
        let account = accountLastFour.flatMap { lastFour in
            ifsc.map { PayeeAccount(lastFour: lastFour, ifsc: $0) }
        }
        return Person(id: id, name: name, handle: handle, account: account)
    }
}

/// `POST /payees` body. The only time the full account number is sent.
struct NewPayeeBodyDTO: Codable, Equatable {
    let name: String
    let accountNumber: String
    let ifsc: String

    init(_ payee: NewPayee) {
        name = payee.name
        accountNumber = payee.accountNumber
        ifsc = payee.ifsc
    }
}
