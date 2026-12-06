import Domain

extension Transaction {
    /// Positive for money in, negative for money out: what `TransactionRow` expects.
    var signedPaise: Int64 {
        direction == .received ? amount.paise : -amount.paise
    }

    /// The note, or what happened if there isn't one.
    var summary: String {
        if let note, !note.isEmpty { return note }
        return direction == .received ? "Received" : "Sent"
    }
}

extension [Transaction] {
    /// Distinct people, most recent first. For "Pay again" and the Pay screen.
    func recentPeople(limit: Int) -> [Person] {
        var seen = Set<Person.ID>()
        var people: [Person] = []
        for transaction in self where seen.insert(transaction.counterparty.id).inserted {
            people.append(transaction.counterparty)
            if people.count == limit { break }
        }
        return people
    }
}
