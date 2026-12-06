import Foundation

/// Who is signed in, and the token that proves it.
public struct Session: Codable, Equatable, Sendable {
    public let userID: String
    public let name: String
    /// Without the `@`.
    public let handle: String
    public let accessToken: String

    public init(userID: String, name: String, handle: String, accessToken: String) {
        self.userID = userID
        self.name = name
        self.handle = handle
        self.accessToken = accessToken
    }

    public var firstName: String {
        name.split(separator: " ").first.map(String.init) ?? name
    }
}

/// Signs someone in and returns their session.
public protocol SignInService: Sendable {
    func signIn() async throws -> Session
}

/// Demo sign-in: always Rafi, the user `MockServer` serves.
/// Cognito sign-in (OAuth 2.0 + PKCE) replaces it in M3.
public struct MockSignInService: SignInService {
    private let delay: Duration

    public init(delay: Duration = .milliseconds(400)) {
        self.delay = delay
    }

    public static let rafi = Session(userID: "p1", name: "Rafi Uddin", handle: "rafi", accessToken: "mock-token")

    public func signIn() async throws -> Session {
        if delay > .zero { try await Task.sleep(for: delay) }
        return Self.rafi
    }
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
