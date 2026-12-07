import Foundation
import Domain

/// The app functions the model may call. They use the same use cases as
/// the screens, check every argument in Swift, and are read-only or
/// draft-only: none of them moves money.
public struct AssistantTools: Sendable {
    let getAccounts: GetAccountsUseCase
    let getTransactions: GetTransactionsUseCase
    let findPerson: FindPersonUseCase
    let getPersonActivity: GetPersonActivityUseCase
    let getRequests: GetPaymentRequestsUseCase
    let getPayees: GetPayeesUseCase
    let now: @Sendable () -> Date
    let calendar: Calendar

    /// Largest note a draft keeps, same as the Pay screen.
    static let noteLimit = 50
    /// Most history pages one search reads.
    static let maxPages = 20

    public init(
        getAccounts: GetAccountsUseCase,
        getTransactions: GetTransactionsUseCase,
        findPerson: FindPersonUseCase,
        getPersonActivity: GetPersonActivityUseCase,
        getRequests: GetPaymentRequestsUseCase,
        getPayees: GetPayeesUseCase,
        now: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.getAccounts = getAccounts
        self.getTransactions = getTransactions
        self.findPerson = findPerson
        self.getPersonActivity = getPersonActivity
        self.getRequests = getRequests
        self.getPayees = getPayees
        self.now = now
        self.calendar = calendar
    }
}

/// Why a tool said no, in words the assistant can pass on.
public enum AssistantToolError: Error, Equatable, Sendable {
    case personNotFound(String)
    case ambiguousPerson(String, [Person])
    case missingAmount(Person)
    case invalidAmount
    case notEnoughBalance(Money)
    case unavailable

    public var message: String {
        switch self {
        case .personNotFound(let name):
            "I couldn't find anyone called \(name). Try their @handle."
        case .ambiguousPerson(let name, let people):
            "More than one person matches \(name): \(people.map { "\($0.name) (\($0.detail))" }.joined(separator: ", ")). Which one?"
        case .missingAmount(let person):
            "How much? For example: \"Pay \(person.firstName) 500\"."
        case .invalidAmount:
            "That amount doesn't look right. Try something like 500 or 1,250.50."
        case .notEnoughBalance:
            "None of your accounts has enough balance for that."
        case .unavailable:
            "I couldn't reach your account just now. Check your connection and try again."
        }
    }
}

extension Person {
    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
}
