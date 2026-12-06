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

/// `{ "code": "...", "message": "..." }`, sent with every non-2xx status.
struct APIErrorBodyDTO: Codable {
    let code: String
    let message: String
}

/// Sends `Endpoint`s and decodes the JSON reply. Safe to share across tasks:
/// it holds only constants.
public final class APIClient: Sendable {
    /// Returns the current access token, or `nil` before sign-in.
    /// Wired to Cognito and the token-refresh actor in M3.
    public typealias AccessTokenProvider = @Sendable () async throws -> String?

    private let baseURL: URL
    private let transport: any HTTPTransport
    private let accessToken: AccessTokenProvider

    public init(
        baseURL: URL,
        transport: any HTTPTransport = URLSessionTransport(),
        accessToken: @escaping AccessTokenProvider = { nil }
    ) {
        self.baseURL = baseURL
        self.transport = transport
        self.accessToken = accessToken
    }

    /// A client backed by an in-memory `MockServer`: no network, no AWS.
    public static func mock(server: MockServer = MockServer()) -> APIClient {
        APIClient(baseURL: MockServer.baseURL, transport: server)
    }

    func send<Response: Decodable>(_ endpoint: Endpoint, as _: Response.Type = Response.self) async throws -> Response {
        var request = try endpoint.urlRequest(baseURL: baseURL)
        if let token = try await accessToken() {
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
