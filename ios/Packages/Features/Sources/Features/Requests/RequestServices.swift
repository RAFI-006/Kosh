import Core
import Domain

/// What the request screens (Requests, a person's page) need, in one value,
/// so the app builds it once instead of passing seven arguments around.
public struct RequestServices: Sendable {
    let getRequests: GetPaymentRequestsUseCase
    let requestMoney: RequestMoneyUseCase
    let payRequest: PayRequestUseCase
    let declineRequest: DeclineRequestUseCase
    let getAccounts: GetAccountsUseCase
    let findPerson: FindPersonUseCase
    /// Face ID before paying a request.
    let authenticator: any UserAuthenticator

    public init(
        getRequests: GetPaymentRequestsUseCase,
        requestMoney: RequestMoneyUseCase,
        payRequest: PayRequestUseCase,
        declineRequest: DeclineRequestUseCase,
        getAccounts: GetAccountsUseCase,
        findPerson: FindPersonUseCase,
        authenticator: any UserAuthenticator
    ) {
        self.getRequests = getRequests
        self.requestMoney = requestMoney
        self.payRequest = payRequest
        self.declineRequest = declineRequest
        self.getAccounts = getAccounts
        self.findPerson = findPerson
        self.authenticator = authenticator
    }
}
