import Foundation
import Testing
@testable import Core

/// Hands out "fresh-1", "fresh-2"… and counts how often it was asked.
private actor CountingRefresh: SignInService {
    private(set) var calls = 0
    private let expired: Bool
    init(expired: Bool = false) { self.expired = expired }

    func signIn(username: String, password: String) async throws -> Session { fatalError("not used") }
    func refresh(_ session: Session) async throws -> Session {
        calls += 1
        try await Task.sleep(for: .milliseconds(50)) // long enough for callers to pile up
        if expired { throw SignInError.sessionExpired }
        return session.refreshed(accessToken: "fresh-\(calls)", expiresAt: .distantFuture)
    }
    func signOut(_ session: Session) async {}
}

@MainActor
private final class ExpiryFlag {
    var fired = false
}

struct TokenRefresherTests {
    private func session(expiresIn seconds: TimeInterval) -> Session {
        Session(userID: "u1", name: "Rafi Uddin", handle: "rafi", accessToken: "old",
                refreshToken: "r1", accessTokenExpiresAt: Date().addingTimeInterval(seconds))
    }

    @Test func validTokenIsUsedAsIs() async throws {
        let service = CountingRefresh()
        let refresher = TokenRefresher(store: InMemorySessionStore(session(expiresIn: 600)), service: service) {}
        #expect(try await refresher.accessToken() == "old")
        #expect(await service.calls == 0)
    }

    @Test func noSessionMeansNoToken() async throws {
        let refresher = TokenRefresher(store: InMemorySessionStore(), service: CountingRefresh()) {}
        #expect(try await refresher.accessToken() == nil)
    }

    @Test func nearlyExpiredTokenIsRefreshedOnceForManyCallers() async throws {
        let store = InMemorySessionStore(session(expiresIn: 30))
        let service = CountingRefresh()
        let refresher = TokenRefresher(store: store, service: service) {}

        async let a = refresher.accessToken()
        async let b = refresher.accessToken()
        async let c = refresher.accessToken()
        let tokens = try await [a, b, c]

        #expect(tokens == ["fresh-1", "fresh-1", "fresh-1"])
        #expect(await service.calls == 1)
        #expect(store.load()?.accessToken == "fresh-1")
        #expect(store.load()?.refreshToken == "r1")
    }

    @Test func deadRefreshTokenSignsOut() async throws {
        let flag = await ExpiryFlag()
        let refresher = TokenRefresher(store: InMemorySessionStore(session(expiresIn: 600)),
                                       service: CountingRefresh(expired: true)) { flag.fired = true }
        await #expect(throws: SignInError.sessionExpired) { try await refresher.forceRefresh() }
        #expect(await flag.fired)
    }
}

/// Answers Cognito calls with a canned reply.
private final class CognitoStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var reply: (status: Int, body: String) = (200, "{}")
    nonisolated(unsafe) static var lastTarget: String?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastTarget = request.value(forHTTPHeaderField: "X-Amz-Target")
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.reply.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(Self.reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized)
struct CognitoSignInServiceTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func service() -> CognitoSignInService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CognitoStub.self]
        let now = now
        return CognitoSignInService(
            region: "ap-south-1",
            clientID: "client",
            urlSession: URLSession(configuration: configuration),
            loadProfile: { token in
                #expect(token == "access")
                return .init(id: "sub-1", name: "Rafi Uddin", handle: "rafi")
            },
            now: { now }
        )
    }

    @Test func signInReturnsTokensAndProfile() async throws {
        CognitoStub.reply = (200, #"{"AuthenticationResult":{"AccessToken":"access","IdToken":"id","RefreshToken":"refresh","ExpiresIn":900,"TokenType":"Bearer"}}"#)
        let session = try await service().signIn(username: "Rafi", password: "Kosh1234")
        #expect(CognitoStub.lastTarget == "AWSCognitoIdentityProviderService.InitiateAuth")
        #expect(session == Session(userID: "sub-1", name: "Rafi Uddin", handle: "rafi", accessToken: "access",
                                   refreshToken: "refresh", accessTokenExpiresAt: now.addingTimeInterval(900)))
    }

    @Test func wrongPasswordIsIncorrectCredentials() async {
        CognitoStub.reply = (400, #"{"__type":"NotAuthorizedException","message":"Incorrect username or password."}"#)
        await #expect(throws: SignInError.incorrectCredentials) {
            try await service().signIn(username: "rafi", password: "nope")
        }
    }

    @Test func refreshKeepsTheRefreshToken() async throws {
        CognitoStub.reply = (200, #"{"AuthenticationResult":{"AccessToken":"access-2","ExpiresIn":900}}"#)
        let old = Session(userID: "sub-1", name: "Rafi Uddin", handle: "rafi", accessToken: "access", refreshToken: "refresh")
        let fresh = try await service().refresh(old)
        #expect(fresh.accessToken == "access-2")
        #expect(fresh.refreshToken == "refresh")
    }

    @Test func revokedRefreshTokenIsSessionExpired() async {
        CognitoStub.reply = (400, #"{"__type":"NotAuthorizedException","message":"Refresh Token has been revoked"}"#)
        let old = Session(userID: "sub-1", name: "Rafi Uddin", handle: "rafi", accessToken: "a", refreshToken: "r")
        await #expect(throws: SignInError.sessionExpired) { try await service().refresh(old) }
    }
}
