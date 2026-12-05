import Domain

/// `GET /people` item, and the `counterparty` inside transactions and requests.
struct PersonDTO: Decodable {
    let id: String
    let name: String
    let handle: String
}

extension PersonDTO {
    func toDomain() -> Person {
        Person(id: id, name: name, handle: handle)
    }
}
