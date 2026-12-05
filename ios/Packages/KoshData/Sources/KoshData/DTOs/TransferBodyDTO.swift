import Domain

/// `POST /transfers` body. The draft's `id` goes in the `Idempotency-Key`
/// header, not here.
struct TransferBodyDTO: Encodable, Equatable {
    let fromAccountId: String
    let payeeId: String
    let amountPaise: Int64
    let note: String?

    init(_ draft: TransferDraft) {
        fromAccountId = draft.fromAccountID
        payeeId = draft.payee.id
        amountPaise = draft.amount.paise
        note = draft.note
    }
}

/// `POST /requests` body.
struct PaymentRequestBodyDTO: Encodable, Equatable {
    let personId: String
    let amountPaise: Int64
    let note: String?
}
