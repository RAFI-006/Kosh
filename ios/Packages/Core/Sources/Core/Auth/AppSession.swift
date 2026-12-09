import Foundation
import Observation

/// Decides what the app shows: sign-in, the lock screen, or the app.
///
/// Locks on launch and when you come back after `lockAfter`, if the Face ID
/// lock is on. Settings for the lock live in `UserDefaults` (not secret);
/// the session itself lives in the `SessionStore` (the Keychain).
@MainActor
@Observable
public final class AppSession {
    public enum Phase: Equatable, Sendable {
        case signedOut
        case locked
        case unlocked
    }

    /// How long the app can be in the background before it locks again.
    public enum LockAfter: Int, CaseIterable, Identifiable, Sendable {
        case immediately = 0
        case oneMinute = 60
        case twoMinutes = 120
        case fiveMinutes = 300

        public var id: Int { rawValue }

        public var title: String {
            switch self {
            case .immediately: "Immediately"
            case .oneMinute: "After 1 minute"
            case .twoMinutes: "After 2 minutes"
            case .fiveMinutes: "After 5 minutes"
            }
        }
    }

    public enum Keys {
        public static let lockEnabled = "lockEnabled"
        public static let lockAfter = "lockAfterSeconds"
    }

    public private(set) var phase: Phase = .signedOut
    public private(set) var session: Session?
    public private(set) var isSigningIn = false
    public private(set) var isUnlocking = false
    /// Last sign-in or unlock problem, in plain words.
    public private(set) var message: String?

    public private(set) var isLockEnabled: Bool
    public var lockAfter: LockAfter {
        didSet { defaults.set(lockAfter.rawValue, forKey: Keys.lockAfter) }
    }

    private let store: any SessionStore
    private let signInService: any SignInService
    private let authenticator: any UserAuthenticator
    private let defaults: UserDefaults
    private let now: () -> Date
    private var backgroundedAt: Date?

    public init(
        store: any SessionStore,
        signInService: any SignInService,
        authenticator: any UserAuthenticator,
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.signInService = signInService
        self.authenticator = authenticator
        self.defaults = defaults
        self.now = now
        isLockEnabled = defaults.object(forKey: Keys.lockEnabled) as? Bool ?? true
        lockAfter = (defaults.object(forKey: Keys.lockAfter) as? Int).flatMap(LockAfter.init) ?? .twoMinutes

        session = store.load()
        if session == nil {
            phase = .signedOut
        } else {
            phase = isLockEnabled ? .locked : .unlocked
        }
    }

    // MARK: - Sign in and out

    /// Returns whether it worked, so the screen can clear the password if not.
    @discardableResult
    public func signIn(username: String, password: String) async -> Bool {
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phase == .signedOut, !isSigningIn else { return false }
        guard !username.isEmpty, !password.isEmpty else {
            message = "Enter your username and password."
            return false
        }
        isSigningIn = true
        message = nil
        defer { isSigningIn = false }
        do {
            let session = try await signInService.signIn(username: username, password: password)
            try store.save(session)
            self.session = session
            // You just proved who you are; no need to unlock as well.
            phase = .unlocked
            return true
        } catch SignInError.incorrectCredentials {
            message = "Incorrect username or password."
        } catch {
            message = "We couldn't sign you in. Check your connection and try again."
        }
        return false
    }

    public func signOut() {
        // Kill the refresh token on the server too, so a copy of it is useless.
        if let ended = store.load() {
            Task { [signInService] in await signInService.signOut(ended) }
        }
        endSession()
    }

    /// The refresh token stopped working (30 days passed, or it was revoked):
    /// back to sign-in, with a word on why.
    public func sessionExpired() {
        guard phase != .signedOut else { return }
        endSession()
        message = "Your session expired. Sign in again."
    }

    private func endSession() {
        store.clear()
        session = nil
        message = nil
        backgroundedAt = nil
        phase = .signedOut
    }

    // MARK: - Lock

    public func unlock() async {
        guard phase == .locked, !isUnlocking else { return }
        isUnlocking = true
        message = nil
        defer { isUnlocking = false }
        switch await authenticator.authenticate(reason: "Unlock Kosh") {
        case .approved: phase = .unlocked
        case .cancelled: break
        case .failed(let text): message = text
        }
    }

    public func didEnterBackground() {
        guard phase == .unlocked else { return }
        backgroundedAt = now()
    }

    /// Locks if the app was away for `lockAfter` or longer.
    public func willEnterForeground() {
        defer { backgroundedAt = nil }
        guard phase == .unlocked, isLockEnabled, let backgroundedAt else { return }
        if now().timeIntervalSince(backgroundedAt) >= TimeInterval(lockAfter.rawValue) {
            phase = .locked
        }
    }

    /// Turning the lock on is free; turning it off needs Face ID first, so
    /// someone holding an unlocked phone can't remove the protection.
    public func setLockEnabled(_ enabled: Bool) async {
        guard enabled != isLockEnabled else { return }
        if !enabled {
            let result = await authenticator.authenticate(reason: "Turn off Face ID lock")
            guard result == .approved else { return }
        }
        isLockEnabled = enabled
        defaults.set(enabled, forKey: Keys.lockEnabled)
    }
}
