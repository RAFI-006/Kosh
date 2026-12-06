import Foundation
import Observation
import Domain
import KoshData
import Core
import AI
import Features

/// Builds and holds the app's long-lived objects (API client, repositories,
/// use cases, security services). Views get it from the environment.
///
/// This is the only place that knows whether the app talks to AWS or to the
/// in-memory `MockServer`: everything below it sees the same `APIClient`.
@MainActor
@Observable
final class AppContainer {
    let config: AppConfig
    let router: Router

    // Repositories
    let accountRepository: any AccountRepository
    let transactionRepository: any TransactionRepository
    let personRepository: any PersonRepository
    let transferRepository: any TransferRepository
    let paymentRequestRepository: any PaymentRequestRepository

    // Use cases, what the screens call
    let getAccounts: GetAccountsUseCase
    let getTransactions: GetTransactionsUseCase
    let findPerson: FindPersonUseCase
    let getPersonActivity: GetPersonActivityUseCase
    let sendMoney: SendMoneyUseCase
    let requestMoney: RequestMoneyUseCase
    let getRequests: GetPaymentRequestsUseCase
    let payRequest: PayRequestUseCase
    let declineRequest: DeclineRequestUseCase

    // Security
    /// Face ID before money moves. Auto-approves under `-uiTesting`, where there's no face.
    let authenticator: any UserAuthenticator
    /// Signed out, locked or unlocked: what the app shows.
    let session: AppSession

    // Assistant
    /// The demo model for now; Apple's on-device model later (M6).
    let model: any ModelService
    /// What the model may call: read-only lookups and drafts.
    let assistantTools: AssistantTools

    init(config: AppConfig, router: Router = Router(), client: APIClient? = nil) {
        self.config = config
        self.router = router

        let client = client ?? Self.makeClient(for: config)
        accountRepository = AccountRepositoryImpl(client: client)
        transactionRepository = TransactionRepositoryImpl(client: client)
        personRepository = PersonRepositoryImpl(client: client)
        transferRepository = TransferRepositoryImpl(client: client)
        paymentRequestRepository = PaymentRequestRepositoryImpl(client: client)

        getAccounts = GetAccountsUseCase(repository: accountRepository)
        getTransactions = GetTransactionsUseCase(repository: transactionRepository)
        findPerson = FindPersonUseCase(repository: personRepository)
        getPersonActivity = GetPersonActivityUseCase(repository: personRepository)
        sendMoney = SendMoneyUseCase(repository: transferRepository)
        requestMoney = RequestMoneyUseCase(repository: paymentRequestRepository)
        getRequests = GetPaymentRequestsUseCase(repository: paymentRequestRepository)
        payRequest = PayRequestUseCase(repository: paymentRequestRepository)
        declineRequest = DeclineRequestUseCase(repository: paymentRequestRepository)

        authenticator = config.isUITesting ? ApprovingAuthenticator() : BiometricAuthenticator()

        model = MockModelService()
        assistantTools = AssistantTools(
            getAccounts: getAccounts,
            getTransactions: getTransactions,
            findPerson: findPerson,
            getPersonActivity: getPersonActivity,
            getRequests: getRequests
        )

        // UI tests start signed in (unless `-signedOut`), keep the session in
        // memory, and reset display settings so runs don't leak into each other.
        let store: any SessionStore
        if config.isUITesting {
            store = InMemorySessionStore(config.startsSignedOut ? nil : MockSignInService.rafi)
            for key in [KoshSettingsKey.hideBalances, AppSession.Keys.lockEnabled, AppSession.Keys.lockAfter] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        } else {
            store = KeychainSessionStore()
        }
        session = AppSession(
            store: store,
            signInService: MockSignInService(delay: config.isUITesting ? .zero : .milliseconds(400)),
            authenticator: authenticator
        )
    }

    /// Shown in Settings.
    var modeLabel: String {
        config.isMockMode ? "Demo (mock server)" : "Live (AWS)"
    }

    /// Everything the request screens need, bundled.
    var requestServices: RequestServices {
        RequestServices(
            getRequests: getRequests,
            requestMoney: requestMoney,
            payRequest: payRequest,
            declineRequest: declineRequest,
            getAccounts: getAccounts,
            findPerson: findPerson,
            authenticator: authenticator
        )
    }

    static func live(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        bundle: Bundle = .main
    ) -> AppContainer {
        AppContainer(config: AppConfig(arguments: arguments, bundle: bundle))
    }

    /// Mock mode, or no API host configured: in-memory `MockServer` with a
    /// short delay so loading states are visible. Otherwise the AWS API.
    /// Access tokens are wired in M3 (Cognito login).
    private static func makeClient(for config: AppConfig) -> APIClient {
        guard !config.isMockMode, let baseURL = config.apiBaseURL else {
            return .mock(server: MockServer(latency: config.mockLatency))
        }
        return APIClient(baseURL: baseURL)
    }
}

/// Settings read from launch arguments and Info.plist (filled from Config.xcconfig).
struct AppConfig: Sendable, Equatable {
    /// `-mockMode` launch argument: run against `MockServer` instead of AWS.
    /// Also on when no API host is configured, so a fresh clone just runs.
    let isMockMode: Bool
    /// `-uiTesting` launch argument: no mock delay, and payments skip Face ID.
    let isUITesting: Bool
    /// `-signedOut` with `-uiTesting`: start on the sign-in screen.
    let startsSignedOut: Bool
    /// Delay per mock response. Zero under `-uiTesting` so UI tests run fast.
    let mockLatency: Duration
    let apiBaseURL: URL?
    let cognitoRegion: String
    let cognitoUserPoolID: String
    let cognitoClientID: String

    init(arguments: [String], bundle: Bundle) {
        func value(_ key: String) -> String {
            (bundle.object(forInfoDictionaryKey: key) as? String) ?? ""
        }
        let host = value("KoshAPIHost")
        isMockMode = arguments.contains("-mockMode") || host.isEmpty
        isUITesting = arguments.contains("-uiTesting")
        startsSignedOut = arguments.contains("-signedOut")
        mockLatency = isUITesting ? .zero : .milliseconds(300)
        apiBaseURL = host.isEmpty ? nil : URL(string: "https://\(host)")
        cognitoRegion = value("KoshCognitoRegion")
        cognitoUserPoolID = value("KoshCognitoUserPoolID")
        cognitoClientID = value("KoshCognitoClientID")
    }
}
