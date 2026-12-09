import Foundation
import Testing
import Domain
@testable import KoshData

/// Records the request and answers with a canned reply.
private final class RecordingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _lastRequest: URLRequest?
    let status: Int
    let body: String

    init(status: Int = 200, body: String) {
        self.status = status
        self.body = body
    }

    var lastRequest: URLRequest? { lock.withLock { _lastRequest } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { _lastRequest = request }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}

/// 401 for one token, 200 for any other.
private final class RejectsTokenTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _tokens: [String?] = []
    let rejected: String

    init(rejecting token: String) { rejected = token }

    var tokensSeen: [String?] { lock.withLock { _tokens } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let header = request.value(forHTTPHeaderField: "Authorization")
        lock.withLock { _tokens.append(header) }
        let status = header == "Bearer \(rejected)" ? 401 : 200
        let body = status == 401 ? #"{"message":"Unauthorized"}"# : "[]"
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

struct APIClientTests {
    private let baseURL = URL(string: "https://api.example.com/prod")!

    @Test func retriesOnceWithAFreshTokenAfter401() async throws {
        let transport = RejectsTokenTransport(rejecting: "stale")
        let client = APIClient(baseURL: baseURL, transport: transport,
                               accessToken: { "stale" }, refreshAccessToken: { "fresh" })

        let accounts = try await client.send(.accounts, as: [AccountDTO].self)

        #expect(accounts.isEmpty)
        #expect(transport.tokensSeen == ["Bearer stale", "Bearer fresh"])
    }

    @Test func secondUnauthorizedIsFinal() async {
        let transport = RejectsTokenTransport(rejecting: "stale")
        let client = APIClient(baseURL: baseURL, transport: transport,
                               accessToken: { "stale" }, refreshAccessToken: { "stale" })

        let error = await #expect(throws: APIError.self) {
            try await client.send(.accounts, as: [AccountDTO].self)
        }
        #expect(error?.isUnauthorized == true)
        #expect(transport.tokensSeen.count == 2)
    }

    @Test func buildsURLAndAddsBearerToken() async throws {
        let transport = RecordingTransport(body: #"{ "items": [], "nextCursor": null }"#)
        let client = APIClient(baseURL: baseURL, transport: transport, accessToken: { "jwt-123" })

        _ = try await client.send(.transactions(cursor: "10"), as: TransactionPageDTO.self)

        let request = try #require(transport.lastRequest)
        #expect(request.url?.absoluteString == "https://api.example.com/prod/transactions?cursor=10")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer jwt-123")
    }

    @Test func noTokenMeansNoAuthorizationHeader() async throws {
        let transport = RecordingTransport(body: "[]")
        let client = APIClient(baseURL: baseURL, transport: transport)

        _ = try await client.send(.accounts, as: [AccountDTO].self)

        #expect(transport.lastRequest?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func transferSendsIdempotencyKeyAndJSONBody() async throws {
        let transport = RecordingTransport(body: "{}")
        let client = APIClient(baseURL: baseURL, transport: transport)
        let amit = Person(id: "p2", name: "Amit", handle: "amit")
        let draft = try TransferDraft(fromAccountID: "a1", payee: amit, amount: Money(paise: 500), note: "tea")
        let endpoint = try Endpoint.transfer(TransferBodyDTO(draft), idempotencyKey: draft.id)

        _ = try? await client.send(endpoint, as: TransactionDTO.self)

        let request = try #require(transport.lastRequest)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Idempotency-Key") == draft.id.uuidString)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let sent = try JSONCoding.decoder.decode(TransferBodyDTO.self, from: try #require(request.httpBody))
        #expect(sent.amountPaise == 500)
        #expect(sent.payeeId == "p2")
    }

    @Test func non2xxBecomesServerError() async {
        let transport = RecordingTransport(
            status: 422,
            body: #"{ "code": "insufficient_funds", "message": "Not enough money." }"#
        )
        let client = APIClient(baseURL: baseURL, transport: transport)

        await #expect(throws: APIError.server(status: 422, code: "insufficient_funds", message: "Not enough money.")) {
            try await client.send(.accounts, as: [AccountDTO].self)
        }
    }

    @Test func non2xxWithoutJSONStillThrows() async {
        let client = APIClient(baseURL: baseURL, transport: RecordingTransport(status: 502, body: "Bad Gateway"))

        await #expect(throws: APIError.server(status: 502, code: "unknown", message: "bad gateway")) {
            try await client.send(.accounts, as: [AccountDTO].self)
        }
    }

    @Test func badBodyIsDecodingError() async {
        let client = APIClient(baseURL: baseURL, transport: RecordingTransport(body: #"{ "nope": 1 }"#))

        await #expect {
            try await client.send(.accounts, as: [AccountDTO].self)
        } throws: { error in
            if case APIError.decoding = error { true } else { false }
        }
    }

    @Test func acceptsDatesWithMilliseconds() async throws {
        let client = APIClient(baseURL: baseURL, transport: RecordingTransport(body: """
        [ { "id": "r1", "direction": "incoming", "counterparty": { "id": "p2", "name": "Amit", "handle": "amit" },
            "amountPaise": 100, "note": null, "status": "pending", "createdAt": "2026-12-01T19:30:00.123Z" } ]
        """))

        let requests = try await client.send(.requests, as: [PaymentRequestDTO].self)

        #expect(requests.count == 1)
    }
}
