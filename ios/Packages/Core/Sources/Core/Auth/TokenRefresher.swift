import Foundation

/// Hands `APIClient` a working access token, refreshing it when it's about
/// to expire or the server turned it down.
///
/// An actor, so when five calls find the token stale at once, only one
/// refresh goes to Cognito and the other four wait for its result.
/// (Flutter comparison: like a Dio interceptor sharing one `Completer` for
/// the refresh.)
public actor TokenRefresher {
    private let store: any SessionStore
    private let service: any SignInService
    private let onExpired: @MainActor @Sendable () -> Void
    private let now: @Sendable () -> Date
    /// Refresh this long before expiry, so a token doesn't die mid-request.
    private let leeway: TimeInterval

    private var inFlight: Task<Session, Error>?

    /// - Parameter onExpired: Called when the refresh token stops working;
    ///   the app goes back to the sign-in screen.
    public init(
        store: any SessionStore,
        service: any SignInService,
        leeway: TimeInterval = 60,
        now: @escaping @Sendable () -> Date = Date.init,
        onExpired: @escaping @MainActor @Sendable () -> Void
    ) {
        self.store = store
        self.service = service
        self.leeway = leeway
        self.now = now
        self.onExpired = onExpired
    }

    /// The token to send now, or `nil` when no one is signed in.
    public func accessToken() async throws -> String? {
        guard let session = store.load() else { return nil }
        if let expiry = session.accessTokenExpiresAt, expiry.timeIntervalSince(now()) < leeway {
            return try await refresh(session).accessToken
        }
        return session.accessToken
    }

    /// After a 401: get a new token even if this one looks valid.
    public func forceRefresh() async throws -> String? {
        guard let session = store.load() else { return nil }
        return try await refresh(session).accessToken
    }

    private func refresh(_ stale: Session) async throws -> Session {
        if let inFlight { return try await inFlight.value }

        let task = Task { [service] in try await service.refresh(stale) }
        inFlight = task
        defer { inFlight = nil }

        do {
            let fresh = try await task.value
            // Only if it's still the same session: someone may have signed
            // out (or in as someone else) while we waited.
            if store.load()?.refreshToken == stale.refreshToken {
                try store.save(fresh)
            }
            return fresh
        } catch SignInError.sessionExpired {
            if store.load()?.refreshToken == stale.refreshToken {
                await onExpired()
            }
            throw SignInError.sessionExpired
        }
    }
}
