import Foundation

/// One backend route: method, path, query, body and extra headers.
/// Built only through the static factories below, so every route the app
/// calls is listed in one place (see "Endpoint" in docs/PROJECT.md).
struct Endpoint: Sendable, Equatable {
    enum Method: String, Sendable {
        case get = "GET"
        case post = "POST"
    }

    let method: Method
    let path: String
    var query: [URLQueryItem] = []
    var body: Data?
    var headers: [String: String] = [:]
}

extension Endpoint {
    /// Who the token belongs to.
    static let me = Endpoint(method: .get, path: "/me")

    static let accounts = Endpoint(method: .get, path: "/accounts")

    static func transactions(cursor: String?) -> Endpoint {
        Endpoint(
            method: .get,
            path: "/transactions",
            query: cursor.map { [URLQueryItem(name: "cursor", value: $0)] } ?? []
        )
    }

    /// Your payees, all of them.
    static let payees = Endpoint(method: .get, path: "/payees")

    static func addPayee(_ body: NewPayeeBodyDTO) throws -> Endpoint {
        Endpoint(method: .post, path: "/payees", body: try JSONCoding.encoder.encode(body))
    }

    /// Searches your payees by name, handle or phone.
    static func people(query: String) -> Endpoint {
        Endpoint(method: .get, path: "/people", query: [URLQueryItem(name: "query", value: query)])
    }

    static func personActivity(_ personID: String) -> Endpoint {
        Endpoint(method: .get, path: "/people/\(personID)/activity")
    }

    /// `idempotencyKey` is the draft's id, so a retry never pays twice.
    static func transfer(_ body: TransferBodyDTO, idempotencyKey: UUID) throws -> Endpoint {
        Endpoint(
            method: .post,
            path: "/transfers",
            body: try JSONCoding.encoder.encode(body),
            headers: ["Idempotency-Key": idempotencyKey.uuidString]
        )
    }

    static let requests = Endpoint(method: .get, path: "/requests")

    static func createRequest(_ body: PaymentRequestBodyDTO) throws -> Endpoint {
        Endpoint(method: .post, path: "/requests", body: try JSONCoding.encoder.encode(body))
    }

    static func payRequest(_ requestID: String) -> Endpoint {
        Endpoint(method: .post, path: "/requests/\(requestID)/pay")
    }

    static func declineRequest(_ requestID: String) -> Endpoint {
        Endpoint(method: .post, path: "/requests/\(requestID)/decline")
    }
}

extension Endpoint {
    /// Joins the endpoint onto `baseURL`, e.g. `https://abc.execute-api…/accounts`.
    func urlRequest(baseURL: URL) throws -> URLRequest {
        var components = URLComponents(
            url: baseURL.appending(path: path),
            resolvingAgainstBaseURL: false
        )
        if !query.isEmpty { components?.queryItems = query }
        guard let url = components?.url else { throw APIError.invalidRequest(path) }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        return request
    }
}
