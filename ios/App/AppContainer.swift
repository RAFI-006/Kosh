import Foundation
import Observation
import os
import Domain
import KoshData
import Core
import AI
import Features

/// Builds and holds the app's long-lived objects (API client, repositories,
/// use cases, security services). Views get it from the environment.
///
/// This is the only place that knows whether the app talks to AWS (the
/// default) or to the in-memory `MockServer` (UI tests, `-mockMode`, or no
/// API host configured): everything below it sees the same `APIClient`.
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
    let payeeRepository: any PayeeRepository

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
    let getPayees: GetPayeesUseCase
    let addPayee: AddPayeeUseCase

    // Security
    /// Face ID before money moves. Auto-approves under `-uiTesting`, where there's no face.
    let authenticator: any UserAuthenticator
    /// Signed out, locked or unlocked: what the app shows.
    let session: AppSession
    /// True while the "device is in debug mode" warning should cover the app.
    /// Set at launch from `SecurityMonitor`; cleared when the user continues.
    var showsDebugWarning: Bool

    // Assistant
    /// Apple's on-device model where the phone has it, else the demo model.
    let model: any ModelService
    /// What the model may call: read-only lookups and drafts.
    let assistantTools: AssistantTools

    init(config: AppConfig, router: Router = Router(), client: APIClient? = nil) {
        self.config = config
        self.router = router

        // Who's signed in, and how. UI tests keep the session in memory and
        // start signed in (unless `-signedOut`); the app uses the Keychain.
        let store: any SessionStore
        if config.isUITesting {
            store = InMemorySessionStore(config.startsSignedOut ? nil : MockSignInService.rafi)
            for key in [KoshSettingsKey.hideBalances, AppSession.Keys.lockEnabled, AppSession.Keys.lockAfter] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        } else {
            store = KeychainSessionStore()
        }

        // `AppSession` is made last, but the refresher must reach it when the
        // refresh token dies. The relay is filled in once it exists.
        let expiry = SessionExpiryRelay()
        let urlSession = Self.makeSession(for: config)
        let signInService: any SignInService
        let apiClient: APIClient
        if let client {
            signInService = MockSignInService(delay: .zero)
            apiClient = client
        } else if !config.isMockMode, let baseURL = config.apiBaseURL {
            // Live: Cognito for tokens, API Gateway for data, both over the
            // pinned session. Sign-in asks `GET /me` whose tokens it just got.
            let refresher = Box<TokenRefresher>()
            let live = APIClient(
                baseURL: baseURL,
                transport: URLSessionTransport(session: urlSession),
                accessToken: { try await refresher.value?.accessToken() },
                refreshAccessToken: { try await refresher.value?.forceRefresh() }
            )
            signInService = CognitoSignInService(
                region: config.cognitoRegion,
                clientID: config.cognitoClientID,
                urlSession: urlSession,
                loadProfile: { token in
                    let me = try await live.profile(accessToken: token)
                    return .init(id: me.id, name: me.name, handle: me.handle)
                }
            )
            refresher.value = TokenRefresher(store: store, service: signInService) {
                expiry.session?.sessionExpired()
            }
            apiClient = live
        } else {
            signInService = MockSignInService(delay: config.isUITesting ? .zero : .milliseconds(400))
            apiClient = .mock(server: MockServer(latency: config.mockLatency))
        }

        accountRepository = AccountRepositoryImpl(client: apiClient)
        transactionRepository = TransactionRepositoryImpl(client: apiClient)
        personRepository = PersonRepositoryImpl(client: apiClient)
        transferRepository = TransferRepositoryImpl(client: apiClient)
        paymentRequestRepository = PaymentRequestRepositoryImpl(client: apiClient)
        payeeRepository = PayeeRepositoryImpl(client: apiClient)

        getAccounts = GetAccountsUseCase(repository: accountRepository)
        getTransactions = GetTransactionsUseCase(repository: transactionRepository)
        findPerson = FindPersonUseCase(repository: personRepository)
        getPersonActivity = GetPersonActivityUseCase(repository: personRepository)
        sendMoney = SendMoneyUseCase(repository: transferRepository)
        requestMoney = RequestMoneyUseCase(repository: paymentRequestRepository)
        getRequests = GetPaymentRequestsUseCase(repository: paymentRequestRepository)
        payRequest = PayRequestUseCase(repository: paymentRequestRepository)
        declineRequest = DeclineRequestUseCase(repository: paymentRequestRepository)
        getPayees = GetPayeesUseCase(repository: payeeRepository)
        addPayee = AddPayeeUseCase(repository: payeeRepository)

        authenticator = config.isUITesting ? ApprovingAuthenticator() : BiometricAuthenticator()

        showsDebugWarning = config.checksDebugger
            && SecurityMonitor().currentRisks().contains(.debuggerAttached)

        model = Self.makeModel(for: config)
        assistantTools = AssistantTools(
            getAccounts: getAccounts,
            getTransactions: getTransactions,
            findPerson: findPerson,
            getPersonActivity: getPersonActivity,
            getRequests: getRequests,
            getPayees: getPayees
        )

        session = AppSession(store: store, signInService: signInService, authenticator: authenticator)
        expiry.session = session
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

    /// Apple Intelligence when this phone has it on and ready; the pattern-
    /// matching demo model otherwise, and always under `-uiTesting` so UI
    /// tests get the same answers every run. Checked once at launch.
    private static func makeModel(for config: AppConfig) -> any ModelService {
        if !config.isUITesting, #available(iOS 26.0, *), FoundationModelService.isAvailable {
            return FoundationModelService()
        }
        return MockModelService()
    }

    /// The `URLSession` for every call to AWS: API Gateway and Cognito.
    /// Pinned unless a debug build was launched with `-noPinning`.
    private static func makeSession(for config: AppConfig) -> URLSession {
        guard config.pinsCertificates else { return URLSession(configuration: .ephemeral) }
        let pinner = CertificatePinner(pins: CertificatePinner.awsPins) { host in
            // SecurityMonitor will collect these in M4; for now, a log line.
            Logger(subsystem: "dev.kosh", category: "security")
                .fault("Certificate pin check failed for \(host, privacy: .public)")
        }
        return pinner.makeSession()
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
    /// Off only in debug builds launched with `-noPinning`, so a proxy like
    /// Proxyman can read the traffic. Release builds always pin.
    let pinsCertificates: Bool
    /// Warn at launch if a debugger is attached. Off under `-uiTesting`, and
    /// in debug builds launched with `-noDebugWarning` (Xcode always attaches one).
    let checksDebugger: Bool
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
        #if DEBUG
        pinsCertificates = !arguments.contains("-noPinning")
        checksDebugger = !isUITesting && !arguments.contains("-noDebugWarning")
        #else
        pinsCertificates = true
        checksDebugger = !isUITesting
        #endif
        mockLatency = isUITesting ? .zero : .milliseconds(300)
        apiBaseURL = host.isEmpty ? nil : URL(string: "https://\(host)")
        cognitoRegion = value("KoshCognitoRegion")
        cognitoUserPoolID = value("KoshCognitoUserPoolID")
        cognitoClientID = value("KoshCognitoClientID")
    }
}

/// Lets the token refresher reach `AppSession`, which is created after it.
@MainActor
private final class SessionExpiryRelay {
    weak var session: AppSession?
}

/// Set once during `AppContainer.init`, read from any task afterwards.
private final class Box<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value?

    var value: Value? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
