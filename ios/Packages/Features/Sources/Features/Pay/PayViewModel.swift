import Foundation
import Observation
import Core
import Domain
import DesignSystem

/// The whole Pay flow: pick a payee → amount → review → confirm → receipt.
/// Only payees can be paid; new ones are added with `AddPayeeView`.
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

    static let noteLimit = 50

    /// Screens pushed on top of "find person". The receipt is a full-screen cover, not a step.
    var path: [Step] = []

    // MARK: Find person

    var query = ""
    private(set) var results: [Person] = []
    /// All your payees, A to Z.
    private(set) var payees: [Person] = []
    private(set) var payeesError: String?
    /// The query `results` belong to; `nil` before any search finishes.
    private(set) var searchedQuery: String?
    private(set) var searchError: String?

    // MARK: Amount

    private(set) var payee: Person?
    private(set) var accounts: [Account] = []
    /// True once a load has finished, so "no accounts" isn't shown while loading.
    private(set) var hasLoaded = false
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
    private let getPayees: GetPayeesUseCase
    let addPayee: AddPayeeUseCase
    private let getAccounts: GetAccountsUseCase
    private let sendMoney: SendMoneyUseCase
    let authenticator: any UserAuthenticator

    init(
        findPerson: FindPersonUseCase,
        getPayees: GetPayeesUseCase,
        addPayee: AddPayeeUseCase,
        getAccounts: GetAccountsUseCase,
        sendMoney: SendMoneyUseCase,
        authenticator: any UserAuthenticator,
        payee: Person? = nil
    ) {
        self.findPerson = findPerson
        self.getPayees = getPayees
        self.addPayee = addPayee
        self.getAccounts = getAccounts
        self.sendMoney = sendMoney
        self.authenticator = authenticator
        if let payee { select(payee) }
    }

    // MARK: - Find person

    /// Accounts (for balances) and payees. Runs each time the flow starts,
    /// so balances are fresh. The amount step says if accounts are missing.
    func load() async {
        let getAccounts = getAccounts
        let getPayees = getPayees
        async let accountsResult = try? await getAccounts.execute()
        async let payeesResult = try? await getPayees.execute()
        let (accounts, payees) = await (accountsResult, payeesResult)

        if let accounts {
            self.accounts = accounts
            if fromAccountID == nil || !accounts.contains(where: { $0.id == fromAccountID }) {
                fromAccountID = accounts.first?.id
            }
        }
        if let payees {
            self.payees = payees
            payeesError = nil
        } else {
            payeesError = "We couldn't load your payees. Check your connection and try again."
        }
        hasLoaded = true
    }

    /// A payee was just added: show them in the list.
    func added(_ payee: Person) {
        payees = (payees.filter { $0.id != payee.id } + [payee])
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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
        AmountRules.error(for: amountText, maxPaise: fromAccount?.balance.paise)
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
