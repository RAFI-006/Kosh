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
