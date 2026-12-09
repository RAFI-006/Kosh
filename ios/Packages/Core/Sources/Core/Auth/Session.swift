import Foundation

/// Who is signed in, and the tokens that prove it.
public struct Session: Codable, Equatable, Sendable {
    /// The Cognito `sub` (the backend's USER#<id>); "p1" in mock mode.
    public let userID: String
    public let name: String
    /// Without the `@`.
    public let handle: String
    /// Sent as `Authorization: Bearer …` on every API call. Lives 15 minutes.
    public let accessToken: String
    /// Gets a new access token without the password. Lives 30 days.
    /// `nil` in mock mode, where the access token never expires.
    public let refreshToken: String?
    /// When `accessToken` stops working; `nil` means never (mock mode).
    public let accessTokenExpiresAt: Date?

    public init(
        userID: String,
        name: String,
        handle: String,
        accessToken: String,
        refreshToken: String? = nil,
        accessTokenExpiresAt: Date? = nil
    ) {
        self.userID = userID
        self.name = name
        self.handle = handle
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.accessTokenExpiresAt = accessTokenExpiresAt
    }

    /// The same session with a fresh access token.
    public func refreshed(accessToken: String, expiresAt: Date, refreshToken: String? = nil) -> Session {
        Session(
            userID: userID,
            name: name,
            handle: handle,
            accessToken: accessToken,
            refreshToken: refreshToken ?? self.refreshToken,
            accessTokenExpiresAt: expiresAt
        )
    }

    public var firstName: String {
        name.split(separator: " ").first.map(String.init) ?? name
    }
}

/// Checks a username and password and returns the session; keeps it fresh;
/// ends it. Like a bank, there's no sign-up: users are created by the
/// backend's seed script.
public protocol SignInService: Sendable {
    /// Throws `SignInError.incorrectCredentials` for a wrong username or
    /// password; any other error means the check couldn't be made (offline…).
    func signIn(username: String, password: String) async throws -> Session

    /// A new access token from the refresh token. Throws
    /// `SignInError.sessionExpired` when the refresh token no longer works
    /// (30 days passed, or it was revoked): the user must sign in again.
    func refresh(_ session: Session) async throws -> Session

    /// Tells the server to stop accepting this session's refresh token.
    /// Best effort: signing out on the phone happens either way.
    func signOut(_ session: Session) async
}

public enum SignInError: Error, Equatable, Sendable {
    /// Wrong username or password. Deliberately doesn't say which, so
    /// nobody can find out which usernames exist.
    case incorrectCredentials
    /// The refresh token stopped working; sign in again.
    case sessionExpired
}

/// Demo sign-in for mock mode: only Rafi, the user `MockServer` serves,
/// with the same password the backend's seed script gives him.
/// `CognitoSignInService` is the real one.
public struct MockSignInService: SignInService {
    public static let demoUsername = "rafi"
    public static let demoPassword = "Kosh1234"

    private let delay: Duration

    public init(delay: Duration = .milliseconds(400)) {
        self.delay = delay
    }

    public static let rafi = Session(userID: "p1", name: "Rafi Uddin", handle: "rafi", accessToken: "mock-token")

    public func signIn(username: String, password: String) async throws -> Session {
        if delay > .zero { try await Task.sleep(for: delay) }
        // Usernames ignore case, like the Cognito user pool; passwords don't.
        guard username.lowercased() == Self.demoUsername, password == Self.demoPassword else {
            throw SignInError.incorrectCredentials
        }
        return Self.rafi
    }

    /// Mock tokens never expire.
    public func refresh(_ session: Session) async throws -> Session { session }

    public func signOut(_ session: Session) async {}
}

/// Where the session lives between launches.
public protocol SessionStore: Sendable {
    func load() -> Session?
    func save(_ session: Session) throws
    func clear()
}

/// The real store: the Keychain, this device only.
public struct KeychainSessionStore: SessionStore {
    private static let key = "session"
    private let keychain: KeychainStore

    public init(keychain: KeychainStore = KeychainStore()) {
        self.keychain = keychain
    }

    public func load() -> Session? {
        guard let data = try? keychain.data(for: Self.key) else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    public func save(_ session: Session) throws {
        try keychain.set(JSONEncoder().encode(session), for: Self.key)
    }

    public func clear() {
        try? keychain.remove(Self.key)
    }
}

/// Forgets everything when the app quits. For tests and UI tests.
public final class InMemorySessionStore: SessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var session: Session?

    public init(_ session: Session? = nil) {
        self.session = session
    }

    public func load() -> Session? { lock.withLock { session } }
    public func save(_ session: Session) throws { lock.withLock { self.session = session } }
    public func clear() { lock.withLock { session = nil } }
}
