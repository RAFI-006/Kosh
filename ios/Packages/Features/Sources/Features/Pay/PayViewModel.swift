import Foundation
import Observation
import Core
import Domain
import DesignSystem

/// The whole Pay flow: find person → amount → review → confirm → receipt.
///
/// One view model for every step, so going back keeps what was typed and
/// a retry after a network failure reuses the same draft (and so the same
/// idempotency key: it can't pay twice).
@MainActor
@Observable
final class PayViewModel {
    enum Step: Hashable {
        case amount
        case review
    }

    enum SendState: Equatable {
        case idle
        case confirming
        case sending
    }

    static let recentCount = 5
    static let noteLimit = 50

    /// Screens pushed on top of "find person". The receipt is a full-screen cover, not a step.
    var path: [Step] = []

    // MARK: Find person

    var query = ""
    private(set) var results: [Person] = []
    private(set) var recentPeople: [Person] = []
    /// The query `results` belong to; `nil` before any search finishes.
    private(set) var searchedQuery: String?
    private(set) var searchError: String?

    // MARK: Amount

    private(set) var payee: Person?
    private(set) var accounts: [Account] = []
    var fromAccountID: Account.ID?
    var amountText = ""
    var note = "" {
        didSet { if note.count > Self.noteLimit { note = String(note.prefix(Self.noteLimit)) } }
    }

    // MARK: Review and send

    private(set) var draft: TransferDraft?
    private(set) var sendState: SendState = .idle
    private(set) var sendError: String?
    /// Set when the money has gone; the view shows the receipt for it.
    var receipt: Transaction?

    private let findPerson: FindPersonUseCase
    private let getAccounts: GetAccountsUseCase
    private let getTransactions: GetTransactionsUseCase
    private let sendMoney: SendMoneyUseCase
    private let authenticator: any UserAuthenticator

    init(
        findPerson: FindPersonUseCase,
        getAccounts: GetAccountsUseCase,
        getTransactions: GetTransactionsUseCase,
        sendMoney: SendMoneyUseCase,
        authenticator: any UserAuthenticator
    ) {
        self.findPerson = findPerson
        self.getAccounts = getAccounts
        self.getTransactions = getTransactions
        self.sendMoney = sendMoney
        self.authenticator = authenticator
    }

    // MARK: - Find person

    /// Accounts (for balances) and recent people. Runs each time the flow
    /// starts, so balances are fresh. Failures here only hide "Recent";
    /// the amount step says if accounts are missing.
    func load() async {
        let getAccounts = getAccounts
        let getTransactions = getTransactions
        async let accountsResult = try? await getAccounts.execute()
        async let pageResult = try? await getTransactions.execute()
        let (accounts, page) = await (accountsResult, pageResult)

        if let accounts {
            self.accounts = accounts
            if fromAccountID == nil || !accounts.contains(where: { $0.id == fromAccountID }) {
                fromAccountID = accounts.first?.id
            }
        }
        if let page {
            recentPeople = page.transactions.recentPeople(limit: Self.recentCount)
        }
    }

    var isQueryEmpty: Bool {
        query.trimmingCharacters(in: .whitespaces).trimmingPrefix("@").isEmpty
    }

    /// Searches for `query`. The view calls it after a short pause in typing.
    func search() async {
        let query = query
        guard !isQueryEmpty else {
            results = []
            searchedQuery = nil
            searchError = nil
            return
        }
        do {
            let found = try await findPerson.execute(query: query)
            // Typing moved on while this was in flight; a newer search will answer.
            guard query == self.query else { return }
            results = found
            searchedQuery = query
            searchError = nil
        } catch {
            guard !Task.isCancelled, query == self.query else { return }
            searchError = "We couldn't search right now. Check your connection and try again."
        }
    }

    func select(_ person: Person) {
        if person != payee {
            amountText = ""
            note = ""
        }
        payee = person
        sendError = nil
        path = [.amount]
    }

    // MARK: - Amount

    var fromAccount: Account? {
        accounts.first { $0.id == fromAccountID }
    }

    var enteredPaise: Int64? {
        KoshMoney.paise(from: amountText)
    }

    /// Plain words for what's wrong with the amount, or `nil` if it's fine
    /// or nothing is typed yet.
    var amountError: String? {
        guard !amountText.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        guard let paise = enteredPaise else { return "Enter an amount like 250 or 250.50." }
        guard paise > 0 else { return "Enter an amount more than ₹ 0." }
        if let fromAccount, paise > fromAccount.balance.paise {
            return "Not enough balance in this account."
        }
        return nil
    }

    var canReview: Bool {
        payee != nil && fromAccount != nil && (enteredPaise ?? 0) > 0 && amountError == nil
    }

    /// Checks the amount and moves to Review. Keeps the earlier draft (and its
    /// idempotency key) if nothing changed, so going back and forth after a
    /// failed send can't make a second payment.
    func review() {
        guard canReview, let payee, let fromAccountID, let paise = enteredPaise else { return }
        let amount = Money(paise: paise)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNote = trimmedNote.isEmpty ? nil : trimmedNote

        if let draft, draft.payee == payee, draft.fromAccountID == fromAccountID,
           draft.amount == amount, draft.note == cleanNote {
            // Same payment as before: keep its id.
        } else {
            draft = try? TransferDraft(fromAccountID: fromAccountID, payee: payee, amount: amount, note: cleanNote)
        }
        guard draft != nil else { return }
        sendError = nil
        path = [.amount, .review]
    }

    // MARK: - Confirm and send

    /// Face ID first, then the money. Never sends without approval.
    func confirmAndSend() async {
        guard let draft, sendState == .idle else { return }
        sendError = nil

        sendState = .confirming
        let reason = "Send \(KoshMoney.string(paise: draft.amount.paise)) to \(draft.payee.name)"
        switch await authenticator.authenticate(reason: reason) {
        case .approved:
            break
        case .cancelled:
            sendState = .idle
            return
        case .failed(let message):
            sendError = message
            sendState = .idle
            return
        }

        sendState = .sending
        do {
            receipt = try await sendMoney.execute(draft)
        } catch TransferError.insufficientFunds {
            sendError = "Not enough balance in this account. Nothing was deducted."
        } catch TransferError.rejected(let message) {
            sendError = "\(message) Nothing was deducted."
        } catch {
            // The outcome is unknown. Retrying sends the same draft, which
            // the backend recognises, so it can't pay twice.
            sendError = "We couldn't confirm the payment. Check your connection and try again. You won't be charged twice."
        }
        sendState = .idle
    }

    /// Back to an empty "find person" screen, after Done or Cancel.
    func reset() {
        path = []
        query = ""
        results = []
        searchedQuery = nil
        searchError = nil
        payee = nil
        amountText = ""
        note = ""
        draft = nil
        sendError = nil
        sendState = .idle
        receipt = nil
    }
}
