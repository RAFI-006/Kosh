import Foundation

/// Moves bytes for `APIClient`. The real one is `URLSession`; in mock mode
/// it is `MockServer`, so everything above it (endpoints, JSON, DTOs,
/// repositories) runs the same code either way.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        return (data, http)
    }
}

/// What can go wrong talking to the backend. Offline and timeout errors
/// arrive unchanged as `URLError`.
public enum APIError: Error, Equatable, Sendable {
    /// The endpoint couldn't be turned into a URL.
    case invalidRequest(String)
    /// The response wasn't HTTP.
    case invalidResponse
    /// Non-2xx status. `code` is the backend's machine-readable reason,
    /// e.g. `"insufficient_funds"`; `message` is safe to show.
    case server(status: Int, code: String, message: String)
    /// 2xx, but the body didn't match the DTO.
    case decoding(String)
}

extension APIError {
    /// 401: no token, or one API Gateway turned down.
    var isUnauthorized: Bool {
        if case .server(status: 401, _, _) = self { return true }
        return false
    }
}

/// `{ "code": "...", "message": "..." }`, sent with every non-2xx status.
struct APIErrorBodyDTO: Codable {
    let code: String
    let message: String
}

/// Sends `Endpoint`s and decodes the JSON reply. Safe to share across tasks:
/// it holds only constants.
public final class APIClient: Sendable {
    /// Returns the current access token, or `nil` before sign-in.
    public typealias AccessTokenProvider = @Sendable () async throws -> String?

    private let baseURL: URL
    private let transport: any HTTPTransport
    private let accessToken: AccessTokenProvider
    private let refreshAccessToken: AccessTokenProvider?

    /// - Parameters:
    ///   - accessToken: Sent as `Authorization: Bearer …` on every call.
    ///   - refreshAccessToken: Called once after a 401 for a new token; the
    ///     call is then retried with it. `nil`: a 401 is final.
    public init(
        baseURL: URL,
        transport: any HTTPTransport = URLSessionTransport(),
        accessToken: @escaping AccessTokenProvider = { nil },
        refreshAccessToken: AccessTokenProvider? = nil
    ) {
        self.baseURL = baseURL
        self.transport = transport
        self.accessToken = accessToken
        self.refreshAccessToken = refreshAccessToken
    }

    /// A client backed by an in-memory `MockServer`: no network, no AWS.
    public static func mock(server: MockServer = MockServer()) -> APIClient {
        APIClient(baseURL: MockServer.baseURL, transport: server)
    }

    /// `GET /me` with a token that isn't stored yet: sign-in calls this to
    /// learn whose tokens it just got.
    public func profile(accessToken token: String) async throws -> ProfileDTO {
        try await send(.me, token: token)
    }

    func send<Response: Decodable>(_ endpoint: Endpoint, as _: Response.Type = Response.self) async throws -> Response {
        do {
            return try await send(endpoint, token: try await accessToken())
        } catch let error as APIError where error.isUnauthorized {
            // The token was turned down (expired early, or revoked): get a
            // new one and try once more. A second 401 is final.
            guard let refreshAccessToken, let fresh = try await refreshAccessToken() else { throw error }
            return try await send(endpoint, token: fresh)
        }
    }

    private func send<Response: Decodable>(_ endpoint: Endpoint, token: String?) async throws -> Response {
        var request = try endpoint.urlRequest(baseURL: baseURL)
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await transport.send(request)

        guard (200..<300).contains(response.statusCode) else {
            let body = try? JSONCoding.decoder.decode(APIErrorBodyDTO.self, from: data)
            throw APIError.server(
                status: response.statusCode,
                code: body?.code ?? "unknown",
                message: body?.message ?? HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
            )
        }

        do {
            return try JSONCoding.decoder.decode(Response.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }
}
