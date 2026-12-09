import Foundation

/// Real sign-in: talks to the Cognito user pool directly over HTTPS.
///
/// Cognito's API is one URL (`https://cognito-idp.<region>.amazonaws.com/`)
/// where the `X-Amz-Target` header names the action, like calling a method
/// by name. Three actions are used:
/// - `InitiateAuth` with `USER_PASSWORD_AUTH`: username + password → tokens
/// - `InitiateAuth` with `REFRESH_TOKEN_AUTH`: refresh token → new access token
/// - `RevokeToken`: sign-out kills the refresh token on the server
///
/// No AWS SDK: three small JSON calls don't need one.
public struct CognitoSignInService: SignInService {
    /// Who the tokens belong to, from the backend's `GET /me`.
    public struct Profile: Sendable, Equatable {
        public let id: String
        public let name: String
        public let handle: String?

        public init(id: String, name: String, handle: String?) {
            self.id = id
            self.name = name
            self.handle = handle
        }
    }

    /// Loads the profile with a just-issued access token (not saved yet).
    public typealias ProfileLoader = @Sendable (_ accessToken: String) async throws -> Profile

    private let endpoint: URL
    private let clientID: String
    private let urlSession: URLSession
    private let loadProfile: ProfileLoader
    private let now: @Sendable () -> Date

    public init(
        region: String,
        clientID: String,
        urlSession: URLSession,
        loadProfile: @escaping ProfileLoader,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        endpoint = URL(string: "https://cognito-idp.\(region).amazonaws.com/")!
        self.clientID = clientID
        self.urlSession = urlSession
        self.loadProfile = loadProfile
        self.now = now
    }

    // MARK: - SignInService

    public func signIn(username: String, password: String) async throws -> Session {
        let result: CognitoTokens
        do {
            result = try await initiateAuth(flow: "USER_PASSWORD_AUTH", parameters: [
                "USERNAME": username,
                "PASSWORD": password,
            ])
        } catch let error as CognitoError where error.isNotAuthorized {
            throw SignInError.incorrectCredentials
        }
        guard let refreshToken = result.RefreshToken else { throw CognitoError.missingTokens }

        let profile = try await loadProfile(result.AccessToken)
        return Session(
            userID: profile.id,
            name: profile.name,
            handle: profile.handle ?? username.lowercased(),
            accessToken: result.AccessToken,
            refreshToken: refreshToken,
            accessTokenExpiresAt: now().addingTimeInterval(TimeInterval(result.ExpiresIn))
        )
    }

    public func refresh(_ session: Session) async throws -> Session {
        guard let refreshToken = session.refreshToken else { throw SignInError.sessionExpired }
        do {
            let result = try await initiateAuth(flow: "REFRESH_TOKEN_AUTH", parameters: [
                "REFRESH_TOKEN": refreshToken,
            ])
            return session.refreshed(
                accessToken: result.AccessToken,
                expiresAt: now().addingTimeInterval(TimeInterval(result.ExpiresIn)),
                refreshToken: result.RefreshToken
            )
        } catch let error as CognitoError where error.isNotAuthorized {
            throw SignInError.sessionExpired
        }
    }

    public func signOut(_ session: Session) async {
        guard let refreshToken = session.refreshToken else { return }
        let body = ["Token": refreshToken, "ClientId": clientID]
        _ = try? await call("RevokeToken", body: body, as: Empty.self)
    }

    // MARK: - Cognito calls

    private func initiateAuth(flow: String, parameters: [String: String]) async throws -> CognitoTokens {
        let body = InitiateAuthBody(AuthFlow: flow, ClientId: clientID, AuthParameters: parameters)
        let response = try await call("InitiateAuth", body: body, as: InitiateAuthResponse.self)
        // A challenge (e.g. "set a new password") means the seed script didn't
        // finish this user. The app has no screen for that.
        guard let result = response.AuthenticationResult else {
            throw CognitoError.challenge(response.ChallengeName ?? "unknown")
        }
        return result
    }

    private func call<Body: Encodable, Response: Decodable>(
        _ action: String,
        body: Body,
        as _: Response.Type
    ) async throws -> Response {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-amz-json-1.1", forHTTPHeaderField: "Content-Type")
        request.setValue("AWSCognitoIdentityProviderService.\(action)", forHTTPHeaderField: "X-Amz-Target")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CognitoError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let failure = try? JSONDecoder().decode(ErrorBody.self, from: data)
            throw CognitoError.service(type: failure?.type ?? "HTTP \(http.statusCode)")
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }
}

/// What Cognito said no with. Only reaches the user as a generic
/// "couldn't sign you in"; `NotAuthorizedException` becomes a `SignInError`.
enum CognitoError: Error, Equatable {
    /// `__type` from the error body, e.g. `"NotAuthorizedException"`.
    case service(type: String)
    case challenge(String)
    case missingTokens
    case invalidResponse

    /// Wrong password, or a refresh token that expired or was revoked.
    var isNotAuthorized: Bool {
        guard case .service(let type) = self else { return false }
        // Cognito sometimes prefixes the type, e.g. "com.amazonaws…#NotAuthorizedException".
        return type.hasSuffix("NotAuthorizedException") || type.hasSuffix("UserNotFoundException")
    }
}

// Cognito's JSON uses PascalCase keys, so these mirror it as-is.
private struct InitiateAuthBody: Encodable {
    let AuthFlow: String
    let ClientId: String
    let AuthParameters: [String: String]
}

private struct InitiateAuthResponse: Decodable {
    let AuthenticationResult: CognitoTokens?
    let ChallengeName: String?
}

private struct CognitoTokens: Decodable {
    let AccessToken: String
    /// Seconds until the access token expires (900 for Kosh).
    let ExpiresIn: Int
    /// Only on sign-in, not on refresh.
    let RefreshToken: String?
}

private struct ErrorBody: Decodable {
    let type: String
    enum CodingKeys: String, CodingKey { case type = "__type" }
}

private struct Empty: Decodable {}
