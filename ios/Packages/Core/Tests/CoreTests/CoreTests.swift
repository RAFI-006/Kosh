import Foundation
import Testing
@testable import Core

private actor ScriptedAuthenticator: UserAuthenticator {
    var result: AuthenticationResult
    private(set) var reasons: [String] = []
    init(_ result: AuthenticationResult) { self.result = result }
    func set(_ result: AuthenticationResult) { self.result = result }
    func authenticate(reason: String) async -> AuthenticationResult {
        reasons.append(reason)
        return result
    }
}

private struct FailingSignIn: SignInService {
    struct Failure: Error {}
    func signIn(username: String, password: String) async throws -> Session { throw Failure() }
    func refresh(_ session: Session) async throws -> Session { throw Failure() }
    func signOut(_ session: Session) async {}
}

/// A clock the test moves by hand.
private final class TestClock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_000_000)
    func advance(_ seconds: TimeInterval) { date.addTimeInterval(seconds) }
}

@MainActor
struct AppSessionTests {
    private let defaults: UserDefaults = {
        let name = "AppSessionTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }()
    private let clock = TestClock()

    private func makeSession(
        stored: Session? = nil,
        auth: ScriptedAuthenticator = ScriptedAuthenticator(.approved),
        signIn: any SignInService = MockSignInService(delay: .zero)
    ) -> AppSession {
        let clock = clock
        return AppSession(
            store: InMemorySessionStore(stored),
            signInService: signIn,
            authenticator: auth,
            defaults: defaults,
            now: { clock.date }
        )
    }

    @Test func startsSignedOutWithNoSession() {
        #expect(makeSession().phase == .signedOut)
    }

    @Test func startsLockedWithASession() {
        let session = makeSession(stored: MockSignInService.rafi)
        #expect(session.phase == .locked)
        #expect(session.session?.firstName == "Rafi")
    }

    @Test func signInUnlocksAndSaves() async {
        let store = InMemorySessionStore()
        let session = AppSession(store: store, signInService: MockSignInService(delay: .zero),
                                 authenticator: ScriptedAuthenticator(.approved), defaults: defaults)
        let worked = await session.signIn(username: " Rafi ", password: "Kosh1234")
        #expect(worked)
        #expect(session.phase == .unlocked)
        #expect(store.load() == MockSignInService.rafi)
    }

    @Test func wrongPasswordSaysSoAndStaysSignedOut() async {
        let store = InMemorySessionStore()
        let session = AppSession(store: store, signInService: MockSignInService(delay: .zero),
                                 authenticator: ScriptedAuthenticator(.approved), defaults: defaults)
        let worked = await session.signIn(username: "rafi", password: "kosh1234")
        #expect(!worked)
        #expect(session.phase == .signedOut)
        #expect(session.message == "Incorrect username or password.")
        #expect(store.load() == nil)
    }

    @Test func emptyFieldsDontCallTheService() async {
        let session = makeSession(signIn: FailingSignIn())
        await session.signIn(username: "  ", password: "Kosh1234")
        #expect(session.message == "Enter your username and password.")
    }

    @Test func failedSignInExplains() async {
        let session = makeSession(signIn: FailingSignIn())
        await session.signIn(username: "rafi", password: "Kosh1234")
        #expect(session.phase == .signedOut)
        #expect(session.message == "We couldn't sign you in. Check your connection and try again.")
    }

    @Test func unlockNeedsFaceID() async {
        let auth = ScriptedAuthenticator(.cancelled)
        let session = makeSession(stored: MockSignInService.rafi, auth: auth)

        await session.unlock()
        #expect(session.phase == .locked)
        #expect(session.message == nil)

        await auth.set(.failed(message: "Try again."))
        await session.unlock()
        #expect(session.phase == .locked)
        #expect(session.message == "Try again.")

        await auth.set(.approved)
        await session.unlock()
        #expect(session.phase == .unlocked)
    }

    @Test func locksOnlyAfterTheTimeout() async {
        let session = makeSession(stored: MockSignInService.rafi)
        await session.unlock()
        #expect(session.lockAfter == .twoMinutes)

        session.didEnterBackground()
        clock.advance(119)
        session.willEnterForeground()
        #expect(session.phase == .unlocked)

        session.didEnterBackground()
        clock.advance(120)
        session.willEnterForeground()
        #expect(session.phase == .locked)
    }

    @Test func turningLockOffNeedsFaceIDAndIsRemembered() async {
        let auth = ScriptedAuthenticator(.cancelled)
        let session = makeSession(stored: MockSignInService.rafi, auth: auth)

        await session.setLockEnabled(false)
        #expect(session.isLockEnabled)

        await auth.set(.approved)
        await session.setLockEnabled(false)
        #expect(!session.isLockEnabled)
        #expect(await auth.reasons.last == "Turn off Face ID lock")

        // Next launch skips the lock.
        #expect(makeSession(stored: MockSignInService.rafi).phase == .unlocked)
    }

    @Test func lockTimeoutIsRemembered() {
        makeSession().lockAfter = .fiveMinutes
        #expect(makeSession().lockAfter == .fiveMinutes)
    }

    @Test func signOutForgetsTheSession() async {
        let store = InMemorySessionStore(MockSignInService.rafi)
        let session = AppSession(store: store, signInService: MockSignInService(delay: .zero),
                                 authenticator: ScriptedAuthenticator(.approved), defaults: defaults)
        session.signOut()
        #expect(session.phase == .signedOut)
        #expect(store.load() == nil)
    }
}

@Suite struct SecurityMonitorTests {
    @Test func reportsAttachedDebugger() {
        #expect(SecurityMonitor(isDebuggerAttached: { true }).currentRisks() == [.debuggerAttached])
    }

    @Test func reportsNothingWhenClean() {
        #expect(SecurityMonitor(isDebuggerAttached: { false }).currentRisks().isEmpty)
    }

    @Test func kernelCheckRuns() {
        // Whatever the answer under the test runner, the sysctl call must not crash.
        _ = SecurityMonitor.processIsTraced()
    }
}
